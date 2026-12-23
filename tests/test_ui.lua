-- Drives the window logic against a fake ImGui that records calls.
local H = require "tests.helpers"
local Mock = require "tests.mock_reaper"
local UI = require "lib.ui"

local state = Mock.install {
  Mock.item { name = "loud", value = 0.9 }, Mock.item { name = "quiet", value = 0.1 },
  Mock.item { name = "midi", midi = true },
}

local click, texts, depth = nil, {}, 0
local enabled, mods = {}, 0
local constants = { SortDirection_Descending = 2, TableColumnFlags_IsEnabled = 1, Mod_Alt = 4 }
local returns = {
  TableGetColumnFlags = function(_, i) return enabled[i] == false and 0 or 1 end,
  TableSetColumnEnabled = function(_, i, v) enabled[i] = v end,
  GetKeyMods = function() return mods end,
  CreateContext = function() return {} end,
  Begin = function() return true, true end,
  BeginTable = function() return true end,
  BeginPopupModal = function() return false end,
  BeginItemTooltip = function() return true end,
  TableSetColumnIndex = function() return true end,
  TableNeedSort = function() return false, true end,
  TableGetColumnSortSpecs = function() return true, 8, 9, 2 end,  -- RMS Total, descending
  Button = function(_, label) return label == click end,
  InputDouble = function(_, _, v) return false, v end,
  Text = function(_, t) assert(type(t) == "string" or type(t) == "number", "Text needs a string"); texts[#texts + 1] = tostring(t) end,
  Selectable = function(_, label) return label:find("^loud") ~= nil end,
}
local pushed = 0
returns.PushStyleColor = function() pushed = pushed + 1 end
returns.PopStyleColor = function(_, n) pushed = pushed - n end
returns.PushStyleVar = function() pushed = pushed + 1 end
returns.PopStyleVar = function(_, n) pushed = pushed - (n or 1) end
local ImGui = setmetatable({}, { __index = function(_, key)
  if key:find("_") then return constants[key] or 0 end
  return function(...)
    if returns[key] then return returns[key](...) end
    return false
  end
end })

local ui = UI.new(ImGui)
H.check(ui:frame(), "first frame")
H.check(pushed == 0, "every pushed colour is popped")
click = "Analyze selected"; ui:frame(); click = nil
for _ = 1, 500 do ui:frame(); if not ui.job then break end end
H.check(not ui.job and #ui.results == 3, "analysis finishes across frames")
ui:frame()
H.check(ui.results[1].info.name == "loud" and ui.results[2].info.name == "quiet"
  and ui.results[3].info.name == "midi", "sorted by RMS Total, missing last")
H.check(state.cursor == 0, "row click moves the edit cursor")

returns.TableGetColumnSortSpecs = function() return false end
ui.sort_dirty = true; ui:frame()
H.check(ui.results[1].order == 1 and ui.results[3].order == 3, "no sort column restores selection order")

-- Option+click on a column check mark
local function shown()
  local n = 0
  for i = 0, 13 do if enabled[i] ~= false then n = n + 1 end end
  return n
end
ui:frame()
enabled[3] = false; ui:frame(); ui:frame()
H.check(shown() == 13, "plain click changes one column")
enabled[3] = true; ui:frame()
mods = 4; enabled[5] = false; ui:frame(); ui:frame()
H.check(shown() == 1 and enabled[0] ~= false, "option+click with all shown leaves only Item")
enabled[2] = true; ui:frame(); ui:frame()
H.check(shown() == 14, "option+click with all others hidden shows all")
enabled[7] = false; mods = 0; ui:frame()  -- key released before the change is seen
H.check(shown() == 1, "quick release still works")

local path = os.tmpname()
os.remove(path)
ui.path = path
H.check(ui:export(false), "export")
ui.path = path .. ".csv"
H.check(not ui:export(false) and ui.confirm_path, "existing file needs confirmation")
H.check(ui:export(true), "overwrite after confirmation")
os.remove(path .. ".csv")
ui:shutdown()
H.check(state.ext.silence_db == "-60.0" or state.ext.silence_db == "-60", "settings saved")
state.ext.mode = "source"
H.check(UI.new(ImGui).mode == "timeline", "every launch starts as on timeline")
local launched = UI.new(ImGui)
launched:analyze()
H.check(launched.job and launched.job.mode == "timeline", "analysis on launch")
