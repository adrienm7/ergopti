--- _shared/tests/lua/keyboard/tap_hold_translation_writing_contract.lua

--- ==============================================================================
--- MODULE: Shared Tap-Hold File Writing Contract
--- DESCRIPTION:
--- What tap_hold.engine.shared_file writes back after a macOS save: only the
--- leaves the save changed, what a reset removes, the config.toml rows and the
--- file path a warning names.
--- ==============================================================================

local SharedFile = require("tap_hold.engine.shared_file")
local Fixture = require("tests.lua.keyboard.tap_hold_translation_fixture")

local M = {}

local is_table = Fixture.is_table

--- A copy of a plain value.
local function copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, item in pairs(value) do out[key] = copy(item) end
	return out
end

--- The file after a save that turned the model `before` into `after`.
local function saved(document, before, after, with_config)
	SharedFile.apply_karabiner(document, before, after, Fixture.context(), is_table, with_config)
	return document
end

--- The model of one key.
local function model_of(key, entry)
	return { tap_holds = { config = { [key] = entry } } }
end

--- The file of one key.
local function file_of(key, entry, extra)
	local section = { keys = { [key] = entry } }
	for field, value in pairs(extra or {}) do section[field] = value end
	return { tap_hold = section }
end

local function leaf_cases(helpers)
	helpers.it("leaves the file alone when the save changes nothing", function()
		local before = model_of("caps_lock", { tap = "mac_copy", hold = "ctrl", timeout_ms = 200 })
		local document = file_of("caps_lock", { tap_action = "Copy", hold_modifier = "Ctrl + Shift",
			time_activation_seconds = 0.3, linux_only = 1 }, { inherit_defaults = false })
		local same_document = copy(document)
		helpers.assert_eq(saved(document, before, copy(before)), same_document)
	end)

	helpers.it("writes a changed tap and delay in the file's spelling", function()
		local document = saved(file_of("caps_lock", { tap_action = "enter", linux_only = 1 }),
			model_of("caps_lock", { tap = "enter", timeout_ms = 200 }),
			model_of("caps_lock", { tap = "mac_copy", timeout_ms = 350 }))
		helpers.assert_eq(document, file_of("caps_lock", { tap_action = "copy", time_activation_seconds = 0.35,
			linux_only = 1 }))
	end)

	helpers.it("switches a rebound key back on and leaves an untouched one off", function()
		local document = { tap_hold = { keys = { caps_lock = { enabled = false }, escape = { enabled = false } } } }
		saved(document, { tap_holds = { config = { escape = {} } } },
			{ tap_holds = { config = { caps_lock = { tap = "enter" }, escape = {} } } })
		helpers.assert_eq(document, { tap_hold = { keys = { caps_lock = { tap_action = "enter" },
			escape = { enabled = false } } } })
	end)
end

