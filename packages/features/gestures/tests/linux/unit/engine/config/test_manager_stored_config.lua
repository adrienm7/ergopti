--- tests/unit/gestures/engine/config/test_manager_stored_config.lua

--- ==============================================================================
--- MODULE: Gesture Stored Configuration
--- DESCRIPTION:
--- What config.toml holds is read once: the legacy section under the canonical
--- one, retired entries reported with their path and left out, and the same
--- walk answering the cleanup, the scope and the parameter transaction.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local Fixture = dofile(dir .. "/binding_fixture.lua")
local TomlCodec = require("core.text.engine.toml_codec")

local FINDER = "gestures.adapters.touchpad_finder"

--- A finder with no touchpad, counting how often a start was attempted.
local function no_touchpad()
	local calls = { 0 }
	return { find = function() calls[1] = calls[1] + 1; return nil, "none" end }, calls
end

local CONFIG = [==[
[linux.gestures]
tap_3 = "enter"
tap_4 = "vol_up"

[linux.action_parameters]
tap_3__open_url = "https://legacy.example"
tap_4__open_url = "https://legacy-four.example"
keyboard__ctrl_k__open_url = "https://keyboard.example"

[gestures]
enabled = true
tap_4 = "enter"
tap_9 = "enter"
tap_2 = 5
tap_5 = "retired_action"
slot_text = "enter"

[gestures.modes]
swipe_3_left = "Incremental"
swipe_3_up = "often"
tap_3 = "x1"

[gestures.sensitivities]
swipe_3_left = 7
swipe_3_up = "wide"
tap_3 = 7

[gesture_parameters]
tap_4__open_url = "https://current.example"
tap_2__open_url = "ftp://refused"
tap_2__retired = "x"
removed_slot__open_url = "https://gone.example"
]==]

local OUTDATED = {
	"gestures.tap_9", "gestures.tap_2", "gestures.tap_5", "gestures.slot_text",
	"gestures.modes.swipe_3_up", "gestures.modes.tap_3",
	"gestures.sensitivities.swipe_3_up", "gestures.sensitivities.tap_3",
	"gesture_parameters.tap_2__open_url", "gesture_parameters.tap_2__retired",
	"gesture_parameters.removed_slot__open_url",
}

--- Runs a body over a manager that loaded CONFIG.
local function loaded(body, options)
	local finder, calls = no_touchpad()
	Fixture.with_config(CONFIG, function(path, read)
		local init = { persist = true, config_path = path }
		for key, value in pairs(options or {}) do init[key] = value end
		Fixture.with_manager({ stubs = { [FINDER] = finder }, init = init, stored_master = true },
			function(manager, logs) body(manager, logs, calls, path, read) end)
	end)
end

helpers.describe("gestures: loading the stored configuration", function()
	helpers.it("lets the canonical section win over the legacy one and says so once", function()
		loaded(function(manager, logs, calls)
			helpers.assert_eq(manager.get_action("tap_3"), "enter", "legacy alone is kept")
			helpers.assert_eq(manager.get_action("tap_4"), "enter", "canonical wins")
			helpers.assert_eq(manager.get_action("tap_5"), "none")
			helpers.assert_eq(manager.get_action_parameter("tap_3", "open_url"), "https://legacy.example")
			helpers.assert_eq(manager.get_action_parameter("tap_4", "open_url"), "https://current.example")
			helpers.assert_eq(manager.get_mode("swipe_3_left"), "incremental")
			helpers.assert_eq(manager.get_sensitivity("swipe_3_left"), 7)
			helpers.assert_eq(manager.get_mode("swipe_3_up"), manager.DEFAULT_MODES.swipe_3_up)
			helpers.assert_eq(calls[1], 1, "the stored master starts the reader")
			helpers.assert_true(Fixture.logged(logs, "info",
				"legacy [linux.gestures] section — they will be rewritten under [gestures]"))
		end)
	end)

	helpers.it("lets the caller's master win over the stored one", function()
		loaded(function(_, _, calls) helpers.assert_eq(calls[1], 0) end, { enabled = false })
	end)

	helpers.it("reports every retired entry with its path", function()
		local Outdated = require("settings.engine.migration.outdated")
		loaded(function(manager)
			local reported = Outdated.collect_reports(function()
				manager.mark_config_reads(TomlCodec.decode(CONFIG), function() end)
			end)
			for _, path in ipairs(OUTDATED) do helpers.assert_eq(reported[path], true, path) end
			helpers.assert_nil(reported["gestures.enabled"])
			helpers.assert_nil(reported["gestures.modes"])
			helpers.assert_nil(reported["gestures.sensitivities"])
		end)
	end)

	helpers.it("reports a mode table's name when it holds no table", function()
		local Outdated = require("settings.engine.migration.outdated")
		Fixture.with_manager({}, function(manager)
			local reported = Outdated.collect_reports(function()
				manager.mark_config_reads({ gestures = { modes = "all", sensitivities = 3 } }, function() end)
			end)
			helpers.assert_eq(reported["gestures.modes"], true)
			helpers.assert_eq(reported["gestures.sensitivities"], true)
		end)
	end)
end)

