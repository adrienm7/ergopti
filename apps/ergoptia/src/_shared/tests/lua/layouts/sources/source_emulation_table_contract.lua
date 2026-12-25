--- _shared/tests/lua/layouts/sources/source_emulation_table_contract.lua

--- ==============================================================================
--- MODULE: Layout Source Emulation Table Contract
--- DESCRIPTION:
--- What the emulation table of a layout source becomes when a driver compiles
--- it, and which malformed tables are refused then, with the place at fault,
--- rather than on a key. The shared typing vectors replay whole tables
--- (source_emulation_contract.lua); here each record stands alone, so a check
--- that disappears is seen.
--- ==============================================================================

local M = {}

-- What the source compiler writes at the head of a table.
local FORMAT = require("layouts.engine.composer.source_emulation").FORMAT

--- A table with one native layer, after the given fields are set.
local function table_of(fields)
	local source = { format = FORMAT, version = 1, layout = "probe",
		layers = { { id = "base", native = true, selectors = { { required = {}, optional = {} } }, keys = {} } } }
	for field, value in pairs(fields or {}) do source[field] = value end
	return source
end

--- Checks that a table is refused with a message holding a text.
local function assert_refused(helpers, Engine, source, expected)
	local ok, err = pcall(Engine.compile, source)
	helpers.assert_eq(ok, false, expected .. " is refused")
	helpers.assert_contains(err, expected)
end

-- Two characters is the longest text a magic key of these tables types.
local MAGIC = { m = { rules = { { after = "a", types = "b" } }, fallback = "" } }
local DEAD = { acute = { terminator = "´", inputs = { e = { text = "é" } }, dead_inputs = {} } }

--- What one key of a layer does.
local function mapping_cases(helpers, Engine)
	--- Compiles one mapping of the A key.
	local function compiled(value)
		local source = table_of({ magic = MAGIC, magic_types_max = 2, dead_keys = DEAD })
		source.layers[1].keys.KeyA = value
		return Engine.compile(source).layers[1].keys.KeyA
	end

	helpers.it("keeps what each kind of key does", function()
		for _, value in ipairs({ { ["repeat"] = 1 }, { ["repeat"] = 2, text = "x" }, { magic = "m" }, { magic = "m", text = "x" },
			{ text = "a" }, { text = "" }, { text = "a", compose = "b" }, { key = "Tab", modifiers = { "shift", "alt" } },
			{ disabled = true }, { dead_key = "acute" } }) do
			helpers.assert_eq(compiled(value), value)
		end
		helpers.assert_eq(compiled({ key = "Tab" }), { key = "Tab", modifiers = {} })
	end)

	helpers.it("refuses a malformed key and names it", function()
		for _, value in ipairs({ 5, {}, { ["repeat"] = 0 }, { ["repeat"] = 3 }, { ["repeat"] = 1, text = "" }, { ["repeat"] = 1, text = 5 },
			{ magic = "none" }, { magic = "m", text = "" }, { magic = "m", text = 5 }, { text = 5 }, { text = "a", compose = 5 },
			{ key = 5 }, { disabled = "yes" }, { dead_key = "none" }, { dead_key = 5 } }) do
			local source = table_of({ magic = MAGIC, magic_types_max = 2, dead_keys = DEAD })
			source.layers[1].keys.KeyA = value
			assert_refused(helpers, Engine, source, "malformed mapping at layers.base.KeyA.")
		end
		local source = table_of({ magic = { MAGIC.m }, magic_types_max = 2 })
		source.layers[1].keys.KeyA = { magic = 1 }
		assert_refused(helpers, Engine, source, "malformed mapping at layers.base.KeyA.")
	end)

	helpers.it("keeps what a native key answers a dead key with, text or dead key alone", function()
		local source = table_of()
		-- The .keylayout's own dead key is named even when the table lacks it.
		source.layers[1].compose_keys = { KeyE = { text = "é", compose = "e" }, KeyD = { dead_key = "elsewhere" } }
		helpers.assert_eq(Engine.compile(source).layers[1].compose_keys,
			{ KeyE = { text = "é", compose = "e" }, KeyD = { dead_key = "elsewhere" } })
		for _, value in ipairs({ 5, { key = "Tab" }, { dead_key = 5 }, {} }) do
			source.layers[1].compose_keys = { KeyE = value }
			assert_refused(helpers, Engine, source, "malformed mapping at layers.base.compose_keys.KeyE.")
		end
		source.layers[1].compose_keys = "x"
		assert_refused(helpers, Engine, source, "malformed compose keys at layers.base.")
	end)
