--- tests/unit/keyboard/engine/layers/test_nav_layer_observation.lua

--- ==============================================================================
--- MODULE: Navigation Layer Load Observation (macOS)
--- DESCRIPTION:
--- A load vouches for the keys it read only while everything it read them with
--- is still the module it started with. A replaced reader, decoder or loader
--- must be used by the next load, but its layer reserves no key.
---
--- COVERAGE:
--- 1. Each port replaced, or made indirect, withdraws the inventory in place
---    and gives the next load none; put back, both work again.
--- 2. A port replaced for the time of one read is noticed.
--- 3. A load that read other files, more or fewer, or carried on after a failed
---    read, vouches for nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.support.keyboard.nav_layer_world")

local JSON, TOML = "core.text.engine.json", "core.text.engine.toml_codec"
local WRITER, LAYERS = "core.text.engine.toml_codec.writer", "layouts.engine.layers.layers"
local LAYER = "keyboard.engine.layers.nav_layer"

--- Replaces a field of a table with a wrapper counting its calls.
--- @return function undo, table calls
local function wrap(owner, name)
	local original, calls = owner[name], { count = 0 }
	owner[name] = function(...)
		calls.count = calls.count + 1
		return original(...)
	end
	return function() owner[name] = original end, calls
end





-- =================================
-- =================================
-- ======= 1/ Replaced ports =======
-- =================================
-- =================================

--- The owners of the ports: the layer module, then the modules it reads with.
local function owners(layer)
	return { { LAYER, layer }, { JSON, require(JSON) }, { TOML, require(TOML) }, { WRITER, require(WRITER) },
		{ LAYERS, package.loaded[LAYERS] } }
end