local function hold_writing_cases(helpers)
	helpers.it("rewrites the three hold fields as one, in the field the hold needs", function()
		local function after_hold(hold)
			return saved(file_of("caps_lock", { hold_modifier = "Ctrl", hold_layer = "old", hold_action = "old",
				tap_action = "enter" }), model_of("caps_lock", { tap = "enter", hold = "ctrl" }),
				model_of("caps_lock", { tap = "enter", hold = hold })).tap_hold.keys.caps_lock
		end
		helpers.assert_eq(after_hold("nav"), { tap_action = "enter", hold_layer = "nav" })
		helpers.assert_eq(after_hold("hyper"), { tap_action = "enter", hold_modifier = "shift+alt+cmd" })
		helpers.assert_eq(after_hold("mac_copy"), { tap_action = "enter", hold_action = "copy" })
		helpers.assert_eq(after_hold("none"), { tap_action = "enter" })
		helpers.assert_eq(after_hold(nil), { tap_action = "enter" })
		helpers.assert_eq(after_hold("ctrl_twin"), { tap_action = "enter", hold_modifier = "Ctrl",
			hold_layer = "old", hold_action = "old" }, "the same modifier is no change")
	end)

	helpers.it("writes a cleared tap or hold as nothing over the shipped keys", function()
		local before = model_of("caps_lock", { tap = "enter", hold = "ctrl" })
		for _, after in ipairs({ model_of("caps_lock", {}), model_of("caps_lock", { tap = "none", hold = "none" }) }) do
			local start = { tap_action = "enter", hold_modifier = "ctrl", hold_layer = "old", hold_action = "old" }
			helpers.assert_eq(saved(file_of("caps_lock", start, { inherit_defaults = true }), before, after),
				file_of("caps_lock", { tap_action = "none", hold_modifier = "" }, { inherit_defaults = true }))
		end
		helpers.assert_eq(saved(file_of("caps_lock", { tap_action = "enter", hold_modifier = "ctrl" },
			{ inherit_defaults = "yes" }), before, model_of("caps_lock", {})), { tap_hold = { inherit_defaults = "yes" } })
		helpers.assert_eq(saved(file_of("caps_lock", { tap_action = "enter", time_activation_seconds = 1 },
			{ inherit_defaults = true }), model_of("caps_lock", { tap = "enter", timeout_ms = 1000 }),
			model_of("caps_lock", { tap = "enter" })),
			file_of("caps_lock", { tap_action = "enter" }, { inherit_defaults = true }), "only a tap or hold is written empty")
	end)

	helpers.it("removes the hold of a key the model no longer has", function()
		helpers.assert_eq(saved(file_of("caps_lock", { hold_modifier = "ctrl" }), model_of("caps_lock", { hold = "ctrl" }),
			{ tap_holds = { config = {} } }), {})
	end)

	-- The changes of a save are ordered: a parent goes before its fields, and a
	-- cleared hold group before the hold written in it.
	helpers.it("orders the changes of many keys saved at once", function()
		local names = { "caps_lock", "left_command", "left_control", "escape" }
		local ids = { "caps_lock", "left_alt", "left_ctrl", "escape" }
		local broken, fixed, cleared = { config = {} }, { config = {} }, { config = {} }
		local scalars, repaired, emptied = {}, {}, {}
		for index, name in ipairs(names) do
			broken.config[name], scalars[ids[index]] = "scalar", "scalar"
			fixed.config[name] = { tap = "enter", hold = "ctrl", timeout_ms = 100, tap_action_2 = "enter" }
			repaired[ids[index]] = { tap_action = "enter", hold_modifier = "ctrl", time_activation_seconds = 0.1,
				tap_action_2 = "enter" }
			cleared.config[name] = {}
			emptied[ids[index]] = { tap_action = "none", hold_modifier = "" }
		end
		local document = { tap_hold = { inherit_defaults = true, keys = scalars } }
		saved(document, { tap_holds = broken }, { tap_holds = fixed })
		helpers.assert_eq(document.tap_hold.keys, repaired)
		saved(document, { tap_holds = fixed }, { tap_holds = cleared })
		helpers.assert_eq(document.tap_hold.keys, emptied)
	end)
end

local function carried_cases(helpers)
	helpers.it("writes over a value the model never read", function()
		local after = model_of("caps_lock", { tap = "enter" })
		helpers.assert_eq(saved({ tap_hold = "scalar" }, {}, after), file_of("caps_lock", { tap_action = "enter" }))
		helpers.assert_eq(saved({ tap_hold = { keys = 4 } }, {}, after), file_of("caps_lock", { tap_action = "enter" }))
	end)

	helpers.it("writes the tap-dance slots with the file's ids and holds", function()
		local before = model_of("caps_lock", { tap_action_2 = "enter", hold_after_taps_2 = "nav" })
		local after = model_of("caps_lock", { tap_action_2 = "mac_copy", tap_action_3 = "none",
			hold_after_taps_1 = "hyper", hold_after_taps_2 = "mac_copy" })
		local document = saved(file_of("caps_lock", { tap_action_2 = "enter", hold_after_taps_2 = "nav" }), before, after)
		helpers.assert_eq(document, file_of("caps_lock", { tap_action_2 = "copy",
			hold_after_taps_1 = "shift+alt+cmd", hold_after_taps_2 = "copy" }))
		helpers.assert_eq(saved(file_of("caps_lock", { tap_action_2 = "enter" }),
			model_of("caps_lock", { tap_action_2 = "enter" }), model_of("caps_lock", { tap_action_2 = "none" })), {})
	end)

	helpers.it("carries the fields no driver owns, at each level", function()
		local shared = { "kept" }
		local before = { tap_holds = { mine = shared, config = { caps_lock = { note = 1 } } } }
		local after = { tap_holds = { mine = "new", config = { caps_lock = { note = 2 } } } }
		helpers.assert_eq(saved({}, before, after),
			{ tap_hold = { mine = "new", keys = { caps_lock = { note = 2 } } } })
		local same_list = { tap_holds = { mine = shared, config = { caps_lock = { note = 1 } } } }
		helpers.assert_eq(saved({}, before, same_list), {}, "the same list by reference is unchanged")
	end)

	helpers.it("takes a change of number kind or of the sign of zero for a change", function()
		local function writes(old, new)
			local document = saved({}, { mod_combos = { simultaneous_threshold_ms = old } },
				{ mod_combos = { simultaneous_threshold_ms = new } }, true)
			return document.mod_combos ~= nil
		end
		-- Parsed, not written: one chunk folds the two zeroes into one constant.
		local plus, minus = tonumber("0.0"), tonumber("-0.0")
		helpers.assert_eq(writes(plus, minus), true)
		helpers.assert_eq(writes(minus, tonumber("-0.0")), false)
		helpers.assert_eq(writes(3, 3), false)
		helpers.assert_eq(writes(3, 4), true)
		if math.type then helpers.assert_eq(writes(0, 0.0), true) end
	end)
