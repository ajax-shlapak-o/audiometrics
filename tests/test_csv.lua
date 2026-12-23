local CSV = require "lib.csv"
local H = require "tests.helpers"

local rows = { {
  info = { track_name = "Drums", name = '=SUM(A1), "kick"\nnew', file = "Бочка.wav",
    position = 1.5, length = 2, channels = 2, sample_rate = 48000 },
  mode = "source", silence_db = -60, notes = { "a", "b" },
  metrics = { peak = { -1, -2 }, rms = { -12.5, -math.huge }, peak_max = -1, rms_total = -15.51,
    lufs = nil, crest = 11.5, silence_pct = 0, longest_silence = 0, zcr_max = 0.04 },
}, {
  info = { track_name = "MIDI", name = "midi", file = "", position = 0, length = 1,
    channels = 0, sample_rate = 0 },
  mode = "source", silence_db = -60, notes = {}, error = "MIDI take",
} }

local text = CSV.build(rows, "standard")
H.check(text:sub(1, 3) == "\239\187\191", "BOM")
H.check(text:find('"\'=SUM(A1), ""kick""\nnew"', 1, true), "quoting and formula guard")
H.check(text:find("Бочка.wav", 1, true), "UTF-8 kept")
H.check(text:find(",-12.50,,-15.51,,11.50,", 1, true), "-inf and missing values are empty")
H.check(text:find("ERROR: MIDI take", 1, true), "failed items are listed")

local excel = CSV.build(rows, "excel_ua")
H.check(excel:find(";-12,50;;-15,51;;11,50;", 1, true), "semicolon and decimal comma")
H.check(excel:find("Бочка.wav;1,500;2,000;2;48000;source;", 1, true), "row layout")

local header = text:match("^\239\187\191([^\r]*)")
local _, commas = header:gsub(",", "")
H.check(commas == #CSV.columns - 1, "header column count")

local path = os.tmpname()
H.check(CSV.write(path, text), "write")
local f = io.open(path, "rb")
H.check(f:read("a") == text, "bytes on disk")
f:close(); os.remove(path)
H.check(CSV.write("/nonexistent_dir_x/a.csv", text) == false, "write error is reported")
