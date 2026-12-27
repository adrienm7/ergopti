--- tests/unit/keyboard/engine/settings_document/test_config_save_refusals.lua

--- ==============================================================================
--- MODULE: Remap Settings A Save Refuses
--- DESCRIPTION:
--- Every refusal leaves tap_hold.toml and config.toml as they were, answers
--- false and says in the log which file and why. A call its caller got wrong
--- raises before any file is read.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.engine.settings_document.settings_world")

local META, TAP_HOLD, CONFIG = World.META, World.TAP_HOLD, World.CONFIG

--- A neutral state that says nothing about Karabiner.
local function state_of(world, changes)
	local state = world.config.build_default_state(World.KEYS, World.COMBOS)
	state.enabled = nil
	for field, value in pairs(changes or {}) do state[field] = value end
	return state
end

--- Saves, and checks that nothing was written and what the log says.
--- @param world table
--- @param state table
--- @param line string The one error line.
--- @param ... any The other arguments of the save.
local function refused(world, state, line, ...)
	local before = { world.files[TAP_HOLD], world.files[CONFIG] }
	helpers.assert_eq({ World.save(world, state, ...) }, { false })
	helpers.assert_eq({ world.files[TAP_HOLD], world.files[CONFIG] }, before)
	helpers.assert_eq(world.writes, {})
	helpers.assert_eq(World.said(world, "error"), { "error karabiner " .. line })
end

--- The line of a candidate the owner will not publish.
local function candidate(reason)
	return "User config candidate for '" .. TAP_HOLD .. "' refused: " .. reason .. "."
end

local NOT_ENCODED = candidate("the candidate could not be encoded as TOML")

local function call_cases()
	--- The message a save raises, without its place.
	local function raised(world, ...)
		local ok, err = pcall(World.save, world, state_of(world), ...)
		helpers.assert_eq(ok, false)
		return (tostring(err):gsub("^.-:%d+: ", ""))
	end

	helpers.it("raises on a source it cannot compare", function()
		World.with(META, nil, function(world)
			for _, source in ipairs({ "text", {}, { status = "ok" }, { status = "ok", content = 3 },
				{ status = "error", content = "" } }) do
				helpers.assert_eq(raised(world, nil, source), "invalid remap source precondition")
			end
			for _, source in ipairs({ { status = "absent" }, { status = "ok", content = META } }) do
				helpers.assert_eq(raised(world, true, source), "invalid remap source precondition")
			end
			helpers.assert_eq(world.writes, {})
		end)
	end)

	helpers.it("raises on an intent it cannot read", function()
		World.with(META, nil, function(world)
			local plain = "remap leaf intent must be a plain { leaves = ... } table"
			for _, case in ipairs({ { "all", plain }, { {}, plain }, { { leaves = "all" }, plain },
				{ setmetatable({ leaves = {} }, {}), plain },
				{ { leaves = {}, more = 1 }, "remap leaf intent has an unknown field" },
				{ { leaves = { [1] = true } }, "remap leaf intent names each leaf with true" },
				{ { leaves = { ["tap_holds.enabled"] = 1 } }, "remap leaf intent names each leaf with true" },
				{ { leaves = { ["karabiner.runtime"] = true } },
					"remap leaf intent names a leaf this owner does not write: karabiner.runtime" },
			}) do
				helpers.assert_eq(raised(world, nil, nil, case[1]), case[2])
			end
			helpers.assert_eq(raised(world, true, nil, { leaves = {} }), "a reset already owns every remap leaf")
			helpers.assert_eq(world.writes, {})
		end)
	end)

	helpers.it("admits every leaf a menu sets, and each key and combination", function()
		World.with(nil, nil, function(world)
			local leaves = {}
			for _, path in ipairs({ "tap_holds.enabled", "tap_holds.timeout_ms", "tap_holds.sticky_timeout_ms",
				"tap_holds.lone_modifier_tap_max_ms", "mod_combos.enabled", "mod_combos.simultaneous_threshold_ms",
				"mod_combos.symmetric", "category_enabled.key_combinations", "tap_holds.config.escape",
				"mod_combos.config.esc_tab" }) do leaves[path] = true end
			local owned = world.config.explicit_leaves({ leaves = leaves })
			helpers.assert_eq(owned, leaves)
			helpers.assert_true(owned ~= leaves, "the caller's table is not the owner's")
			helpers.assert_eq(world.config.explicit_leaves(nil), {})
		end)
	end)
