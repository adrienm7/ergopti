--- _shared/tests/lua/settings_migration/migrate_chord_mutation_contract.lua

--- ==============================================================================
--- MODULE: Migration Chord Action Contract
--- DESCRIPTION:
--- When a recorded shortcut becomes a slot of the shortcut table: the physical
--- names a chord may be written with, the choices that keep the old record in
--- place, and the catalogue the driver loads before the migration runs.
--- ==============================================================================

local Engine = require("settings.engine.migration.migrate")
local Writer = require("core.text.engine.toml_codec.writer")

--- A context small enough to read: four modifiers, four keys, four groups.
local function context_of(changes)
	local context = {
		modifier_chords = {
			keys = { { id = "a" }, { id = "enter", chord_key = "return", macos_key = "kp_enter" }, { id = "comma", chord_key = "," },
				{ id = "e" } },
			platforms = { macos = {
				modifiers = { { id = "cmd", hammerspoon = "cmd" }, { id = "ctrl", hammerspoon = "ctrl" },
					{ id = "option", hammerspoon = "alt" }, { id = "shift", hammerspoon = "shift" } },
				shortcut_groups = { { prefix = "ctrl_shift_", modifiers = { "ctrl", "shift" } },
					{ prefix = "ctrl_", modifiers = { "ctrl" } }, { prefix = "option_", modifiers = { "option" } },
					{ prefix = "cmd_", modifiers = { "cmd" } } },
			} },
		},
		assignable_actions = { open_editor = true, none = true, copy = true, retired = false },
	}
	if changes then changes(context) end
	return context
end
local OP = { op = "move_chord_action", section = "old", key = "chord", to_section = "slots", action = "open_editor",
	conditional_key = "cmd_e", disabled_action = "none", platform = "macos" }

local function registry_of(op)
	return assert(Engine.validate_registry({ registry = { current_version = 2, unstamped_version = 1 },
		steps = { v1_to_v2 = { from = 1, to = 2, drivers = { "hs" }, reason = "Contract.", ops = { op or OP } } } }))
end

