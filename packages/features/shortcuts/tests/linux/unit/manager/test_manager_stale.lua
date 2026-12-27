--- tests/unit/shortcuts/manager/test_manager_stale.lua

--- ==============================================================================
--- MODULE: What Is Left Behind (Linux shortcuts)
--- DESCRIPTION:
--- Nothing of an earlier state reaches the present one: the hold of an earlier
--- CapsWord session never ends a later one, and a wrap-symbol collision frame
--- is refused, without reading any file, once what it was built from changed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.shortcuts.manager.manager_fixture")
local Catalogue = require("tests.unit.shortcuts.manager.catalogue_double")

local ROUTES = "settings.engine.paths"
local ON = "[shortcuts]\nenabled = true\nwrap_text_if_selected = true\n"

--- A persisted manager over a counting reader, its configuration route
--- answering world.route.
local function with_inventory(body)
	Fixture.with_config(ON, function(path)
		Fixture.with({ init = false, prepare = function(world)
			Catalogue.prepare(world)
			local real = require(ROUTES)
			local routes = {}
			for name, value in pairs(real) do routes[name] = value end
			routes.config = function() return world.route end
			world.route = path
			package.loaded[ROUTES] = routes
			local catalogue = world.on_read
			world.reads = {}
			world.on_read = function(asked)
				world.reads[#world.reads + 1] = asked
				return catalogue(asked)
			end
		end }, function(world, manager)
			manager.init({ persist = true, config_path = path })
			world.reads = {}
			body(world, manager, path)
		end)
	end)
end

helpers.describe("shortcuts manager: a session after the manager started again", function()
	helpers.it("is not ended by the lost hold of the session before", function()
		Fixture.with(nil, function(world, manager)
			helpers.assert_eq(manager.toggle_caps_word(), true)
			local stale = world.hook.on_lost
			manager.init({ persist = false, enabled = true })
			manager.init({ persist = false, enabled = true })
			helpers.assert_eq(manager.toggle_caps_word(), true)
			stale("late")
			helpers.assert_eq(manager.is_caps_word_active(), true)
		end)
	end)
end)

helpers.describe("shortcuts manager: a collision frame refused early", function()
	helpers.it("reads no file when the route names another one", function()
		with_inventory(function(world, manager)
			world.route = "/elsewhere/config.toml"
			helpers.assert_nil(manager.capture_collision_inventory())
			helpers.assert_eq(world.reads, {})
		end)
	end)

	for name, change in pairs({
		["replaced state"] = function(_, manager) manager.set_enabled(true) end,
		["route naming another file"] = function(world) world.route = "/elsewhere/config.toml" end,
		["moved catalogue"] = function(world) world.catalogue_path = "/elsewhere/wrap.json" end,
	}) do
		helpers.it("reads no file to confirm a frame of a " .. name, function()
			with_inventory(function(world, manager)
				local frame = manager.capture_collision_inventory()
				change(world, manager)
				world.reads = {}
				helpers.assert_eq(frame.current(), false)
				helpers.assert_eq(world.reads, {})
			end)
		end)
	end

	helpers.it("answers nothing when only its last confirmation reads another file", function()
		with_inventory(function(world, manager, path)
			local counted, seen = world.on_read, 0
			world.on_read = function(asked)
				if asked ~= path then return counted(asked) end
				seen = seen + 1
				-- The capture, the first confirmation, then the last one.
				if seen == 3 then return ON .. "# edited\n", "ok" end
				return ON, "ok"
			end
			helpers.assert_nil(manager.capture_collision_inventory())
		end)
	end)
end)