end

local function file_cases()
	helpers.it("refuses beside a config.toml it cannot use", function()
		World.with(META, "= =", function(world)
			for _, unreadable in ipairs({ false, true }) do
				if unreadable then world.unreadable[CONFIG] = "error" end
				helpers.assert_eq({ World.save(world, state_of(world)) }, { false })
				helpers.assert_eq(world.writes, {})
				helpers.assert_eq(World.said(world, "error")[2], "error karabiner Refusing to save the remap settings: "
					.. "the config.toml beside '" .. TAP_HOLD .. "' is unsafe — settings NOT saved.")
			end
		end)
	end)

	helpers.it("refuses over a file it cannot read, or whose reading it cannot name", function()
		World.with(META, nil, function(world)
			world.unreadable[TAP_HOLD] = "error"
			refused(world, state_of(world), "Refusing to overwrite the unsafe user config at '" .. TAP_HOLD .. "' — settings NOT saved.")
			refused(world, state_of(world), "Refusing to repair unreadable user config at '" .. TAP_HOLD .. "'.", true)
			world.unreadable[TAP_HOLD] = "busy"
			refused(world, state_of(world), "Refusing to overwrite user config at '" .. TAP_HOLD .. "' after an unclassified read.")
			refused(world, state_of(world), "Refusing to repair unreadable user config at '" .. TAP_HOLD .. "'.", true)
		end)
	end)

	helpers.it("refuses over a file it cannot parse", function()
		World.with("= =", nil, function(world)
			refused(world, state_of(world), "Refusing to overwrite the unparseable user config at '" .. TAP_HOLD
				.. "' — settings NOT saved. Repair or delete the file, or use Tap-Holds › Restore recommended values, "
				.. "which backs it up and rewrites it.")
		end)
	end)

	helpers.it("refuses over a file a newer build saved", function()
		World.with("[_meta]\nschema_version = 9999\n", nil, function(world)
			refused(world, state_of(world), "Refusing to overwrite '" .. TAP_HOLD
				.. "': it was saved by a newer build or its version is unusable — settings NOT saved.")
			refused(world, state_of(world), NOT_ENCODED, true)
		end)
	end)

	local function changed(path) return "Refusing to overwrite '" .. path .. "': it changed after its backup — settings NOT saved." end

	helpers.it("refuses when tap_hold.toml is no longer the one backed up", function()
		World.with(META, nil, function(world)
			refused(world, state_of(world), changed(TAP_HOLD), nil, { status = "absent" })
			refused(world, state_of(world), changed(TAP_HOLD), nil, { status = "ok", content = META .. "\n" })
			world.files[TAP_HOLD] = nil
			refused(world, state_of(world), changed(TAP_HOLD), nil, { status = "ok", content = META })
		end)
	end)

	helpers.it("refuses when config.toml is no longer the one backed up", function()
		World.with(META, "[mod_combos]\n", function(world)
			local function expecting(config) return { status = "ok", content = META, config = config } end
			refused(world, state_of(world), changed(CONFIG), nil, expecting({ status = "absent" }))
			refused(world, state_of(world), changed(CONFIG), nil, expecting({ status = "ok", content = "" }))
			local same = { status = "ok", content = "[mod_combos]\n" }
			helpers.assert_eq((World.save(world, state_of(world), nil, expecting(same))), true)
			world.files = { [TAP_HOLD] = META }
			helpers.assert_eq((World.save(world, state_of(world), nil, expecting({ status = "absent", content = "" }))), true,
				"two absent files are the same, whatever the receipt carries")
		end)
	end)
