--- tests/unit/keyboard/engine/watchers/test_capsword_events.lua

--- ==============================================================================
--- MODULE: CapsWord Shared Events Through the macOS Watcher
--- DESCRIPTION:
--- Replays the shared corpus of events through the real watcher: each one ends
--- CapsWord, or keeps it, as its checkbox says. Then what only macOS has: the
--- marked command of a tap-hold, the reserved keys and the driver's own chords.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.capsword_watcher_harness")

local TYPES = Harness.TYPES
local fresh_harness, activate, pointer, key = Harness.fresh, Harness.activate, Harness.pointer, Harness.key





-- ==============================================
-- ==============================================
-- ======= 1/ Shared Events, Real Watcher =======
-- ==============================================
-- ==============================================

-- macOS key codes and characters of the corpus' named keys. A silent key
-- carries a private-use character, as macOS gives an arrow U+F702.
local KEYS = {
	space = { 49, " " }, enter = { 36, "\r" }, tab = { 48, "\t" }, escape = { 53, "\27" },
	backspace = { 51, "\127" }, delete = { 117, "\239\156\168" }, insert = { 114, "\239\157\134" },
	up = { 126, "\239\156\128" }, down = { 125, "\239\156\129" }, left = { 123, "\239\156\130" },
	right = { 124, "\239\156\131" }, home = { 115, "\239\156\169" }, ["end"] = { 119, "\239\156\171" },
	page_up = { 116, "\239\156\172" }, page_down = { 121, "\239\156\173" },
	f1 = { 122, "\239\156\132" }, f12 = { 111, "\239\156\143" },
}
local POINTERS = { gesture = { TYPES.gesture }, pointer_motion = { TYPES.mouseMoved }, left_click = { TYPES.leftMouseDown },
	right_click = { TYPES.rightMouseDown }, middle_click = { TYPES.otherMouseDown, 2 }, other_buttons = { TYPES.otherMouseDown, 4 } }
local FLAG_OF = { shift = "shift", altgr = "alt", alt = "alt", ctrl = "ctrl", meta = "cmd" }

--- Quartz flags of the corpus' neutral modifiers.
local function flags_of(mods)
	local flags = {}
	for _, name in ipairs(mods) do flags[FLAG_OF[name]] = true end
	return flags
end

--- The corpus, and a harness holding the settings of one of its rows.
local function read_corpus()
	local file = assert(io.open(helpers.driver_root() .. "../_shared/tests/corpus/caps_word/auto_off_vectors.json", "rb"))
	local corpus = require("core.text.engine.json").decode(file:read("*a"))
	file:close()
	return corpus
end
local function harness_for(row)
	local overrides = { shipped = true, caps_word_idle_timeout_seconds = 0 }
	if row.terminators then overrides.caps_word_terminators = row.terminators end
	for _, kind in ipairs(row.on or {}) do overrides["caps_word_keys_" .. kind] = true end
	for _, kind in ipairs(row.off or {}) do overrides["caps_word_keys_" .. kind] = false end
	return fresh_harness(overrides)
end

helpers.describe("CapsWord shared events through the macOS watcher (capsword-events)", function()
	helpers.it("ends on each corpus event that does not continue the word, at once, and on no other", function()
		local corpus, replayed, skipped = read_corpus(), 0, {}
		for _, row in ipairs(corpus.events) do
			local h = harness_for(row)
			activate(h)
			if row.type == "text" then key(h, row.text)
			elseif row.type == "pointer" then pointer(h, POINTERS[row.kind][1], POINTERS[row.kind][2])
			elseif row.type == "key" and KEYS[row.key] then
				key(h, KEYS[row.key][2], { code = KEYS[row.key][1], flags = flags_of(row.mods) })
			elseif row.type == "chord" and row.mods[1] ~= "alt" then
				key(h, "c", { code = 8, flags = flags_of(row.mods) })
			else
				-- A tap's action arrives as the key it sends (the marker case below), a
				-- modifier alone is no key-down, Option chooses a character, and the
				-- menu key's code is a Karabiner signal.
				skipped[#skipped + 1] = row.name
				goto continue
			end
			replayed = replayed + 1
			helpers.assert_eq(h.active, not row.ends, row.name)
			if row.ends and row.type ~= "pointer" then
				helpers.assert_eq(h.capslock[#h.capslock], false, row.name .. ": Caps Lock goes off at once")
			end
			::continue::
		end
		helpers.assert_true(replayed >= 78, "the corpus must reach the watcher, replayed " .. replayed
			.. ", skipped: " .. table.concat(skipped, ", "))
	end)

	helpers.it("judges a tap-hold's marked command by its own box, and a deletion as one", function()
		local COMMAND = { ctrl = true, alt = true, cmd = true, shift = true }
		for _, case in ipairs({
			{ "copy", "c", 8, { cmd = true }, nil, true },
			{ "copy, tap-hold actions unchecked", "c", 8, { cmd = true }, "tap_action", false },
			{ "delete the word", "\127", 51, { alt = true }, nil, false },
		}) do
			local h = fresh_harness({ shipped = true, caps_word_idle_timeout_seconds = 0,
				[case[5] and "caps_word_keys_" .. case[5] or "caps_word_keys_deletion"] = false })
			activate(h)
			h.sentinels.claim_key(90, true, COMMAND)
			key(h, case[2], { code = case[3], flags = case[4] })
			helpers.assert_eq(h.active, not case[6], case[1])
		end
		-- The marker belongs to one key-down: the next chord is the hand's.
		local h = fresh_harness({ shipped = true, caps_word_keys_tap_action = false })
		activate(h)
		h.sentinels.claim_key(90, true, COMMAND)
		key(h, "c", { code = 8, flags = { cmd = true } })
		key(h, "c", { code = 8, flags = { cmd = true } })
		helpers.assert_eq(h.active, false, "the second Cmd+C is a shortcut")
	end)

	helpers.it("a window switch from a tap ends it; signals, repeats, dead keys and the driver's own paste do not", function()
		local h = fresh_harness({ shipped = true })
		activate(h)
		key(h, "", { code = 33 })
		key(h, "c", { code = 8, flags = { cmd = true }, autorepeat = true })
		key(h, "v", { code = 9, flags = { cmd = true }, owned = true })
		for _, code in ipairs({ 80, 90, 106, 110 }) do key(h, "\239\157\132", { code = code }) end
		helpers.assert_eq(h.active, true, "none of them is a key of the hand")
		key(h, "\239\157\132", { code = 64 })
		helpers.assert_eq(h.active, false, "F17 stands for the tap's window switch")
	end)
end)
