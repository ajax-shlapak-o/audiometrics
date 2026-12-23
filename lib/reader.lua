-- REAPER side: selected items and block-wise audio reading.
local Reader = {}

Reader.BLOCK = 4096

local function basename(path) return path:match("[^/\\]+$") or path end

-- section / reversed sources report 0 Hz themselves: ask the parent
local function source_format(source)
  local rate, channels, file = 0, 0, ""
  while source do
    if rate <= 0 then rate = reaper.GetMediaSourceSampleRate(source) end
    if channels <= 0 then channels = reaper.GetMediaSourceNumChannels(source) end
    if file == "" then file = reaper.GetMediaSourceFileName(source, "") end
    if rate > 0 and channels > 0 and file ~= "" then break end
    source = reaper.GetMediaSourceParent(source)
  end
  return rate, channels, file
end

local function describe(item)
  local info = {
    item = item,
    position = reaper.GetMediaItemInfo_Value(item, "D_POSITION"),
    length = reaper.GetMediaItemInfo_Value(item, "D_LENGTH"),
    name = "", file = "", track_name = "", channels = 0, sample_rate = 0,
  }
  info.track = reaper.GetMediaItem_Track(item)
  if info.track then
    local _, name = reaper.GetTrackName(info.track)
    info.track_name = name or ""
  end
  local take = reaper.GetActiveTake(item)
  if not take then info.name = "(empty item)"; info.error = "no active take"; return info end
  info.take = take
  info.name = reaper.GetTakeName(take) or ""
  if reaper.TakeIsMIDI(take) then info.error = "MIDI take"; return info end
  local rate, channels, file = source_format(reaper.GetMediaItemTake_Source(take))
  info.sample_rate, info.channels, info.file = rate, channels, basename(file)
  if info.name == "" then info.name = info.file end
  if rate <= 0 or channels <= 0 then info.error = "media offline or unreadable" end
  return info
end

function Reader.selected_items()
  local list = {}
  for i = 0, reaper.CountSelectedMediaItems(0) - 1 do
    list[#list + 1] = describe(reaper.GetSelectedMediaItem(0, i))
  end
  return list
end

local function overlaps(info)
  local a, b = info.position, info.position + info.length
  for i = 0, reaper.CountTrackMediaItems(info.track) - 1 do
    local other = reaper.GetTrackMediaItem(info.track, i)
    if other ~= info.item then
      local s = reaper.GetMediaItemInfo_Value(other, "D_POSITION")
      local e = s + reaper.GetMediaItemInfo_Value(other, "D_LENGTH")
      if s < b - 1e-6 and e > a + 1e-6 then return true end
    end
  end
  return false
end

--- mode: "source" (take accessor) or "timeline" (track accessor over the item range)
--- returns a stream, or nil and an error message
function Reader.open(info, mode)
  if info.error then return nil, info.error end
  local notes, accessor, start, length = {}, nil, 0, 0
  local channels = info.channels

  if mode == "timeline" then
    if reaper.GetMediaItemInfo_Value(info.item, "B_MUTE") == 1 then notes[#notes + 1] = "item muted" end
    if overlaps(info) then notes[#notes + 1] = "overlaps other items: their audio is included" end
    local pan = reaper.GetMediaItemTakeInfo_Value(info.take, "D_PAN")
    local track_channels = math.floor(reaper.GetMediaTrackInfo_Value(info.track, "I_NCHAN"))
    if channels == 1 and pan == 0 then channels = 1
    else channels = math.max(2, math.min(channels, track_channels)) end
    accessor = reaper.CreateTrackAudioAccessor(info.track)
    start, length = info.position, info.length
  else
    if reaper.GetMediaItemTakeInfo_Value(info.take, "I_CHANMODE") ~= 0 then
      notes[#notes + 1] = "take channel mode is set"
    end
    accessor = reaper.CreateTakeAudioAccessor(info.take)
    if accessor then
      start = reaper.GetAudioAccessorStartTime(accessor)
      length = reaper.GetAudioAccessorEndTime(accessor) - start
    end
  end
  if not accessor then return nil, "cannot create audio accessor" end

  local rate = info.sample_rate
  local total = math.floor(length * rate + 0.5)
  if total <= 0 then
    reaper.DestroyAudioAccessor(accessor)
    return nil, "item has no audio length"
  end

  local stream = { total = total, done = 0, channels = channels, sample_rate = rate, notes = notes }
  local buffer = reaper.new_array(Reader.BLOCK * channels)
  local any_audio = false

  --- returns samples, frames | nil when finished | false, message on error
  function stream:read()
    if self.done >= self.total then
      if not any_audio then
        any_audio = true
        self.notes[#self.notes + 1] = "accessor returned no audio"
      end
      return nil
    end
    local frames = math.min(Reader.BLOCK, self.total - self.done)
    buffer.clear()
    local result = reaper.GetAudioAccessorSamples(
      accessor, rate, channels, start + self.done / rate, frames, buffer)
    if result < 0 then return false, "audio read error" end
    if result > 0 then any_audio = true end
    self.done = self.done + frames
    return buffer.table(1, frames * channels), frames
  end

  function stream:close()
    if accessor then reaper.DestroyAudioAccessor(accessor); accessor = nil end
  end

  return stream
end

return Reader