end

local function value_cases()
	for name, case in pairs({
		["a switch that is not one"] = { { enabled = "yes" } },
		["a consent that is not one"] = { { close_other_instances = "yes" } },
		["a key without its actions"] = { { tap_hold_config = { escape = "copy" } } },
		["a key without a name"] = { { tap_hold_config = { { tap = "none", hold = "none" } } } },
		["a combination without its actions"] = { { mod_combos_config = { esc_tab = "copy" } } },
		["a negative one-shot timeout"] = { { sticky_timeout_ms = -1 }, "candidate has an invalid tap_holds.sticky_timeout_ms" },
		["a negative lone-tap window"] = { { lone_modifier_tap_max_ms = -1 },
			"candidate has an invalid tap_holds.lone_modifier_tap_max_ms" },
	}) do
		helpers.it("refuses " .. name, function()
			World.with(META, nil, function(world)
				local line = case[2] and candidate(case[2]) or NOT_ENCODED
				refused(world, state_of(world, case[1]), line)
				refused(world, state_of(world, case[1]), line, true)
			end)
		end)
	end

	helpers.it("refuses a binding it cannot name among those it can", function()
		World.with(META, nil, function(world)
			for _, field in ipairs({ "tap_hold_config", "mod_combos_config" }) do
				for _, bad in ipairs({ { 1, { tap = "none" } }, { "escape", "copy" } }) do
					-- The bound entry comes first: the bad one is met while writing.
					local id = field == "tap_hold_config" and "caps_lock" or "esc_tab"
					local entries = { { id, { tap = "copy" } }, bad }
					local config = setmetatable({}, { __pairs = function()
						local index = 0
						return function() index = index + 1 if entries[index] then return entries[index][1], entries[index][2] end end
					end })
					refused(world, state_of(world, { [field] = config }), NOT_ENCODED)
				end
			end
		end)
	end)

	helpers.it("refuses to write beside a [karabiner] that is not a table", function()
		for _, section in ipairs({ "3", '"on"', "[]", "[1]" }) do
			World.with("karabiner = " .. section .. "\n" .. META, nil, function(world)
				refused(world, state_of(world, { enabled = false }), NOT_ENCODED)
				refused(world, state_of(world, { close_other_instances = false }), NOT_ENCODED)
			end)
		end
	end)
end

local OWNED = "candidate has no explicit repair owner for "

