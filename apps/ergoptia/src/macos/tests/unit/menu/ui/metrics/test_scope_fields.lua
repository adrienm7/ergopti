--- tests/unit/menu/ui/metrics/test_scope_fields.lua

--- ==============================================================================
--- MODULE: Metrics Scope Fields
--- DESCRIPTION:
--- Reads what the Metrics scope owner captures, applies to the engine and both
--- readouts, and puts back, one setting at a time.
--- ==============================================================================

local helpers = require("tests.helpers")

local STATE = {
	["metrics.enabled"] = "keystats_enabled",
}

--- Builds the scope owner and hands back the runtime ports it publishes.
local function with_scope(callback)
	helpers.with_fresh_modules({ "metrics.ui.menu.scope", "settings.ui.menu.scoped_preferences" }, function()
		local Manifest = require("menu.engine.manifest_reader")
		local Preferences = require("settings.engine.preferences.preferences")
		package.loaded["settings.ui.menu.scoped_preferences"] = { new = function(ports) return ports end }
		local world = { pending = false, calls = {}, state = {}, rows = {}, answers = {} }
		for _, row in ipairs(Manifest.scope_operations("metrics", "clear")) do
			local key = Preferences.flat_key_for(row.section .. "." .. row.key)
			STATE[row.section .. "." .. row.key] = key
			world.state[key] = { "kept", key }
		end
		local function owner(name, methods)
			local port = {}
			for _, method in ipairs(methods) do
				port[method] = function(value)
					world.calls[#world.calls + 1] = { name .. "." .. method, value }
					local answer = world.answers[name .. "." .. method]
					if answer == nil then return true end
					return answer
				end
			end
			port.configuration_snapshot = function() return world[name] end
			return port
		end
		world.core = { enabled = true, options = {} }
		world.menubar = { running = true }
		world.widget = { running = true }
		world.ports = require("metrics.ui.menu.scope").new({
			path = "config", state = world.state, script_control = "control",
			core = owner("core", { "apply_configuration", "start", "stop", "is_running" }),
			menubar = owner("menubar", { "apply_configuration" }),
			widget = owner("widget", { "apply_configuration" }),
			activation_pending = function() return world.pending end,
		})
		world.called = function(name)
			for _, call in ipairs(world.calls) do
				if call[1] == name then return call[2] or true end
			end
		end
		callback(world, Manifest)
	end)
end

--- Rows that set every Metrics setting to the given values.
local function rows(values)
	local list = {}
	for path, value in pairs(values) do
		local section, key = path:match("^(.*)%.([^.]+)$")
		list[#list + 1] = { section = section, key = key, value = value }
	end
	return list
end

helpers.describe("Metrics scope: applying settings", function()
	helpers.it("delivers each setting to its own owner", function()
		with_scope(function(world)
			local set = {}
			for path, key in pairs(STATE) do set[path] = "value of " .. key end
			set["metrics.enabled"] = true
			world.ports.runtime.capture()
			helpers.assert_eq(world.ports.runtime.apply(nil, rows(set)), true)
			local native = world.called("core.apply_configuration")
			helpers.assert_eq(native.options, { menubar = "value of keystats_menubar_wpm",
				float = "value of keystats_float_wpm", float_graph = "value of keystats_float_graph",
				idle_minutes = "value of keystats_idle_minutes", goal_minutes = "value of keystats_goal_minutes" })
			helpers.assert_eq(native.disabled_apps, "value of keystats_disabled_apps")
			helpers.assert_eq(native.private_filter_enabled, "value of keystats_private_filter_enabled")
			helpers.assert_eq(native.secure_field_filter_enabled, "value of keystats_secure_filter_enabled")
			helpers.assert_eq(native.system_auth_filter_enabled, "value of keystats_system_auth_filter_enabled")
			helpers.assert_eq(world.called("menubar.apply_configuration"),
				{ running = "value of keystats_menubar_wpm", colors = "value of keystats_menubar_colors" })
			helpers.assert_eq(world.called("widget.apply_configuration"), { running = "value of keystats_float_wpm",
				colors = "value of keystats_float_colors", graph = "value of keystats_float_graph" })
			helpers.assert_nil(world.called("core.stop"))
		end)
	end)

	helpers.it("takes the default for a removed setting", function()
		with_scope(function(world, Manifest)
			world.ports.runtime.capture()
			local path = "metrics.private_filter_enabled"
			helpers.assert_true(world.ports.runtime.apply(nil,
				{ { section = "metrics", key = "private_filter_enabled", delete = true, value = "ignored" } }))
			helpers.assert_eq(world.state[STATE[path]], Manifest.default_for(path))
		end)
	end)

	helpers.it("stops collection and both readouts when consent is withdrawn", function()
		with_scope(function(world)
			world.ports.runtime.capture()
			world.state.keystats_menubar_wpm, world.state.keystats_float_wpm = true, true
			helpers.assert_true(world.ports.runtime.apply(nil, rows({ ["metrics.enabled"] = false })))
			helpers.assert_true(world.called("core.stop"))
			helpers.assert_eq(world.called("menubar.apply_configuration").running, false)
			helpers.assert_eq(world.called("widget.apply_configuration").running, false)
		end)
	end)

	helpers.it("refuses to grant consent", function()
		with_scope(function(world)
			world.core.enabled = false
			world.ports.runtime.capture()
			helpers.assert_eq(pcall(world.ports.runtime.apply, nil, rows({ ["metrics.enabled"] = true })), false)
			helpers.assert_eq(#world.calls, 0)
		end)
	end)
end)

helpers.describe("Metrics scope: refusals and demotion", function()
	helpers.it("reports the first owner that refuses", function()
		for _, refusing in ipairs({ "core.stop", "core.apply_configuration", "menubar.apply_configuration",
			"widget.apply_configuration" }) do
			with_scope(function(world)
				world.ports.runtime.capture()
				world.answers[refusing] = false
				helpers.assert_eq(world.ports.runtime.apply(nil, rows({ ["metrics.enabled"] = false })), false, refusing)
				helpers.assert_eq(world.calls[#world.calls][1], refusing)
			end)
		end
	end)

	helpers.it("waits for a pending activation", function()
		with_scope(function(world)
			local snapshot = world.ports.runtime.capture()
			world.pending = true
			helpers.assert_nil(world.ports.runtime.capture())
			helpers.assert_eq(world.ports.runtime.apply(nil, {}), false)
			helpers.assert_eq(world.ports.runtime.restore(snapshot), false)
			helpers.assert_eq(#world.calls, 0)
		end)
	end)

	helpers.it("marks each cleared row's preference for demotion handling", function()
		with_scope(function(world)
			helpers.assert_eq(world.ports.demotion_keys(rows({ ["metrics.enabled"] = false })),
				{ keystats_enabled = true })
			helpers.assert_eq(world.ports.scope, "metrics")
			helpers.assert_eq(world.ports.demotion_feature, "metrics")
		end)
	end)
end)

helpers.describe("Metrics scope: putting the previous settings back", function()
	helpers.it("restores every setting and owner, starting a stopped engine once", function()
		with_scope(function(world)
			local snapshot = world.ports.runtime.capture()
			local kept = world.state.keystats_disabled_apps
			for key in pairs(world.state) do world.state[key] = "changed" end
			world.answers["core.is_running"] = false
			helpers.assert_eq(world.ports.runtime.restore(snapshot), true)
			helpers.assert_eq(world.called("core.start"), "control")
			helpers.assert_true(world.called("menubar.apply_configuration") == world.menubar)
			helpers.assert_true(world.called("widget.apply_configuration") == world.widget)
			for key, value in pairs(world.state) do helpers.assert_eq(value, { "kept", key }) end
			helpers.assert_true(world.state.keystats_disabled_apps ~= kept, "a detached copy")
		end)
	end)

	helpers.it("leaves a running engine alone and stops a disabled one", function()
		with_scope(function(world)
			local snapshot = world.ports.runtime.capture()
			helpers.assert_true(world.ports.runtime.restore(snapshot))
			helpers.assert_nil(world.called("core.start"))
			helpers.assert_nil(world.called("core.stop"))
		end)
		with_scope(function(world)
			world.core.enabled = false
			helpers.assert_true(world.ports.runtime.restore(world.ports.runtime.capture()))
			helpers.assert_true(world.called("core.stop"))
		end)
	end)

	helpers.it("answers false and keeps the state when an owner refuses", function()
		for _, refusing in ipairs({ "core.apply_configuration", "core.start", "menubar.apply_configuration",
			"widget.apply_configuration" }) do
			with_scope(function(world)
				local snapshot = world.ports.runtime.capture()
				world.state.keystats_enabled = "changed"
				world.answers["core.is_running"], world.answers[refusing] = false, false
				helpers.assert_eq(world.ports.runtime.restore(snapshot), false, refusing)
				helpers.assert_eq(world.state.keystats_enabled, "changed")
			end)
		end
	end)
end)





helpers.describe("Metrics scope: what a refused request says", function()
	--- The message a call raises.
	local function raised(fn, ...)
		local ok, message = pcall(fn, ...)
		helpers.assert_eq(ok, false)
		return tostring(message)
	end

	helpers.it("says consent cannot be granted, and names a setting it does not own", function()
		with_scope(function(world)
			world.core.enabled = false
			world.ports.runtime.capture()
			helpers.assert_true(raised(world.ports.runtime.apply, nil, rows({ ["metrics.enabled"] = true }))
				:find("consent", 1, true) ~= nil)
			local unknown = raised(world.ports.runtime.apply, nil, rows({ ["llm.enabled"] = false }))
			helpers.assert_true(unknown:find("unexpected", 1, true) ~= nil)
			helpers.assert_true(unknown:find("llm.enabled", 1, true) ~= nil)
		end)
	end)

	helpers.it("names a setting that lost its preference owner", function()
		with_scope(function(world)
			local Preferences = require("settings.engine.preferences.preferences")
			local real = Preferences.flat_key_for
			Preferences.flat_key_for = function() return nil end
			local message = raised(require("metrics.ui.menu.scope").new,
				{ state = world.state, core = world.core })
			Preferences.flat_key_for = real
			helpers.assert_true(message:find("owner missing", 1, true) ~= nil)
			helpers.assert_true(message:find("metrics.", 1, true) ~= nil)
		end)
	end)
end)
