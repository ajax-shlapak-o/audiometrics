-- Medium-grey theme with dark text, same palette as the Spectrum Analyzer app
-- (specplot/gui/theme.py). No blue anywhere. Colours are 0xRRGGBBAA.
local Theme = {}

local WINDOW, BUTTON, BASE, ALTERNATE = 0x98989DFF, 0xA8A8ADFF, 0xB8B8BDFF, 0xB0B0B5FF
local TEXT, DIM, BORDER = 0x1C1C1EFF, 0x3E3E42FF, 0x7A7A7FFF
local LIGHT, POPUP, DARK, SHADOW = 0xC8C8CDFF, 0xC8C8CDFF, 0x6A6A6FFF, 0x4A4A4EFF

Theme.WARNING_TEXT = 0x402500FF

Theme.colors = {
  Text = TEXT, TextDisabled = DIM, TextSelectedBg = 0x7A7A7F80,
  WindowBg = WINDOW, ChildBg = BASE, PopupBg = POPUP, Border = BORDER,
  TitleBg = BUTTON, TitleBgActive = BUTTON, TitleBgCollapsed = BUTTON,
  FrameBg = BASE, FrameBgHovered = LIGHT, FrameBgActive = LIGHT, CheckMark = TEXT,
  Button = BUTTON, ButtonHovered = BASE, ButtonActive = BORDER,
  Header = BUTTON, HeaderHovered = BUTTON, HeaderActive = WINDOW,
  TableHeaderBg = BUTTON, TableRowBg = BASE, TableRowBgAlt = ALTERNATE,
  TableBorderStrong = BORDER, TableBorderLight = 0x8A8A8FFF,
  Separator = BORDER, SeparatorHovered = DARK, SeparatorActive = SHADOW,
  ScrollbarBg = WINDOW, ScrollbarGrab = DARK, ScrollbarGrabHovered = SHADOW, ScrollbarGrabActive = DIM,
  ResizeGrip = BORDER, ResizeGripHovered = DARK, ResizeGripActive = SHADOW,
  PlotHistogram = BORDER, NavCursor = DIM, ModalWindowDimBg = 0x00000040,
}

-- the main action buttons: darker than the window, with an outline
local ACTION = { Button = 0x84848AFF, ButtonHovered = 0x919197FF, ButtonActive = 0x727277FF, Border = SHADOW }

function Theme.push_action_buttons(ImGui, ctx)
  for name, color in pairs(ACTION) do ImGui.PushStyleColor(ctx, ImGui["Col_" .. name], color) end
  ImGui.PushStyleVar(ctx, ImGui.StyleVar_FrameBorderSize, 1)
end

function Theme.pop_action_buttons(ImGui, ctx)
  ImGui.PopStyleVar(ctx)
  ImGui.PopStyleColor(ctx, 4)
end

--- push before ImGui.Begin so the title bar is themed; returns the count to pop
function Theme.push(ImGui, ctx)
  local count = 0
  for name, color in pairs(Theme.colors) do
    ImGui.PushStyleColor(ctx, ImGui["Col_" .. name], color)
    count = count + 1
  end
  return count
end

return Theme