helpers.describe("gestures: what the cleanup, the scope and a transaction read from a file", function()
	helpers.it("marks exactly what it takes, and applies nothing while marking", function()
		Fixture.with_manager({}, function(manager)
			local marked = {}
			manager.mark_config_reads(TomlCodec.decode(CONFIG), function(...)
				marked[#marked + 1] = table.concat({ ... }, "|")
			end)
			table.sort(marked)
			helpers.assert_eq(marked, {
				"gesture_parameters|tap_4__open_url",
				"gestures|enabled", "gestures|modes|swipe_3_left", "gestures|sensitivities|swipe_3_left",
				"gestures|tap_4",
				"linux|action_parameters|keyboard__ctrl_k__open_url",
				"linux|action_parameters|tap_3__open_url", "linux|action_parameters|tap_4__open_url",
				"linux|gestures|tap_3", "linux|gestures|tap_4",
			})
			helpers.assert_eq(manager.get_action("tap_4"), "none")
			helpers.assert_eq(manager.get_mode("swipe_3_left"), manager.DEFAULT_MODES.swipe_3_left)
		end)
	end)

	helpers.it("deletes only the legacy leaves it consumed, and only gesture values", function()
		Fixture.with_manager({}, function(manager)
			local found = {}
			for _, row in ipairs(manager.scope_legacy_operations(TomlCodec.decode(CONFIG))) do
				helpers.assert_eq(row.delete, true)
				found[#found + 1] = row.section .. "|" .. row.key
			end
			table.sort(found)
			helpers.assert_eq(found, {
				"linux.action_parameters|tap_3__open_url", "linux.action_parameters|tap_4__open_url",
				"linux.gestures|tap_3", "linux.gestures|tap_4",
			})
		end)
	end)

	helpers.it("lists the parameter paths and legacy rows of the recognized bindings", function()
		Fixture.with_manager({}, function(manager)
			manager.set_action_parameter("tap_5", "open_url", "https://runtime.example")
			manager.set_action_parameter("tap_2", "open_url", "https://runtime.example")
			local paths, legacy = manager.parameter_configuration_inventory(TomlCodec.decode(CONFIG),
				function(binding) return binding == "tap_4" or binding == "tap_5" or binding == "keyboard__ctrl_k" end)
			table.sort(paths)
			helpers.assert_eq(paths, { "gesture_parameters.tap_4__open_url", "gesture_parameters.tap_5__open_url" })
			local rows = {}
			for _, row in ipairs(legacy) do
				helpers.assert_eq(row.delete, true)
				rows[#rows + 1] = row.section .. "|" .. row.key
			end
			table.sort(rows)
			helpers.assert_eq(rows, { "linux.action_parameters|keyboard__ctrl_k__open_url",
				"linux.action_parameters|tap_4__open_url" })
		end)
	end)
end)

helpers.describe("gestures: a file that cannot be read changes nothing", function()
	helpers.it("stays quiet for an absent file and reports an unreadable one", function()
		Fixture.with_config(nil, function(path)
			Fixture.with_manager({ init = { persist = true, config_path = path } }, function(manager, logs)
				helpers.assert_eq(manager.get_action("tap_3"), "none")
				helpers.assert_eq(Fixture.logged(logs, "error", "unreadable"), false)
				helpers.assert_eq(Fixture.logged(logs, "info", "legacy"), false)
			end)
		end)
		local writer = {
			read_classified = function() return nil, "error", "permission denied" end,
			batch_write = function() return true end,
		}
		Fixture.with_manager({ stubs = { ["core.text.engine.toml_codec.writer"] = writer },
			init = { persist = true, config_path = "/nowhere/config.toml" } }, function(_, logs)
			helpers.assert_true(Fixture.logged(logs, "error", "Gesture configuration is unreadable: permission denied"))
		end)
		Fixture.with_manager({ stubs = { ["core.text.engine.toml_codec.writer"] = {} },
			init = { persist = true, config_path = "/nowhere/config.toml" } }, function(manager, logs)
			helpers.assert_true(Fixture.logged(logs, "error", "classified file reader unavailable"))
			helpers.assert_eq(manager.set_action("tap_3", "enter"), false)
			helpers.assert_true(Fixture.logged(logs, "error", "TOML writer is unavailable"))
		end)
	end)

	helpers.it("ignores a file that does not parse", function()
		Fixture.with_config("[gestures\ntap_3 = \"enter\"", function(path)
			Fixture.with_manager({ init = { persist = true, config_path = path } }, function(manager)
				helpers.assert_eq(manager.get_action("tap_3"), "none")
			end)
		end)
	end)

	helpers.it("reads nothing without persistence", function()
		Fixture.with_config('[gestures]\ntap_3 = "enter"\n', function(path)
			Fixture.with_manager({ init = { persist = false, config_path = path } }, function(manager)
				helpers.assert_eq(manager.get_action("tap_3"), "none")
				helpers.assert_eq(manager.set_action("tap_3", "enter"), true)
			end)
		end)
	end)
end)

helpers.describe("gestures: the daemon's init contract", function()
	helpers.it("refuses malformed ports by name", function()
		Fixture.with_manager({ init = false }, function(manager)
			for fragment, opts in pairs({
				["action_handlers must be a table"] = { action_handlers = "x" },
				["is_paused must be a function"] = { is_paused = true },
				["must map a string id to a function"] = { action_handlers = { id = 1 } },
				["must map a string id"] = { action_handlers = { function() end } },
			}) do
				local ok, failure = pcall(manager.init, opts)
				helpers.assert_eq(ok, false, fragment)
				helpers.assert_true(tostring(failure):find(fragment, 1, true) ~= nil, tostring(failure))
			end
		end)
	end)

	helpers.it("refuses to start again while an owned program or window has not stopped", function()
		for _, stuck in ipairs({ "gestures.engine.program_owner", "shortcuts.adapters.window_switch" }) do
			local stops = { value = false }
			local owner = { new = function()
				return { stop = function() return stops.value end, has_pending = function() return false end }
			end }
			Fixture.with_manager({ stubs = { [stuck] = owner } }, function(manager)
				helpers.assert_eq(manager.init({ enabled = false }), false, stuck)
				stops.value = true
				helpers.assert_nil(manager.init({ enabled = false }))
			end)
		end
	end)

	helpers.it("starts from the shared default when nothing states the master", function()
		local finder, calls = no_touchpad()
		local default = require("menu.engine.manifest_reader").default_for("gestures.enabled")
		Fixture.with_manager({ stubs = { [FINDER] = finder }, stored_master = true }, function()
			helpers.assert_eq(calls[1], default and 1 or 0)
		end)
	end)
end)