end

--- Magic keys: their tables and what they type.
local function magic_cases(helpers, Engine)
	--- A table with one magic table and its bound.
	local function with_magic(entry, longest)
		return table_of({ magic = { m = entry }, magic_types_max = longest })
	end

	helpers.it("keeps magic rules, counting the characters they type", function()
		local entry = { rules = { { after = "ab", types = "é🦆" }, { after = "c", types = "d" } }, fallback = "éé" }
		helpers.assert_eq(Engine.compile(with_magic(entry, 2)).magic, { m = entry })
		helpers.assert_eq(Engine.compile(with_magic({ rules = {}, fallback = "x" }, 1)).magic.m.fallback, "x")
		helpers.assert_eq(Engine.compile(table_of({ magic = {} })).magic, {}, "no magic key, no bound to declare")
	end)

	helpers.it("refuses magic keys without a whole positive bound", function()
		for _, longest in ipairs({ 0, -1, 1.5, "2", false }) do
			assert_refused(helpers, Engine, with_magic({ rules = {}, fallback = "" }, longest or nil), "without magic_types_max")
		end
		assert_refused(helpers, Engine, table_of({ magic = "x" }), "malformed magic keys")
	end)

	helpers.it("refuses a malformed magic table and names its rule", function()
		for _, entry in ipairs({ 5, { fallback = "" }, { rules = {} }, { rules = "x", fallback = "" }, { rules = {}, fallback = 5 } }) do
			assert_refused(helpers, Engine, with_magic(entry, 2), "malformed magic key at magic.m.")
		end
		assert_refused(helpers, Engine, with_magic({ rules = {}, fallback = "ééé" }, 2), "fallback longer than 2 characters at magic.m.")
		for _, rule in ipairs({ 5, { types = "b" }, { after = 5, types = "b" }, { after = "", types = "b" }, { after = "a" },
			{ after = "a", types = 5 }, { after = "a", types = "" }, { after = "a", types = "ééé" } }) do
			assert_refused(helpers, Engine, with_magic({ rules = { { after = "a", types = "b" }, rule }, fallback = "" }, 2),
				"malformed rule at magic.m.rules[2].")
		end
	end)

	helpers.it("types the character one or two places back, whole", function()
		for _, case in ipairs({ { 1, "ab", "b" }, { 2, "ab", "a" }, { 1, "a🦆", "🦆" }, { 2, "🦆é", "🦆" }, { 2, "🦆🦆", "🦆" },
			{ 1, "🦆éa", "a" }, { 1, "", "" }, { 2, "a", "" } }) do
			helpers.assert_eq(Engine.context_text({}, { ["repeat"] = case[1] }, case[2]), case[3], case[1] .. " back in " .. case[2])
		end
		helpers.assert_eq(Engine.context_text({}, { ["repeat"] = 2, text = "x" }, "a"), "x")
	end)

	helpers.it("types the rule with the longest context, else the key's text, else the fallback", function()
		local magic = { m = { fallback = "F", rules = { { after = "b", types = "1" }, { after = "ab", types = "2" },
			{ after = "ab", types = "3" }, { after = "b", types = "4" } } } }
		for _, case in ipairs({ { "xab", "2" }, { "xb", "1" }, { "ba", "F" }, { "", "F" } }) do
			helpers.assert_eq(Engine.context_text(magic, { magic = "m" }, case[1]), case[2], "after " .. case[1])
		end
		helpers.assert_eq(Engine.context_text(magic, { magic = "m", text = "own" }, "ba"), "own")
		helpers.assert_eq(Engine.context_text(magic, { magic = "m", text = "own" }, "b"), "1")
	end)
end

