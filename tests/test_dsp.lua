local DSP = require "lib.dsp"
local H = require "tests.helpers"

local function run(data, frames, channels, fs, block)
  local a = DSP.new { sample_rate = fs, channels = channels }
  block = block or 8192
  local done = 0
  while done < frames do
    local n = math.min(block, frames - done)
    local part = {}
    for i = 1, n * channels do part[i] = data[done * channels + i] end
    a:process(part, n)
    done = done + n
  end
  return a:finish()
end

-- BS.1770 calibration: 997 Hz full-scale sine in one channel = -3.01 LUFS
for _, fs in ipairs { 44100, 48000, 96000 } do
  local d, n = H.sine(fs, 5, 997, { 1 })
  local r = run(d, n, 1, fs)
  H.near(r.lufs, -3.01, 0.02, "997 Hz LUFS at " .. fs)  -- 96 kHz: -3.028, same design as libebur128
  H.near(r.rms[1], -3.0103, 0.001, "sine RMS at " .. fs)
  H.near(r.peak[1], 0, 0.001, "sine peak at " .. fs)
  H.near(r.crest, 3.0103, 0.002, "sine crest at " .. fs)
end

-- stereo: total RMS is the root of the mean of squares (Audacity "Stereo")
local d, n = H.sine(48000, 2, 1000, { 0.5, 0.25 })
local r = run(d, n, 2, 48000)
H.near(r.rms[1], DSP.db(0.5 / math.sqrt(2)), 0.001, "RMS L")
H.near(r.rms[2], DSP.db(0.25 / math.sqrt(2)), 0.001, "RMS R")
H.near(r.rms_total, DSP.db(math.sqrt((0.5 ^ 2 + 0.25 ^ 2) / 4)), 0.001, "RMS total")
H.near(r.zcr_max, 2 * 1000 / 48000, 0.0001, "ZCR")

-- block size must not change anything
local other = run(d, n, 2, 48000, 137)
for _, key in ipairs { "rms_total", "peak_max", "lufs", "crest", "silence_pct", "zcr_max" } do
  H.near(other[key], r[key], 1e-9, "block independence: " .. key)
end

-- digital silence
local zero = {}
for i = 1, 96000 do zero[i] = 0 end
r = run(zero, 48000, 2, 48000)
H.check(r.rms_total == -math.huge and r.peak_max == -math.huge, "silence is -inf")
H.check(r.lufs == nil and r.lufs_status == "below_gate", "silence has no LUFS")
H.check(r.crest == nil, "silence has no crest")
H.near(r.silence_pct, 100, 1e-9, "silence 100%")
H.near(r.longest_silence, 1, 1e-9, "longest silence")
H.check(r.silence_count == 1, "one silent run")

-- one silent channel must not poison crest
d, n = H.sine(48000, 1, 1000, { 0.5, 0 })
r = run(d, n, 2, 48000)
H.near(r.crest, 3.0103, 0.002, "crest ignores silent channel")

-- too short for LUFS, multichannel, NaN, empty
d, n = H.sine(48000, 0.2, 1000, { 0.5 })
r = run(d, n, 1, 48000)
H.check(r.lufs_status == "too_short", "short clip")
d, n = H.sine(48000, 1, 1000, { 0.1, 0.2, 0.3, 0.4 })
r = run(d, n, 4, 48000)
H.check(r.lufs_status == "unsupported_layout" and #r.rms == 4, "4 channels")
r = run({ 0 / 0, 0.5 }, 2, 1, 48000)
H.check(r.bad_samples == 1 and r.peak_max == r.peak_max, "NaN is counted, not propagated")
r = run({}, 0, 1, 48000)
H.check(r.empty, "empty input")
