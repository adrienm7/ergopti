--- tests/unit/ai/engine/prediction/engine_output/test_engine_d_collision_frame.lua

--- ==============================================================================
--- MODULE: Tooltip Keys, Claims Made Around An Initialization
--- DESCRIPTION:
--- The tooltip's keys are claimed for the engine as it was built. A second
--- initialization can run inside the first, from a port or from an option read
--- on demand: the claims taken meanwhile end with it, and none is made for a
--- tooltip or a pause port that is only half in place.
--- ==============================================================================

local helpers = require("tests.helpers")
local Offers = require("tests.support.ai.engine.output.offers_world")
local Core = require("tests.support.ai.engine.output.engine_core")

--- The world's options, with some replaced.
--- @param world table
--- @param changes table
--- @return table options
local function options_with(world, changes)
	local options = {}
	for key, value in pairs(world.options) do options[key] = value end
	for key, value in pairs(changes) do options[key] = value end
	return options
end

--- Another tooltip with the same methods.
--- @param world table
--- @return table overlay
local function other_overlay(world)
	local overlay = {}
	for key, value in pairs(world.overlay) do overlay[key] = value end
	return overlay
end

--- Options read on demand: reading one named in hooks runs its hook first.
--- @param options table
--- @param hooks table Option name to function, each run once.
--- @return table lazy
local function read_on_demand(options, hooks)
	return setmetatable({}, { __index = function(_, key)
		local hook = hooks[key]
		hooks[key] = nil
		if hook then hook() end
		return options[key]
	end })
end

helpers.describe("engine tooltip keys: claims made around an initialization", function()
	helpers.it("a claim taken inside an interrupted initialization ends with it", function()
		Offers.with_engine(nil, function(world)
			local profiles = package.loaded["ai.engine.settings.profiles"]
			local init, is_enabled = profiles.init, profiles.is_enabled
			local frame, during
			profiles.init = function(...)
				profiles.init = init
				world.engine.init(world.options)
				profiles.is_enabled = function()
					profiles.is_enabled = is_enabled
					frame = world.engine.capture_collision_inventory()
					during = frame and frame.current()
					return is_enabled()
				end
				return init(...)
			end
			world.engine.init(world.options)
			helpers.assert_eq(during, true, "the inner initialization is complete")
			helpers.assert_eq({ frame.current(), frame.sealed() }, { false, false })
			helpers.assert_nil(world.engine.capture_collision_inventory())
			world.engine.init(world.options)
			helpers.assert_not_nil(world.engine.capture_collision_inventory())
		end)
	end)

	helpers.it("a claim ends as soon as another tooltip is put in place", function()
		Offers.with_engine(nil, function(world)
			local frame, before, after
			world.engine.init(read_on_demand(options_with(world, { overlay = other_overlay(world) }), {
				overlay = function()
					world.engine.init(world.options)
					frame = world.engine.capture_collision_inventory()
					before = frame.sealed()
				end,
				notify = function() after = frame.sealed() end,
			}))
			helpers.assert_eq({ before, after }, { true, false })
		end)
	end)

	helpers.it("nothing is claimed for a tooltip the last complete initialization did not build", function()
		Offers.with_engine(nil, function(world)
			local complete, halfway
			world.engine.init(read_on_demand(options_with(world, { overlay = other_overlay(world) }), {
				overlay = function()
					world.engine.init(world.options)
					complete = world.engine.capture_collision_inventory()
				end,
				notify = function() halfway = { world.engine.capture_collision_inventory() } end,
			}))
			helpers.assert_eq(type(complete), "table")
			helpers.assert_eq(halfway, {})
		end)
	end)
end)

helpers.describe("engine tooltip keys: claims refused while they are made", function()
	helpers.it("nothing is claimed from a configuration that was no longer the current one", function()
		Offers.with_engine(nil, function(world)
			local reads = 0
			world.frame = { validation = { "ctrl" }, navigation = { "alt" }, enabled = true, path = "/config.toml",
				content = "text", status = "ok", sealed = function() return true end,
				current = function() reads = reads + 1; return reads > 1 end }
			helpers.assert_nil(world.engine.capture_collision_inventory())
			helpers.assert_eq(type(world.engine.capture_collision_inventory()), "table")
		end)
	end)

	helpers.it("nothing is claimed for a configuration a settings transaction took over meanwhile", function()
		Offers.with_engine(nil, function(world)
			local owner = Core.settled_owner()
			world.frame = { validation = { "ctrl" }, navigation = { "alt" }, enabled = true, path = "/config.toml",
				content = "text", status = "ok", sealed = function() return true end,
				current = function() world.engine.acquire_configuration(owner); return true end }
			helpers.assert_nil(world.engine.capture_collision_inventory())
			helpers.assert_eq(world.engine.release_configuration(owner), true, "the transaction held the engine")
		end)
	end)

	helpers.it("nothing is claimed after the shutdown of an engine whose switch is unreadable", function()
		Offers.with_engine(nil, function(world)
			package.loaded["ai.engine.settings.profiles"].is_enabled = function() return "unreadable" end
			world.engine.init(world.options)
			world.engine.shutdown_runtime()
			world.frame = { validation = { "ctrl" }, navigation = { "alt" }, enabled = "unreadable", path = "/config.toml",
				content = "text", status = "ok", sealed = function() return true end, current = function() return true end }
			helpers.assert_nil(world.engine.capture_collision_inventory())
		end)
	end)
end)
