--- tests/unit/keyboard/engine/settings_document/test_config_catalogues.lua

--- ==============================================================================
--- MODULE: The Remap Catalogues Read From Disk
--- DESCRIPTION:
--- The three shipped JSON lists, the names their actions take in the user's
--- language and the modifier chords generated beside them. A malformed entry
--- stops the load and names the action; an unreadable list is said, never guessed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.settings_document.settings_world")

local ACTIONS = "/data/actions.json"
local CHORDS = "/data/modifier_chords.json"

-- The texts of the fixture's locale; any other key has none.
local TEXTS = {
	["sg_actions.save"] = "Enregistrer", ["sg_actions.enter"] = "Entrée", ["sg_actions.blank"] = "",
	["sg_actions.sticky_shift"] = "{1} rémanent", ["key.shift"] = "Maj",
	["tap_hold.hold.nav_layer"] = "Navigation", ["tap_hold.hold.silent_layer"] = "",
	["remap.category.keyboard_shortcuts"] = "Raccourcis",
}

--- Runs a body over the settings module with in-memory JSON files.
--- @param files table Path -> text.
--- @param body function Receives the world: files, opens (path -> count), open handles.
local function with_catalogues(files, body)
	World.with(nil, nil, function(world)
		local I18n, Paths = package.loaded["core.i18n.engine.i18n"], package.loaded["core.fs.engine.paths"]
		local Layout = require("layouts.engine.layout")
		local kept = { gestures = package.loaded["gestures.engine.actions"], shared = Paths.shared, open = io.open,
			code = Layout.key_code_for_char, form = Layout.keyboard_form, product = Layout.default_virtual_keyboard_product }
		world.json, world.opens, world.handles, world.texts, world.codes = files, {}, 0, TEXTS, { e = "key_e" }
		I18n.has = function(key) return world.texts[key] ~= nil end
		I18n.get = function(key) return world.texts[key] or key end
		package.loaded["gestures.engine.actions"] = { karabiner_aliases = function() return { ["return"] = "enter" } end }
		Paths.shared = function(relative)
			if relative == "shortcuts/data/actions/modifier_chords.json" then return CHORDS end
			return kept.shared(relative)
		end
		Layout.key_code_for_char = function(char, product) return (world.codes[char] or char) .. "@" .. product end
		Layout.keyboard_form = function() return "ansi" end
		Layout.default_virtual_keyboard_product = function() return "default" end
		io.open = function(path, mode)
			if type(path) ~= "string" or path:sub(1, 6) ~= "/data/" then return kept.open(path, mode) end
			assert(mode == "r", "a shipped list is read, never written")
			world.opens[path] = (world.opens[path] or 0) + 1
			local text = world.json[path]
			if text == nil then return nil, "no such file" end
			world.handles = world.handles + 1
			return { read = function(_, format) return assert(format == "*a" and text, "the whole list is read") end, close = function() world.handles = world.handles - 1 end }
		end
		world.paths, world.layout = Paths, Layout
		local ok, err = pcall(body, world)
		io.open, Paths.shared = kept.open, kept.shared
		Layout.key_code_for_char, Layout.keyboard_form = kept.code, kept.form
		Layout.default_virtual_keyboard_product = kept.product
		package.loaded["gestures.engine.actions"] = kept.gestures
		if not ok then error(err, 0) end
	end)
end

--- Loads an actions.json of this text.
local function actions(world, text)
	world.json[ACTIONS] = text
	return world.config.load_available_actions(ACTIONS)
end

