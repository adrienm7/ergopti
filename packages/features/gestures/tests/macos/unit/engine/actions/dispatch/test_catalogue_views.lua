--- tests/unit/gestures/engine/actions/dispatch/test_catalogue_views.lua

--- ==============================================================================
--- MODULE: What the action catalogue shows
--- DESCRIPTION:
--- The pickers, labels and identities the driver derives from the generated
--- catalogue and the shared modifier chords, over a small catalogue whose every
--- row is known; a broken install stops the load with the command that repairs it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Dispatch = require("tests.support.gestures.dispatch_fixture")
local it, eq = Dispatch.it, helpers.assert_eq

local CHORDS = [[{ "platforms": { "macos": { "modifiers": [
	{ "id": "cmd", "label": "Cmd", "hammerspoon": "cmd" },
	{ "id": "option", "label": "Option", "hammerspoon": "alt" } ] } },
	"keys": [ { "id": "a", "label": "A" }, { "id": "enter", "key_name": "enter", "macos_key": "return" } ] }]]

--- A catalogue small enough to be read whole.
local function small_catalogue()
	return {
		karabiner_aliases = { cmd_tab = "app_previous" },
		ax_items = { "tabs", "volume" },
		sg_items = {
			{ kind = "action", id = "none" },
			{ kind = "heading", level = 1, key = "heading.sound" },
			{ kind = "action", id = "mute" },
			{ kind = "action", id = "open_url" },
			{ kind = "heading", level = 2, key = "heading.marked" },
			{ kind = "action", id = "only_elsewhere" },
			{ kind = "modifier_chords", level = 2, group_key = "heading.chords" },
		},
		actions = {
			mute = { family = "sg", label_key = "label.mute" },
			open_url = { family = "sg", label_key = "label.open_url", parameter = "url" },
			sticky_shift = { family = "sg", label_key = "label.sticky_shift" },
			untranslated = { family = "sg", label_key = "label.untranslated" },
		},
	}
end

local TEXTS = {
	["heading.sound"] = "Sound", ["heading.marked"] = "##Marked # twice", ["heading.chords"] = "With %s",
	["label.mute"] = "Mute", ["label.open_url"] = "Open a link", ["label.sticky_shift"] = "Hold {1}",
	["sg_actions.none"] = "Nothing", ["sg_actions.elsewhere"] = "Elsewhere",
	["ax_actions.elsewhere_axis"] = "Elsewhere axis",
}