--- Dead keys.
local function dead_key_cases(helpers, Engine)
	helpers.it("keeps a dead key whose rules type a text, chain, or both", function()
		local dead_keys = { acute = { terminator = "´", inputs = { e = { text = "é" }, x = { next = "grave" } },
			dead_inputs = { acute = { text = "´", next = "acute" } } }, grave = { terminator = "", inputs = {}, dead_inputs = {} } }
		helpers.assert_eq(Engine.compile(table_of({ dead_keys = dead_keys })).dead_keys, dead_keys)
		helpers.assert_eq(Engine.compile(table_of()).dead_keys, {})
	end)

	helpers.it("refuses a malformed dead key and names the rule at fault", function()
		assert_refused(helpers, Engine, table_of({ dead_keys = 5 }), "malformed dead keys")
		for _, dead in ipairs({ 5, { inputs = {}, dead_inputs = {} }, { terminator = 5, inputs = {}, dead_inputs = {} } }) do
			assert_refused(helpers, Engine, table_of({ dead_keys = { acute = dead } }), "malformed dead key at dead_keys.acute.")
		end
		assert_refused(helpers, Engine, table_of({ dead_keys = { DEAD.acute } }), "malformed dead key at dead_keys.1.")
		assert_refused(helpers, Engine, table_of({ dead_keys = { acute = { terminator = "", dead_inputs = {} } } }),
			"malformed dead key at dead_keys.acute.inputs.")
		assert_refused(helpers, Engine, table_of({ dead_keys = { acute = { terminator = "", inputs = {} } } }),
			"malformed dead key at dead_keys.acute.dead_inputs.")
		for _, rule in ipairs({ 5, {}, { text = 5 }, { next = "none" }, { next = 5 }, { text = "x", next = "none" } }) do
			local acute = { terminator = "", inputs = { e = rule }, dead_inputs = {} }
			assert_refused(helpers, Engine, table_of({ dead_keys = { acute = acute } }), "malformed dead key at dead_keys.acute.inputs.e.")
		end
	end)
end

--- Custom modifiers, layers, shortcuts and remaps.
local function record_cases(helpers, Engine)
	helpers.it("compiles modifiers, layers, shortcuts and remaps into their lookups", function()
		local source = table_of({
			modifiers = { { id = "mod3", mode = "held", keys = { "CapsLock", "Backslash" } }, { id = "lock4", mode = "locked" } },
			shortcuts = { { key = "KeyJ", modifiers = { "alt_left" }, send_key = "ArrowLeft", send_modifiers = { "control" } } },
			remaps = { { key = "Insert", to = "Delete" }, { key = "Pause", to = "" } },
		})
		source.layers[2] = { id = "third", selectable = false, selectors = { { required = { "mod3", "kana" }, optional = { "caps_lock" } } },
			keys = { KeyA = { text = "a" } } }
		local model = Engine.compile(source)
		helpers.assert_eq(model.custom, { mod3 = "held", lock4 = "locked" })
		helpers.assert_eq(model.modifier_keys, { CapsLock = { id = "mod3", mode = "held" }, Backslash = { id = "mod3", mode = "held" } })
		helpers.assert_eq(model.shortcuts, source.shortcuts)
		helpers.assert_eq(model.remaps, { Insert = "Delete", Pause = "" })
		helpers.assert_eq(model.layers[1], { id = "base", native = true, selectable = true,
			selectors = { { required = {}, optional = {} } }, keys = {}, compose_keys = {} })
		helpers.assert_eq(model.layers[2], { id = "third", native = false, selectable = false,
			selectors = source.layers[2].selectors, keys = { KeyA = { text = "a" } }, compose_keys = {} })
		helpers.assert_eq(model.layer_by_id.third, model.layers[2])
		helpers.assert_eq({ Engine.holds_modifier_key(model, "CapsLock"), Engine.holds_modifier_key(model, "F1") }, { true, false })
	end)

	helpers.it("compiles a table that holds nothing", function()
		local model = Engine.compile({ format = FORMAT, version = 1 })
		helpers.assert_eq({ model.layers, model.shortcuts, model.tap_holds, model.remaps, model.custom }, { {}, {}, {}, {}, {} })
		helpers.assert_eq({ model.magic, model.dead_keys, model.modifier_keys }, { {}, {}, {} })
		assert_refused(helpers, Engine, "x", "not an " .. FORMAT .. " version 1 table")
		assert_refused(helpers, Engine, nil, "not an " .. FORMAT .. " version 1 table")
	end)

	helpers.it("knows both sides of the modifiers that have two, and no other", function()
		local function with_modifier(id)
			return table_of({ shortcuts = { { key = "KeyJ", modifiers = { id }, send_key = "Tab", send_modifiers = {} } } })
		end
		for _, id in ipairs({ "shift", "control", "alt", "alt_right", "meta", "caps_lock", "kana",
			"shift_left", "shift_right", "control_right", "alt_left", "meta_left" }) do
			helpers.assert_eq(Engine.compile(with_modifier(id)).shortcuts[1].modifiers, { id })
		end
		for _, id in ipairs({ "hyper", "caps_lock_left", "kana_right", "left", 5 }) do
			assert_refused(helpers, Engine, with_modifier(id), "unknown modifier '" .. id .. "' at shortcuts[1].")
		end
	end)

	helpers.it("refuses a malformed record and names it", function()
		local function layer(change)
			local source = table_of()
			change(source.layers[1])
			return source
		end
		local function shortcut(change)
			local entry = { key = "KeyJ", modifiers = {}, send_key = "Tab", send_modifiers = {} }
			change(entry)
			return table_of({ shortcuts = { entry } })
		end
		for _, case in ipairs({
			{ table_of({ modifiers = { { mode = "held" } } }), "malformed custom modifier" },
			{ table_of({ modifiers = { { id = "m" } } }), "malformed custom modifier" },
			{ table_of({ modifiers = { { id = "m", mode = "toggle" } } }), "malformed custom modifier" },
			{ table_of({ modifiers = { { id = "m", mode = "held", keys = { "F1" } }, { id = "n", mode = "held", keys = { "F1" } } } }),
				"share the key F1." },
			{ layer(function(l) l.id = nil end), "malformed layer" }, { layer(function(l) l.selectors = nil end), "malformed layer" },
			{ layer(function(l) l.keys = nil end), "malformed layer" },
			{ layer(function(l) l.selectors[1].required = nil end), "no modifier list at layers[1].selectors[1]." },
			{ layer(function(l) l.selectors[1].optional = { "hyper" } end), "'hyper' at layers[1].selectors[1]." },
			{ shortcut(function(s) s.key = nil end), "malformed shortcut at shortcuts[1]." },
			{ shortcut(function(s) s.send_key = nil end), "malformed shortcut at shortcuts[1]." },
			{ shortcut(function(s) s.send_modifiers = nil end), "no modifier list at shortcuts[1]." },
			{ table_of({ remaps = { { to = "Tab" } } }), "malformed remap" }, { table_of({ remaps = { { key = "Tab" } } }), "malformed remap" },
		}) do
			assert_refused(helpers, Engine, case[1], case[2])
		end
	end)