end

local function shape_cases(helpers)
	helpers.it("replaces a value of the wrong shape by the table that repairs it", function()
		local broken = model_of("caps_lock", "scalar")
		local fixed = model_of("caps_lock", { tap = "enter", hold = "ctrl" })
		helpers.assert_eq(saved(file_of("caps_lock", "scalar"), broken, fixed),
			file_of("caps_lock", { tap_action = "enter", hold_modifier = "ctrl" }))
		helpers.assert_eq(saved({ tap_hold = { keys = "scalar" } }, { tap_holds = { config = "scalar" } }, fixed),
			file_of("caps_lock", { tap_action = "enter", hold_modifier = "ctrl" }))
		helpers.assert_eq(saved({ tap_hold = "scalar" }, { tap_holds = "scalar" }, fixed),
			file_of("caps_lock", { tap_action = "enter", hold_modifier = "ctrl" }))
		helpers.assert_eq(saved({}, fixed, broken), file_of("caps_lock", "scalar"))
		helpers.assert_eq(saved({}, {}, { tap_holds = { config = "scalar" } }), { tap_hold = { keys = "scalar" } })
		helpers.assert_eq(saved({}, {}, { tap_holds = "scalar" }), { tap_hold = "scalar" })
	end)

	helpers.it("deletes a leaf without inventing its tables", function()
		local before = model_of("caps_lock", { tap = "enter" })
		helpers.assert_eq(saved({ other = 1 }, before, model_of("caps_lock", {})), { other = 1 })
		helpers.assert_eq(saved({ tap_hold = "scalar" }, before, model_of("caps_lock", {})), { tap_hold = "scalar" })
		helpers.assert_eq(saved({ tap_hold = { keys = { caps_lock = { tap_action = "enter" }, escape = {} } } },
			before, model_of("caps_lock", {})), { tap_hold = { keys = { escape = {} } } })
	end)

	helpers.it("writes the karabiner section only when the save changed it", function()
		local karabiner = { runtime = "a" }
		local document = { karabiner = { runtime = "file" } }
		saved(document, { karabiner = karabiner }, { karabiner = karabiner })
		helpers.assert_eq(document, { karabiner = { runtime = "file" } })
		local changed = { runtime = "b" }
		saved(document, { karabiner = karabiner }, { karabiner = changed })
		helpers.assert_true(document.karabiner == changed)
	end)

	helpers.it("refuses a key or combination macOS cannot place", function()
		for _, case in ipairs({
			{ model_of("ghost", { tap = "enter" }), "macOS tap-hold key 'ghost' has no catalogue id" },
			{ { mod_combos = { config = { ghost = {} } } }, "macOS key combination 'ghost' has no pair id" },
		}) do
			local ok, err = pcall(saved, {}, {}, case[1], true)
			helpers.assert_eq({ ok, err }, { false, case[2] })
		end
	end)
end

