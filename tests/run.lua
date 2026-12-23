-- usage (from the project root): lua tests/run.lua
package.path = "./?.lua;" .. package.path
local H = require "tests.helpers"
for _, name in ipairs { "test_dsp", "test_csv", "test_reader", "test_ui" } do
  local file = io.open("tests/" .. name .. ".lua", "r")
  if file then file:close(); require("tests." .. name) end
end
print(("%d passed, %d failed"):format(H.passed, H.failures))
if H.failures > 0 then
  if os and os.exit and not NO_EXIT then os.exit(1) end
end