local function name_cases()
	helpers.it("names an action from the registry, by its own id or its alias", function()
		with_catalogues({}, function(world)
			local list = actions(world, '[{"id":"save","label":"Save"},{"id":"return","label":"Return"},'
				.. '{"id":"blank","label":"Blank"},{"id":"other","label":"Other"},{"id":"sticky_shift","label":"S"}]')
			local labels = {}
			for index, action in ipairs(list) do labels[index] = { action.label, action.short_label } end
			local shift = world.texts["sg_actions.sticky_shift"]:gsub("{1}", require("platform.input.keycodes.key_names")
				.label("shift", "macos", package.loaded["core.i18n.engine.i18n"].get))
			helpers.assert_eq(labels, { { "Enregistrer", "Enregistrer" }, { "Entrée", "Entrée" }, { "Blank" }, { "Other" },
				{ shift, shift } })
			local said = World.said(world, "debug")
			helpers.assert_contains(said[1], " 3 of 5 action label(s) from the shared registry.")
		end)
	end)

	helpers.it("keeps the catalogue's names, and says so, without a registry", function()
		for _, registry in ipairs({ true, {}, { karabiner_aliases = 3 } }) do
			with_catalogues({}, function(world)
				package.loaded["gestures.engine.actions"] = registry
				helpers.assert_eq(actions(world, '[{"id":"return","label":"Return"}]')[1].label, "Return")
				helpers.assert_eq(World.said(world, "warn"),
					{ "warn karabiner Action registry unavailable — aliased labels stay in their catalogue language." })
			end)
		end
	end)

	helpers.it("names a modifier hold, a layer hold, a key and a category", function()
		with_catalogues({}, function(world)
			local list = actions(world, '[{"id":"a","modifiers":["cmd","shift"]},{"id":"hyper","modifiers":["cmd"]},'
				.. '{"id":"b","hold_layer":"nav"},{"id":"c","key_name":"alt_gr"},{"id":"d","key_name":"cmd"},'
				.. '{"id":"e","label":"E","category":"keyboard_shortcuts"}]')
			local KeyNames = require("platform.input.keycodes.key_names")
			local get = package.loaded["core.i18n.engine.i18n"].get
			helpers.assert_eq({ list[1].label, list[1].short_label }, { KeyNames.modifiers_heading({ "cmd", "shift" }, "macos", get),
				KeyNames.modifiers_label({ "cmd", "shift" }, "macos", get) })
			helpers.assert_eq({ list[2].label, list[2].short_label },
				{ "Hyper — " .. KeyNames.modifiers_heading({ "cmd" }, "macos", get), "Hyper" })
			helpers.assert_eq({ list[3].label, list[3].short_label }, { "🗂 Navigation", "Navigation" })
			for index, key in pairs({ [4] = "alt_gr", [5] = "cmd" }) do
				local name = KeyNames.label(key, "macos", get)
				-- Command has a symbol on its keys; the AltGr level has none.
				local glyph = key == "cmd" and "⌘ " or ""
				helpers.assert_eq({ list[index].label, list[index].short_label }, { glyph .. name, name })
			end
			helpers.assert_eq({ list[6].label, list[6].category }, { "E", "Raccourcis" })
		end)
	end)
end

local function malformed_cases()
	for text, detail in pairs({
		['{"id":"m","modifiers":[]}'] = "remap action m declares no modifier",
		['{"id":"m","modifiers":"cmd"}'] = "remap action m declares no modifier",
		['{"id":"l","hold_layer":""}'] = "remap action l declares no layer",
		['{"id":"l","hold_layer":3}'] = "remap action l declares no layer",
		['{"id":"l","hold_layer":"silent"}'] = "remap action l: tap_hold.hold.silent_layer has no text",
		['{"id":"k","key_name":"nose"}'] = "remap action k names no known key",
		['{"id":"k","key_name":3}'] = "remap action k names no known key",
		['{"id":"c","category":"Big Keys"}'] = "remap action c: category Big Keys is not a category id",
		['{"id":"c","category":3}'] = "remap action c: category 3 is not a category id",
	}) do
		helpers.it("stops on " .. text, function()
			with_catalogues({}, function(world)
				local ok, err = pcall(actions, world, "[" .. text .. "]")
				helpers.assert_eq(ok, false)
				-- The message blames the loader that read the entry.
				local where, message = err:match("^(.-):%d+: (.*)$")
				helpers.assert_eq(message, detail)
				helpers.assert_contains(where, "config.lua")
				ok, err = pcall(world.config.load_available_actions, ACTIONS)
				helpers.assert_eq({ ok, (err:gsub(":%d+:", ":")) }, { false, where .. ": " .. detail })
			end)
		end)
	end

	helpers.it("stops on a layer whose text is not one", function()
		with_catalogues({}, function(world)
			package.loaded["core.i18n.engine.i18n"].get = function() return nil end
			local ok, err = pcall(actions, world, '[{"id":"l","hold_layer":"nav"}]')
			helpers.assert_eq({ ok, err:match(": (remap.*)$") }, { false, "remap action l: tap_hold.hold.nav_layer has no text" })
		end)
	end)
