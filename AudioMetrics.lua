-- @description AudioMetrics: levels and dynamics of selected items (table + CSV)
-- @version 1.0.0
-- @author ajax-shlapak-o
-- @about
--   Peak, RMS (as Audacity "Measure RMS"), LUFS-I, crest, silence and ZCR.
--   Requires ReaImGui 0.10 or newer (ReaPack > ReaTeam Extensions).

local directory = debug.getinfo(1, "S").source:match("^@(.*[/\\])") or ""
package.path = directory .. "?.lua;" .. package.path

local function fail(message) reaper.ShowMessageBox(message, "AudioMetrics", 0) end

if not reaper.ImGui_GetBuiltinPath then
  return fail("AudioMetrics needs the ReaImGui extension.\n\nInstall it with ReaPack:\n" ..
    "Extensions > ReaPack > Browse packages > ReaImGui, then restart REAPER.")
end
package.path = reaper.ImGui_GetBuiltinPath() .. "/?.lua;" .. package.path
local loaded, ImGui = pcall(function() return require "imgui" "0.10" end)
if not loaded then
  return fail("AudioMetrics needs ReaImGui 0.10 or newer.\n\nUpdate it with ReaPack.\n\n" .. tostring(ImGui))
end

-- reload own modules on every run so updates apply without restarting REAPER
for _, name in ipairs { "lib.dsp", "lib.reader", "lib.job", "lib.csv", "lib.theme", "lib.ui" } do
  package.loaded[name] = nil
end
local UI = require "lib.ui"

-- toolbar button (REAPER 7.03+): lit while the window is open, a second click closes it
if reaper.set_action_options then reaper.set_action_options(1 | 4) end

local ui = UI.new(ImGui)
reaper.atexit(function()
  ui:shutdown()
  if reaper.set_action_options then reaper.set_action_options(8) end
end)

ui:analyze()  -- measure what is selected as soon as the window opens

local function loop()
  if ui:frame() then reaper.defer(loop) end
end
reaper.defer(loop)
