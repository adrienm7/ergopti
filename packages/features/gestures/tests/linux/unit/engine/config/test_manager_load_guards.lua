--- tests/unit/gestures/engine/config/test_manager_load_guards.lua

--- ==============================================================================
--- MODULE: What the Manager Checks While It Loads
--- DESCRIPTION:
--- A manifest or catalogue it cannot honor is refused by name, a modifier
--- chord file it cannot read is named in the log, and an emitter that could
--- not be admitted at load is never used afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local EMITTER = "gestures.engine.combo_emitter"
local CATALOGUE = "_generated.action_catalogue"
local CHORDS_FILE = "shortcuts/data/actions/modifier_chords.json"

--- A module answering like the real one but for the given fields.
local function overriding(name, fields)
	return setmetatable(fields, { __index = require(name) })
end

--- Loads a fresh manager over `modules`; every dependency is loaded beforehand,
--- so only the manager reads the doubles.
local function load_over(modules, body)
	World.run({ no_init = true }, function() end)
	World.run({ modules = modules, no_init = true }, body)
end

helpers.describe("load: the emitter admitted once", function()
	helpers.it("never presses through an emitter that carried a metatable at load", function()
		local pressed = 0
		local emitter = setmetatable({ press = function() pressed = pressed + 1; return true end,
			can_fallback = function() return false end, modifier_codes = {} }, {})
		World.run({ modules = { [EMITTER] = emitter } }, function(world)
			setmetatable(emitter, nil)
			world.M.execute_action("enter")
			helpers.assert_eq(pressed, 0)
			helpers.assert_eq(World.count(world, "error", "The gesture emitter is unavailable"), 1)
		end)
	end)

	helpers.it("still loads, and refuses every chord, when the emitter cannot be required", function()
		local saved = package.preload[EMITTER]
		package.preload[EMITTER] = function() error("no uinput") end
		local ok, failure = pcall(World.run, {}, function(world)
			package.loaded[EMITTER] = nil
			world.M.execute_action("enter")
			helpers.assert_eq(World.count(world, "error", "The gesture emitter is unavailable"), 1)
		end)
		package.preload[EMITTER] = saved
		if not ok then error(failure, 0) end
	end)
end)

helpers.describe("load: what is logged and refused by name", function()
	helpers.it("files its lines under its own module name", function()
		local tags = {}
		local logger = {}
		for _, level in ipairs({ "trace", "done", "debug", "info", "warn", "error", "start", "success" }) do
			logger[level] = function(tag) tags[tag] = true end
		end
		World.run({ modules = { ["core.logger.engine.shim"] = logger } }, function(world)
			tags = {}
			world.M.execute_action("no_such_action")
			helpers.assert_eq(tags["gestures.engine.manager"], true)
		end)
	end)

	helpers.it("refuses a master default that is not a boolean, naming the setting", function()
		local path = require("settings._generated.keys").KEY.GESTURES_ENABLED
		local Manifest = require("menu.engine.manifest_reader")
		local stub = overriding("menu.engine.manifest_reader", { default_for = function(key)
			if key == path then return "yes" end
			return Manifest.default_for(key)
		end })
		local ok, failure = pcall(load_over, { ["menu.engine.manifest_reader"] = stub }, function() end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("The manifest default for " .. path .. " must be a boolean.",
			1, true) ~= nil, tostring(failure))
	end)

	helpers.it("names the action the catalogue wrongly asks to confirm", function()
		local real = require(CATALOGUE)
		local actions = {}
		for name, meta in pairs(real.actions) do actions[name] = meta end
		actions.enter = { label_key = actions.enter.label_key, confirm = true }
		local catalogue = overriding(CATALOGUE, { actions = actions })
		catalogue.sg_items, catalogue.slots = real.sg_items, real.slots
		local ok, failure = pcall(load_over, { [CATALOGUE] = catalogue }, function() end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("the catalogue asks to confirm 'enter'", 1, true) ~= nil,
			tostring(failure))
	end)
end)

