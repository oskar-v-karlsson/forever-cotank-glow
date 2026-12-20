-- Run from the repository root:  lua5.1 tests/run.lua  (or make check)
package.path = "./tests/?.lua;" .. package.path
local H = require("harness")

local files = {
    "tests/test_glow.lua",
}

for _, file in ipairs(files) do
    H.current = file
    local chunk = assert(loadfile(file))
    chunk(H)
end

print(string.format("%d passed, %d failed", H.passed, H.failures))
if H.failures > 0 then os.exit(1) end