--- A model holding every config-owned leaf.
local function owned_model()
	return { category_enabled = { key_combinations = true },
		tap_holds = { enabled = true, sticky_timeout_ms = 5, lone_modifier_tap_max_ms = 6, timeout_ms = 100 },
		mod_combos = { enabled = false, simultaneous_threshold_ms = 40, symmetric = true, mine = 1,
			config = { caps_and_control = { combo = "mac_copy", tap = "enter", hold = "none", note = 2 },
				command_and_caps = "scalar" } } }
end

local function document_cases(helpers)
	helpers.it("keeps the config-owned leaves out of the file except at the import", function()
		helpers.assert_eq(SharedFile.new_file(owned_model(), Fixture.context(), is_table),
			{ tap_hold = { time_activation_seconds = 0.1 } })
		local model = owned_model()
		model.karabiner, model.extra = { runtime = "a" }, { kept = true }
		helpers.assert_eq(SharedFile.from_karabiner(model, Fixture.context(), is_table), {
			karabiner = { runtime = "a" }, extra = { kept = true },
			tap_hold = { enabled = true, sticky_timeout_ms = 5, lone_modifier_tap_max_ms = 6,
				time_activation_seconds = 0.1 },
			mod_combos = { enabled = false, simultaneous_threshold_ms = 40, symmetric = true, mine = 1,
				config = { caps_lock_then_left_ctrl = { combo = "copy", tap = "enter", note = 2 },
					left_alt_then_caps_lock = "scalar" } } })
		helpers.assert_eq(SharedFile.from_karabiner({ mod_combos = "x", tap_holds = { timeout_ms = "soon" } },
			Fixture.context(), is_table), { mod_combos = "x", tap_hold = { time_activation_seconds = "soon" } })
		helpers.assert_eq(SharedFile.from_karabiner({ mod_combos = { config = "x" } }, Fixture.context(), is_table),
			{ mod_combos = { config = "x" } })
	end)

	helpers.it("lists the config.toml rows a save changed, sorted", function()
		local rows = SharedFile.config_rows(owned_model(), {
			category_enabled = { key_combinations = false },
			tap_holds = { enabled = true, sticky_timeout_ms = 9 },
			mod_combos = { enabled = false, simultaneous_threshold_ms = 40, symmetric = true,
				config = { caps_and_control = { combo = "enter", hold = "mac_copy" }, command_and_caps = "scalar" } },
		}, Fixture.context(), is_table)
		local pair = "mod_combos.config.caps_lock_then_left_ctrl"
		helpers.assert_eq(rows, {
			{ section = "category_enabled", key = "key_combinations", value = false },
			{ section = pair, key = "combo", value = "enter" },
			{ section = pair, key = "hold", value = "copy" },
			{ section = pair, key = "tap", delete = true },
			{ section = "tap_holds", key = "lone_modifier_tap_max_ms", delete = true },
			{ section = "tap_holds", key = "sticky_timeout_ms", value = 9 },
		})
		helpers.assert_eq(SharedFile.config_rows(owned_model(), owned_model(), Fixture.context(), is_table), {})
		helpers.assert_eq(SharedFile.config_rows({ tap_holds = "x", mod_combos = "y", category_enabled = "z" },
			{ mod_combos = { config = "x" } }, Fixture.context(), is_table), {})
		helpers.assert_eq(SharedFile.config_rows({}, { mod_combos = { config = { command_and_caps = "s" } } },
			Fixture.context(), is_table), { { section = "mod_combos.config", key = "left_alt_then_caps_lock", value = "s" } })
		local ok, err = pcall(SharedFile.config_rows, {}, { mod_combos = { config = { ghost = {} } } },
			Fixture.context(), is_table)
		helpers.assert_eq({ ok, err }, { false, "macOS key combination 'ghost' has no pair id" })
	end)
end

--- A file holding everything a reset meets.
local function full_file()
	return { karabiner = {}, other = 1,
		tap_hold = { inherit_defaults = true, enabled = true, sticky_timeout_ms = 1, lone_modifier_tap_max_ms = 2,
			time_activation_seconds = 3, keys = { caps_lock = {}, left_command = {}, left_alt = {}, alt_gr = { x = 1 },
				ghost = {} } },
		mod_combos = { enabled = true, simultaneous_threshold_ms = 1, symmetric = true, mine = 2,
			config = { caps_lock_then_left_ctrl = {}, tab_then_alt_gr = {}, ghost_then_tab = {}, tab_then_ghost = {},
				nonsense = {} } } }
