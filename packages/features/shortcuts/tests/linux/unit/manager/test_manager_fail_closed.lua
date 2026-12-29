--- tests/unit/shortcuts/manager/test_manager_fail_closed.lua

--- ==============================================================================
--- MODULE: Shortcuts Manager Failing Closed (Linux)
--- DESCRIPTION:
--- A configuration that cannot be read or trusted leaves the shortcuts off and
--- gives no collision inventory, whatever the manifest ships as default.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")
local Catalogue = require("tests.unit.shortcuts.manager.catalogue_double")

local ON = "[shortcuts]\nenabled = true\nwrap_text_if_selected = true\n"

--- A manifest shipping both switches on, so failing closed differs from a default.
local function shipped_on(world)
	Catalogue.prepare(world)
	local real = require("menu.engine.manifest_reader")
	package.loaded["menu.engine.manifest_reader"] = setmetatable({ default_for = function(path)
		if path == "shortcuts.enabled" or path == "shortcuts.wrap_text_if_selected" then return true end
		return real.default_for(path)
	end }, { __index = real })
end

--- A route that answers the fixture file for config.toml only.
local function routed(world, path)
	local real = require("settings.engine.paths")
	package.loaded["settings.engine.paths"] = setmetatable({ config = function(name)
		return name == "config.toml" and path or "/elsewhere"
	end }, { __index = real })
end

--- A persisted manager over content, prepared by `prepare`.
local function started(content, prepare, body)
	Fixture.with_config(content, function(path)
		Fixture.with({ init = false, prepare = function(world)
			prepare(world)
			routed(world, path)
		end }, function(world, manager)
			manager.init({ persist = true, config_path = path })
			body(world, manager, path)
		end)
	end)
end

--- Makes the configuration read answer what `answer` returns.
local function read_config_as(world, path, answer)
	local catalogue = world.on_read
	world.on_read = function(asked)
		if asked == path then return answer() end
		return catalogue(asked)
	end
end

helpers.describe("shortcuts manager: a configuration it cannot trust", function()
	for name, content in pairs({
		["a broken file"] = "[shortcuts\n",
		["a master that is no boolean"] = "[shortcuts]\nenabled = 3\nwrap_text_if_selected = true\n",
	}) do
		helpers.it("is off on " .. name, function()
			started(content, shipped_on, function(_, manager)
				helpers.assert_eq(manager.is_enabled(), false)
			end)
		end)
	end

	for name, content in pairs({
		["a broken file"] = "[shortcuts\n",
		["a wrap switch that is no boolean"] = "[shortcuts]\nwrap_text_if_selected = 3\n",
	}) do
		helpers.it("wraps nothing typed on " .. name, function()
			started(content, shipped_on, function(_, manager)
				helpers.assert_eq(manager.is_wrap_on_type_enabled(), false)
			end)
		end)
	end

	helpers.it("is off when the read is not acknowledged", function()
		Fixture.with_config(ON, function(path)
			Fixture.with({ init = false, prepare = shipped_on }, function(world, manager)
				read_config_as(world, path, function() return nil, "error" end)
				manager.init({ persist = true, config_path = path })
				helpers.assert_eq(manager.is_enabled(), false)
				helpers.assert_eq(manager.is_wrap_on_type_enabled(), false)
			end)
		end)
	end)

	helpers.it("reads no file when not persisting", function()
		Fixture.with_config(ON, function(path)
			Fixture.with({ init = false }, function(_, manager)
				manager.init({ persist = false, config_path = path })
				helpers.assert_eq(manager.is_enabled(), false)
				helpers.assert_eq(manager.is_wrap_on_type_enabled(), false)
			end)
		end)
	end)

	helpers.it("advances the revision once per start", function()
		started(nil, Catalogue.prepare, function(_, manager, path)
			local epoch = manager.wrap_selection_epoch()
			manager.init({ persist = true, config_path = path })
			helpers.assert_eq(manager.wrap_selection_epoch(), epoch + 1)
		end)
	end)

	helpers.it("saves the wrap switch it publishes, and keeps the other pairs wrapping", function()
		started("[shortcuts.wrap_symbols.states]\n\"A\" = false\n", Catalogue.prepare, function(_, manager)
			helpers.assert_nil(manager.get_wrap_pair("A"))
			helpers.assert_eq(manager.get_wrap_pair("("), { left = "(", right = ")" })
			manager.set_wrap_on_type_enabled(true)
			helpers.assert_eq(manager.is_wrap_on_type_enabled(), true)
			manager.set_wrap_on_type_enabled(false)
			helpers.assert_eq(manager.is_wrap_on_type_enabled(), false)
		end)
	end)

	helpers.it("applies the wrap choices of a restored configuration", function()
		started(nil, Catalogue.prepare, function(_, manager, path)
			local owner = {}
			manager.acquire_configuration(owner)
			Fixture.write(path, "[shortcuts.wrap_symbols.states]\n\"(\" = false\n")
			manager.apply_configuration(owner, manager.configuration_snapshot(owner))
			helpers.assert_nil(manager.get_wrap_pair("("))
		end)
	end)
end)

