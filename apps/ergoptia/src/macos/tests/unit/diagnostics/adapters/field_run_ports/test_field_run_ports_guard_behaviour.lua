--- tests/unit/diagnostics/adapters/field_run_ports/test_field_run_ports_guard_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Ports Configuration Guard
--- DESCRIPTION:
--- What the configuration guard of the field run captures, puts back, removes
--- and reports.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_run_ports_world")

local with_ports = World.with_ports
local file_system = World.file_system
local storage = World.storage

local LOG = "diagnostics.adapters.field_run_ports"





-- ======================================
-- ======================================
-- ======= 1/ Configuration guard =======
-- ======================================
-- ======================================

local KEYS = { "ConfigTomlPath", "TapHoldConfigPath", "MlxActiveModelPath", "PersonalTomlPath",
	"PersonalInfoTomlPath" }

--- The guard's owners over five files and a preference table.
local function guard(files, settings, script)
	script = script or {}
	local fs = file_system(files, script.fs)
	local world = { modules = {
		["core.fs.adapters.file_system"] = fs,
		["core.fs.adapters.storage"] = storage(settings, script.storage),
		["settings.engine.paths"] = { get = function(key)
			if script.paths and script.paths[key] ~= nil then return script.paths[key] or nil end
			return "/" .. key
		end },
		["keyboard.adapters.karabiner.lease_controller"] = { RUNTIME_SETTING_KEYS = { "ledger" } },
	} }
	return world, fs
end

--- One file per guarded key.
local function guarded_files()
	local files = {}
	for _, key in ipairs(KEYS) do files["/" .. key] = "before " .. key end
	return files
end

helpers.describe("field run ports: configuration snapshot", function()
	helpers.it("captures the five files and every preference but the runtime ones", function()
		local files = guarded_files()
		files["/TapHoldConfigPath"] = nil
		local world = guard(files, { b = 2, ledger = { "t" }, a = "x" })
		with_ports(world, function(ports)
			local snapshot = ports.config_snapshot()
			local captured = {}
			for _, file in ipairs(snapshot.files) do
				captured[#captured + 1] = table.concat({ file.key, file.path, file.status, file.content or "-" }, "|")
			end
			helpers.assert_eq(captured, {
				"ConfigTomlPath|/ConfigTomlPath|ok|before ConfigTomlPath",
				"TapHoldConfigPath|/TapHoldConfigPath|absent|-",
				"MlxActiveModelPath|/MlxActiveModelPath|ok|before MlxActiveModelPath",
				"PersonalTomlPath|/PersonalTomlPath|ok|before PersonalTomlPath",
				"PersonalInfoTomlPath|/PersonalInfoTomlPath|ok|before PersonalInfoTomlPath",
			})
			helpers.assert_eq(snapshot.settings, { a = '"x"', b = "2" })
		end)
	end)

	helpers.it("refuses an unresolved path or an unreadable file", function()
		local cases = {
			{ { paths = { PersonalTomlPath = false } }, "config path PersonalTomlPath is unresolved" },
			{ { paths = { PersonalTomlPath = "" } }, "config path PersonalTomlPath is unresolved" },
			{ { fs = { status = { ["/TapHoldConfigPath"] = "denied" } } },
				"config file TapHoldConfigPath is unreadable" },
		}
		for _, case in ipairs(cases) do
			with_ports((guard(guarded_files(), {}, case[1])), function(ports)
				local ok, err = pcall(ports.config_snapshot)
				helpers.assert_eq({ ok, err }, { false, case[2] })
			end)
		end
	end)
end)

helpers.describe("field run ports: configuration restore", function()
	helpers.it("rewrites each changed file and asks a reload only for a live one", function()
		local live = { ConfigTomlPath = true, PersonalTomlPath = true, PersonalInfoTomlPath = true }
		for _, key in ipairs(KEYS) do
			local files = guarded_files()
			local world, fs = guard(files, {})
			with_ports(world, function(ports, run)
				local snapshot = ports.config_snapshot()
				files["/" .. key] = "changed"
				helpers.assert_eq(ports.config_restore(snapshot),
					{ restored = { key }, failed = {}, reload = live[key] == true })
				helpers.assert_eq(run.logs,
					{ { "warn", LOG, "The field run changed %s; putting it back.", key } })
			end)
			helpers.assert_eq(fs.calls, { { "write", "/" .. key, "before " .. key } })
		end
	end)

	helpers.it("deletes a created file and names a file it could not put back", function()
		local cases = {
			{ fs = { write = false }, key = "ConfigTomlPath", before = "a", after = "b" },
			{ fs = { write = "yes" }, key = "ConfigTomlPath", before = "a", after = "b" },
			{ fs = { delete = false }, key = "PersonalTomlPath", after = "b" },
			{ fs = { delete = "yes" }, key = "PersonalTomlPath", after = "b" },
		}
		for _, case in ipairs(cases) do
			local files = { ["/" .. case.key] = case.before }
			local world, fs = guard(files, {}, { fs = case.fs })
			with_ports(world, function(ports)
				local snapshot = ports.config_snapshot()
				files["/" .. case.key] = case.after
				helpers.assert_eq(ports.config_restore(snapshot),
					{ restored = {}, failed = { case.key }, reload = false })
			end)
			helpers.assert_eq(fs.calls[1][1], case.before and "write" or "delete")
		end
		local files = {}
		local world, fs = guard(files, {})
		with_ports(world, function(ports)
			local snapshot = ports.config_snapshot()
			files["/PersonalInfoTomlPath"] = "new"
			helpers.assert_eq(ports.config_restore(snapshot),
				{ restored = { "PersonalInfoTomlPath" }, failed = {}, reload = true })
		end)
		helpers.assert_eq(fs.calls, { { "delete", "/PersonalInfoTomlPath" } })
	end)

	helpers.it("puts back changed, removed and added preferences, sorted, and says which failed", function()
		for _, outcome in ipairs({ true, false, "yes" }) do
			local settings = { z = 1, m = { 2 }, ledger = 1 }
			local script = {}
			if outcome ~= true then script = { set = outcome, delete = outcome } end
			with_ports((guard({}, settings, { storage = script })), function(ports, run)
				local snapshot = ports.config_snapshot()
				settings.z, settings.m, settings.b, settings.ledger = 3, nil, "added", 2
				local result = ports.config_restore(snapshot)
				local names = { "setting_b", "setting_m", "setting_z" }
				helpers.assert_eq(result, { restored = outcome == true and names or {},
					failed = outcome == true and {} or names, reload = false })
				local messages = {}
				for _, log in ipairs(run.logs) do messages[log[4]] = log[3] end
				helpers.assert_eq(messages, {
					b = "The field run added the preference %s; removing it.",
					m = "The field run changed the preference %s; putting it back.",
					z = "The field run changed the preference %s; putting it back.",
				})
			end)
			if outcome == true then helpers.assert_eq(settings, { z = 1, m = { 2 }, ledger = 2 }) end
		end
	end)
end)