--- Loads the actions over the small catalogue, its texts and the given chords.
--- @param world table
--- @param catalogue any
--- @param chords string|nil
local function load_catalogue(world, catalogue, chords)
	local i18n = package.loaded["core.i18n.engine.i18n"]
	world.asked = {}
	i18n.get = function(key)
		world.asked[#world.asked + 1] = key
		return TEXTS[key] or key
	end
	i18n.has = function(key) return TEXTS[key] ~= nil end
	i18n.format = function(key, ...) return string.format(TEXTS[key], ...) end
	local files = package.loaded["core.fs.adapters.file_system"]
	local read = files.read
	files.read = function(path)
		if path:find("shortcuts/data/actions/modifier_chords.json", 1, true) then return chords end
		return read(path)
	end
	package.loaded["_generated.action_catalogue"] = catalogue
	return world.reload()
end

helpers.describe("a broken action catalogue", function()
	local function without(field)
		local catalogue = small_catalogue()
		catalogue[field] = nil
		return catalogue
	end
	for _, case in ipairs({
		{ "that cannot be loaded", nil }, { "that is not a table", "broken catalogue" },
		{ "that is a number", 42 },
		{ "without actions", without("actions") }, { "without single actions", without("sg_items") },
		{ "without axes", without("ax_items") },
	}) do
		it("stops the load for a catalogue " .. case[1], function(world)
			package.preload["_generated.action_catalogue"] = function() error("no such catalogue") end
			local ok, reason = load_catalogue(world, case[2], CHORDS)
			package.preload["_generated.action_catalogue"] = nil
			eq(ok, false)
			helpers.assert_contains(reason, "_generated/action_catalogue.lua is missing or invalid")
			helpers.assert_contains(reason, "Run `npm run gen`")
			helpers.assert_contains(reason, case[2] == nil and "no such catalogue" or tostring(case[2]))
		end)
	end

	it("stops the load for a row of an unknown kind", function(world)
		local catalogue = small_catalogue()
		catalogue.sg_items[2].kind = "mystery"
		local ok, reason = load_catalogue(world, catalogue, CHORDS)
		eq(ok, false)
		helpers.assert_contains(reason, "gestures/actions: unknown catalogue item kind 'mystery'.")
	end)
end)

helpers.describe("the pickers", function()
	it("list the axes after the disabled one", function(world)
		load_catalogue(world, small_catalogue(), CHORDS)
		eq(world.actions.AX_NAMES, { "none", "tabs", "volume" })
	end)

	it("list the actions under their translated headings, chords included", function(world)
		load_catalogue(world, small_catalogue(), CHORDS)
		local names = require("platform.input.keycodes.key_names")
		local cmd = names.modifiers_label({ "cmd" }, "macos", package.loaded["core.i18n.engine.i18n"].get)
		local option = names.modifiers_label({ "option" }, "macos", package.loaded["core.i18n.engine.i18n"].get)
		local expected = { "none", "#Sound", "mute", "open_url", "##Marked # twice", "only_elsewhere",
			"##With " .. cmd, "cmd_a", "cmd_enter", "##With " .. option, "option_a", "option_enter",
			"##With " .. cmd .. " + " .. option, "cmd_option_a", "cmd_option_enter" }
		eq(world.actions.get_sg_names(), expected)
		eq(world.actions.SG_NAMES, expected)
	end)

	it("offer a hotstring only the actions that run here without a value", function(world)
		local names = require("platform.input.keycodes.key_names")
		local modifiers_label = names.modifiers_label
		names.modifiers_label = function() return "chord" end
		-- A chord whose id reads as a heading is no action a list can offer.
		eq(load_catalogue(world, small_catalogue(), (CHORDS:gsub('"id": "cmd"', '"id": "#cmd"'))), true)
		eq(world.actions.is_assignable("#cmd_a"), true)
		local choices = {}
		for _, choice in ipairs(world.actions.get_hotstring_action_choices()) do
			choices[#choices + 1] = choice.value .. "=" .. choice.label
		end
		names.modifiers_label = modifiers_label
		eq(choices, { "mute=Mute", "option_a=chord + A", "option_enter=chord + " .. names.label("enter", "macos",
			package.loaded["core.i18n.engine.i18n"].get) })
	end)

	it("press the native keys of a chord", function(world)
		load_catalogue(world, small_catalogue(), CHORDS)
		eq(world.actions.execute_single("cmd_option_enter", "tap_3"), true)
		eq(world.actions.execute_single("option_a", "tap_3"), true)
		eq(world.calls.keys, { { mods = { "cmd", "alt" }, key = "return" }, { mods = { "alt" }, key = "a" } })
	end)
end)

helpers.describe("unusable modifier chords", function()
	for _, case in ipairs({
		{ "missing", nil, "not found" }, { "not JSON", "{ broken", "is invalid" },
		{ "not an object", "42", "is invalid" },
		{ "without platforms", '{ "keys": [] }' }, { "without macOS", '{ "platforms": {}, "keys": [] }' },
		{ "without modifiers", '{ "platforms": { "macos": {} }, "keys": [] }' },
		{ "without keys", (CHORDS:gsub('"keys".*', '"keys": 3 }')) },
	}) do
		it("leave the other actions available when " .. case[1], function(world)
			eq(load_catalogue(world, small_catalogue(), case[2]), true)
			eq(world.logged("warn", case[3] or "chords", "shortcuts/data/actions/modifier_chords.json"), case[3] and 1 or 0)
			eq(world.logged("warn"), case[3] and 1 or 0)
			local names = world.actions.get_sg_names()
			eq(names[#names], "only_elsewhere")
			eq(world.actions.is_assignable("cmd_a"), false)
			eq(world.actions.get_label("mute"), "Mute")
		end)
	end
end)

helpers.describe("labels", function()
	it("name an action in the user's language, or by its id", function(world)
		load_catalogue(world, small_catalogue(), CHORDS)
		local shift = require("platform.input.keycodes.key_names").label("shift", "macos",
			package.loaded["core.i18n.engine.i18n"].get)
		local enter = require("platform.input.keycodes.key_names").chord_label({ "cmd" }, { key_name = "enter" },
			"macos", package.loaded["core.i18n.engine.i18n"].get)
		world.asked = {}
		local labels = {}
		for index, id in ipairs({ false, "none", "mute", "elsewhere", "elsewhere_axis", "untranslated", "unknown",
			"sticky_shift", "cmd_enter" }) do
			labels[index] = world.actions.get_label(id or nil)
		end
		eq(labels, { "Nothing", "Nothing", "Mute", "Elsewhere", "Elsewhere axis", "untranslated", "unknown",
			"Hold " .. shift, enter })
		for _, key in ipairs(world.asked) do
			eq(key == "sg_actions.unknown" or key == "ax_actions.unknown", false, "an absent text is never fetched")
		end
	end)
end)

helpers.describe("identities", function()
	it("accept only the ids the catalogue offers", function(world)
		load_catalogue(world, small_catalogue(), CHORDS)
		for id, assignable in pairs({ none = true, mute = true, tabs = true, volume = true,
			only_elsewhere = true, cmd_option_a = true, cmd_z = false, elsewhere = false, [42] = false }) do
			eq(world.actions.is_assignable(id), assignable, tostring(id))
		end
		eq(world.actions.is_assignable(nil), false)
	end)

	it("list what the driver can run, sorted", function(world)
		load_catalogue(world, small_catalogue(), CHORDS)
		local ids = world.actions.registered_action_ids()
		for _, family in ipairs({ "sg", "ax" }) do
			local sorted, present = {}, {}
			for index, id in ipairs(ids[family]) do sorted[index], present[id] = id, true end
			table.sort(sorted)
			eq(ids[family], sorted)
			eq({ present.mute, present.cmd_a, present.volume, present.only_elsewhere },
				family == "sg" and { true, true } or { [3] = true })
		end
	end)

	it("resolve a Karabiner id without exposing the catalogue", function(world)
		local catalogue = small_catalogue()
		load_catalogue(world, catalogue, CHORDS)
		local aliases = world.actions.karabiner_aliases()
		eq(aliases, { cmd_tab = "app_previous" })
		aliases.cmd_tab = "changed"
		eq(world.actions.karabiner_aliases(), { cmd_tab = "app_previous" })
		catalogue.karabiner_aliases = nil
		eq(world.actions.karabiner_aliases(), {})
	end)

	it("know which axis can be repeated", function(world)
		load_catalogue(world, small_catalogue(), CHORDS)
		eq(world.actions.is_scalable("volume"), true)
		eq(world.actions.is_scalable("unknown"), nil)
	end)

	it("split a stored key only at an action that takes a value", function(world)
		load_catalogue(world, small_catalogue(), CHORDS)
		for key, expected in pairs({
			keyboard__primary_k__open_url = { "keyboard__primary_k", "open_url", n = 2 },
			__open_url = { "", "open_url", n = 2 },
			tap_3__mute = { n = 2 }, tap_3__unknown = { n = 2 }, open_url = { n = 2 },
			tap_3__open_url_twice = { n = 2 }, [42] = { n = 2 },
		}) do
			eq(table.pack(world.actions.split_action_parameter_key(key)), expected, tostring(key))
		end
		eq(world.actions.get_action_parameter_spec("open_url"), "url")
		eq(world.actions.get_action_parameter_spec("mute"), nil)
		eq(world.actions.get_action_parameter_spec("unknown"), nil)
	end)
end)