end

--- Tap-holds.
local function tap_hold_cases(helpers, Engine)
	--- A table with one tap-hold on the space bar, after a change.
	local function with_tap_hold(change, fields)
		local entry = { key = "Space", tap = { text = " " }, hold_modifier = "shift", threshold_ms = 200 }
		change(entry)
		local source = table_of(fields)
		source.tap_holds = { entry }
		return source
	end

	helpers.it("keeps a tap-hold holding a modifier or a layer", function()
		helpers.assert_eq(Engine.compile(with_tap_hold(function() end)).tap_holds,
			{ Space = { key = "Space", tap = { text = " " }, hold_modifier = "shift", threshold_ms = 200 } })
		local source = with_tap_hold(function(entry) entry.hold_modifier, entry.hold_layer = nil, "base" end)
		helpers.assert_eq(Engine.compile(source).tap_holds.Space.hold_layer, "base")
	end)

	helpers.it("refuses a malformed tap-hold and says what is wrong", function()
		local magic = { magic = MAGIC, magic_types_max = 2 }
		for _, case in ipairs({
			{ function(entry) entry.key = nil end, "malformed tap-hold at tap_holds[1] (no key)" },
			{ function(entry) entry.threshold_ms = nil end, "malformed tap-hold at tap_holds[1]" },
			{ function(entry) entry.hold_modifier = nil end, "needs one hold at tap_holds[1]." },
			{ function(entry) entry.hold_layer = "base" end, "needs one hold at tap_holds[1]." },
			{ function(entry) entry.hold_modifier, entry.hold_layer = nil, "none" end, "unknown layer 'none'." },
			{ function(entry) entry.hold_modifier = "hyper" end, "unknown modifier 'hyper'." },
			{ function(entry) entry.tap = nil end, "malformed mapping at tap_holds[1].tap." },
			-- A tap is typed at its release: nothing says what was typed before it.
			{ function(entry) entry.tap = { ["repeat"] = 1 } end, "malformed mapping at tap_holds[1].tap." },
			{ function(entry) entry.tap = { magic = "m" } end, "malformed mapping at tap_holds[1].tap." },
		}) do
			assert_refused(helpers, Engine, with_tap_hold(case[1], magic), case[2])
		end
		local _, err = pcall(Engine.compile, with_tap_hold(function(entry) entry.threshold_ms = 0 end))
		helpers.assert_true(not tostring(err):find("no key", 1, true), "a bad delay is not reported as a missing key")
	end)

	helpers.it("gives a key one role", function()
		local source = with_tap_hold(function() end)
		source.tap_holds[2] = source.tap_holds[1]
		assert_refused(helpers, Engine, source, "The key Space has two roles in the emulation table.")
		source = with_tap_hold(function() end, { modifiers = { { id = "m", mode = "held", keys = { "Space" } } } })
		assert_refused(helpers, Engine, source, "The key Space has two roles in the emulation table.")
	end)
