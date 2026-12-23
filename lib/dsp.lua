-- Pure DSP for one clip. No REAPER or ImGui calls here.
local DSP = {}
DSP.__index = DSP

local log, sqrt, abs, tan, pi, floor = math.log, math.sqrt, math.abs, math.tan, math.pi, math.floor
local HUGE = math.huge

local function db(x) if x <= 0 then return -HUGE end return 20 * log(x, 10) end
DSP.db = db

-- K-weighting (ITU-R BS.1770-4), coefficients derived for any sample rate
-- with the same parameters as libebur128.
local function k_coefficients(fs)
  local f0, gain, q = 1681.974450955533, 3.999843853973347, 0.7071752369554196
  local k = tan(pi * f0 / fs)
  local vh = 10 ^ (gain / 20)
  local vb = vh ^ 0.4996667741545416
  local a0 = 1 + k / q + k * k
  local shelf = {
    (vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0,
    2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0,
  }
  f0, q = 38.13547087602444, 0.5003270373238773
  k = tan(pi * f0 / fs)
  a0 = 1 + k / q + k * k
  -- numerator of the high-pass stage is exactly {1, -2, 1}: it is not divided by a0
  local highpass = { 1, -2, 1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0 }
  return shelf, highpass
end

--- cfg: sample_rate, channels, silence_db
function DSP.new(cfg)
  local fs, n = cfg.sample_rate, cfg.channels
  assert(fs and fs > 0, "invalid sample rate")
  assert(n and n >= 1, "invalid channel count")
  local self = setmetatable({
    fs = fs, n = n, frames = 0, bad = 0,
    threshold = 10 ^ ((cfg.silence_db or -60) / 20),
    silent = 0, run = 0, longest = 0, runs = 0,
    ch = {},
  }, DSP)
  for c = 1, n do self.ch[c] = { peak = 0, sum = 0, crossings = 0, negative = nil } end

  if n <= 2 and fs > 2 * 1681.974450955533 then
    self.shelf, self.hp = k_coefficients(fs)
    self.hop = floor(fs / 10 + 0.5)
    self.hop_fill, self.hop_energy = 0, 0
    self.hops = {}     -- last four 100 ms energy sums
    self.blocks = {}   -- mean energy of every 400 ms block
    for c = 1, n do
      local s = self.ch[c]
      s.x1, s.x2, s.y1, s.y2, s.z1, s.z2 = 0, 0, 0, 0, 0, 0
    end
  end
  return self
end

--- data: interleaved samples (1-based); frames: number of frames to consume
function DSP:process(data, frames)
  local n, threshold, chs = self.n, self.threshold, self.ch
  local shelf, hp = self.shelf, self.hp
  local b0, b1, b2, a1, a2, c1, c2
  if shelf then
    b0, b1, b2, a1, a2 = shelf[1], shelf[2], shelf[3], shelf[4], shelf[5]
    c1, c2 = hp[4], hp[5]
  end

  for f = 0, frames - 1 do
    local offset = f * n
    local loud = 0
    local energy = 0
    for c = 1, n do
      local s = chs[c]
      local x = data[offset + c]
      if x ~= x or x == HUGE or x == -HUGE then x = 0; self.bad = self.bad + 1 end
      local mag = abs(x)
      if mag > loud then loud = mag end
      if mag > s.peak then s.peak = mag end
      s.sum = s.sum + x * x
      local negative = x < 0
      if s.negative ~= nil and negative ~= s.negative then s.crossings = s.crossings + 1 end
      s.negative = negative

      if shelf then
        local y = b0 * x + b1 * s.x1 + b2 * s.x2 - a1 * s.y1 - a2 * s.y2
        local z = y - 2 * s.y1 + s.y2 - c1 * s.z1 - c2 * s.z2
        s.x2, s.x1 = s.x1, x
        s.y2, s.y1 = s.y1, y
        s.z2, s.z1 = s.z1, z
        energy = energy + z * z
      end
    end

    if loud < threshold then
      self.silent = self.silent + 1
      if self.run == 0 then self.runs = self.runs + 1 end
      self.run = self.run + 1
      if self.run > self.longest then self.longest = self.run end
    else
      self.run = 0
    end

    if shelf then
      self.hop_energy = self.hop_energy + energy
      self.hop_fill = self.hop_fill + 1
      if self.hop_fill == self.hop then
        local h = self.hops
        h[1], h[2], h[3], h[4] = h[2], h[3], h[4], self.hop_energy
        if h[1] then
          self.blocks[#self.blocks + 1] = (h[1] + h[2] + h[3] + h[4]) / (4 * self.hop)
        end
        self.hop_fill, self.hop_energy = 0, 0
      end
    end
  end
  self.frames = self.frames + frames
end

local function lufs_of(energy) return -0.691 + 10 * log(energy, 10) end

local function integrated(blocks)
  if not blocks then return nil, "unsupported_layout" end
  if #blocks == 0 then return nil, "too_short" end
  local absolute = 10 ^ ((-70 + 0.691) / 10)
  local function mean_above(gate)
    local sum, count = 0, 0
    for i = 1, #blocks do
      if blocks[i] > gate then sum, count = sum + blocks[i], count + 1 end
    end
    if count > 0 then return sum / count end
  end
  local first = mean_above(absolute)
  if not first then return nil, "below_gate" end
  local gated = mean_above(math.max(absolute, first / 10))  -- -10 LU = energy / 10
  if not gated then return nil, "below_gate" end
  return lufs_of(gated), "ok"
end

function DSP:finish()
  local frames, n = self.frames, self.n
  local r = {
    channels = n, sample_rate = self.fs, frames = frames, duration = frames / self.fs,
    peak = {}, rms = {}, zcr = {}, bad_samples = self.bad,
  }
  if frames == 0 then r.empty = true; return r end
  local mean_sum, peak_max, crest, zcr_max = 0, 0, nil, 0
  for c = 1, n do
    local s = self.ch[c]
    local mean_square = s.sum / frames
    mean_sum = mean_sum + mean_square
    if s.peak > peak_max then peak_max = s.peak end
    r.peak[c] = db(s.peak)
    r.rms[c] = db(sqrt(mean_square))
    r.zcr[c] = frames > 1 and s.crossings / (frames - 1) or 0
    if r.zcr[c] > zcr_max then zcr_max = r.zcr[c] end
    if mean_square > 0 then
      local value = r.peak[c] - r.rms[c]
      if not crest or value < crest then crest = value end
    end
  end
  r.peak_max = db(peak_max)
  r.rms_total = db(sqrt(mean_sum / n))
  r.crest = crest
  r.zcr_max = zcr_max
  r.silence_pct = 100 * self.silent / frames
  r.silence_count = self.runs
  r.longest_silence = self.longest / self.fs
  r.lufs, r.lufs_status = integrated(self.blocks)
  return r
end

return DSP
