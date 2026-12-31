--- tests/unit/menu/ui/gestures_and_apps/test_gestures_menu_scope_ports.lua

--- ==============================================================================
--- MODULE: Gesture scope runtime ports
--- DESCRIPTION:
--- What the gesture scope owner gives the scoped preference transaction: which
--- rows it snapshots and applies to the runtime, when it refuses, and how a
--- snapshot is restored.
--- ==============================================================================

local helpers = require("tests.helpers")
local KEY = require("settings._generated.keys").KEY
local Manifest = require("menu.engine.manifest_reader")

local PARAMETERS, MODES, STEPS = KEY.GESTURES_ACTION_PARAMETERS, KEY.GESTURES_MODES, KEY.GESTURES_SENSITIVITIES

--- Builds the owner over a controlled runtime and hands its ports to `body`.
local function with_ports(body)
	helpers.with_stub_scope({ "gestures.ui.menu.scope", "settings.ui.menu.scoped_preferences",
		"settings.engine.scope.preferences_scope" }, function()
		local f = { calls = {}, refused = {}, ignored = {}, enabled = true }
		package.loaded["settings.ui.menu.scoped_preferences"] = { new = function(ports) f.ports = ports; return ports end }
		package.loaded["settings.engine.scope.preferences_scope"] = { new = function(config)
			f.config = config
			return { transaction = true }
		end }
		package.loaded["gestures.ui.menu.scope"] = nil
		local values = { action = { tap_3 = "lookup", swipe_3_left = "copy" }, mode = {}, sensitivity = {} }
		local function record(...) f.calls[#f.calls + 1] = { ... } end
		local function answer(name)
			if f.refused[name] ~= nil then return f.refused[name] end
			return true
		end
		local runtime = { SINGLE_SLOTS = { "tap_3" }, AXIS_SLOTS = { "swipe_3_left" } }
		runtime.is_enabled = function() return f.enabled end
		runtime.enable_all = function()
			record("enable_all")
			if not f.ignored.enable_all then f.enabled = true end
			return answer("enable_all")
		end
		runtime.disable_all = function()
			record("disable_all")
			f.enabled = false
			return answer("disable_all")
		end
		for kind, store in pairs(values) do
			runtime["get_" .. kind] = function(slot) return store[slot] end
			runtime["set_" .. kind] = function(slot, value)
				record("set_" .. kind, slot, value)
				if not f.ignored["set_" .. kind] then store[slot] = value end
				return answer("set_" .. kind)
			end
		end
		f.runtime, f.values, f.state = runtime, values, { gestures = true }
		f.options = { gestures = runtime, state = f.state, path = "config", files = {} }
		f.owner = require("gestures.ui.menu.scope").new(f.options)
		body(f, f.ports)
	end)
end

--- Expects `call` to raise an error whose message holds `fragment`.
local function raises(call, fragment)
	local ok, message = pcall(call)
	helpers.assert_eq(ok, false, fragment)
	helpers.assert_true(tostring(message):find(fragment, 1, true) ~= nil, tostring(message))
end

local function row(section, key, value)
	return { section = section, key = key, value = value }
end

local function removal(section, key)
	return { section = section, key = key, delete = true }
end

local function sets(f)
	local found = {}
	for _, call in ipairs(f.calls) do
		if call[1]:sub(1, 4) == "set_" then found[#found + 1] = call end
	end
	return found
end

helpers.describe("gesture scope: ownership handed to the transaction", function()
	helpers.it("passes its options on as the gesture scope", function()
		with_ports(function(f, ports)
			helpers.assert_true(f.owner == ports)
			helpers.assert_eq(ports.path, "config")
			helpers.assert_true(ports.files == f.options.files)
			helpers.assert_true(ports.state == f.state)
			helpers.assert_eq(ports.scope, "gestures")
			helpers.assert_eq(ports.demotion_feature, "gestures")
			helpers.assert_nil(f.options.scope, "the caller's options are left alone")
		end)
	end)

	helpers.it("ends the demotion only when the switch itself is published", function()
		with_ports(function(_, ports)
			helpers.assert_eq(ports.demotion_keys({ row("gestures", "tap_3"), row("gestures", "enabled") }),
				{ gestures = true })
			helpers.assert_eq(ports.demotion_keys({ row("gestures", "tap_3"), row(MODES, "enabled") }), {})
			helpers.assert_eq(ports.demotion_keys({}), {})
		end)
	end)

	helpers.it("gives the preference transaction the gesture runtime", function()
		with_ports(function(f, ports)
			local config = { path = "config" }
			helpers.assert_eq(ports.transaction_factory(config), { transaction = true })
			helpers.assert_true(f.config == config)
			helpers.assert_true(config.gestures == f.runtime)
		end)
	end)
end)

helpers.describe("gesture scope: snapshot", function()
	helpers.it("records the switch, the saved switch and every runtime-owned row", function()
		with_ports(function(f, ports)
			f.enabled, f.state.gestures = false, true
			f.values.mode.swipe_3_left = "incremental"
			f.values.sensitivity.swipe_3_left = false
			local snapshot = ports.runtime.capture({
				row("gestures", "enabled"), row("gestures", "tap_3"), row("gestures", "swipe_3_left"),
				row(MODES, "swipe_3_left"), row(STEPS, "swipe_3_left"),
				row(PARAMETERS, "tap_3__open_url"), row("gestures", "retired_field"),
			})
			helpers.assert_eq(snapshot.master, false)
			helpers.assert_eq(snapshot.state_master, true)
			helpers.assert_eq(snapshot.values, {
				{ getter = "get_action", setter = "set_action", slot = "tap_3", value = "lookup" },
				{ getter = "get_action", setter = "set_action", slot = "swipe_3_left", value = "copy" },
				{ getter = "get_mode", setter = "set_mode", slot = "swipe_3_left", value = "incremental" },
				{ getter = "get_sensitivity", setter = "set_sensitivity", slot = "swipe_3_left", value = false },
			})
		end)
	end)

	helpers.it("refuses a runtime that cannot say its switch", function()
		with_ports(function(f, ports)
			f.enabled = nil
			raises(function() ports.runtime.capture({}) end, "gesture master snapshot unavailable")
		end)
	end)

	helpers.it("refuses a setting it cannot read back later", function()
		with_ports(function(_, ports)
			raises(function() ports.runtime.capture({ row(MODES, "tap_3") }) end,
				"gesture setting snapshot unavailable")
		end)
	end)

	helpers.it("refuses a row another scope owns", function()
		with_ports(function(_, ports)
			raises(function() ports.runtime.capture({ row("shortcuts", "tap_3") }) end,
				"unexpected gesture scope owner: shortcuts")
		end)
	end)
end)

helpers.describe("gesture scope: apply", function()
	helpers.it("stops the runtime, writes each owned value, then follows the switch row", function()
		with_ports(function(f, ports)
			f.state.gestures = false
			helpers.assert_eq(ports.runtime.apply(nil, {
				row("gestures", "enabled", true), row("gestures", "tap_3", "paste"),
				row(MODES, "swipe_3_left", "incremental"), row(STEPS, "swipe_3_left", 9),
				row(PARAMETERS, "tap_3__open_url", "x"), row("gestures", "retired_field", "x"),
			}), true)
			helpers.assert_eq(f.calls, { { "disable_all" }, { "set_action", "tap_3", "paste" },
				{ "set_mode", "swipe_3_left", "incremental" }, { "set_sensitivity", "swipe_3_left", 9 },
				{ "enable_all" } })
			helpers.assert_eq(f.state.gestures, true)
		end)
	end)

	helpers.it("leaves the runtime stopped for a switch row set off", function()
		with_ports(function(f, ports)
			helpers.assert_eq(ports.runtime.apply(nil, { row("gestures", "enabled", false) }), true)
			helpers.assert_eq(f.calls, { { "disable_all" } })
			helpers.assert_eq(f.state.gestures, false)
		end)
	end)

	for _, live in ipairs({ true, false }) do
		helpers.it("keeps the live switch without a switch row (" .. tostring(live) .. ")", function()
			with_ports(function(f, ports)
				f.enabled, f.state.gestures = live, not live
				helpers.assert_eq(ports.runtime.apply(nil, { row("gestures", "tap_3", "paste") }), true)
				helpers.assert_eq(f.enabled, live)
				helpers.assert_eq(f.state.gestures, live)
			end)
		end)
	end

	helpers.it("applies the manifest default of a removed row", function()
		with_ports(function(f, ports)
			local default = Manifest.default_for("gestures.sensitivities.swipe_3_left")
			f.values.sensitivity.swipe_3_left = 60
			helpers.assert_eq(ports.runtime.apply(nil, { removal(STEPS, "swipe_3_left") }), true)
			helpers.assert_eq(f.values.sensitivity.swipe_3_left, default)
		end)
	end)

	helpers.it("refuses a switch that is not a boolean, before touching the runtime", function()
		with_ports(function(f, ports)
			raises(function() ports.runtime.apply(nil, { row("gestures", "enabled", "yes") }) end,
				"gesture master is unavailable")
			helpers.assert_eq(f.calls, {})
		end)
	end)
end)

helpers.describe("gesture scope: a runtime step that refuses", function()
	local rows = { row("gestures", "enabled", true), row("gestures", "tap_3", "paste") }
	local function refused(prepare, body)
		with_ports(function(f, ports)
			f.state.gestures = "untouched"
			prepare(f)
			helpers.assert_eq(ports.runtime.apply(nil, rows), false)
			helpers.assert_eq(f.state.gestures, "untouched")
			if body then body(f) end
		end)
	end

	helpers.it("writes nothing when the runtime does not stop", function()
		refused(function(f) f.refused.disable_all = "pending" end, function(f)
			helpers.assert_eq(sets(f), {})
		end)
	end)

	helpers.it("fails on a setter that does not answer true", function()
		refused(function(f) f.refused.set_action = "accepted" end)
	end)

	helpers.it("fails on a setter whose value does not read back", function()
		refused(function(f) f.ignored.set_action = true end)
	end)

	helpers.it("fails when the runtime does not start again", function()
		refused(function(f) f.refused.enable_all = "pending" end)
	end)

	helpers.it("fails when the runtime does not report the wanted switch", function()
		refused(function(f) f.ignored.enable_all = true end)
	end)
end)

helpers.describe("gesture scope: restore", function()
	local function snapshot_of(ports)
		return ports.runtime.capture({ row("gestures", "tap_3") })
	end

	helpers.it("puts the values, the switch and the saved switch back", function()
		with_ports(function(f, ports)
			f.enabled, f.state.gestures = false, true
			local snapshot = snapshot_of(ports)
			helpers.assert_eq(ports.runtime.apply(nil, { row("gestures", "enabled", true),
				row("gestures", "tap_3", "paste") }), true)
			f.calls = {}
			helpers.assert_eq(ports.runtime.restore(snapshot), true)
			helpers.assert_eq(f.values.action.tap_3, "lookup")
			helpers.assert_eq(f.enabled, false, "the live switch is restored")
			helpers.assert_eq(f.state.gestures, true, "the saved switch is restored separately")
		end)
	end)

	helpers.it("answers false and keeps the saved switch when the runtime refuses", function()
		with_ports(function(f, ports)
			local snapshot = snapshot_of(ports)
			f.state.gestures = "current"
			f.refused.set_action = false
			helpers.assert_eq(ports.runtime.restore(snapshot), false)
			helpers.assert_eq(f.state.gestures, "current")
		end)
	end)
end)