end

--- Which tables need the engine, and which layer the held modifiers select.
local function use_cases(helpers, Engine)
	helpers.it("sees a record of any kind, and none in a bare native layout", function()
		helpers.assert_eq(Engine.has_records(Engine.compile(table_of())), false)
		helpers.assert_eq(Engine.has_records(Engine.compile(table_of({ modifiers = { { id = "m", mode = "held" } } }))), false,
			"a modifier on no key does nothing")
		local typed = table_of()
		typed.layers[2] = { id = "second", selectors = {}, keys = { KeyA = { text = "a" } } }
		for label, source in pairs({
			modifier = table_of({ modifiers = { { id = "m", mode = "held", keys = { "F1" } } } }),
			tap_hold = table_of({ tap_holds = { { key = "Space", tap = { text = " " }, hold_modifier = "shift", threshold_ms = 200 } } }),
			remap = table_of({ remaps = { { key = "Pause", to = "" } } }),
			shortcut = table_of({ shortcuts = { { key = "KeyJ", modifiers = {}, send_key = "Tab", send_modifiers = {} } } }),
			layer = typed,
		}) do
			helpers.assert_eq(Engine.has_records(Engine.compile(source)), true, label)
		end
	end)

	helpers.it("selects a layer by the modifiers it requires and allows", function()
		for _, case in ipairs({
			{ {}, {}, {}, true }, { { "shift" }, {}, {}, false }, { { "shift" }, {}, { "shift" }, true },
			{ {}, { "shift" }, {}, true }, { {}, { "shift" }, { "shift" }, true }, { {}, { "shift" }, { "alt" }, false },
			{ { "shift", "alt" }, {}, { "alt" }, false }, { { "shift", "alt" }, {}, { "alt", "shift" }, true },
			{ { "shift" }, {}, { "shift", "alt" }, false }, { { "shift_left" }, {}, { "shift_left" }, true },
			{ { "shift_left" }, {}, { "shift" }, true }, { { "control" }, {}, { "control_left" }, true },
			{ { "meta_right" }, {}, { "meta" }, true }, { { "meta_left" }, {}, { "meta_right" }, false },
			{ { "mod_left" }, {}, { "mod" }, false }, { { "mod_left" }, {}, { "mod_left" }, true },
		}) do
			helpers.assert_eq(Engine.selector_matches({ required = case[1], optional = case[2] }, case[3]), case[4],
				table.concat(case[1], "+") .. " (" .. table.concat(case[2], "+") .. ") for " .. table.concat(case[3], "+"))
		end
	end)

	helpers.it("starts a session on a compiled table alone", function()
		for _, model in ipairs({ "x", {}, { layers = 5 }, 5 }) do
			local ok, err = pcall(Engine.new_session, model)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "needs a compiled table")
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Engine = require("layouts.engine.composer.source_emulation")
	helpers.describe("layout source emulation table (shared contract)", function()
		mapping_cases(helpers, Engine)
		magic_cases(helpers, Engine)
		dead_key_cases(helpers, Engine)
		record_cases(helpers, Engine)
		tap_hold_cases(helpers, Engine)
		use_cases(helpers, Engine)
	end)
end

return M