helpers.describe("shortcuts manager: no inventory from an untrusted state", function()
	helpers.it("none once a later start could not read the file", function()
		started(nil, Catalogue.prepare, function(world, manager, path)
			local unreadable = true
			read_config_as(world, path, function()
				if unreadable then return nil, "error" end
			end)
			manager.init({ persist = true, config_path = path })
			unreadable = false
			helpers.assert_nil(manager.capture_collision_inventory())
		end)
	end)

	helpers.it("none from a read that is not acknowledged", function()
		started(nil, Catalogue.prepare, function(world, manager, path)
			read_config_as(world, path, function() return nil, "error" end)
			helpers.assert_nil(manager.capture_collision_inventory())
		end)
	end)

	for name, content in pairs({
		["only the saved master differs"] = "[shortcuts]\nenabled = false\nwrap_text_if_selected = true\n",
		["only the saved wrap switch differs"] = "[shortcuts]\nenabled = true\nwrap_text_if_selected = false\n",
	}) do
		helpers.it("none when " .. name, function()
			started(ON, Catalogue.prepare, function(_, manager, path)
				Fixture.write(path, content)
				helpers.assert_nil(manager.capture_collision_inventory())
			end)
		end)
	end

	helpers.it("none, and no error, without a catalogue", function()
		started(ON, function(world)
			Catalogue.prepare(world)
			world.catalogue_status = "error"
		end, function(_, manager)
			helpers.assert_nil(manager.capture_collision_inventory())
		end)
	end)

	helpers.it("claims the route's own file only", function()
		started(ON, Catalogue.prepare, function(_, manager, path)
			local frame = manager.capture_collision_inventory()
			helpers.assert_eq(frame.path, path)
			helpers.assert_eq(frame.current(), true)
		end)
	end)

	helpers.it("claims no symbol longer than one character", function()
		started(ON, function(world)
			Catalogue.prepare(world)
			world.catalogue = '{"groups":[{"default_enabled":true,"pairs":[{"left":"<<","right":">"}]}]}'
		end, function(_, manager)
			local frame = manager.capture_collision_inventory()
			helpers.assert_eq(#frame.claims, 2)
			helpers.assert_eq(frame.claims[1].key, ">")
		end)
	end)

	helpers.it("none when the file changes while the claims are built", function()
		local during
		started(ON, function(world)
			Catalogue.prepare(world)
			local real = require("core.text.engine.unicode_case")
			package.loaded["core.text.engine.unicode_case"] = setmetatable({ is_single_character = function(text)
				if during then during() end
				return real.is_single_character(text)
			end }, { __index = real })
		end, function(_, manager, path)
			during = function() Fixture.write(path, ON .. "# edited\n") end
			helpers.assert_nil(manager.capture_collision_inventory())
		end)
	end)
end)
