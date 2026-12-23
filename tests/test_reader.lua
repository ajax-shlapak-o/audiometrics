local H = require "tests.helpers"
local Mock = require "tests.mock_reaper"
local Reader = require "lib.reader"
local Job = require "lib.job"

local function run(items, mode)
  local state = Mock.install(items)
  local job = Job.new(Reader.selected_items(), { mode = mode or "source", silence_db = -60 })
  local guard = 0
  while not job.finished and guard < 10000 do job:step(0.01); guard = guard + 1 end
  return job.results, state
end

local r, state = run {
  Mock.item { length = 1, channels = 2 },
  Mock.item { midi = true },
  Mock.item { empty = true },
  Mock.item { result = -1 },
  Mock.item { result = 0 },
  Mock.item { section = true, length = 0.5 },
}
H.check(#r == 6, "every selected item has a row")
H.check(r[1].metrics.frames == 48000, "frame count")
H.near(r[1].metrics.rms_total, -6.0206, 0.001, "constant 0.5")
H.check(r[2].error == "MIDI take" and r[3].error == "no active take", "skipped items explain why")
H.check(r[4].error == "audio read error" and r[4].metrics == nil, "-1 is an error, no numbers")
H.check(r[5].error == nil and r[5].metrics.silence_pct == 100 and r[5].metrics.frames == 48000,
  "0 means silence and analysis continues")
H.check(r[5].notes[1] == "accessor returned no audio", "fully silent accessor is noted")
H.check(r[6].metrics.frames == 24000, "section source uses parent format")
H.check(state.live == 0 and state.created == 4, "accessors destroyed")

r = run { Mock.item { value = 2 } }
H.check(r[1].notes[1]:find("above full scale"), "over 0 dBFS is noted")

-- timeline mode: project time, overlap and mute notes
local track = { name = "A", nchan = 2, items = {} }
local a = Mock.item { position = 10, length = 1, track = track }
Mock.item { position = 10.5, length = 1, track = track }
r, state = run({ a }, "timeline")
H.check(state.last_kind == "track" and state.last_time >= 10, "track accessor, project time")
H.check(r[1].notes[1]:find("overlaps"), "overlap note")
H.check(state.last_channels == 1, "mono item stays mono")
a.pan, a.muted = -1, true
r, state = run({ a }, "timeline")
H.check(state.last_channels == 2 and r[1].notes[1] == "item muted", "panned mono is read as stereo")

-- cancel releases the accessor
state = Mock.install { Mock.item { length = 600 } }
local job = Job.new(Reader.selected_items(), { mode = "source", silence_db = -60 })
job:step(0.002)
H.check(state.live == 1 and job:progress() > 0, "running")
job:cancel()
H.check(state.live == 0 and job.finished and job.cancelled, "cancel destroys accessor")

-- an exception inside processing releases the accessor and is reported
state = Mock.install { Mock.item {} }
reaper.GetAudioAccessorSamples = function() error("boom") end
job = Job.new(Reader.selected_items(), { mode = "source", silence_db = -60 })
job:step(1)
H.check(state.live == 0 and job.results[1].error:find("boom"), "exception handled")

-- item deleted while being analyzed
state = Mock.install { Mock.item { length = 600 } }
job = Job.new(Reader.selected_items(), { mode = "source", silence_db = -60 })
job:step(0.002)
reaper.ValidatePtr = function() return false end
job:step(1)
H.check(state.live == 0 and job.results[1].error:find("removed"), "deleted item")
