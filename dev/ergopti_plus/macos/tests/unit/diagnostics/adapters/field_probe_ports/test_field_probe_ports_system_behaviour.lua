--- tests/unit/diagnostics/adapters/field_probe_ports/test_field_probe_ports_system_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Probe Ports System Readings
--- DESCRIPTION:
--- The permission, keymap, hold, input source and layout file readings of the
--- field probe ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_probe_ports_world")

local with_ports = World.with_ports
local brand = World.brand





-- ==================================
-- ==================================
-- ======= 1/ System readings =======
-- ==================================
-- ==================================

--- The permission owners, with the two native queries under test control.
local function permission_world(eventtap)
	return {
		modules = {
			["onboarding.adapters.accessibility_permission"] = {
				is_trusted = function() return true end,
				bundle_id = function() return "bundle.id" end,
				bundle_path = function() return "/Applications/Some.app", "extra" end,
			},
			["platform.system.screen_capture"] = { permission_state = function() return "denied" end },
		},
		hs = { eventtap = eventtap },
	}
end

helpers.describe("field probe ports: permissions", function()
	helpers.it("answers the grants and asks the keyboard access without prompting", function()
		local asked
		local world = permission_world({
			checkKeyboardEventAccess = function(prompt) asked = prompt; return false end,
			isSecureInputEnabled = function() return true end,
		})
		with_ports(world, function(ports)
			helpers.assert_eq(ports.permission_facts(), { accessibility = true, screen_recording = "denied",
				input_monitoring = false, secure_input = true, bundle_id = "bundle.id" })
		end)
		helpers.assert_eq(asked, false, "the query must not prompt")
	end)

	helpers.it("answers nil for a native query that is absent, raises or is not a boolean", function()
		local cases = {
			{},
			{ checkKeyboardEventAccess = function() return "granted" end, isSecureInputEnabled = function() return 1 end },
			-- A raised value that happens to be a boolean is still not an answer.
			{ checkKeyboardEventAccess = function() error(false) end, isSecureInputEnabled = function() error(true) end },
		}
		for _, eventtap in ipairs(cases) do
			with_ports(permission_world(eventtap), function(ports)
				local facts = ports.permission_facts()
				helpers.assert_nil(facts.input_monitoring)
				helpers.assert_nil(facts.secure_input)
			end)
		end
		with_ports(permission_world(nil), function(ports)
			helpers.assert_nil(ports.permission_facts().input_monitoring)
		end)
	end)

	helpers.it("answers the running bundle path alone", function()
		with_ports(permission_world({}), function(ports)
			helpers.assert_eq({ ports.running_bundle_path() }, { "/Applications/Some.app" })
		end)
	end)

	helpers.it("answers the tap states only once the keymap offers them", function()
		local states = { started = true }
		for _, case in ipairs({ { nil }, { true }, { {} }, { { tap_states = function() return states end }, states } }) do
			with_ports({ modules = {} }, function(ports)
				local saved = package.loaded["hotstrings.engine.expander"]
				package.loaded["hotstrings.engine.expander"] = case[1]
				local answer = ports.tap_states()
				package.loaded["hotstrings.engine.expander"] = saved
				helpers.assert_eq(answer, case[2])
			end)
		end
	end)

	helpers.it("answers the two hold counters and the worst hold", function()
		local asked = {}
		with_ports({ modules = {
			["metrics.engine.perf.phase_stats"] = { counter = function(name)
				asked[#asked + 1] = name
				return #asked * 3
			end },
			["core.logger.engine.logger"] = { worst_timer_hold = function() return "worst" end },
		} }, function(ports)
			helpers.assert_eq(ports.hold_counts(), { over_250ms = 3, over_1000ms = 6, worst = "worst" })
		end)
		helpers.assert_eq(asked, { "runtime.timer_hold_over_250ms", "runtime.timer_hold_over_1000ms" })
	end)

	helpers.it("answers the selected and enabled input sources", function()
		local layouts = { ids = { "a", "b" } }
		local world = { modules = { ["layouts.adapters.keyboard_source_probe"] = {
			enabled_layouts = function() return layouts end,
			current_source_id = function() return "a" end,
		} } }
		with_ports(world, function(ports)
			helpers.assert_eq(ports.input_source_facts(), { current = "a", enabled_ids = { "a", "b" } })
			layouts = nil
			helpers.assert_eq(ports.input_source_facts(), { current = "a" })
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Layout files =======
-- ===============================
-- ===============================

--- Runs layout_files over scripted folders.
local function layout_files(env, folders)
	local listed, result = {}, nil
	with_ports({ env = env, modules = { ["core.fs.engine.dir"] = { entries = function(dir)
		listed[#listed + 1] = dir
		return folders[dir] or {}
	end } } }, function(ports) result = ports.layout_files() end)
	return result, listed
end

helpers.describe("field probe ports: layout files", function()
	helpers.it("collects the brand's keylayouts and bundle files of both folders, sorted", function()
		local files, listed = layout_files({ HOME = "/Users/u" }, {
			["/Users/u/Library/Keyboard Layouts"] = { "zz-" .. brand .. ".keylayout", brand:upper() .. ".bundle", "Other.keylayout",
				brand .. ".icns", brand .. ".keylayout.bak", "Other.bundle" },
			["/Users/u/Library/Keyboard Layouts/" .. brand:upper() .. ".bundle/Contents/Resources"] = { "b.keylayout", "a.keylayout",
				"b.icns", "c.keylayout.old" },
			["/Library/Keyboard Layouts"] = { brand:lower() .. ".keylayout", "my " .. brand:lower() .. ".bundle" },
		})
		local user = "/Users/u/Library/Keyboard Layouts"
		helpers.assert_eq(files, {
			keylayouts = {
				"/Library/Keyboard Layouts/" .. brand:lower() .. ".keylayout",
				user .. "/" .. brand:upper() .. ".bundle/Contents/Resources/a.keylayout",
				user .. "/" .. brand:upper() .. ".bundle/Contents/Resources/b.keylayout",
				user .. "/zz-" .. brand .. ".keylayout",
			},
			plists = {
				"/Library/Keyboard Layouts/my " .. brand:lower() .. ".bundle/Contents/Info.plist",
				user .. "/" .. brand:upper() .. ".bundle/Contents/Info.plist",
			},
		})
		helpers.assert_eq(listed[1], user, "the user's folder comes first")
	end)

	helpers.it("reads only the system folder without a home", function()
		local files, listed = layout_files({ HOME = false }, {
			["/Library/Keyboard Layouts"] = { brand .. ".keylayout" },
		})
		helpers.assert_eq(listed, { "/Library/Keyboard Layouts" })
		helpers.assert_eq(files, { keylayouts = { "/Library/Keyboard Layouts/" .. brand .. ".keylayout" }, plists = {} })
	end)
end)