--- Each way of replacing a port, as { name, apply() -> undo }.
local function replacements(layer)
	local out = {}
	for _, owner in ipairs(owners(layer)) do
		local name, module = owner[1], owner[2]
		out[#out + 1] = { name .. " reloaded", function()
			package.loaded[name] = setmetatable({}, { __index = module })
			return function() package.loaded[name] = module end
		end }
		out[#out + 1] = { name .. " made indirect", function()
			setmetatable(module, {})
			return function() setmetatable(module, nil) end
		end }
	end
	local ports = {
		{ layer, { "load", "build_rule", "wheel_slots", "capture_configured_inputs" } },
		{ require(JSON), { "decode" } }, { require(TOML), { "decode" } }, { require(WRITER), { "read_classified" } },
		{ package.loaded[LAYERS], { "load_context", "load_user_file", "user_file_path", "new_context", "load",
			"format_resolution" } },
	}
	for _, group in ipairs(ports) do
		for _, port in ipairs(group[2]) do
			out[#out + 1] = { "the port " .. port, function() return (wrap(group[1], port)) end }
		end
	end
	return out
end

helpers.describe("Navigation layer observation ports", function()
	helpers.it("vouches for no key while a port is replaced, and does again once it is back", function()
		World.with(function(layer, world)
			world.bindings = { KeyA = { kind = "none" } }
			local capture, load = layer.capture_configured_inputs, layer.load
			local opts = { shared_root = World.ROOT, config_dir = "/config" }
			local loaded, observation = load(opts)
			local inventory = capture(loaded, observation)
			helpers.assert_eq(inventory.codes, { 0 })
			for _, replacement in ipairs(replacements(layer)) do
				local name, undo = replacement[1], replacement[2]()
				local answers = { capture(loaded, observation) == nil, inventory.sealed(), inventory.current() }
				local ok, _, unobserved = pcall(load, opts)
				undo()
				helpers.assert_eq(answers, { true, false, false }, name)
				helpers.assert_eq(ok, true, name)
				helpers.assert_nil(unobserved, name .. ": the load it served")
				helpers.assert_eq(inventory.current(), true, name .. " put back")
				helpers.assert_not_nil(select(2, load(opts)), name .. " put back, next load")
			end
		end)
	end)

	helpers.it("loads through the port in place, not through the one it started with", function()
		World.with(function(layer, world)
			local cases = { { require(JSON), "decode" }, { require(TOML), "decode" }, { require(WRITER), "read_classified" },
				{ world.loader, "load_context" }, { world.loader, "load_user_file" } }
			for _, case in ipairs(cases) do
				local undo, calls = wrap(case[1], case[2])
				local loaded = world.load()
				undo()
				helpers.assert_true(calls.count > 0, case[2] .. " in place is the one used")
				helpers.assert_eq(type(loaded), "table")
			end
			helpers.assert_eq(type(layer.load), "function")
		end)
	end)
end)

helpers.describe("Navigation layer observation of a changing port", function()
	helpers.it("reads one load with one reader, whatever replaces it meanwhile", function()
		local Writer = require(WRITER)
		for _, replaced_before in ipairs({ false, true }) do
			World.with(function(layer, world)
				local genuine = Writer.read_classified
				if replaced_before then Writer.read_classified = function(path) return genuine(path) end end
				world.during_context = function()
					Writer.read_classified = function() return nil, "error", "another reader" end
				end
				local ok, loaded, observation = pcall(world.load)
				Writer.read_classified = genuine
				helpers.assert_eq(ok, true, tostring(loaded))
				helpers.assert_nil(observation)
				helpers.assert_eq(type(layer.load), "function")
			end)
		end
	end)

	helpers.it("vouches for nothing with a loader whose port is no function", function()
		World.with(function(layer, world)
			world.loader.user_file_path = nil
			helpers.assert_nil((World.inventory(layer, world)))
		end, function(_, loader) loader.user_file_path = "layers.toml" end)
		World.with(function(layer, world)
			helpers.assert_nil((World.inventory(layer, world)))
		end, function(_, loader) loader.user_file_path = "layers.toml" end)
	end)

	helpers.it("notices a port replaced for the time of one read, or after the last one", function()
		local Json = require(JSON)
		World.with(function(layer, world)
			world.during_context = function(opts)
				local undo = wrap(Json, "decode")
				opts.read_file(World.REGISTRY_PATH)
				undo()
			end
			world.shipped = { World.VOCABULARY_PATH }
			helpers.assert_nil((World.inventory(layer, world)))
			world.during_context = nil
			world.shipped = { World.REGISTRY_PATH, World.VOCABULARY_PATH }
			helpers.assert_not_nil((World.inventory(layer, world)))
		end)
		World.with(function(layer, world)
			world.bindings = { KeyA = { kind = "none" } }
			local undo
			world.on_format = function() undo = undo or wrap(Json, "decode") end
			local _, observation = world.load()
			undo()
			helpers.assert_nil(observation, "the port changed while the inputs were read")
			helpers.assert_eq(type(layer.load), "function")
		end)
	end)

	helpers.it("withdraws an inventory whose port changes while it is checked", function()
		local Json = require(JSON)
		World.with(function(layer, world)
			world.bindings = { KeyA = { kind = "none" } }
			local inventory = World.inventory(layer, world)
			local undo
			world.on_format = function() undo = undo or wrap(Json, "decode") end
			local sealed = inventory.sealed()
			undo()
			helpers.assert_eq(sealed, false)
			helpers.assert_eq(inventory.sealed(), true)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Other sources =======
-- ================================
-- ================================

helpers.describe("Navigation layer observation sources", function()
	helpers.it("vouches for the three files of the layer, whether or not the user has one", function()
		for _, file in ipairs({ { nil, "absent" }, { "", "ok" }, { "[layers]", "ok" } }) do
			World.with(function(layer, world)
				world.files[World.USER_PATH] = file
				helpers.assert_not_nil((World.inventory(layer, world)))
				local loaded, observation = world.load({ shared_root = World.ROOT .. "/", config_dir = "/config" })
				helpers.assert_not_nil(layer.capture_configured_inputs(loaded, observation), "a trailing separator")
			end)
		end
	end)

	helpers.it("vouches for no other file, nor for more or fewer", function()
		local cases = {
			["another registry"] = function(world) world.shipped[1] = "/other/physical_keys.json" end,
			["another vocabulary"] = function(world) world.shipped[2] = "/other/layer_actions.toml" end,
			["the files in another order"] = function(world) world.shipped = { World.VOCABULARY_PATH, World.REGISTRY_PATH } end,
			["another user file"] = function(world) world.user_path = "/other/layers.toml" end,
			["a file read twice"] = function(world) world.shipped[3] = World.VOCABULARY_PATH end,
			["a file not read"] = function(world) world.shipped[2] = nil end,
		}
		for why, change in pairs(cases) do
			World.with(function(layer, world)
				change(world)
				for _, path in ipairs(world.shipped) do world.files[path] = { "text", "ok" } end
				helpers.assert_nil((World.inventory(layer, world)), why)
			end)
		end
	end)

	helpers.it("vouches for nothing after a failed read the loader passed over", function()
		local broken = { ["an error"] = { nil, "error", "disk fault" }, ["a text said absent"] = { "text", "absent" },
			["a success without a text"] = { nil, "ok" }, ["an absent file"] = { nil, "absent" } }
		for _, path in ipairs({ World.REGISTRY_PATH, World.VOCABULARY_PATH, World.USER_PATH }) do
			for why, file in pairs(broken) do
				-- The user's own file may be absent; a shipped one may not.
				if path ~= World.USER_PATH or why ~= "an absent file" then
					World.with(function(layer, world)
						world.swallow, world.files[path] = true, file
						helpers.assert_nil((World.inventory(layer, world)), path .. ": " .. why)
					end)
				end
			end
		end
	end)
end)
