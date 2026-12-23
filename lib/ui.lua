-- ReaImGui window. Presentation only: all numbers come from lib/job.lua.
local Reader = require "lib.reader"
local Job = require "lib.job"
local CSV = require "lib.csv"
local Theme = require "lib.theme"

local UI = {}
UI.__index = UI

local SECTION = "AudioMetrics"
local TITLE = "AudioMetrics"

local function finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

local function number(v, digits)
  if v == -math.huge then return "-inf" end
  if not finite(v) then return "N/A" end
  return string.format("%." .. (digits or 2) .. "f", v)
end
UI.number = number

local function metric(field, index)
  return function(r)
    local v = r.metrics and r.metrics[field]
    if index then v = v and v[index] end
    return v
  end
end

-- {title, width, getter, digits (nil = text), hidden by default}
local COLUMNS = {
  { "Item", 220, function(r) return r.info.name end },
  { "Track", 100, function(r) return r.info.track_name end },
  { "Ch", 30, function(r) return r.channels or r.info.channels end, 0 },
  { "Length s", 70, function(r) return r.info.length end, 2 },
  { "Peak L", 60, metric("peak", 1), 2 },
  { "Peak R", 60, metric("peak", 2), 2 },
  { "RMS L", 60, metric("rms", 1), 2 },
  { "RMS R", 60, metric("rms", 2), 2 },
  { "RMS Total", 75, metric("rms_total"), 2 },
  { "LUFS-I", 60, metric("lufs"), 2 },
  { "Crest", 55, metric("crest"), 2 },
  { "Silence %", 70, metric("silence_pct"), 2 },
  { "ZCR", 60, metric("zcr_max"), 4 },
  { "Notes", 260, function(r)
      local t = {}
      if r.error then t[1] = r.error end
      for _, n in ipairs(r.notes) do t[#t + 1] = n end
      return table.concat(t, "; ")
    end },
}

function UI.sort(rows, column, descending)
  local get = COLUMNS[column][3]
  table.sort(rows, function(a, b)
    local x, y = get(a), get(b)
    if x == y then return a.order < b.order end
    if x == nil then return false end        -- missing values always last
    if y == nil then return true end
    if descending then return x > y end
    return x < y
  end)
end

--- Option/Alt+click in the header menu, as in Pro Tools: the clicked column's new
--- state is applied to all columns. The menu belongs to ImGui, so this works from
--- outside by watching what the click changed. Column 1 (Item) always stays:
--- Dear ImGui asserts on a table with no enabled column.
function UI:sync_columns()
  local ImGui, ctx = self.ImGui, self.ctx
  local now = {}
  for i = 1, #COLUMNS do
    now[i] = ImGui.TableGetColumnFlags(ctx, i - 1) & ImGui.TableColumnFlags_IsEnabled ~= 0
  end
  local alt = ImGui.GetKeyMods(ctx) & ImGui.Mod_Alt ~= 0
  local target
  if self.shown and (alt or self.alt_before) then  -- the change shows up a frame after the click
    local changed, count = nil, 0
    for i = 1, #COLUMNS do
      if now[i] ~= self.shown[i] then changed, count = i, count + 1 end
    end
    if count == 1 then target = now[changed] end
  end
  if target ~= nil then
    for i = 2, #COLUMNS do
      ImGui.TableSetColumnEnabled(ctx, i - 1, target)
      now[i] = target
    end
  end
  self.shown, self.alt_before = now, alt
end

local function setting(key, default)
  local v = reaper.GetExtState(SECTION, key)
  if v == "" then return default end
  return v
end

local function default_directory()
  local _, project = reaper.EnumProjects(-1, "")
  if project and project ~= "" then
    local dir = project:match("^(.*)[/\\]")
    local base = project:match("([^/\\]+)$"):gsub("%.[^%.]+$", "")
    return dir, base
  end
  return reaper.GetProjectPath(""), "AudioMetrics"
end

function UI.new(ImGui)
  local self = setmetatable({
    ImGui = ImGui,
    ctx = ImGui.CreateContext(TITLE),
    mode = "timeline",  -- every launch starts "As on timeline"
    silence_db = tonumber(setting("silence_db", "-60")) or -60,
    format = setting("csv_format", "standard"),
    results = {}, status = "Select items on the timeline and press Analyze.",
    path = "",
  }, UI)
  return self
end

function UI:analyze()
  local items = Reader.selected_items()
  if #items == 0 then self.status = "No items selected."; return end
  self.results, self.job = {}, Job.new(items, { mode = self.mode, silence_db = self.silence_db })
  self.analyzed = { mode = self.mode, silence_db = self.silence_db }
  self.sort_dirty = true
  self.status = ("Analyzing %d item(s)..."):format(#items)
end

function UI:update()
  local job = self.job
  if not job then return end
  job:step(0.03)
  for i = #self.results + 1, #job.results do
    job.results[i].order = i
    self.results[i] = job.results[i]
  end
  if job.finished then
    self.status = job.cancelled
      and ("Cancelled: %d of %d item(s) analyzed."):format(#self.results, #job.items)
      or ("Done: %d item(s)."):format(#self.results)
    self.job, self.sort_dirty = nil, true
  end
end

function UI:stop()
  if self.job then self.job:cancel() end
end

function UI:export(overwrite)
  local path = self.path
  if path == "" then self.export_message = "Enter a file name."; return false end
  if not path:lower():match("%.csv$") then path = path .. ".csv" end
  if not overwrite then
    local existing = io.open(path, "rb")
    if existing then existing:close(); self.confirm_path = path; return false end
  end
  local rows = {}
  for i, r in ipairs(self.results) do rows[i] = r end
  local ok, message = CSV.write(path, CSV.build(rows, self.format))
  self.confirm_path = nil
  if not ok then self.export_message = "Could not write: " .. tostring(message); return false end
  self.status = "Exported: " .. path
  reaper.SetExtState(SECTION, "csv_format", self.format, true)
  return true
end

function UI:open_export()
  local dir, base = default_directory()
  local separator = dir:find("\\") and "\\" or "/"
  self.path = dir .. separator .. base .. " metrics.csv"
  self.confirm_path, self.export_message = nil, nil
  self.ImGui.OpenPopup(self.ctx, "Export CSV")
end

function UI:export_popup()
  local ImGui, ctx = self.ImGui, self.ctx
  if not ImGui.BeginPopupModal(ctx, "Export CSV", nil, ImGui.WindowFlags_AlwaysAutoResize) then return end
  ImGui.SetNextItemWidth(ctx, 460)
  local changed, path = ImGui.InputText(ctx, "File", self.path)
  if changed then self.path, self.confirm_path = path, nil end
  if reaper.JS_Dialog_BrowseForSaveFile then
    ImGui.SameLine(ctx)
    if ImGui.Button(ctx, "Browse...") then
      local dir = self.path:match("^(.*)[/\\]") or ""
      local name = self.path:match("[^/\\]*$")
      local ok, chosen = reaper.JS_Dialog_BrowseForSaveFile("Export CSV", dir, name, "CSV\0*.csv\0")
      if ok == 1 and chosen ~= "" then self.path, self.confirm_path = chosen, nil end
    end
  end
  if ImGui.RadioButton(ctx, "Comma, decimal point", self.format == "standard") then self.format = "standard" end
  ImGui.SameLine(ctx)
  if ImGui.RadioButton(ctx, "Semicolon, decimal comma (Excel UA)", self.format == "excel_ua") then
    self.format = "excel_ua"
  end
  if self.export_message then ImGui.Text(ctx, self.export_message) end
  if self.confirm_path then
    ImGui.Text(ctx, "File already exists. Overwrite?")
    if ImGui.Button(ctx, "Overwrite") then
      if self:export(true) then ImGui.CloseCurrentPopup(ctx) end
    end
  elseif ImGui.Button(ctx, "Save") then
    if self:export(false) then ImGui.CloseCurrentPopup(ctx) end
  end
  ImGui.SameLine(ctx)
  if ImGui.Button(ctx, "Close") then ImGui.CloseCurrentPopup(ctx) end
  ImGui.EndPopup(ctx)
end

function UI:toolbar()
  local ImGui, ctx = self.ImGui, self.ctx
  local busy = self.job ~= nil

  Theme.push_action_buttons(ImGui, ctx)
  ImGui.BeginDisabled(ctx, busy)
  if ImGui.Button(ctx, "Analyze selected") then self:analyze() end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  ImGui.BeginDisabled(ctx, not busy)
  if ImGui.Button(ctx, "Cancel") then self.job:cancel() end
  ImGui.EndDisabled(ctx)
  ImGui.SameLine(ctx)
  ImGui.BeginDisabled(ctx, busy or #self.results == 0)
  if ImGui.Button(ctx, "Export CSV...") then self:open_export() end
  ImGui.EndDisabled(ctx)
  Theme.pop_action_buttons(ImGui, ctx)

  ImGui.BeginDisabled(ctx, busy)
  if ImGui.RadioButton(ctx, "Source file", self.mode == "source") then self.mode = "source" end
  ImGui.SetItemTooltip(ctx, "The take's audio without item/take volume, fades or track FX.")
  ImGui.SameLine(ctx)
  if ImGui.RadioButton(ctx, "As on timeline", self.mode == "timeline") then self.mode = "timeline" end
  ImGui.SetItemTooltip(ctx, "What the track plays in the item's range, before track FX and fader.")
  ImGui.SameLine(ctx)
  ImGui.SetNextItemWidth(ctx, 90)
  local changed, value = ImGui.InputDouble(ctx, "Silence threshold, dBFS", self.silence_db, 0, 0, "%.0f")
  if changed then self.silence_db = math.max(-150, math.min(0, value)) end
  ImGui.EndDisabled(ctx)

  if busy then
    ImGui.ProgressBar(ctx, self.job:progress(), -1, 0)
  end
  ImGui.Text(ctx, self.status)
  local a = self.analyzed
  if a and not busy and (a.mode ~= self.mode or a.silence_db ~= self.silence_db) then
    ImGui.TextColored(ctx, Theme.WARNING_TEXT, "Settings changed: press Analyze again to update the numbers.")
  end
end

function UI:tooltip(r)
  local ImGui, ctx = self.ImGui, self.ctx
  if not ImGui.BeginItemTooltip(ctx) then return end
  ImGui.Text(ctx, r.info.name)
  if r.info.file ~= "" then ImGui.Text(ctx, "Source: " .. r.info.file) end
  local met = r.metrics
  if met and not met.empty then
    ImGui.Text(ctx, ("%d Hz, longest silence %.3f s"):format(met.sample_rate, met.longest_silence))
    for c = 1, met.channels do
      ImGui.Text(ctx, ("Ch %d: peak %s dBFS, RMS %s dB"):format(c, number(met.peak[c]), number(met.rms[c])))
    end
  end
  ImGui.Text(ctx, "Click to move the edit cursor to this item.")
  ImGui.EndTooltip(ctx)
end

function UI:table()
  local ImGui, ctx = self.ImGui, self.ctx
  local flags = ImGui.TableFlags_Sortable | ImGui.TableFlags_SortTristate | ImGui.TableFlags_Resizable | ImGui.TableFlags_Reorderable
    | ImGui.TableFlags_Hideable | ImGui.TableFlags_RowBg | ImGui.TableFlags_Borders
    | ImGui.TableFlags_ScrollX | ImGui.TableFlags_ScrollY
  if not ImGui.BeginTable(ctx, "results", #COLUMNS, flags) then return end
  ImGui.TableSetupScrollFreeze(ctx, 1, 1)
  for i, column in ipairs(COLUMNS) do
    local column_flags = ImGui.TableColumnFlags_WidthFixed
    if i == 1 then column_flags = column_flags | ImGui.TableColumnFlags_NoHide end
    ImGui.TableSetupColumn(ctx, column[1], column_flags, column[2], i)
  end
  ImGui.TableHeadersRow(ctx)
  self:sync_columns()

  local changed = ImGui.TableNeedSort(ctx)
  if changed or self.sort_dirty then
    local ok, _, id, direction = ImGui.TableGetColumnSortSpecs(ctx, 0)
    if ok then
      UI.sort(self.results, id, direction == ImGui.SortDirection_Descending)
    else  -- no sort column: selection (timeline) order
      table.sort(self.results, function(a, b) return a.order < b.order end)
    end
    self.sort_dirty = false
  end

  for row, r in ipairs(self.results) do
    ImGui.TableNextRow(ctx)
    for i, column in ipairs(COLUMNS) do
      if ImGui.TableSetColumnIndex(ctx, i - 1) then
        local value, digits = column[3](r), column[4]
        if i == 1 then
          if ImGui.Selectable(ctx, value .. "##" .. r.order) and reaper.ValidatePtr(r.info.item, "MediaItem*") then
            reaper.SetEditCurPos(r.info.position, true, false)
          end
          self:tooltip(r)
        elseif digits then
          -- R column stays blank for mono material
          if value == nil and r.metrics and r.metrics.channels == 1 and column[1]:find(" R$") then
            ImGui.Text(ctx, "")
          else
            ImGui.Text(ctx, number(value, digits))
          end
        else
          ImGui.Text(ctx, value)
        end
      end
    end
  end
  ImGui.EndTable(ctx)
end

--- draw one frame; returns false when the window was closed
function UI:frame()
  local ImGui, ctx = self.ImGui, self.ctx
  self:update()
  local colors = Theme.push(ImGui, ctx)
  ImGui.SetNextWindowSize(ctx, 1100, 420, ImGui.Cond_FirstUseEver)
  local visible, open = ImGui.Begin(ctx, TITLE, true)
  if visible then
    self:toolbar()
    self:export_popup()
    self:table()
    ImGui.End(ctx)
  end
  ImGui.PopStyleColor(ctx, colors)
  return open
end

function UI:shutdown()
  self:stop()
  reaper.SetExtState(SECTION, "silence_db", tostring(self.silence_db), true)
end

return UI