end

local function reset_cases(helpers)
	local function reset(document)
		SharedFile.drop_karabiner_owned(document, Fixture.context(), is_table)
		return document
	end

	helpers.it("removes what macOS owns and what no driver has, keeping the rest", function()
		helpers.assert_eq(reset(full_file()), { other = 1,
			tap_hold = { inherit_defaults = true, keys = { alt_gr = { x = 1 } } },
			mod_combos = { mine = 2, config = { tab_then_alt_gr = {} } } })
	end)

	helpers.it("leaves no empty section behind", function()
		helpers.assert_eq(reset({ tap_hold = { keys = { caps_lock = {} } },
			mod_combos = { config = { caps_lock_then_left_ctrl = {} } } }), {})
		helpers.assert_eq(reset({ tap_hold = { enabled = true, keys = "x" }, mod_combos = { config = "x" } }), {})
		helpers.assert_eq(reset({ tap_hold = "x", mod_combos = { "a" } }), {})
		helpers.assert_eq(reset({ other = 1 }), { other = 1 })
	end)

	helpers.it("sorts the config.toml rows by section, then key", function()
		local rows = SharedFile.config_rows({}, { mod_combos = { simultaneous_threshold_ms = 30, symmetric = false,
			config = { caps_and_control = { tap = "enter" } } } }, Fixture.context(), is_table)
		helpers.assert_eq(rows, {
			{ section = "mod_combos", key = "simultaneous_threshold_ms", value = 30 },
			{ section = "mod_combos", key = "symmetric", value = false },
			{ section = "mod_combos.config.caps_lock_then_left_ctrl", key = "tap", value = "enter" },
		})
	end)

	helpers.it("names the leaf of the file a model path stands for", function()
		local function file_path(path) return SharedFile.file_segments(path, Fixture.context()) end
		helpers.assert_eq(file_path({ "tap_holds", "config", "left_control", "hold" }),
			{ "tap_hold", "keys", "left_ctrl", "hold_modifier" })
		helpers.assert_eq(file_path({ "tap_holds", "config", "ghost", "tap" }), { "tap_hold", "keys", "ghost", "tap_action" })
		helpers.assert_eq(file_path({ "tap_holds", "config", "caps_lock", "timeout_ms" }),
			{ "tap_hold", "keys", "caps_lock", "time_activation_seconds" })
		helpers.assert_eq(file_path({ "tap_holds", "config", "caps_lock", "note" }),
			{ "tap_hold", "keys", "caps_lock", "note" })
		helpers.assert_eq(file_path({ "tap_holds", "config" }), { "tap_hold", "keys" })
		helpers.assert_eq(file_path({ "tap_holds", "config", "left_control" }), { "tap_hold", "keys", "left_ctrl" })
		helpers.assert_eq(file_path({ "mod_combos", "config", "caps_and_control" }),
			{ "mod_combos", "config", "caps_lock_then_left_ctrl" })
		helpers.assert_eq(file_path({ "tap_holds", "timeout_ms" }), { "tap_hold", "time_activation_seconds" })
		helpers.assert_eq(file_path({ "tap_holds", "enabled" }), { "tap_hold", "enabled" })
		helpers.assert_eq(file_path({ "mod_combos", "config", "caps_and_control", "tap" }),
			{ "mod_combos", "config", "caps_lock_then_left_ctrl", "tap" })
		helpers.assert_eq(file_path({ "mod_combos", "config", "ghost" }), { "mod_combos", "config", "ghost" })
		helpers.assert_eq(file_path({ "mod_combos", "config" }), { "mod_combos", "config" })
		helpers.assert_eq(file_path({ "mod_combos", "enabled", "caps_and_control" }),
			{ "mod_combos", "enabled", "caps_and_control" })
		helpers.assert_eq(file_path({ "karabiner", "config", "caps_and_control" }),
			{ "karabiner", "config", "caps_and_control" })
	end)
end

--- Registers the contract in a driver suite.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("tap-hold file translation: writing (tap-hold-translation-writing)", function()
		leaf_cases(helpers)
		hold_writing_cases(helpers)
		carried_cases(helpers)
		shape_cases(helpers)
		document_cases(helpers)
		reset_cases(helpers)
	end)
end

return M
