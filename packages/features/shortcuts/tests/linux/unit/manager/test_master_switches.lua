--- tests/unit/shortcuts/manager/test_master_switches.lua

--- ==============================================================================
--- MODULE: Shortcut Master And Personal Switches (Linux)
--- DESCRIPTION:
--- The master, wrap-on-type and personal switches are saved before they are
--- published, read back at the next start, and fail closed on a broken file.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")
local Writers = require("tests.unit.shortcuts.manager.writer_double")
local Manifest = require("menu.engine.manifest_reader")

local DEFAULT_ENABLED = Manifest.default_for("shortcuts.enabled")
local DEFAULT_WRAP = Manifest.default_for("shortcuts.wrap_text_if_selected")

--- A manager persisting to a file holding content.
local function persisted(content, body, options)
	Fixture.with_config(content, function(path)
		local init = { persist = true, config_path = path }
		for key, value in pairs(options or {}) do init[key] = value end
		Fixture.with({ prepare = Writers.prepare, init = init }, function(world, manager)
			body(world, manager, path)
		end)
	end)
end

helpers.describe("shortcuts manager: the state read at start", function()
	helpers.it("is off and at revision zero before the start", function()
		Fixture.with({ init = false }, function(_, manager)
			helpers.assert_eq(manager.is_enabled(), false)
			helpers.assert_eq(manager.wrap_selection_epoch(), 0)
		end)
	end)

	local cases = {
		{ name = "no file", enabled = DEFAULT_ENABLED, wrap = DEFAULT_WRAP },
		{ name = "no shortcuts section", content = "[other]\nx = 1\n", enabled = DEFAULT_ENABLED, wrap = DEFAULT_WRAP },
		{ name = "a shortcuts value that is no section", content = "shortcuts = 3\n", enabled = DEFAULT_ENABLED,
			wrap = DEFAULT_WRAP },
		{ name = "saved switches off", content = "[shortcuts]\nenabled = false\nwrap_text_if_selected = false\n",
			enabled = false, wrap = false },
		{ name = "saved switches on", content = "[shortcuts]\nenabled = true\nwrap_text_if_selected = true\n",
			enabled = true, wrap = true },
		{ name = "a master that is no boolean", content = "[shortcuts]\nenabled = \"yes\"\n", enabled = false,
			wrap = DEFAULT_WRAP, error = "Shortcut enabled state is invalid" },
		{ name = "a wrap switch that is no boolean",
			content = "[shortcuts]\nenabled = true\nwrap_text_if_selected = 1\n", enabled = true, wrap = false,
			error = "Wrap-on-type state is invalid" },
		{ name = "a broken file", content = "[shortcuts\n", enabled = false, wrap = false,
			error = "Shortcut configuration is invalid" },
	}
	for _, case in ipairs(cases) do
		helpers.it("follows " .. case.name, function()
			persisted(case.content, function(world, manager)
				helpers.assert_eq(manager.is_enabled(), case.enabled)
				helpers.assert_eq(manager.is_wrap_on_type_enabled(), case.wrap)
				if case.error then
					helpers.assert_true(world.logged("error", case.error), case.error)
				else
					helpers.assert_true(not world.logged("error", "Shortcut"))
					helpers.assert_true(not world.logged("error", "Wrap-on-type"))
					helpers.assert_true(not world.logged("error", "Personal"))
				end
				helpers.assert_true(world.logged("info", "Shortcuts manager initialised (enabled="
					.. tostring(case.enabled) .. ", wrap_on_type=" .. tostring(case.wrap) .. ")."))
			end)
		end)
	end
end)

