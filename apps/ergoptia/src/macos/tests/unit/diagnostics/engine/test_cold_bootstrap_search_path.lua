--- tests/unit/diagnostics/engine/test_cold_bootstrap_search_path.lua

--- The cold acceptance adds the checkout to the module search path; it must not
--- damage the entries the native host already had.
local helpers = require("tests.helpers")

local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/macos/launch/macos_cold_bootstrap.lua")
local CONFIG = { driver = "/private/driver", shared = "/private/shared", result = "/private/result.json" }

helpers.describe("cold bootstrap module search path", function()
	helpers.it("keeps the first inherited entry usable", function()
		local marker = os.tmpname()
		local directory, name = marker:match("^(.*)[/\\]([^/\\]+)$")
		name = name:gsub("%.", "_") .. "_inherited"
		local module_path = directory .. "/" .. name .. ".lua"
		local previous_hs, previous_path = rawget(_G, "hs"), package.path
		local previous_owner = rawget(_G, "ergopti_cold_bootstrap_owner")
		local published
		-- A foreign architecture ends the run right after the path is set up.
		_G.hs = { processInfo = { arch = "x86_64" },
			json = { read = function() return CONFIG end,
				write = function(value) published = value; return true end } }
		package.path = directory .. "/?.lua;" .. previous_path
		local env = setmetatable({ os = { getenv = function() return "/private/config.json" end } },
			{ __index = _G })
		local ok, failure = xpcall(function()
			local file = assert(io.open(module_path, "wb"))
			assert(file:close())
			assert(loadfile(FIXTURE, "t", env))()
			helpers.assert_true(published.error ~= nil, "A foreign architecture is refused")
			helpers.assert_true(package.searchpath(name, package.path) ~= nil,
				"The inherited entry no longer resolves its modules")
		end, debug.traceback)
		package.path, _G.hs, _G.ergopti_cold_bootstrap_owner = previous_path, previous_hs, previous_owner
		os.remove(module_path)
		os.remove(marker)
		assert(ok, failure)
	end)
end)
