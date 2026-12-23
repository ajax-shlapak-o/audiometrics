-- Small fake of the REAPER API used by the reader, job and UI tests.
local M = {}

function M.item(spec)
  spec.position = spec.position or 0
  spec.length = spec.length or 1
  spec.channels = spec.channels or 1
  spec.rate = spec.rate or 48000
  spec.track = spec.track or { name = "T", nchan = 2, items = {} }
  spec.track.items[#spec.track.items + 1] = spec
  return spec
end

function M.install(selected)
  local state = { live = 0, created = 0, ext = {}, clock = 0, cursor = nil }
  local r = {}
  function r.CountSelectedMediaItems() return #selected end
  function r.GetSelectedMediaItem(_, i) return selected[i + 1] end
  function r.GetMediaItemInfo_Value(it, key)
    return ({ D_POSITION = it.position, D_LENGTH = it.length, B_MUTE = it.muted and 1 or 0 })[key]
  end
  function r.GetMediaItem_Track(it) return it.track end
  function r.GetTrackName(tr) return true, tr.name end
  function r.GetMediaTrackInfo_Value(tr) return tr.nchan end
  function r.CountTrackMediaItems(tr) return #tr.items end
  function r.GetTrackMediaItem(tr, i) return tr.items[i + 1] end
  function r.GetActiveTake(it) if not it.empty then return it end end
  function r.GetTakeName(t) return t.name or "" end
  function r.TakeIsMIDI(t) return t.midi == true end
  function r.GetMediaItemTake_Source(t) return t.section and { parent = t } or t end
  function r.GetMediaSourceSampleRate(s) return s.parent and 0 or s.rate end
  function r.GetMediaSourceNumChannels(s) return s.parent and 0 or s.channels end
  function r.GetMediaSourceFileName(s) return s.parent and "" or (s.file or "/a/b/x.wav") end
  function r.GetMediaSourceParent(s) return s.parent end
  function r.GetMediaItemTakeInfo_Value(t, key) return ({ D_PAN = t.pan or 0, I_CHANMODE = t.chanmode or 0 })[key] end
  local function accessor(kind, object)
    state.live = state.live + 1; state.created = state.created + 1
    return { kind = kind, object = object }
  end
  function r.CreateTakeAudioAccessor(t) return accessor("take", t) end
  function r.CreateTrackAudioAccessor(tr) return accessor("track", tr) end
  function r.DestroyAudioAccessor() state.live = state.live - 1 end
  function r.GetAudioAccessorStartTime() return 0 end
  function r.GetAudioAccessorEndTime(a) return a.object.length end
  -- signal: constant `value` (default 0.5); `result` forces the return code
  function r.GetAudioAccessorSamples(a, rate, ch, time, frames, buf)
    local it = a.object
    if a.kind == "track" then it = a.object.items[1] end
    state.last_time, state.last_channels, state.last_kind = time, ch, a.kind
    if it.result and it.result <= 0 then return it.result end
    for i = 1, frames * ch do buf[i] = it.value or 0.5 end
    return 1
  end
  function r.new_array(size)
    local data = {}
    local buf = setmetatable({}, { __index = data, __newindex = data })
    data.clear = function() for i = 1, size do data[i] = 0 end end
    data.table = function(offset, n)
      local out = {}
      for i = 1, n do out[i] = data[offset + i - 1] end
      return out
    end
    return buf
  end
  function r.time_precise() state.clock = state.clock + 0.001; return state.clock end
  function r.GetExtState(_, k) return state.ext[k] or "" end
  function r.SetExtState(_, k, v) state.ext[k] = v end
  function r.EnumProjects() return {}, state.project or "" end
  function r.GetProjectPath() return "/tmp" end
  function r.ValidatePtr() return true end
  function r.SetEditCurPos(p) state.cursor = p end
  _G.reaper = r
  return state, r
end

return M
