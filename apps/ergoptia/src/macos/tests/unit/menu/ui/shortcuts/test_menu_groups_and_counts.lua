--- tests/unit/menu/ui/shortcuts/test_menu_groups_and_counts.lua

--- ==============================================================================
--- MODULE: Shortcuts Submenu — Groups, Counts and Extensions
--- DESCRIPTION:
--- The windows, groups and counts shortcuts/ui/menu/shortcuts.lua declares:
--- key combinations, CapsWord, keep-awake, personal shortcuts, the shortcuts
--- an extension ships, and the named phase each stage is timed under.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.support.shortcuts.menu_desk")
local ConfigKeys = require("settings._generated.keys")

local COMMAND = ConfigKeys.COMMAND
local case, logged = Desk.case, Desk.logged

local function built(world)
	Desk.build(world)
	return Desk.root(world)
end

--- A remap facade with these chords and reads.
local function karabiner(world, options)
	local function combo(id, first, second, extra)
		local def = { id = id, from = { simultaneous = { { key_code = first }, { key_code = second } } } }
		for key, value in pairs(extra or {}) do def[key] = value end
		return def
	end
	world.ctx.karabiner = {
		MOD_COMBOS = { combo("a_b", "a", "b"), combo("b_a", "b", "a"), combo("c_d", "c", "d"),
			combo("hidden", "e", "f", { menu_hidden = true }), { id = "no_from" },
			{ id = "one_key", from = { simultaneous = { { key_code = "g" } } } },
			{ id = "second_only", from = { simultaneous = { [2] = { key_code = "h" } } } },
			{ id = "no_keys", from = {} } },
		NON_CANONICAL_COMBOS = { b_a = true },
		get_combo_tap_action = function(id) return (options.tap or {})[id] end,
		get_combo_hold_action = function(id) return (options.hold or {})[id] end,
		get_combo_combo_action = function(id) return (options.chord or {})[id] end,
		get_combo_symmetric = function() return options.symmetric end,
		get_key_combinations_enabled = function() return options.enabled end,
	}
	return world.ctx.karabiner
end

local function total(world) return built(world).ctx.state_getters.key_combinations_total() end

helpers.describe("the key combinations' title", function()
	case("counts the pairs with a tap, a hold or a chord", function(world)
		karabiner(world, { tap = { a_b = "x", hidden = "x", no_from = "x", one_key = "x" },
			hold = { b_a = "x" }, chord = { c_d = "x" } })
		helpers.assert_eq(total(world), 3)
		karabiner(world, { tap = { a_b = "none" }, hold = { c_d = 3 } })
		helpers.assert_eq(total(world), 0)
	end)

	case("shows the owning order's chord on the reverse pair under symmetry", function(world)
		karabiner(world, { chord = { a_b = "x" }, symmetric = true })
		helpers.assert_eq(total(world), 2)
		karabiner(world, { chord = { a_b = "x" } })
		helpers.assert_eq(total(world), 1)
		karabiner(world, { chord = { b_a = "x" }, symmetric = true })
		helpers.assert_eq(total(world), 0)
		local facade = karabiner(world, { chord = { b_a = "x" }, symmetric = true })
		facade.NON_CANONICAL_COMBOS = nil
		helpers.assert_eq(total(world), 1)
	end)

	case("counts nothing it cannot read", function(world)
		helpers.assert_eq(total(world), 0)
		local facade = karabiner(world, {})
		facade.get_combo_tap_action = nil
		facade.get_combo_hold_action = function() error("unreadable") end
		facade.get_combo_symmetric = nil
		helpers.assert_eq(total(world), 0)
		facade.MOD_COMBOS = nil
		helpers.assert_eq(total(world), 0)
	end)

	case("is ticked only when the remap says the combinations are on", function(world)
		local function ticked() return built(world).ctx.state_getters.key_combinations_enabled() end
		helpers.assert_eq(ticked(), false)
		karabiner(world, { enabled = true })
		helpers.assert_eq(ticked(), true)
		karabiner(world, { enabled = "yes" })
		helpers.assert_eq(ticked(), false)
		world.ctx.karabiner = {}
		helpers.assert_eq(ticked(), false)
	end)
end)

