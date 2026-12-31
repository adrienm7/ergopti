--- tests/unit/diagnostics/engine/test_native_bootstrap_partial_setup.lua

--- A bootstrap whose poll timer cannot be created still owns its armed
--- admission watchdog: its settled receipt must answer for stopping it.
local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local SourceFile = require("tests.support.source_file")

local NONCE = "0123456789abcdef0123456789abcdef"
local KEY = "__ergopti_native_bootstrap"
local FIXTURE = helpers.driver_root() .. require("core.text.engine.repo_root").id_from_tree("tools", "diagnostics/macos/hammerspoon/hs_native_bootstrap.lua")
local IDENTITY = { processID = 7001, executablePath = "/private/Hammerspoon",
	bundleID = "org.hammerspoon.Hammerspoon", version = "1.1.1" }

helpers.describe("native bootstrap interrupted setup", function()
	helpers.it("reports an admission watchdog that will not stop", function()
		local base = os.tmpname()
		local paths = { context = base .. ".context", settled = base .. ".settled" }
		local previous_hs, previous_owner = rawget(_G, "hs"), rawget(_G, KEY)
		local watchdog
		_G.hs = {
			processInfo = IDENTITY,
			json = { decode = Json.decode, encode = Json.encode },
			fs = { attributes = function() return nil end },
			timer = {
				doAfter = function(_, callback)
					watchdog = { fire = callback, stop = function() return false end }
					return watchdog
				end,
				new = function() error("independent creation failure") end,
			},
		}
		_G[KEY] = nil
		local ok, failure = xpcall(function()
			local file = assert(io.open(paths.context, "wb"))
			assert(file:write(assert(Json.encode({
				schema_version = 1, contract = "hs.startup.native-feature", feature = "karabiner_config",
				nonce = NONCE, admission_timeout = 10, feature_timeout = 30,
				executable = IDENTITY.executablePath, bundle_id = IDENTITY.bundleID,
				version = IDENTITY.version, paths = paths,
			}))))
			assert(file:close())
			local bootstrap = assert(loadfile(FIXTURE))()
			helpers.assert_eq(pcall(bootstrap.run, paths.context), false)
			watchdog.fire()
			local receipt = Json.decode(SourceFile.read(paths.settled))
			helpers.assert_eq(receipt.complete, false)
			helpers.assert_eq(receipt.cleanup_acknowledged, false)
			local reasons = table.concat(receipt.errors, "\n")
			helpers.assert_true(reasons:find("Bootstrap timer stop refused", 1, true) ~= nil, reasons)
		end, debug.traceback)
		_G.hs, _G[KEY] = previous_hs, previous_owner
		for _, path in pairs({ base, paths.context, paths.settled }) do os.remove(path) end
		assert(ok, failure)
	end)
end)
