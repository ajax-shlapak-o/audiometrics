-- CSV export. Pure Lua.
local CSV = {}

CSV.formats = {
  standard = { separator = ",", decimal = "." },
  excel_ua = { separator = ";", decimal = "," },
}

local function finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end

local function m(field, index)
  return function(r)
    local v = r.metrics and r.metrics[field]
    if index then v = v and v[index] end
    return v
  end
end

local function per_channel(field)
  return function(r)
    local v = r.metrics and r.metrics[field]
    if not v or #v <= 2 then return "" end
    local out = {}
    for i = 1, #v do out[i] = finite(v[i]) and string.format("%.2f", v[i]) or "-inf" end
    return table.concat(out, " | ")
  end
end

-- {title, getter, digits (nil = text)}
CSV.columns = {
  { "Track", function(r) return r.info.track_name end },
  { "Item", function(r) return r.info.name end },
  { "Source file", function(r) return r.info.file end },
  { "Position (s)", function(r) return r.info.position end, 3 },
  { "Length (s)", function(r) return r.info.length end, 3 },
  { "Channels", function(r) return r.channels or r.info.channels end, 0 },
  { "Sample rate (Hz)", function(r) return r.info.sample_rate end, 0 },
  { "Signal", function(r) return r.mode end },
  { "Peak L (dBFS)", m("peak", 1), 2 },
  { "Peak R (dBFS)", m("peak", 2), 2 },
  { "Peak max (dBFS)", m("peak_max"), 2 },
  { "RMS L (dB)", m("rms", 1), 2 },
  { "RMS R (dB)", m("rms", 2), 2 },
  { "RMS Total (dB)", m("rms_total"), 2 },
  { "LUFS-I", m("lufs"), 2 },
  { "Crest (dB)", m("crest"), 2 },
  { "Silence (%)", m("silence_pct"), 2 },
  { "Silence threshold (dBFS)", function(r) return r.silence_db end, 1 },
  { "Longest silence (s)", m("longest_silence"), 3 },
  { "ZCR", m("zcr_max"), 4 },
  { "Peak per channel", per_channel("peak") },
  { "RMS per channel", per_channel("rms") },
  { "Notes", function(r)
      local notes = {}
      if r.error then notes[1] = "ERROR: " .. r.error end
      for _, n in ipairs(r.notes or {}) do notes[#notes + 1] = n end
      return table.concat(notes, "; ")
    end },
}

local function quote(text, separator)
  if text:find('["\r\n]') or text:find(separator, 1, true) then
    return '"' .. text:gsub('"', '""') .. '"'
  end
  return text
end

function CSV.build(results, format_name)
  local format = CSV.formats[format_name] or CSV.formats.standard
  local lines, header = {}, {}
  for i, column in ipairs(CSV.columns) do header[i] = quote(column[1], format.separator) end
  lines[1] = table.concat(header, format.separator)
  for _, result in ipairs(results) do
    local cells = {}
    for i, column in ipairs(CSV.columns) do
      local value, digits = column[2](result), column[3]
      local text = ""
      if digits then
        if finite(value) then
          text = string.format("%." .. digits .. "f", value):gsub("%.", format.decimal)
        end
      else
        text = tostring(value or "")
        -- names must not be executed as spreadsheet formulas
        if text:find("^[=+%-@\t\r]") and column[1]:find("per channel") == nil then text = "'" .. text end
      end
      cells[i] = quote(text, format.separator)
    end
    lines[#lines + 1] = table.concat(cells, format.separator)
  end
  return "\239\187\191" .. table.concat(lines, "\r\n") .. "\r\n"
end

function CSV.write(path, text)
  local file, message = io.open(path, "wb")
  if not file then return false, message end
  local ok, write_message = file:write(text)
  local closed, close_message = file:close()
  if not ok then return false, write_message end
  if not closed then return false, close_message end
  return true
end

return CSV