end

local CATALOGUE = '{"platforms":{"macos":{"modifiers":[{"id":"cmd","karabiner":"command"},{"id":"shift","karabiner":"shift"}]}},'
	.. '"keys":[{"id":"e","label":"E"},{"id":"tab","key_name":"tab","karabiner_key":"tab"}]}'

local function chord_cases()
	helpers.it("adds every chord of the shared catalogue, resolved for the layout", function()
		with_catalogues({ [CHORDS] = CATALOGUE }, function(world)
			local list = actions(world, "[]")
			local by_id, ids = {}, {}
			for index, action in ipairs(list) do by_id[action.id], ids[index] = action, action.id end
			helpers.assert_eq(ids, { "cmd_e", "cmd_tab", "shift_e", "shift_tab", "cmd_shift_e", "cmd_shift_tab" })
			local get, KeyNames = package.loaded["core.i18n.engine.i18n"].get, require("platform.input.keycodes.key_names")
			local typed = KeyNames.chord_label({ "cmd", "shift" }, { id = "e", label = "E" }, "macos", get)
			helpers.assert_eq(by_id.cmd_shift_e, { id = "cmd_shift_e", label = typed, short_label = typed, category = "Raccourcis",
				holdable = false, logical_char = "e", karabiner_modifiers = { "command", "shift" },
				karabiner_to = { { key_code = "key_e@default", modifiers = { "command", "shift" } } } })
			helpers.assert_eq(by_id.shift_e.karabiner_to, { { key_code = "key_e@default", modifiers = { "shift" } } })
			local fixed = KeyNames.chord_label({ "cmd" }, { id = "tab", key_name = "tab" }, "macos", get)
			helpers.assert_eq(by_id.cmd_tab, { id = "cmd_tab", label = fixed, short_label = fixed, category = "Raccourcis",
				holdable = false, karabiner_to = { { key_code = "tab", modifiers = { "command" } } } })
			local said = World.said(world)
			helpers.assert_contains(said[1], " 0 of 0 action label(s) from the shared registry.")
			helpers.assert_eq({ said[2], said[3], said[4] }, { "debug karabiner Resolved 3 logical-char action(s) to key codes.",
				"info karabiner Loaded 6 action(s) from actions.json." })
		end)
	end)

	helpers.it("reads the shared catalogue once, whatever becomes of the list beside it", function()
		with_catalogues({ [CHORDS] = CATALOGUE }, function(world)
			helpers.assert_eq({ actions(world, '[{"id":"cmd_e"}]') }, { nil, "action catalogue has duplicate id 'cmd_e'" })
			local said = World.said(world, "error")
			helpers.assert_eq(said, { "error karabiner Cannot load actions: action catalogue has duplicate id 'cmd_e'." })
			helpers.assert_eq(#actions(world, '[{"id":"a"}]'), 7)
			helpers.assert_eq(world.opens, { [CHORDS] = 1, [ACTIONS] = 2 })
			helpers.assert_eq(world.handles, 0, "every file read is closed")
		end)
	end)

	helpers.it("keeps the listed actions when the chords cannot be generated", function()
		for name, text in pairs({ missing = false, broken = "{", ["no modifiers"] = '{"platforms":{"macos":{}},"keys":[]}',
			["no platform"] = '{"keys":[]}', ["other modifiers"] = '{"platforms":{"macos":{"modifiers":3}},"keys":[]}',
			["no keys"] = '{"platforms":{"macos":{"modifiers":[{"id":"cmd","karabiner":"command"}]}}}' }) do
			with_catalogues({ [CHORDS] = text or nil }, function(world)
				helpers.assert_eq(#actions(world, '[{"id":"a"}]'), 1, name)
			end)
		end
		with_catalogues({}, function(world)
			world.paths.shared = function() return nil end
			helpers.assert_eq(#actions(world, '[{"id":"a"}]'), 1)
			helpers.assert_eq(world.opens, { [ACTIONS] = 1 })
		end)
	end)

	helpers.it("refuses an entry that is not an action", function()
		for text, detail in pairs({ ["[3]"] = "action catalogue item 1 must be a table",
			['[{"label":"x"}]'] = "action catalogue item 1 lacks a non-empty id" }) do
			with_catalogues({}, function(world)
				helpers.assert_eq({ actions(world, text) }, { nil, detail })
			end)
		end
	end)
end

local function layout_cases()
	helpers.it("resolves the same list again when the layout changed", function()
		with_catalogues({}, function(world)
			local list = actions(world, '[{"id":"a","logical_char":"e","karabiner_modifiers":[]},{"id":"b"}]')
			helpers.assert_eq(list[1].karabiner_to, { { key_code = "key_e@default" } })
			World.said(world)
			world.codes.e = "key_f"
			helpers.assert_true(world.config.load_available_actions(ACTIONS) == list)
			helpers.assert_eq(list[1].karabiner_to, { { key_code = "key_f@default" } })
			helpers.assert_nil(list[2].karabiner_to)
			helpers.assert_eq(World.said(world), { "debug karabiner Resolved 1 logical-char action(s) to key codes.",
				"debug karabiner Re-resolved 2 cached action(s) for the current layout." })
			helpers.assert_eq({ world.config.resolve_layout_actions(list, "mine") }, { 1, "ansi" })
			helpers.assert_eq(list[1].karabiner_to, { { key_code = "key_f@mine" } })
		end)
	end)

	helpers.it("times the layout snapshot and the key codes one after the other", function()
		with_catalogues({}, function(world)
			local name, clock, spans = "metrics.engine.perf.phase_stats", 0, {}
			local kept = package.loaded[name]
			package.loaded[name] = { now = function() clock = clock + 1 return clock end,
				stop = function(phase, started) spans[#spans + 1] = { phase, started } end }
			local ok, err = pcall(world.config.resolve_layout_actions, {})
			package.loaded[name] = kept
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(spans, { { "karabiner.layout_actions.keyboard_form", 1 }, { "karabiner.layout_actions.key_codes", 2 } })
		end)
	end)

	helpers.it("resolves nothing, and says so, without a list", function()
		with_catalogues({}, function(world)
			helpers.assert_eq({ world.config.resolve_layout_actions("list") }, { 0 })
			helpers.assert_eq(World.said(world),
				{ "error karabiner resolve_layout_actions(): expected a table — nothing resolved." })
		end)
	end)
end

local function list_cases()
	helpers.it("says how much each list holds, or that it holds nothing", function()
		with_catalogues({}, function(world)
			for _, case in ipairs({
				{ world.config.load_available_actions, "Cannot load actions — module will be non-functional." },
				{ world.config.load_tap_hold_keys, "Cannot load tap_hold_keys — module will be non-functional.",
					"Loaded 2 configurable tap / hold key(s)." },
				{ world.config.load_mod_combos, "Cannot load mod_combos — module will be non-functional.",
					"Loaded 2 modifier combo(s)." },
			}) do
				world.json["/data/list.json"] = nil
				helpers.assert_nil(case[1]("/data/list.json"))
				helpers.assert_eq(World.said(world), { "error karabiner Cannot open file '/data/list.json'.",
					"error karabiner " .. case[2] })
				for _, broken in ipairs({ "3", "[1," }) do
					world.json["/data/list.json"] = broken
					helpers.assert_nil(case[1]("/data/list.json"))
					local said = World.said(world)
					helpers.assert_eq({ #said, said[2] }, { 2, "error karabiner " .. case[2] })
					local reason = said[1]:match("^error karabiner Cannot decode JSON from '/data/list.json': (.+)%.$")
					helpers.assert_true(reason ~= nil and reason ~= "nil", said[1])
					if broken == "3" then helpers.assert_eq(reason, "3") end
				end
				if case[3] then
					world.json["/data/list.json"] = '[{"id":"a"},{"id":"b"}]'
					helpers.assert_eq(case[1]("/data/list.json"), { { id = "a" }, { id = "b" } })
					helpers.assert_eq(World.said(world), { "info karabiner " .. case[3] })
				end
			end
			helpers.assert_eq(world.handles, 0)
		end)
	end)
end

helpers.describe("Remap catalogues: names (config-catalogues)", name_cases)
helpers.describe("Remap catalogues: malformed entries (config-catalogues)", malformed_cases)
helpers.describe("Remap catalogues: chords (config-catalogues)", chord_cases)
helpers.describe("Remap catalogues: layout (config-catalogues)", layout_cases)
helpers.describe("Remap catalogues: lists (config-catalogues)", list_cases)