helpers.describe("the declared commands and groups", function()
	case("opens the windows and the personal file", function(world)
		world.ctx.commands = { other = "kept" }
		local opened = 0
		world.ctx.actions = { open_personal_shortcuts = function() opened = opened + 1; error("no editor") end }
		local commands = built(world).ctx.commands
		helpers.assert_eq(commands.other, "kept")
		helpers.assert_eq(commands[COMMAND.USER_WORKFLOWS_EDITOR](), "workflows opened")
		helpers.assert_eq(commands[COMMAND.SHORTCUT_SEQUENCES_OPEN](), "sequences opened")
		commands[COMMAND.EDIT_SHORTCUTS]()
		helpers.assert_eq(opened, 1)
		world.ctx.actions = nil
		built(world).ctx.commands[COMMAND.EDIT_SHORTCUTS]()
		helpers.assert_eq(world.ctx.commands, { other = "kept" }, "the menu's commands are not changed")
	end)

	case("restores and clears the whole scope through the menu's owner", function(world)
		local modes = {}
		world.ctx.apply_shortcuts_scope = function(mode) modes[#modes + 1] = mode; return true end
		local root = built(world)
		helpers.assert_true(root.ctx.state == world.state and root.ctx.updateMenu == world.ctx.updateMenu,
			"the submenu renders over the menu's own context")
		helpers.assert_eq(root.ctx.commands[COMMAND.SCOPE_RESTORE](), true)
		helpers.assert_eq(root.ctx.commands[COMMAND.SCOPE_CLEAR](), true)
		helpers.assert_eq(modes, { "recommended", "clear" })
		world.ctx.apply_shortcuts_scope = nil
		helpers.assert_eq(built(world).ctx.commands[COMMAND.SCOPE_CLEAR](), false)
	end)

	case("restores and clears the whole scope only on a confirmed answer", function(world)
		world.ctx.apply_shortcuts_scope = function() return "yes" end
		local commands = built(world).ctx.commands
		helpers.assert_eq(commands[COMMAND.SCOPE_RESTORE](), false)
		helpers.assert_eq(commands[COMMAND.SCOPE_CLEAR](), false)
	end)

	case("publishes its getters over the menu's own", function(world)
		world.ctx.state_getters = { other = function() return 1 end }
		local getters = built(world).ctx.state_getters
		helpers.assert_true(getters.other == world.ctx.state_getters.other)
		helpers.assert_eq(getters.shortcuts_enabled(), true)
		helpers.assert_eq(getters.shortcut_count_present(), true)
		helpers.assert_eq(getters.personal_shortcuts_total(), 6)
		helpers.assert_eq(getters.keep_awake_total(), 7)
		helpers.assert_eq(getters.caps_word_auto_off_total(), 4)
		world.state.shortcuts = nil
		helpers.assert_eq(built(world).ctx.state_getters.shortcuts_enabled(), false)
	end)

	case("hands each group to its owner", function(world)
		world.ctx.keep_awake_rows = function() return { "awake" } end
		local groups = built(world).groups
		helpers.assert_eq(groups.key_combinations(), { "combinations", world.ctx })
		helpers.assert_eq(groups.caps_word_auto_off(), { "caps", world.ctx })
		helpers.assert_eq(groups.keep_awake(), { "awake" })
		helpers.assert_eq(built(world).providers.shortcuts_accessibility(),
			{ { label = "shortcuts_menu/shortcuts_accessibility" } })
	end)

	case("draws no keep-awake menu without its rows, and says so", function(world)
		helpers.assert_nil(built(world).groups.keep_awake())
		helpers.assert_true(logged(world, "error", "ctx.keep_awake_rows is absent"))
	end)
end)

helpers.describe("the declared commands and groups (2)", function()
	case("draws one switch per personal part", function(world)
		world.personal = { { name = "mail", label = "Mail", checked = true } }
		built(world).groups.personal_shortcuts()
		local group = world.built.personal_shortcuts_group
		local rows = group.providers.personal_shortcut_parts()
		helpers.assert_eq({ rows[1].label, rows[1].checked }, { "Mail", true })
		helpers.assert_eq(rows[1].action(), "toggled mail")
		helpers.assert_true(group.ctx == world.ctx)
		helpers.assert_eq(group.category, "Shortcuts")
	end)

	case("says no part is registered when the file registered none", function(world)
		for _, parts in ipairs({ false, {} }) do
			world.personal = parts or nil
			built(world).groups.personal_shortcuts()
			helpers.assert_eq(world.built.personal_shortcuts_group.providers.personal_shortcut_parts(),
				{ { label = "personal_shortcuts_group/personal_shortcut_parts/none_registered" } })
		end
	end)
end)

helpers.describe("the declared commands and groups (2)", function()
	case("times each stage under its own phase, a raising one too", function(world)
		world.ctx.keep_awake_rows = function() return "first", "second" end
		local root = built(world)
		local first, second = root.groups.keep_awake()
		helpers.assert_eq({ first, second }, { "first", "second" })
		root.providers.tap_keys()
		world.ctx.keep_awake_rows = function() error("broken rows", 0) end
		local ok, err = pcall(root.groups.keep_awake)
		helpers.assert_eq({ ok, err }, { false, "broken rows" })
		helpers.assert_eq(world.phases, { { "menu_shortcuts.keep_awake", 100 },
			{ "menu_shortcuts.tap_keys", 100 }, { "menu_shortcuts.keep_awake", 100 } })
	end)
end)

--- Writes an extension folder holding this shortcuts/menu.lua.
local function extension(name, source)
	local uv = require("luv")
	local dir = assert(uv.fs_mkdtemp(assert(uv.os_tmpdir()) .. "/ergopti_ext_XXXXXX"))
	assert(uv.fs_mkdir(dir .. "/shortcuts", 448))
	if source then
		local handle = assert(io.open(dir .. "/shortcuts/menu.lua", "wb"))
		assert(handle:write(source))
		assert(handle:close())
	end
	return { id = name, name = name, dir = dir }
end

--- Runs a case with a file-system probe over the real files.
local function with_extensions(name, body)
	case(name, function(world)
		local fs = _G.hs.fs
		local previous = fs.attributes
		fs.attributes = function(path)
			local stat = require("luv").fs_stat(path)
			if not stat then return nil end
			return { mode = stat.type }
		end
		local ok, err = xpcall(body, debug.traceback, world)
		fs.attributes = previous
		if not ok then error(err, 0) end
	end)
end

local function extension_rows(world)
	return built(world).providers.extensions_shortcuts()
end

helpers.describe("the extensions' shortcuts", function()
	with_extensions("lists each extension's rows under a counted heading", function(world)
		world.ctx.extension_packs = {
			extension("first", [[add_item({ title = t("k") .. ext_name })
add_item("junk")
add_item({ title = tostring(type(hs)) .. tostring(_G.add_item == add_item) })]]),
			extension("absent", nil),
			extension("silent", "local x = 1"),
		}
		local rows = extension_rows(world)
		local last = rows[#rows]
		helpers.assert_eq(last.label, "first (2)")
		helpers.assert_eq(last.items, { { title = "T:kfirst" }, { title = "tabletrue" } })
		helpers.assert_eq(rows[1].separator, true)
		helpers.assert_eq(#rows, 3, "the boundary, its heading and one extension")
		helpers.assert_eq(#world.logged, 0)
	end)

	with_extensions("lists an extension holding a single shortcut", function(world)
		world.ctx.extension_packs = { extension("one", [[add_item({ title = "x" })]]) }
		local rows = extension_rows(world)
		helpers.assert_eq(rows[#rows].label, "one (1)")
	end)

	with_extensions("skips and names a file that fails to load or to run", function(world)
		world.ctx.extension_packs = { extension("broken", "this is not lua"),
			extension("raising", [[error("boom")]]) }
		helpers.assert_eq(extension_rows(world), {})
		helpers.assert_true(logged(world, "warn", "Could not load"))
		helpers.assert_true(logged(world, "warn", "Extension 'raising' menu.lua error"))
	end)

	with_extensions("draws nothing without a catalogue, its boundary or its rows", function(world)
		helpers.assert_eq(extension_rows(world), {})
		world.ctx.extension_packs = { extension("one", [[add_item({ title = "x" })]]) }
		world.missing_frame = "shortcut_extension_boundary"
		helpers.assert_eq(extension_rows(world), {})
		world.missing_frame = nil
		world.refuse.external_rows = true
		helpers.assert_eq(extension_rows(world), {})
	end)
end)