local function repair_cases()
	for name, case in pairs({
		["tap_holds.timeout_ms"] = { tap = "[tap_hold]\ntime_activation_seconds = 0\n", field = "tap_hold_timeout_ms", value = 300 },
		["tap_holds.sticky_timeout_ms"] = { config = "[tap_holds]\nsticky_timeout_ms = -1\n", field = "sticky_timeout_ms", value = 9 },
		["tap_holds.lone_modifier_tap_max_ms"] = { config = "[tap_holds]\nlone_modifier_tap_max_ms = -1\n",
			field = "lone_modifier_tap_max_ms", value = 9 },
		["tap_holds.enabled"] = { config = "[tap_holds]\nenabled = 1\n", field = "tap_holds_enabled", value = true },
		["mod_combos.simultaneous_threshold_ms"] = { config = "[mod_combos]\nsimultaneous_threshold_ms = 1001\n",
			field = "simultaneous_threshold_ms", value = 60 },
		["mod_combos.symmetric"] = { config = "[mod_combos]\nsymmetric = 1\n", field = "combo_symmetric", value = true },
		["mod_combos.enabled"] = { config = "[mod_combos]\nenabled = 1\n", field = "mod_combos_enabled", value = false },
		["category_enabled.key_combinations"] = { config = "[category_enabled]\nkey_combinations = 1\n",
			field = "key_combinations_enabled", value = false },
		["tap_holds.config.escape"] = { tap = "[tap_hold.keys]\nescape = 3\n", field = "tap_hold_config",
			value = { escape = { tap = "copy" } } },
		["mod_combos.config.esc_tab"] = { config = "[mod_combos.config]\nescape_then_tab = 3\n", field = "mod_combos_config",
			value = { esc_tab = { combo = "copy" } } },
	}) do
		helpers.it("replaces an unusable " .. name .. " only for the setter that names it", function()
			World.with(META .. (case.tap or ""), case.config, function(world)
				local neutral = state_of(world)
				helpers.assert_eq((World.save(world, neutral)), true, "a neutral candidate keeps the value")
				helpers.assert_eq({ world.files[TAP_HOLD], world.files[CONFIG] }, { META .. (case.tap or ""), case.config })
				world.writes = {}
				World.said(world)
				refused(world, state_of(world, { [case.field] = case.value }), candidate(OWNED .. name))
				helpers.assert_eq((World.save(world, state_of(world, { [case.field] = case.value }), nil, nil,
					{ leaves = { [name] = true } })), true)
				local loaded = World.load(world)
				if type(case.value) == "table" then
					local id, slots = next(case.value)
					for slot, action in pairs(slots) do helpers.assert_eq(loaded[case.field][id][slot], action) end
				else
					helpers.assert_eq(loaded[case.field], case.value)
				end
			end)
		end)
	end
end

local function list_cases()
	helpers.it("keeps a list where a section belongs, unless the candidate changes that section", function()
		local tap_text, combo_text = "tap_hold = []\n" .. META, "mod_combos = []\n"
		local cases = {
			{ {}, nil }, { { tap_holds_enabled = true }, "tap_holds" }, { { tap_hold_timeout_ms = 300 }, "tap_holds" },
			{ { sticky_timeout_ms = 3 }, "tap_holds" }, { { lone_modifier_tap_max_ms = 3 }, "tap_holds" },
			{ { tap_hold_config = { escape = { tap = "copy" } } }, "tap_holds" },
			{ { tap_hold_config = { escape = { timeout_ms = 300 } } }, "tap_holds" },
			{ { tap_hold_config = { escape = { timeout_ms = "none" } } }, "tap_holds" },
			{ { mod_combos_enabled = true }, "mod_combos" }, { { simultaneous_threshold_ms = 3 }, "mod_combos" },
			{ { combo_symmetric = true }, "mod_combos" },
			{ { mod_combos_config = { esc_tab = { tap = "copy" } } }, "mod_combos" },
			{ { mod_combos_config = { esc_tab = { hold = "copy" } } }, "mod_combos" },
			{ { mod_combos_config = { esc_tab = { combo = "copy" } } }, "mod_combos" },
		}
		for _, case in ipairs(cases) do
			World.with(tap_text, combo_text, function(world)
				-- A candidate that says nothing of a setting leaves it as it is.
				for _, state in ipairs({ state_of(world, case[1]), case[1] }) do
					if case[2] then
						refused(world, state, candidate(OWNED .. case[2]))
					else
						helpers.assert_eq((World.save(world, state)), true)
						helpers.assert_eq({ world.files[TAP_HOLD], world.files[CONFIG] }, { tap_text, combo_text })
					end
				end
			end)
		end
	end)

	helpers.it("keeps a list where the bindings belong, unless the candidate binds something", function()
		local tap_text, combo_text = META .. "[tap_hold]\nkeys = []\n", "[mod_combos]\nconfig = []\n"
		World.with(tap_text, combo_text, function(world)
			helpers.assert_eq((World.save(world, state_of(world))), true)
			helpers.assert_eq({ world.files[TAP_HOLD], world.files[CONFIG] }, { tap_text, combo_text })
			local array = "a remap dictionary is not an array; the neutral state is used"
			helpers.assert_eq(World.said(world, "warn"), { World.outdated("tap_hold.keys", TAP_HOLD, array),
				World.outdated("mod_combos.config", CONFIG, array) })
			world.writes = {}
			refused(world, state_of(world, { tap_hold_config = { escape = { tap = "copy" } } }), candidate(OWNED .. "tap_holds.config"))
			refused(world, state_of(world, { tap_hold_config = { escape = "copy" } }), NOT_ENCODED)
			for _, slot in ipairs({ "tap", "hold", "combo" }) do
				refused(world, state_of(world, { mod_combos_config = { esc_tab = { [slot] = "copy" } } }),
					candidate(OWNED .. "mod_combos.config"))
			end
			refused(world, state_of(world, { mod_combos_config = { { tap = "none" } } }), NOT_ENCODED)
		end)
	end)
