--- tests/unit/menu/ui/builder/test_accessibility_rows_mut.lua

--- ==============================================================================
--- MODULE: Accessibility Rows Contract
--- DESCRIPTION:
--- What the tray says while the event taps wait for the permission, and that it
--- says nothing once the permission is granted.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "menu.ui.builder.accessibility_rows"
local GATE = "keyboard.adapters.event_tap_gate"
local RENDERER = "menu.engine.manifest_menu"

--- Runs a body against a fresh module, a fake gate and a recording renderer.
--- @param open boolean Whether the permission is granted.
--- @param body function fn(rows, world)
local function with_rows(open, body)
	local world = { open = open, listeners = {}, status = { { title = "waiting" } }, command = { title = "steps" } }
	local saved = {}
	for _, name in ipairs({ MODULE, GATE, RENDERER }) do saved[name] = package.loaded[name] end
	package.loaded[GATE] = {
		is_open = function() return world.open end,
		on_change = function(name, callback) world.listeners[name] = callback end,
	}
	package.loaded[RENDERER] = {
		get_root = function() return { top_level = { { health_dot = { warming = "~" } } } } end,
		status_rows = function(menu_key, row_id, state)
			world.asked = { menu_key, row_id, state }
			return world.status
		end,
		command_row = function(menu_key, command, handlers)
			world.asked, world.click = { menu_key, command }, handlers[command]
			return world.command
		end,
	}
	package.loaded[MODULE] = nil
	local ok, reason = pcall(function() body(require(MODULE), world) end)
	for _, name in ipairs({ MODULE, GATE, RENDERER }) do package.loaded[name] = saved[name] end
	if not ok then error(reason, 0) end
end

helpers.describe("accessibility rows while the permission is missing", function()
	helpers.it("names the permission in the tooltip", function()
		local get = require("core.i18n.engine.i18n").get
		with_rows(false, function(rows)
			helpers.assert_eq(rows.is_waiting(), true)
			helpers.assert_eq(rows.tooltip(),
				get("startup.permission_missing", get("permission_assistant.accessibility.name")))
		end)
	end)

	helpers.it("passes the permission's translated name into the tooltip", function()
		local saved = package.loaded["core.i18n.engine.i18n"]
		package.loaded["core.i18n.engine.i18n"] = {
			get = function(key, argument) return argument and (key .. "(" .. argument .. ")") or ("t:" .. key) end,
		}
		local ok, reason = pcall(with_rows, false, function(rows)
			helpers.assert_eq(rows.tooltip(), "startup.permission_missing(t:permission_assistant.accessibility.name)")
		end)
		package.loaded["core.i18n.engine.i18n"] = saved
		if not ok then error(reason, 0) end
	end)

	helpers.it("grays the reason row of the submenu it was built for", function()
		with_rows(false, function(rows, world)
			helpers.assert_eq(rows.provider("some_menu", "some_row")(), { { title = "waiting" } })
			helpers.assert_eq(world.asked, { "some_menu", "some_row", "waiting" })
			world.status = nil
			helpers.assert_eq(rows.provider("some_menu", "some_row")(), {})
		end)
	end)

	helpers.it("draws a first row that runs the registered steps", function()
		with_rows(false, function(rows, world)
			local shown = 0
			rows.set_steps(function() shown = shown + 1; return "shown" end)
			helpers.assert_eq(rows.missing_rows(), { { title = "steps" } })
			helpers.assert_eq(world.asked, { "top_level", require("settings._generated.keys").COMMAND.ACCESSIBILITY_MISSING })
			helpers.assert_eq(world.click(), "shown")
			helpers.assert_eq(shown, 1)
			world.command = nil
			helpers.assert_eq(rows.missing_rows(), {})
		end)
	end)

	helpers.it("puts the warning dot on a feature that waits", function()
		with_rows(false, function(rows)
			helpers.assert_eq(rows.decorate({ label = "Feature" }), { label = "Feature ~" })
		end)
	end)
end)

helpers.describe("accessibility rows once the permission is granted", function()
	helpers.it("says nothing", function()
		with_rows(true, function(rows)
			helpers.assert_eq(rows.is_waiting(), false)
			helpers.assert_nil(rows.tooltip())
			helpers.assert_eq(rows.provider("some_menu", "some_row")(), {})
			helpers.assert_eq(rows.missing_rows(), {})
			helpers.assert_eq(rows.decorate({ label = "Feature" }), { label = "Feature" })
		end)
	end)

	helpers.it("rebuilds the menu when the permission changes", function()
		with_rows(true, function(rows, world)
			local refresh = function() end
			rows.follow(refresh)
			helpers.assert_eq(world.listeners.menu, refresh)
		end)
	end)

	helpers.it("refuses steps that cannot run", function()
		with_rows(true, function(rows)
			local ok, reason = pcall(rows.set_steps, "steps")
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(reason):find("accessibility_rows.set_steps needs a function", 1, true) ~= nil)
		end)
	end)
end)

return true