helpers.describe("shortcuts manager: the start over an unusable file", function()
	helpers.it("fails closed when the read is not acknowledged", function()
		Fixture.with_config(nil, function(path)
			Fixture.with({ init = false, prepare = Writers.prepare }, function(world, manager)
				world.on_read = function() return nil, "error" end
				manager.init({ persist = true, config_path = path })
				helpers.assert_eq(manager.is_enabled(), false)
				helpers.assert_eq(manager.is_wrap_on_type_enabled(), false)
				helpers.assert_true(world.logged("error", "read was not acknowledged"))
			end)
		end)
	end)

	helpers.it("fails closed, and refuses every save, without a writer", function()
		Fixture.with_config(nil, function(path)
			Fixture.with({ prepare = Writers.absent, init = { persist = true, config_path = path } }, function(world, manager)
				helpers.assert_eq(manager.is_enabled(), false)
				helpers.assert_eq(manager.set_enabled(true), false)
				helpers.assert_eq(manager.set_wrap_on_type_enabled(true), false)
				helpers.assert_eq(manager.set_personal_switch("part", true), false)
				helpers.assert_eq(manager.is_enabled(), false)
				helpers.assert_true(world.logged("error", "Shortcut state cannot be persisted"))
				helpers.assert_true(world.logged("error", "Wrap-on-type state cannot be persisted"))
				helpers.assert_true(world.logged("error", "Personal switch 'part' cannot be persisted"))
			end)
		end)
	end)

	helpers.it("lets the start override the saved master", function()
		persisted("[shortcuts]\nenabled = true\n", function(_, manager)
			helpers.assert_eq(manager.is_enabled(), false)
		end, { enabled = false })
	end)

	helpers.it("names every configuration path it reads", function()
		Fixture.with(nil, function(_, manager)
			local function marks(config)
				local found = {}
				manager.mark_config_reads(config, function(...) found[#found + 1] = table.concat({ ... }, ".") end)
				table.sort(found)
				return found
			end
			helpers.assert_eq(marks({ shortcuts = { enabled = "bad", wrap_text_if_selected = false,
				personal = { a = true, b = false } } }), { "shortcuts.enabled", "shortcuts.personal.a",
				"shortcuts.personal.b", "shortcuts.wrap_text_if_selected" })
			helpers.assert_eq(marks({ shortcuts = {} }), {})
			helpers.assert_eq(marks({}), {})
			helpers.assert_eq(marks({ shortcuts = { personal = "x" } }), {})
		end)
	end)
end)

helpers.describe("shortcuts manager: saving the master and wrap switches", function()
	helpers.it("saves before publishing and advances the revision once", function()
		persisted(nil, function(world, manager, path)
			local epoch = manager.wrap_selection_epoch()
			helpers.assert_eq(manager.disable(), true)
			helpers.assert_eq(manager.wrap_selection_epoch(), epoch + 1)
			helpers.assert_true(world.logged("info", "Shortcuts disabled."))
			helpers.assert_true(Fixture.read(path):find("enabled = false", 1, true) ~= nil)
			helpers.assert_eq(manager.enable(), true)
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_true(world.logged("info", "Shortcuts enabled."))
			helpers.assert_eq(manager.set_wrap_on_type_enabled(false), true)
			helpers.assert_eq(manager.wrap_selection_epoch(), epoch + 3)
			helpers.assert_true(world.logged("info", "Wrap selection on typed symbol disabled."))
			helpers.assert_eq(manager.set_wrap_on_type_enabled(true), true)
			helpers.assert_true(world.logged("info", "Wrap selection on typed symbol enabled."))
			helpers.assert_true(Fixture.read(path):find("wrap_text_if_selected = true", 1, true) ~= nil)
		end)
	end)

	helpers.it("toggle answers the new state", function()
		persisted(nil, function(_, manager)
			local before = manager.is_enabled()
			helpers.assert_eq(manager.toggle(), not before)
			helpers.assert_eq(manager.toggle(), before)
		end)
	end)

	helpers.it("refuses a value that is no boolean", function()
		persisted(nil, function(world, manager)
			helpers.assert_eq(manager.set_enabled("on"), false)
			helpers.assert_eq(manager.set_wrap_on_type_enabled(1), false)
			helpers.assert_true(world.logged("error", "Shortcut state must be a boolean"))
			helpers.assert_true(world.logged("error", "Wrap-on-type state must be a boolean"))
		end)
	end)

	helpers.it("keeps the old state when the write is refused, and names why", function()
		persisted("[shortcuts]\nenabled = true\nwrap_text_if_selected = true\n", function(world, manager)
			local epoch = manager.wrap_selection_epoch()
			world.on_write = function() return false, "disk full" end
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_eq(manager.set_wrap_on_type_enabled(false), false)
			helpers.assert_eq(manager.set_personal_switch("part", true), false)
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_eq(manager.is_wrap_on_type_enabled(), true)
			helpers.assert_eq(manager.personal_switches(), {})
			helpers.assert_eq(manager.wrap_selection_epoch(), epoch)
			helpers.assert_true(world.logged("error", "Could not persist shortcut state: disk full."))
			helpers.assert_true(world.logged("error", "Could not persist the wrap-on-type state: disk full."))
			helpers.assert_true(world.logged("error", "Could not persist personal switch 'part': disk full."))
		end)
	end)

	helpers.it("keeps the old state when the writer raises", function()
		persisted("[shortcuts]\nenabled = true\n", function(world, manager)
			world.on_write = function() error("native failure", 0) end
			helpers.assert_eq(manager.set_enabled(false), false)
			helpers.assert_eq(manager.is_enabled(), true)
			helpers.assert_true(world.logged("error", "Could not persist shortcut state: native failure."))
		end)
	end)
end)

helpers.describe("shortcuts manager: saving without persistence or reload", function()
	helpers.it("changes nothing on disk when not persisting", function()
		Fixture.with({ prepare = Writers.prepare }, function(world, manager)
			world.on_write = function() error("must not write") end
			helpers.assert_eq(manager.set_enabled(false), true)
			helpers.assert_eq(manager.set_wrap_on_type_enabled(false), true)
			helpers.assert_eq(manager.set_personal_switch("part", true), true)
			helpers.assert_eq(manager.personal_switches(), { part = true })
		end)
	end)

	helpers.it("warns when an emulated layout does not reload", function()
		Fixture.with(nil, function(world, manager)
			local answer
			package.loaded["layouts.engine.registry.emulation"] = { reload_if_started = function() return answer end }
			helpers.assert_eq(manager.set_enabled(true), true)
			helpers.assert_true(not world.logged("warn", "emulated layout"))
			answer = false
			helpers.assert_eq(manager.set_enabled(true), true)
			helpers.assert_true(world.logged("warn", "emulated layout did not reload"))
		end)
	end)
end)

helpers.describe("shortcuts manager: personal switches", function()
	helpers.it("saves a switch under the personal section and reads it back", function()
		persisted(nil, function(world, manager, path)
			helpers.assert_eq(manager.set_personal_switch("alpha", true), true)
			helpers.assert_eq(manager.set_personal_switch("beta", false), true)
			helpers.assert_true(world.logged("info", "Personal part 'alpha' enabled."))
			helpers.assert_true(world.logged("info", "Personal part 'beta' disabled."))
			local copy = manager.personal_switches()
			copy.alpha = false
			helpers.assert_eq(manager.personal_switches(), { alpha = true, beta = false })
			manager.init({ persist = true, config_path = path })
			helpers.assert_eq(manager.personal_switches(), { alpha = true, beta = false })
		end)
	end)

	helpers.it("needs a name and a boolean", function()
		persisted(nil, function(world, manager)
			helpers.assert_eq(manager.set_personal_switch(3, true), false)
			helpers.assert_eq(manager.set_personal_switch("alpha", "on"), false)
			helpers.assert_eq(manager.personal_switches(), {})
			helpers.assert_true(world.logged("error", "A personal switch needs a name and a boolean"))
		end)
	end)

	for name, content in pairs({
		["a switch that is no boolean"] = "[shortcuts.personal]\nalpha = true\nbeta = 3\n",
		["a section that is no table"] = "[shortcuts]\npersonal = \"all\"\n",
	}) do
		helpers.it("turns every part off on " .. name, function()
			persisted(content, function(world, manager)
				helpers.assert_eq(manager.personal_switches(), {})
				helpers.assert_true(world.logged("error", "Personal switches are invalid"))
			end)
		end)
	end
end)