end

local function binding_cases()
	helpers.it("names each binding it keeps, and refuses each of its fields", function()
		local notes = { ["3"] = "a binding is a table of actions; the neutral one is used",
			["[]"] = "a remap dictionary is not an array; the neutral state is used" }
		for written, detail in pairs(notes) do
			World.with(META .. "[tap_hold.keys]\nescape = " .. written .. "\n",
				"[mod_combos.config]\nescape_then_tab = " .. written .. "\n", function(world)
				helpers.assert_eq((World.save(world, state_of(world))), true)
				helpers.assert_eq(World.said(world, "warn"), { World.outdated("tap_hold.keys.escape", TAP_HOLD, detail),
					World.outdated("mod_combos.config.escape_then_tab", CONFIG, detail) })
				world.writes = {}
				for _, slots in ipairs({ { tap = "copy" }, { hold = "copy" }, { timeout_ms = 300 }, { timeout_ms = "none" } }) do
					refused(world, state_of(world, { tap_hold_config = { escape = slots } }), candidate(OWNED .. "tap_holds.config.escape"))
				end
				for _, slot in ipairs({ "tap", "hold", "combo" }) do
					refused(world, state_of(world, { mod_combos_config = { esc_tab = { [slot] = "copy" } } }),
						candidate(OWNED .. "mod_combos.config.esc_tab"))
				end
				local edited = state_of(world, { tap_hold_config = { escape = { tap = "copy" } }, mod_combos_config = { esc_tab = { hold = "cut" } } })
				helpers.assert_eq((World.save(world, edited, nil, nil,
					{ leaves = { ["tap_holds.config.escape"] = true, ["mod_combos.config.esc_tab"] = true } })), true)
				local loaded = World.load(world)
				helpers.assert_eq({ loaded.tap_hold_config.escape, loaded.mod_combos_config.esc_tab },
					{ { tap = "copy", hold = "none" }, { tap = "none", hold = "cut", combo = "none" } })
			end)
		end
	end)

	helpers.it("keeps a combination written as one action until the user edits it", function()
		World.with(nil, "[mod_combos.config]\nescape_then_tab = \"copy\"\n", function(world)
			local state = World.load(world)
			World.said(world)
			refused(world, state, NOT_ENCODED)
			state.mod_combos_config.esc_tab.hold = "cut"
			helpers.assert_eq((World.save(world, state, nil, nil, { leaves = { ["mod_combos.config.esc_tab"] = true } })), true)
			helpers.assert_eq(World.load(world).mod_combos_config.esc_tab, { tap = "none", hold = "cut", combo = "none" })
		end)
	end)
end

helpers.describe("Remap settings save: calls refused (config-save-refusals)", call_cases)
helpers.describe("Remap settings save: files refused (config-save-refusals)", file_cases)
helpers.describe("Remap settings save: values refused (config-save-refusals)", value_cases)
helpers.describe("Remap settings save: repairs (config-save-refusals)", repair_cases)
helpers.describe("Remap settings save: values kept (config-save-refusals)", list_cases)
helpers.describe("Remap settings save: bindings kept (config-save-refusals)", binding_cases)
