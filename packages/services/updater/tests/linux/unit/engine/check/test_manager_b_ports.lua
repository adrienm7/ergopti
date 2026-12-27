--- tests/unit/updater/engine/check/test_manager_b_ports.lua

--- ==============================================================================
--- MODULE: AppImage Updater Settings (Linux)
--- DESCRIPTION:
--- The limits, timer and process id the AppImage replacement receives, and the
--- refusal of shared defaults that declare no usable limit.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")

local Json = require("core.text.engine.json")

local function shared_defaults()
	local path = require("core.fs.engine.paths").shared("updater/data/defaults.json")
	local handle = assert(io.open(path, "r"))
	local text = handle:read("*a")
	handle:close()
	return Json.decode(text)
end

local function nothing() return { refusal = function() return {} end } end

--- The ports the manager hands the real replacement module.
--- @param setup table|nil { phases, timer, pid = { value } }
local function ports(setup)
	setup = setup or {}
	local defaults = shared_defaults()
	if setup.phases then setup.phases(defaults.archive_transfer.phase_timeout_ms) end
	local Update = require("updater.engine.appimage_update")
	local real, given = Update.new, nil
	Update.new = function(value) given = value; return nothing() end
	local restarter = package.loaded["updater.engine.restarter"]
	if setup.pid then
		package.loaded["updater.engine.restarter"] = { own_pid = function() return setup.pid[1] end }
	end
	local h = Transport.boot({ defaults = Json.encode(defaults), timer = setup.timer })
	h.manager._resolve_installation = function() return { kind = "appimage", appimage = "/a.AppImage" } end
	local ok, problem = pcall(h.manager.installation_refusal)
	Update.new = real
	package.loaded["updater.engine.restarter"] = restarter
	return ok, problem, given, h.manager
end

helpers.describe("AppImage transfer limits", function()
	helpers.it("(limit-declared) hands over each declared phase ceiling", function()
		local ok, problem, given = ports({ phases = function(phases)
			phases.checksum, phases.archive, phases.hash = 1, 3, 5
		end })
		helpers.assert_eq(ok, true, tostring(problem))
		helpers.assert_eq({ given.timeouts.checksum_ms, given.timeouts.download_ms, given.timeouts.hash_ms },
			{ 1, 3, 5 })
	end)

	helpers.it("(limit-refused) names the phase whose ceiling is unusable", function()
		for index, bad in ipairs({ 0, -5, 1.5, "15", false }) do
			local ok, problem = ports({ phases = function(phases) phases.checksum = bad or nil end })
			helpers.assert_eq(ok, false, "case " .. index)
			helpers.assert_eq(problem, "updater defaults declare no archive_transfer.phase_timeout_ms.checksum")
		end
	end)
end)

helpers.describe("AppImage replacement surroundings", function()
	helpers.it("(ports-timer) lends the scheduler only when it can wait", function()
		local timer = { HAS_ASYNC = true }
		local _, _, given = ports({ timer = timer })
		helpers.assert_true(given.timer == timer)
		local _, _, without = ports({ timer = { HAS_ASYNC = false } })
		helpers.assert_nil(without.timer)
	end)

	helpers.it("(ports-pid) gives its own process id, or zero when unknown", function()
		local _, _, given = ports({ pid = { 4242 } })
		helpers.assert_eq(given.pid, 4242)
		local _, _, unknown = ports({ pid = {} })
		helpers.assert_eq(unknown.pid, 0)
	end)

	helpers.it("(ports-checksum) exposes the checksum rule it hands over", function()
		local _, _, given, m = ports()
		local digest = string.rep("a", 64)
		helpers.assert_true(m._parse_appimage_checksum == given.parse_checksum)
		helpers.assert_eq(m._parse_appimage_checksum(digest .. "  " .. m.LINUX_APPIMAGE_NAME), digest)
	end)
end)