--- The three readings of a migrated file, asserting through the driver's helpers.
local function readers(helpers)
	--- The bytes after the step, without the stamp it always writes.
	local function migrated(source, context, op)
		local plan = Engine.plan("[_meta]\nschema_version = 1\n" .. source, registry_of(op), "hs", context or context_of())
		helpers.assert_eq(plan.detail, nil)
		helpers.assert_eq(plan.outcome, "migrated")
		local stamp = "[_meta]\nschema_version = 2\n"
		helpers.assert_eq(plan.candidate:sub(1, #stamp), stamp)
		return plan.candidate:sub(#stamp + 1)
	end
	local function keeps(source, context, op) helpers.assert_eq(migrated(source, context, op), source) end

	--- The [slots] an inline chord record gives.
	local function slots_of(chord)
		local plan = Engine.plan("[old]\nchord = " .. chord .. "\n", registry_of(), "hs", context_of())
		helpers.assert_eq(plan.outcome, "migrated")
		local plain = Engine.plain(plan.model)
		return plain.slots, plain.old
	end
	return migrated, keeps, slots_of
end

--- Moving a chord record to its slot.
local function chord_move_cases(helpers)
	local migrated, keeps, slots_of = readers(helpers)
	helpers.it("moves the record to its slot and disables the slot it leaves", function()
		helpers.assert_eq(migrated("[old]\nchord = { mods = [\"ctrl\"], key = \"a\" }\nx = 1\n"),
			"[old]\nx = 1\n\n[slots]\ncmd_e = \"none\"\nctrl_a = \"open_editor\"\n")
		helpers.assert_eq(migrated("[old]\nchord = { mods = [\"ctrl\"], key = \"a\" }\n[slots]\ny = 1\n"),
			"[slots]\ny = 1\ncmd_e = \"none\"\nctrl_a = \"open_editor\"\n")
	end)

	helpers.it("disables the slot alone when the shortcut was turned off", function()
		helpers.assert_eq(migrated("[old]\nchord = false\n"), "\n[slots]\ncmd_e = \"none\"\n")
	end)

	helpers.it("reads a chord written as its own table", function()
		helpers.assert_eq(migrated("[old]\nx = 1\n[old.chord]\nmods = [\"cmd\"]\nkey = \"a\"\n"),
			"[old]\nx = 1\n\n[slots]\ncmd_a = \"open_editor\"\ncmd_e = \"none\"\n")
		keeps("[old.chord]\nmods = [\"cmd\"]\nkey = \"a\"\n[old.chord.more]\nx = 1\n")
		keeps("[old.chord]\nmods = [\"cmd\"]\nkey = \"a\"\n[[old.chord.list]]\n")
		keeps("[old.chord]\nmods = [\"cmd\"]\nkey = \"a\"\n\"quoted\" = 1\n")
		helpers.assert_eq(migrated("[old.chord]\nmods = [\"cmd\"]\nkey = \"a\"\n[[old.chords]]\nx = 1\n"),
			"[[old.chords]]\nx = 1\n\n[slots]\ncmd_a = \"open_editor\"\ncmd_e = \"none\"\n")
	end)

	helpers.it("reads each physical name of a modifier and of a key, whatever its case", function()
		for chord, slot in pairs({
			["{ mods = [\"option\"], key = \"a\" }"] = "option_a",
			["{ mods = [\"alt\"], key = \"A\" }"] = "option_a",
			["{ mods = [\"ALT\"], key = \"enter\" }"] = "option_enter",
			["{ mods = [\"cmd\"], key = \"Return\" }"] = "cmd_enter",
			["{ mods = [\"cmd\"], key = \"kp_enter\" }"] = "cmd_enter",
			["{ mods = [\"cmd\"], key = \",\" }"] = "cmd_comma",
			["{ mods = [\"shift\", \"ctrl\"], key = \"a\" }"] = "ctrl_shift_a",
			["{ mods = [\"ctrl\"], key = \"e\" }"] = "ctrl_e",
		}) do
			helpers.assert_eq(slots_of(chord), { [slot] = "open_editor", cmd_e = "none" }, chord)
		end
	end)

	helpers.it("keeps a record no slot can carry", function()
		for _, chord in ipairs({
			"true", "5", "\"cmd+a\"", "[\"cmd\", \"a\"]", "{ key = \"a\" }", "{ mods = [\"cmd\"] }",
			"{ mods = \"cmd\", key = \"a\" }", "{ mods = { cmd = true }, key = \"a\" }", "{ mods = [\"cmd\"], key = 5 }",
			"{ mods = [\"cmd\"], key = \"a\", note = 1 }", "{ mods = [5], key = \"a\" }", "{ mods = [\"hyper\"], key = \"a\" }",
			"{ mods = [\"alt\", \"option\"], key = \"a\" }", "{ mods = [\"cmd\"], key = \"f13\" }",
			"{ mods = [\"cmd\", \"ctrl\"], key = \"a\" }", "{ mods = [\"shift\"], key = \"a\" }", "{ mods = [], key = \"a\" }",
		}) do
			local slots, old = slots_of(chord)
			helpers.assert_eq(slots, nil, chord)
			helpers.assert_true(old ~= nil and old.chord ~= nil, "the record stays: " .. chord)
		end
	end)
end

--- Records and choices that stay in place.
local function chord_kept_cases(helpers)
	local migrated, keeps = readers(helpers)
	helpers.it("keeps a record already on the slot it would disable", function()
		keeps("[old]\nchord = { mods = [\"cmd\"], key = \"e\" }\n")
	end)

	helpers.it("lets a choice the user already made win", function()
		helpers.assert_eq(migrated("[old]\nchord = { mods = [\"ctrl\"], key = \"a\" }\n[slots]\nctrl_a = \"copy\"\ncmd_e = \"copy\"\n"),
			"[slots]\nctrl_a = \"copy\"\ncmd_e = \"copy\"\n")
		helpers.assert_eq(migrated("[old]\nchord = { mods = [\"ctrl\"], key = \"a\" }\n[slots]\nctrl_a = \"copy\"\n"),
			"[slots]\nctrl_a = \"copy\"\ncmd_e = \"none\"\n")
	end)

	helpers.it("moves nothing when a destination holds what the build does not know", function()
		local chord = "[old]\nchord = { mods = [\"ctrl\"], key = \"a\" }\n"
		for _, slots in ipairs({ "[slots]\nctrl_a = \"future\"\n", "[slots]\ncmd_e = \"future\"\n", "[slots]\ncmd_e = \"retired\"\n",
			"[slots]\nctrl_a = 1\n", "[slots]\ncmd_e = true\n", "[slots.ctrl_a]\nx = 1\n", "[slots.cmd_e]\nx = 1\n" }) do
			keeps(chord .. slots)
		end
		keeps("[old]\nchord = false\n[slots]\ncmd_e = \"future\"\n")
	end)

	helpers.it("needs the catalogue and both actions before it touches a record", function()
		local function raises(changes, reason)
			local context = context_of(changes)
			if changes == nil then context = nil end
			local ok, detail = pcall(Engine.plan, "[old]\nchord = false\n", registry_of(), "hs", context)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(tostring(detail):sub(-#reason), reason)
			-- The place it names is the engine's, not the driver's call.
			local model = assert(Engine.model_from_source("[old]\nchord = false\n"))
			ok, detail = pcall(Engine.apply_steps, model, registry_of(), "hs", 1, context)
			helpers.assert_eq(ok, false)
			helpers.assert_true(detail:match("migrate%.lua:%d+: config_migrate: ") ~= nil, detail)
		end
		local missing = "config_migrate: missing chord action context"
		raises(nil, missing)
		for _, changes in ipairs({
			function(context) context.modifier_chords = nil end,
			function(context) context.modifier_chords.keys = nil end,
			function(context) context.modifier_chords.platforms = nil end,
			function(context) context.modifier_chords.platforms.macos = nil end,
			function(context) context.modifier_chords.platforms.macos.modifiers = nil end,
			function(context) context.modifier_chords.platforms.macos.shortcut_groups = nil end,
			function(context) context.assignable_actions = nil end,
		}) do raises(changes, missing) end
		local absent = "config_migrate: migration action is absent from the action catalogue"
		raises(function(context) context.assignable_actions.open_editor = nil end, absent)
		raises(function(context) context.assignable_actions.none = "yes" end, absent)
		-- A file without the record needs no catalogue.
		keeps("[old]\nx = 1\n", {})
		keeps("[other]\nchord = false\n", {})
	end)
end

--- What the driver loads before the migration runs.
local function catalogue_cases(helpers)
	local CATALOGUE = { sg_items = { { kind = "action", id = "none" }, { kind = "title", id = "label" } }, ax_items = { "copy" } }
	local JSON = '{"keys":[{"id":"a"}],"platforms":{"macos":{"modifiers":[{"id":"cmd"}],"shortcut_groups":[]}}}'
	local function load(content, status, catalogue)
		local asked = {}
		local context, detail = Engine.load_context("/r/chords.json", catalogue or CATALOGUE, { read_with_status = function(path)
			asked[#asked + 1] = path
			return content, status
		end })
		helpers.assert_eq(asked, { "/r/chords.json" })
		return context, detail
	end

	helpers.it("joins the modifier catalogue and the actions a slot may hold", function()
		local context, detail = load(JSON, "ok")
		helpers.assert_eq(detail, nil)
		helpers.assert_eq(context.modifier_chords.keys[1].id, "a")
		helpers.assert_eq(context.modifier_chords.platforms.macos.modifiers[1].id, "cmd")
		helpers.assert_eq(context.assignable_actions, { none = true, copy = true, cmd_a = true })
	end)

	helpers.it("needs a path", function()
		for _, path in ipairs({ "", 5 }) do
			local context, detail = Engine.load_context(path, CATALOGUE)
			helpers.assert_nil(context)
			helpers.assert_eq(detail, "no modifier catalogue path")
		end
	end)

	helpers.it("refuses a catalogue it cannot read", function()
		local unread = "the modifier catalogue could not be read"
		for _, status in ipairs({ "absent", "error" }) do
			local context, detail = load(nil, status)
			helpers.assert_nil(context)
			helpers.assert_eq(detail, unread)
		end
		local original = Writer.read_classified
		for _, reader in ipairs({ function() error("reader gone") end, function() return nil, "ok" end, function() return JSON, "error" end }) do
			Writer.read_classified = reader
			local ok, context, detail = pcall(Engine.load_context, "/r/chords.json", CATALOGUE)
			Writer.read_classified = original
			helpers.assert_eq(ok, true)
			helpers.assert_nil(context)
			helpers.assert_eq(detail, unread)
		end
	end)

	helpers.it("refuses a catalogue without its keys, modifiers or groups", function()
		for _, content in ipairs({ "{", "5", "[]", '{"keys":[{"id":"a"}]}', '{"keys":[{"id":"a"}],"platforms":5}',
			'{"keys":[{"id":"a"}],"platforms":{"macos":5}}',
			'{"platforms":{"macos":{"modifiers":[{"id":"cmd"}],"shortcut_groups":[]}}}',
			'{"keys":[{"id":"a"}],"platforms":{"macos":{"shortcut_groups":[]}}}',
			'{"keys":[{"id":"a"}],"platforms":{"macos":{"modifiers":[{"id":"cmd"}]}}}',
			'{"keys":[{"id":"a"}],"platforms":{"linux":{"modifiers":[{"id":"cmd"}],"shortcut_groups":[]}}}' }) do
			local context, detail = load(content, "ok")
			helpers.assert_nil(context, content)
			helpers.assert_eq(detail, "the modifier catalogue is invalid", content)
		end
	end)

	helpers.it("gives the reason of an unusable action catalogue", function()
		local context, detail = load(JSON, "ok", {})
		helpers.assert_nil(context)
		helpers.assert_true(detail:match("^the action catalogue is invalid: .*assignable: invalid action catalogue$") ~= nil, detail)
	end)

	helpers.it("reports a raise while it loads as a refusal", function()
		local name = "core.text.engine.json"
		local previous = package.loaded[name]
		package.loaded[name] = { decode_lossless = function() error("decoder gone", 0) end }
		local ok, context, detail = pcall(load, JSON, "ok")
		package.loaded[name] = previous
		helpers.assert_eq(ok, true)
		helpers.assert_nil(context)
		helpers.assert_eq(detail, "migration context acquisition raised: decoder gone")
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	helpers.describe("migration op: move_chord_action", function()
		chord_move_cases(helpers)
		chord_kept_cases(helpers)
	end)

	helpers.describe("migration context: the catalogue the driver loads", function()
		catalogue_cases(helpers)
	end)
end