--- The loads that leave the chords out, each with the line that says why.
local function chord_cases()
	local Paths, Writer = require("core.fs.engine.paths"), require("core.text.engine.toml_codec.writer")
	local function paths_answering(value)
		return { ["core.fs.engine.paths"] = overriding("core.fs.engine.paths", { shared = function(relative)
			if relative == CHORDS_FILE then return value end
			return Paths.shared(relative)
		end }) }
	end
	local function json(decode)
		return { ["core.text.engine.json"] = { decode = decode } }
	end
	local unreadable = "/nowhere/chords.json"
	local missing_reader = {}
	for key, value in pairs(Writer) do missing_reader[key] = value end
	missing_reader.read_classified = nil
	local resolve = "error Could not resolve the shared modifier chords JSON path."
	local no_decoder = "warn JSON decoder unavailable — modifier chord actions skipped."
	local unparsed = "warn Shared modifier chords JSON failed to parse."
	return {
		{ "no resolved path", paths_answering(nil), resolve },
		{ "an empty path", paths_answering(""), resolve },
		{ "no classified reader", { ["core.text.engine.toml_codec.writer"] = missing_reader },
			"warn Shared modifier chords JSON cannot be read: classified reader unavailable." },
		{ "an unreadable file", paths_answering(unreadable),
			"warn Shared modifier chords JSON unreadable at '" .. unreadable .. "'." },
		{ "a decoder without decode", json(nil), no_decoder },
		{ "a decoder that is no table", { ["core.text.engine.json"] = true }, no_decoder },
		{ "a decoder that raises", json(function() error("bad bytes") end), unparsed },
		{ "a document that is no table", json(function() return 7 end), unparsed },
	}
end

helpers.describe("load: a modifier chord file that cannot be used", function()
	for _, case in ipairs(chord_cases()) do
		helpers.it("loads without chords and says why: " .. case[1], function()
			load_over(case[2], function(world)
				helpers.assert_eq(world.M.emit_combo_for("ctrl_a"), nil)
				local said = 0
				for _, line in ipairs(world.lines) do
					if line == case[3] then said = said + 1 end
				end
				helpers.assert_eq(said, 1, table.concat(world.lines, "\n"))
			end)
		end)
	end
end)

helpers.describe("load: the published tables", function()
	helpers.it("lists the declared actions sorted, without headings or the no-op", function()
		local real = require(CATALOGUE)
		local catalogue = overriding(CATALOGUE, { sg_items = {
			{ kind = "heading", level = 1, key = "x" }, { kind = "action", id = "tab_next" },
			{ kind = "action", id = "none" }, { kind = "action", id = "enter" },
		} })
		catalogue.actions, catalogue.slots = real.actions, real.slots
		load_over({ [CATALOGUE] = catalogue }, function(world)
			helpers.assert_eq(world.M.LINUX_DECLARED_ACTIONS, { "enter", "tab_next" })
		end)
	end)

	helpers.it("offers a recommendation for every axis slot, as for every single one", function()
		local Manifest = require("menu.engine.manifest_reader")
		World.run({}, function(world)
			helpers.assert_true(#world.M.AXIS_SLOTS > 0)
			for _, slot in ipairs(world.M.AXIS_SLOTS) do
				local expected = Manifest.recommended_for("gestures." .. slot)
				helpers.assert_true(expected ~= nil, slot)
				helpers.assert_eq(world.M.RECOMMENDED_GESTURES[slot], expected, slot)
			end
		end)
	end)

	helpers.it("withdraws the published binding identities once the slot table is wrapped", function()
		World.run({}, function(world)
			local slots = require(CATALOGUE).slots
			helpers.assert_true(world.M.published_binding_catalogue() ~= nil)
			setmetatable(slots, {})
			local wrapped = world.M.published_binding_catalogue()
			setmetatable(slots, nil)
			helpers.assert_eq(wrapped, nil)
		end)
	end)
end)
