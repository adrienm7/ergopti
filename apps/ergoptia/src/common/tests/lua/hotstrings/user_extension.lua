--- tests/lua/hotstrings/user_extension.lua

--- ==============================================================================
--- MODULE: A User's Own Extension (test support)
--- DESCRIPTION:
--- Puts an extension where the documentation tells a user to put it: a folder in
--- the `extensions` folder of the settings. It starts from the example the page
--- shows, the demo's real files, under another folder and another name, so the
--- page's steps are what the macOS and Linux tests run.
--- ==============================================================================

local helpers = require("tests.helpers")
local ScratchPath = require("tests.lua.core.scratch_path")

local M = {}

-- The names the user chose: the folder, and the line of the manifest.
M.FOLDER = "my-words"
M.NAME = "My words"

local FILES = { "manifest.toml", "hotstrings/demo-phrases.toml", "hotstrings/demo-symbols.toml", "shortcuts/menu.lua" }

--- Runs a body with a settings folder that holds the user's extension.
--- @param body function Receives the settings folder, without a trailing slash.
function M.with(body)
	local settings = ScratchPath.new("user_extension")
	local target = settings .. "/extensions/" .. M.FOLDER
	assert(os.execute("mkdir -p '" .. target .. "/hotstrings' '" .. target .. "/shortcuts'"))
	for _, name in ipairs(FILES) do
		local source = assert(io.open(helpers.driver_root() .. "/../common/extensions/ergopti-demo/" .. name, "rb"))
		local text = source:read("*a")
		source:close()
		if name == "manifest.toml" then
			local renamed, count = text:gsub('name        = "Demo"', 'name        = "' .. M.NAME .. '"')
			assert(count == 1, "the example's manifest holds its name on one line")
			text = renamed
		end
		local file = assert(io.open(target .. "/" .. name, "wb"))
		assert(file:write(text))
		file:close()
	end
	local ok, err = xpcall(body, debug.traceback, settings)
	os.execute("rm -rf '" .. settings .. "'")
	if not ok then error(err, 0) end
end

return M
