--- tests/support/apps/literal_loader_probe.lua

--- ==============================================================================
--- MODULE: Literal Module Loader Probe
--- DESCRIPTION:
--- A program file installs the literal module loader only when a literal root
--- is exported: a stub loader in a scratch root records what it is handed.
--- ==============================================================================

local helpers = require("tests.helpers")
local quote = require("core.text.engine.utils_core").shell_quote

local M = {}

local SEEN = "__literal_probe_install"

--- Runs the program under scripted ERGOPTI_ variables and asserts each install.
--- @param load function Receives a getenv double and runs the program file.
function M.assert_installs_only_when_exported(load)
	local pipe = assert(io.popen(helpers.program("mktemp") .. " -d"))
	local dir = pipe:read("*l")
	pipe:close()
	os.execute(helpers.program("mkdir") .. " -p " .. quote(dir .. "/core/lifecycle/engine"))
	local file = assert(io.open(dir .. "/core/lifecycle/engine/literal_module_loader.lua", "wb"))
	file:write("return { install = function(...) _G." .. SEEN .. " = { n = select('#', ...), ... } end }\n")
	file:close()
	local real = os.getenv
	local function installed(variables)
		rawset(_G, SEEN, nil)
		local ok, err = pcall(load, function(name)
			if name:sub(1, 8) == "ERGOPTI_" then return variables[name] end
			return real(name)
		end)
		local seen = rawget(_G, SEEN)
		rawset(_G, SEEN, nil)
		return ok, seen, err
	end
	local ok, err = pcall(function()
		for _, case in ipairs({ { {}, nil }, { { ERGOPTI_LITERAL_DIRECT = "1" }, "child-direct" },
			{ { ERGOPTI_LITERAL_DAEMON = "1" }, "daemon" },
			{ { ERGOPTI_LITERAL_DIRECT = "1", ERGOPTI_LITERAL_DAEMON = "1" }, "child-direct" },
			{ { ERGOPTI_LITERAL_DIRECT = "0", ERGOPTI_LITERAL_DAEMON = "0" }, nil } }) do
			local variables = { ERGOPTI_LITERAL_DRIVER_ROOT = dir, ERGOPTI_LITERAL_SHARED_ROOT = "/s",
				ERGOPTI_RUNTIME_PREFIX = "/r" }
			for key, value in pairs(case[1]) do variables[key] = value end
			local loaded, seen = installed(variables)
			helpers.assert_true(loaded)
			helpers.assert_eq(seen, { n = 4, dir, "/s", "/r", case[2] })
		end
		for _, variables in ipairs({ {}, { ERGOPTI_LITERAL_DRIVER_ROOT = "" } }) do
			local loaded, seen = installed(variables)
			helpers.assert_true(loaded)
			helpers.assert_nil(seen)
		end
		local loaded, seen, failure = installed({ ERGOPTI_LITERAL_DRIVER_ROOT = dir })
		helpers.assert_eq(loaded, false)
		helpers.assert_nil(seen)
		helpers.assert_contains(failure, "literal shared root unavailable")
	end)
	os.execute("rm -rf " .. quote(dir))
	if not ok then error(err, 0) end
end

return M
