-- Analyses a list of items in small time slices so the window stays responsive.
local DSP = require "lib.dsp"
local Reader = require "lib.reader"

local Job = {}
Job.__index = Job

function Job.new(items, options)
  return setmetatable({
    items = items, mode = options.mode, silence_db = options.silence_db,
    index = 1, results = {}, finished = #items == 0, cancelled = false,
  }, Job)
end

function Job:progress()
  if self.finished then return 1 end
  local part = 0
  if self.stream then part = self.stream.done / self.stream.total end
  return (self.index - 1 + part) / #self.items
end

function Job:complete_item(metrics, message)
  local info = self.items[self.index]
  local record = {
    info = info, mode = self.mode, silence_db = self.silence_db,
    metrics = metrics, error = message, notes = {},
  }
  if self.stream then
    for _, note in ipairs(self.stream.notes) do record.notes[#record.notes + 1] = note end
    record.channels = self.stream.channels
    self.stream:close()
  end
  if metrics then
    if metrics.peak_max and metrics.peak_max > 0 then
      record.notes[#record.notes + 1] = ("peak %+.2f dBFS: above full scale"):format(metrics.peak_max)
    end
    if metrics.bad_samples > 0 then record.notes[#record.notes + 1] = metrics.bad_samples .. " invalid samples" end
    if metrics.lufs_status == "too_short" then record.notes[#record.notes + 1] = "shorter than 400 ms: no LUFS" end
    if metrics.lufs_status == "unsupported_layout" then
      record.notes[#record.notes + 1] = metrics.channels .. " channels: no LUFS, L/R = channels 1-2"
    end
  end
  self.results[#self.results + 1] = record
  self.stream, self.analyzer = nil, nil
  self.index = self.index + 1
  if self.index > #self.items then self.finished = true end
end

-- one unit of work: open an item, or read and process one block
function Job:advance()
  local item = self.items[self.index].item
  if not reaper.ValidatePtr(item, "MediaItem*") then
    return self:complete_item(nil, "item was removed during analysis")
  end
  if not self.stream then
    local stream, message = Reader.open(self.items[self.index], self.mode)
    if not stream then return self:complete_item(nil, message) end
    self.stream = stream
    self.analyzer = DSP.new {
      sample_rate = stream.sample_rate, channels = stream.channels, silence_db = self.silence_db,
    }
    return
  end
  local data, frames = self.stream:read()
  if data == false then return self:complete_item(nil, frames) end
  if data then return self.analyzer:process(data, frames) end
  return self:complete_item(self.analyzer:finish())
end

function Job:step(budget)
  local deadline = reaper.time_precise() + (budget or 0.03)
  repeat
    if self.finished then return end
    local ok, message = pcall(self.advance, self)
    if not ok then self:complete_item(nil, "analysis failed: " .. tostring(message)) end
  until reaper.time_precise() >= deadline
end

function Job:cancel()
  if self.stream then self.stream:close(); self.stream = nil end
  self.finished, self.cancelled = true, true
end

return Job
