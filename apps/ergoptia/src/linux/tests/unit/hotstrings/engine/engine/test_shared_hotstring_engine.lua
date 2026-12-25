--- apps/ergoptia/src/linux/tests/unit/hotstrings/engine/engine/test_shared_hotstring_engine.lua

--- ==============================================================================
--- MODULE: Shared Hotstring Engine — Unit Tests (Linux)
--- DESCRIPTION:
--- Validates that the shared hotstring engine at _shared/hotstrings/engine/matcher/
--- is accessible from the Linux driver and that its core matching algorithm
--- behaves correctly — providing a smoke test that the path resolution in the
--- engine.lua thin re-export works end-to-end.
---
--- The full cross-driver corpus tests live in:
---   tests/meta/architecture/test_port_adapter_presence.lua
--- This file focuses on functional correctness of the shared engine.
--- ==============================================================================

local helpers = require("tests.helpers")




-- =========================================
-- =========================================
-- ======= 1/ Engine Bootstrap =============
-- =========================================
-- =========================================

--- Resolves the path to _shared/ from this test file's location.
--- @return string|nil Absolute or relative path to _shared/, or nil on failure.
local function shared_lua_path()
	local this = debug.getinfo(1, "S").source:gsub("^@", "")
	-- Navigate: this file → tests/ → linux/ → _shared/
	local linux_root = this:match("^(.*[/\\])tests[/\\]")
	if not linux_root then return nil end
	return linux_root .. "../../_shared"
end

-- Bootstrap: inject _shared/ into package.path before requiring the engine.
local _shared = shared_lua_path()
if _shared then
	local entry = _shared .. "/?.lua"
	if not package.path:find(entry, 1, true) then
		package.path = entry .. ";" .. package.path
	end
end

local engine_mod = require("hotstrings.engine.matcher")
local DelayRules = require("hotstrings.engine.matcher.delay_rules")




-- =========================================
-- =========================================
-- ======= 2/ Suffix Matching ==============
-- =========================================
-- =========================================

helpers.describe("shared hotstring engine — suffix matching", function()
	helpers.it("basic trigger is matched at end of buffer", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, trigger = "btw", replacement = "by the way" } })
		local result
		for _, ch in ipairs({"b", "t", "w"}) do
			result = e:on_char(ch)
		end
		helpers.assert_true(result ~= nil, "should match 'btw'")
		helpers.assert_eq("btw",        result.trigger,     "trigger")
		helpers.assert_eq("by the way", result.replacement, "replacement")
	end)


	helpers.it("a NON auto_expand trigger does not fire on its own last char", function()
		-- The `*` flag under its other name. An entry that does not opt in waits for
		-- a terminator: "ya" must not fire in the middle of "yaourt". macOS did NOT
		-- honour this until 2026-08-03 — it had no gate at any of its three levels —
		-- and nothing caught it because all 29 shared corpus vectors carry
		-- auto_expand = true. This driver gates it at init.lua:361
		-- (mapping.auto_expand == want_auto); the check was read there, and this
		-- drives it, which is a different quality of evidence.
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = false, trigger = "ya", replacement = "y a-t-il" } })
		local result
		for _, ch in ipairs({"y", "a"}) do
			result = e:on_char(ch)
		end
		helpers.assert_true(result == nil,
			"a non auto_expand entry fired the moment its own last character was typed — "
			.. "the AutoHotkey * flag ignored, so the user's word is rewritten as they type it")
	end)

	helpers.it("the same trigger WITH auto_expand does fire there", function()
		-- The contrast, so the case above cannot pass through an engine that simply
		-- never matches anything.
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, trigger = "ya", replacement = "y a-t-il" } })
		local result
		for _, ch in ipairs({"y", "a"}) do
			result = e:on_char(ch)
		end
		helpers.assert_true(result ~= nil, "the positive control must fire")
	end)
	helpers.it("no match when trigger is not at buffer tail", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, trigger = "btw", replacement = "by the way" } })
		local result
		for _, ch in ipairs({"b", "t", "w", "x"}) do
			result = e:on_char(ch)
		end
		helpers.assert_true(result == nil, "should not match after extra char")
	end)

	helpers.it("longer trigger wins over shorter (longest-match-first)", function()
		local e = engine_mod.new()
		e:load_mappings({
			{ auto_expand = true, trigger = "btw",  replacement = "short" },
			{ auto_expand = true, trigger = "btww", replacement = "long"  },
		})
		local result
		for _, ch in ipairs({"b", "t", "w", "w"}) do
			result = e:on_char(ch)
		end
		helpers.assert_true(result ~= nil, "should match")
		helpers.assert_eq("btww", result.trigger, "longer trigger must win")
	end)
end)




-- =========================================
-- =========================================
-- ======= 3/ Word Boundary ================
-- =========================================
-- =========================================

helpers.describe("shared hotstring engine — word boundary", function()
	helpers.it("is_word trigger blocked mid-word", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, trigger = "the", replacement = "X", is_word = true } })
		local result
		for _, ch in ipairs({"o", "t", "h", "e"}) do
			result = e:on_char(ch)
		end
		helpers.assert_true(result == nil, "should not match mid-word")
	end)

	helpers.it("is_word trigger matches after space", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, trigger = "the", replacement = "X", is_word = true } })
		local result
		for _, ch in ipairs({" ", "t", "h", "e"}) do
			result = e:on_char(ch)
		end
		helpers.assert_true(result ~= nil, "should match after space")
	end)
end)




-- =========================================
-- =========================================
-- ======= 4/ Backspace Count ==============
-- =========================================
-- =========================================

helpers.describe("shared hotstring engine — backspace count", function()
	helpers.it("backspace_count = tlen without terminator", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, trigger = "btw", replacement = "by the way" } })
		local result
		for _, ch in ipairs({"b", "t", "w"}) do
			result = e:on_char(ch, { terminator_consumed = false })
		end
		helpers.assert_true(result ~= nil, "match required")
		helpers.assert_eq(3, result.backspace_count, "tlen = 3")
	end)

	helpers.it("backspace_count = tlen when the consumed terminator ends an auto trigger", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, trigger = "btw", replacement = "by the way" } })
		-- The consumed flag rides on the trigger's own last character here:
		-- there is no terminator beyond the trigger, so nothing beyond it
		-- may be erased. (The end-char path, where a separate terminator
		-- follows the trigger, is what adds one — see the corpus vector
		-- backspace_count_with_consumed_terminator.)
		e:on_char("b")
		e:on_char("t")
		local result = e:on_char("w", { is_terminator = true, terminator_consumed = true })
		helpers.assert_true(result ~= nil, "match required")
		helpers.assert_eq(result.backspace_count, 3,
			"tlen = 3: a consumed flag on the auto path erases the trigger, not a neighbour")
		helpers.assert_eq(result.consume_terminator, true,
			"consumption is still reported so the injector replays nothing")
		helpers.assert_nil(result.terminator,
			"no carrier exists to replay on the auto path")
	end)

	helpers.it("carries a non-consumed terminator through expansion state (lnx-001)", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = false, trigger = "teh", replacement = "the" } })
		e:on_char("t")
		e:on_char("e")
		e:on_char("h")
		local result = e:on_char(" ", {
			is_terminator = true,
			terminator_consumed = false,
		})

		helpers.assert_not_nil(result, "the non-auto mapping must fire on Space")
		helpers.assert_eq(result.backspace_count, 4,
			"the visible terminator still has to be erased before replacement")
		helpers.assert_eq(result.consume_terminator, false,
			"catalogue consume=false must survive the engine boundary")
		helpers.assert_eq(result.terminator, " ",
			"the injector needs the exact carrier to replay after the replacement")
		e:apply_expansion(result)
		helpers.assert_eq(e:current_buffer(), "the ",
			"the logical buffer must match the text left in the application")
	end)
end)




-- =========================================
-- =========================================
-- ======= 5/ Case Sensitivity =============
-- =========================================
-- =========================================

helpers.describe("shared hotstring engine — case sensitivity", function()
	helpers.it("default is case-insensitive", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, trigger = "btw", replacement = "by the way" } })
		local result
		for _, ch in ipairs({"B", "T", "W"}) do
			result = e:on_char(ch)
		end
		helpers.assert_true(result ~= nil, "uppercase input should match lowercase trigger")
	end)

	--- Types `text` into a fresh engine holding exactly `mapping`.
	--- @param mapping table One mapping table.
	--- @param text string The characters to type, one codepoint per byte-safe char.
	--- @return table|nil The last on_char result.
	local function type_into(mapping, text)
		local e = engine_mod.new()
		e:load_mappings({ mapping })
		local result
		for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
			result = e:on_char(ch)
		end
		return result
	end

	helpers.it("matches Unicode case pairs outside French (hotstring-unicode-fold)", function()
		for _, pair in ipairs({ {"á", "Á"}, {"σ", "Σ"} }) do
			local result = type_into({ auto_expand = true, trigger = pair[1], replacement = "ok" }, pair[2])
			helpers.assert_true(result ~= nil, "uppercase input should match " .. pair[1])
		end
	end)

	helpers.it("matches a different-width Unicode case pair (hotstring-width-fold)", function()
		local result = type_into({ auto_expand = true, trigger = "k", replacement = "output",
			is_case_sensitive = true }, "K")
		helpers.assert_true(result ~= nil, "Kelvin sign must fold to k")
		helpers.assert_eq("output", result.replacement)
	end)

	helpers.it("matches Unicode simple-fold equivalents including final sigma", function()
		for _, pair in ipairs({ { "σ", "ς" }, { "ς", "Σ" }, { "ß", "ẞ" }, { "s", "ſ" } }) do
			local result = type_into({ auto_expand = true, trigger = pair[1], replacement = "output",
				is_case_sensitive = true }, pair[2])
			helpers.assert_true(result ~= nil, "simple-fold equivalent must match")
			helpers.assert_eq(result.replacement, "output")
		end
	end)


	helpers.it("keeps strict matching and case conformance distinct from simple folding", function()
		local strict = type_into({ auto_expand = true, trigger = "σ", replacement = "output",
			is_case_sensitive = true, is_case_sensitive_strict = true }, "ς")
		helpers.assert_true(strict == nil)
		local conform = type_into({ auto_expand = true, trigger = "σ", replacement = "output" }, "ς")
		helpers.assert_true(conform == nil)
		local full = type_into({ auto_expand = true, trigger = "ß", replacement = "output",
			is_case_sensitive = true }, "ss")
		helpers.assert_true(full == nil)
	end)

	-- The two schema flags are orthogonal, and reading them as one thing is the
	-- bug these three tests exist to prevent. `is_case_sensitive` selects the
	-- REGISTRATION shape (literal, no cased family); `is_case_sensitive_strict`
	-- selects the COMPARISON (no folding). Only the second rejects a wrong case.

	helpers.it("is_case_sensitive_strict rejects wrong case", function()
		local r = type_into({ auto_expand = true, trigger = "BTW", replacement = "by the way",
			is_case_sensitive = true, is_case_sensitive_strict = true }, "btw")
		helpers.assert_true(r == nil, "strict must reject a casing other than the one written")
	end)

	helpers.it("is_case_sensitive_strict accepts the exact case", function()
		local r = type_into({ auto_expand = true, trigger = "BTW", replacement = "by the way",
			is_case_sensitive = true, is_case_sensitive_strict = true }, "BTW")
		helpers.assert_true(r ~= nil and r.replacement == "by the way", "exact case must match")
	end)

	helpers.it("is_case_sensitive without strict still folds, and emits verbatim", function()
		-- The 592-entry shape: `"adn" = { output = "ADN", is_case_sensitive = true }`.
		-- The literal registration exists so the cased family does not generate
		-- "Adn" → "Adn"; the entry still has to fire whatever casing was typed, and
		-- its output is emitted exactly as written. Folding this flag into "compare
		-- exactly" made typing "Adn" do nothing at all.
		local r = type_into({ auto_expand = true, trigger = "adn", replacement = "ADN",
			is_case_sensitive = true }, "Adn")
		helpers.assert_true(r ~= nil, "a literal-registered entry must still fold case when matching")
		helpers.assert_eq("ADN", r.replacement,
			"a literal-registered entry emits its replacement verbatim — never conformed")
	end)
end)





-- =========================================
-- =========================================
-- ======= 6/ Case Conformance =============
-- =========================================
-- =========================================

-- An entry that declares neither case flag gets the cased family: lower, Title
-- and UPPER all fire and the replacement takes the casing that was typed. That
-- is what Windows registers through CreateCaseSensitiveHotstrings and what macOS
-- calls its conform fast path. Linux emitted the stored lowercase for all three,
-- so typing "ABIM " corrected to "abîm" instead of "ABÎM" on 1 100 entries.

helpers.describe("shared hotstring engine — case conformance", function()
	local function conform_result(text)
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, trigger = "abim", replacement = "abîm" } })
		local r
		for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
			r = e:on_char(ch)
		end
		return r
	end

	helpers.it("lowercase input yields the replacement as stored", function()
		local r = conform_result("abim")
		helpers.assert_true(r ~= nil, "the lowercase form must fire")
		helpers.assert_eq("abîm", r.replacement, "lowercase input must not be re-cased")
	end)

	helpers.it("Title-cased input yields a Title-cased replacement", function()
		local r = conform_result("Abim")
		helpers.assert_true(r ~= nil, "the Title form must fire")
		helpers.assert_eq("Abîm", r.replacement, "Title input must produce a Title replacement")
	end)

	helpers.it("UPPERCASE input yields an UPPERCASE replacement, accents included", function()
		local r = conform_result("ABIM")
		helpers.assert_true(r ~= nil, "the UPPER form must fire")
		-- "î" → "Î" comes from the shared accent table, not string.upper, which is
		-- ASCII-only and would have left the accented letter lowercase.
		helpers.assert_eq("ABÎM", r.replacement, "UPPER input must produce an UPPER replacement")
	end)

	helpers.it("a mixed casing fires nothing", function()
		-- No variant is registered for "aBiM", so the entry must not fire at all.
		-- Firing it would have to invent an output casing, and every choice is
		-- wrong; both other drivers decline for the same reason.
		helpers.assert_true(conform_result("aBiM") == nil, "mixed casing must not fire")
	end)
end)




-- =========================================
-- =========================================
-- ======= 7/ Reset ========================
-- =========================================
-- =========================================

helpers.describe("shared hotstring engine — buffer reset", function()
	helpers.it("reset clears buffer so trigger no longer matches", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, trigger = "btw", replacement = "by the way" } })
		e:on_char("b")
		e:on_char("t")
		e:reset()
		local result = e:on_char("w")
		helpers.assert_true(result == nil, "after reset, partial buffer is cleared — no match")
	end)
end)





-- ==================================================
-- ==================================================
-- ======= 9/ final_result and chaining =============
-- ==================================================
-- ==================================================

-- Linux reset the buffer after every expansion, so nothing could ever chain and
-- final_result was unobservable — while Windows and macOS both keep the expanded
-- text and let a later keystroke complete a further trigger. apply_expansion is
-- what closes that; reset() stays for the final case.

--- Feeds a string, applying each expansion the way the driver does.
--- @return table|nil last result, table engine
local function _fr_drive(mappings, text)
	local e = engine_mod.new()
	e:load_mappings(mappings)
	local last
	for ch in text:gmatch(".") do
		local r = e:on_char(ch, {})
		if r then
			last = r
			if r.final_result then e:reset() else e:apply_expansion(r) end
		end
	end
	return last, e
end

helpers.describe("shared hotstring engine — final_result governs chaining", function()
	helpers.it("a non-final expansion stays in the buffer and can chain", function()
		local _, e = _fr_drive({
			{ trigger = "sig", replacement = "JD", auto_expand = true, final_result = false },
		}, "sig")
		helpers.assert_eq("JD", e:current_buffer(),
			"the replacement must remain in the buffer — resetting here is what stopped Linux chaining")
	end)

	helpers.it("the chained trigger fires on the next keystroke", function()
		-- "JDx" carries is_case_sensitive because it is mixed case: an entry that
		-- opts into the cased family registers lower / Title / UPPER only, so a
		-- mixed casing matches no variant and fires on no driver. The literal
		-- registration is what an acronym trigger needs, and it is what the real
		-- corpus uses for exactly this shape.
		local last = _fr_drive({
			{ trigger = "sig", replacement = "JD",       auto_expand = true, final_result = false },
			{ trigger = "JDx", replacement = "John Doe", auto_expand = true, final_result = false,
			  is_case_sensitive = true },
		}, "sigx")
		helpers.assert_true(last ~= nil and last.replacement == "John Doe",
			"the second trigger must complete off the first expansion's output")
	end)

	helpers.it("final_result clears the buffer so nothing chains", function()
		local last, e = _fr_drive({
			{ trigger = "sig", replacement = "JD",       auto_expand = true, final_result = true },
			-- Same literal registration as the chaining case above, so that this test
			-- fails only when final_result stops suppressing the chain — not because
			-- a mixed-case trigger could never have matched in the first place.
			{ trigger = "JDx", replacement = "John Doe", auto_expand = true, is_case_sensitive = true },
		}, "sigx")
		helpers.assert_eq("x", e:current_buffer(), "only the post-expansion keystroke may remain")
		helpers.assert_true(last ~= nil and last.replacement == "JD",
			"the chained trigger must NOT fire when the first expansion is final")
	end)

	helpers.it("a second trigger that EXTENDS the first replacement erases all of it", function()
		-- ab → abcd, then abcde → abcdefgh. Distinct from the sig/JDx case above:
		-- there the second trigger was a fresh word, here it CONTAINS the whole
		-- first replacement, so the second expansion has to erase five characters —
		-- four of which the user never typed, they came out of the first expansion.
		-- A buffer holding only what was physically pressed would compute a
		-- backspace count of 1 and leave "abcd" glued in front of "abcdefgh".
		local last, e = _fr_drive({
			{ trigger = "ab",    replacement = "abcd",     auto_expand = true, final_result = false },
			{ trigger = "abcde", replacement = "abcdefgh", auto_expand = true, final_result = false },
		}, "abe")
		helpers.assert_true(last ~= nil and last.replacement == "abcdefgh",
			"the extended trigger must complete off the first expansion's output")
		helpers.assert_eq(5, last.backspace_count,
			"all five characters of 'abcde' must be erased, not just the one that was typed")
		helpers.assert_eq("abcdefgh", e:current_buffer(),
			"and the buffer must hold the second replacement alone, not both concatenated")
	end)

	helpers.it("apply_expansion never re-enters matching", function()
		-- A replacement containing its own trigger would loop if apply_expansion
		-- re-ran the matcher. Chaining is deferred to the next real keystroke
		-- precisely so this cannot happen.
		local _, e = _fr_drive({
			{ trigger = "ab", replacement = "xaby", auto_expand = true, final_result = false },
		}, "ab")
		helpers.assert_eq("xaby", e:current_buffer(),
			"one expansion only — a self-containing replacement must not recurse")
	end)

	helpers.it("at, att and attention chain through three magic keys", function()
		local star = "\u{2605}"
		local sign = "\u{26A0}\u{FE0F}"
		local e = engine_mod.new()
		e:load_mappings({
			{ trigger = "at" .. star, replacement = "att", auto_expand = true, final_result = false },
			{ trigger = "att" .. star, replacement = "attention", auto_expand = true, final_result = false },
			{ trigger = "attention" .. star, replacement = sign, auto_expand = true, final_result = false },
		})
		local fired = 0
		for ch in ("at" .. star .. star .. star):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
			local r = e:on_char(ch, {})
			if r then
				fired = fired + 1
				e:apply_expansion(r)
			end
		end
		helpers.assert_eq(3, fired, "each of the three magic keys must complete the next trigger")
		helpers.assert_eq(sign, e:current_buffer(), "the chain must end on the sign")
	end)
end)





-- ======================================================
-- ======================================================
-- ======= 10/ French typographic ":" and ";" ===========
-- ======================================================
-- ======================================================

-- The Ergopti layer emits ":" and ";" as NNBSP+":" / NNBSP+";", so the no-break
-- space lands between the trigger and the terminator. Windows strips it in
-- hotstring_match.ahk and macOS in expander.lua; Linux did neither, so a trigger
-- followed by a typographic colon never fired there.

local _NNBSP = string.char(0xE2, 0x80, 0xAF)  -- U+202F narrow no-break space
local _NBSP  = string.char(0xC2, 0xA0)        -- U+00A0 no-break space

--- Feeds an explicit list of characters, marking " ", ":" and ";" as terminators.
--- @param chars table Array of single-character strings.
local function _typo_play(mappings, chars)
	local e = engine_mod.new()
	e:load_mappings(mappings)
	for _, ch in ipairs(chars) do
		local r = e:on_char(ch, { is_terminator = (ch == " " or ch == ":" or ch == ";") })
		if r then return r end
	end
	return nil
end

--- Splits an ASCII word into single characters, then appends the given tail.
local function _chars(word, ...)
	local out = {}
	for i = 1, #word do out[#out + 1] = word:sub(i, i) end
	for _, extra in ipairs({ ... }) do out[#out + 1] = extra end
	return out
end

helpers.describe("shared hotstring engine — typographic ':' and ';'", function()
	local AFAIK = { trigger = "afaik", replacement = "as far as I know", auto_expand = false }

	helpers.it("a trigger followed by NNBSP + ':' fires", function()
		helpers.assert_true(_typo_play({ AFAIK }, _chars("afaik", _NNBSP, ":")) ~= nil,
			"the narrow no-break space must be looked past, not treated as text")
	end)

	helpers.it("the stripped space is counted as replaced", function()
		local r = _typo_play({ AFAIK }, _chars("afaik", _NNBSP, ":"))
		-- 5 trigger + 1 terminator + 1 nbsp: all three sit between the trigger's
		-- start and the caret, so all three are replaced.
		helpers.assert_eq(7, r and r.backspace_count,
			"backspace_count must cover the trigger, the terminator AND the stripped space")
	end)

	helpers.it("the full no-break space works too", function()
		helpers.assert_true(_typo_play({ AFAIK }, _chars("afaik", _NBSP, ";")) ~= nil,
			"U+00A0 must behave like U+202F")
	end)

	helpers.it("a BARE ':' ends a hotstring (hcd-2-bare-colon)", function()
		-- Maintainer decision HCD-2 (2026-11-21): the space is tolerated, not
		-- required, as macOS has done since 2026-11-04.
		local r = _typo_play({ AFAIK }, _chars("afaik", ":"))
		helpers.assert_true(r ~= nil, "a colon with no no-break space before it must fire the end-char path")
		helpers.assert_eq(6, r and r.backspace_count, "the trigger and the colon are replaced, nothing before")
	end)

	helpers.it("an auto trigger ending in ':' is untouched by the rule", function()
		-- The rule belongs to the end-char path only; Windows leaves its star path
		-- alone, and a trigger whose own last codepoint is ":" must still fire.
		local r = _typo_play({ { trigger = "todo:", replacement = "TODO:", auto_expand = true } },
			_chars("todo", ":"))
		helpers.assert_true(r ~= nil and r.replacement == "TODO:",
			"a star trigger ending in ':' must fire on its own last character")
	end)
end)




--- The shared end-character vectors (HCD-2), replayed through the engine.
local function _end_character_vectors()
	local this = debug.getinfo(1, "S").source:gsub("^@", "")
	local linux_root = this:match("^(.*[/\\])tests[/\\]")
	local handle = assert(io.open(linux_root .. "../_shared/tests/corpus/hotstrings/end_character_vectors.json", "r"))
	local raw = handle:read("*a")
	handle:close()
	return require("core.text.engine.json").decode(raw).vectors
end

helpers.describe("shared hotstring engine — end-character corpus (hcd-2-bare-colon)", function()
	for _, vector in ipairs(_end_character_vectors()) do
		helpers.it(vector.id .. " (hcd-2-bare-colon)", function()
			local mappings = {}
			for _, m in ipairs(vector.mappings) do
				mappings[#mappings + 1] = { trigger = m.trigger, replacement = m.replacement,
					auto_expand = m.auto_expand == true }
			end
			local e = engine_mod.new()
			e:load_mappings(mappings)
			local result
			for index, ch in ipairs(vector.typed) do
				result = e:on_char(ch, { is_terminator = (ch == " " or ch == ":" or ch == ";") })
				if index < #vector.typed then
					helpers.assert_nil(result, "only the last character may fire")
				end
			end
			if vector.expected.fires then
				helpers.assert_not_nil(result, "the last character must fire")
				helpers.assert_eq(vector.expected.replacement, result.replacement, "replacement")
				helpers.assert_eq(vector.expected.backspace_count, result.backspace_count, "replaced codepoints")
			else
				helpers.assert_nil(result, "nothing may fire")
			end
		end)
	end
end)




--- The shared expired-winner vectors (HCD-1), replayed through the engine and
--- the daemon's gate: the engine reports its winner alone, so an expired one
--- leaves nothing for a lower rule to fire.
local function _expired_winner_vectors()
	local this = debug.getinfo(1, "S").source:gsub("^@", "")
	local linux_root = this:match("^(.*[/\\])tests[/\\]")
	local handle = assert(io.open(linux_root .. "../_shared/tests/corpus/hotstrings/expired_winner_vectors.json", "r"))
	local raw = handle:read("*a")
	handle:close()
	return require("core.text.engine.json").decode(raw).vectors
end

helpers.describe("shared hotstring engine — expired-winner corpus (hcd-1-expired-winner)", function()
	for _, vector in ipairs(_expired_winner_vectors()) do
		helpers.it(vector.id .. " (hcd-1-expired-winner)", function()
			local mappings, delays = {}, {}
			for _, m in ipairs(vector.mappings) do
				mappings[#mappings + 1] = { trigger = m.trigger, replacement = m.replacement,
					auto_expand = m.auto_expand == true, is_case_sensitive = true,
					is_case_sensitive_strict = true }
				delays[m.trigger] = m.delay_s
			end
			local e = engine_mod.new()
			e:load_mappings(mappings)
			local result
			for index, key in ipairs(vector.typed) do
				result = e:on_char(key.char, { typed_at_ms = key.down_ms, is_terminator = key.char == " " })
				if index < #vector.typed then helpers.assert_nil(result, "only the expander may complete") end
			end
			helpers.assert_not_nil(result, "the typed text completes a winner")
			helpers.assert_eq(vector.expected.winner, result.trigger, "the engine reports its winner")
			local allowed = require("hotstrings.engine.expansion_delay").allows(
				result, delays[result.trigger], 0, false, false, nil)
			local expected_fires = type(vector.expected.fires) == "string" and vector.expected.fires or nil
			helpers.assert_eq(expected_fires ~= nil, allowed == true, "whether the winner fires")
		end)
	end
end)




-- ==========================================================
-- ==========================================================
-- ======= 6/ The Start-Of-Buffer Word Boundary =============
-- ==========================================================
-- ==========================================================

--- The rolling window's cap, mirrored from the engine so the eviction case can
--- be constructed at all. Not read from the module because it is a local there,
--- and a wrong value here fails loudly (the eviction simply never happens and
--- the negative case starts passing for the wrong reason) rather than silently.
local BUFFER_MAX_CHARS = 256

--- Feeds a string one codepoint at a time and returns the last on_char result.
--- @param engine table
--- @param s string ASCII only.
--- @return table|nil
local function _feed(engine, s)
	local r
	for i = 1, #s do r = engine:on_char(s:sub(i, i)) end
	return r
end

helpers.describe("shared hotstring engine — the buffer's own start", function()

	-- WHY THIS EXISTS. `is_word` asks whether a word boundary precedes the trigger.
	-- When the trigger fills the whole buffer there is nothing to look at, and the
	-- three drivers answered differently: macOS and AutoHotkey each carry a flag
	-- saying whether the buffer's start is known to abut a terminator, and this
	-- engine had no such flag — it skipped the check outright and allowed the match.
	-- So a trigger occupying the entire buffer fired here and was refused on the
	-- other two. The flag now exists here as well; these two cases are its halves.

	helpers.it("an is_word trigger filling a FRESH buffer fires", function()
		local engine = engine_mod.new()
		engine:load_mappings({ { trigger = "the", replacement = "THE", is_word = true,
			auto_expand = true, is_case_sensitive = true, is_case_sensitive_strict = true } })
		helpers.assert_true(_feed(engine, "the") ~= nil,
			"a fresh buffer starts where the user started typing, which is a boundary")
	end)

	helpers.it("the same trigger is refused once the rolling window has evicted", function()
		local engine = engine_mod.new()
		-- A trigger exactly as long as the window, so that after one eviction the
		-- trigger fills the buffer and the boundary question has nowhere to look.
		local trigger = string.rep("a", BUFFER_MAX_CHARS)
		engine:load_mappings({ { trigger = trigger, replacement = "X", is_word = true,
			auto_expand = true, is_case_sensitive = true, is_case_sensitive_strict = true } })

		-- One character more than the window: the first is evicted, so the buffer
		-- now begins in the middle of text this engine never saw.
		helpers.assert_true(_feed(engine, string.rep("a", BUFFER_MAX_CHARS + 1)) == nil,
			"after an eviction the buffer's start is not a boundary — it is wherever the "
			.. "window happened to cut — so an is_word trigger reaching it must be refused")
	end)

	helpers.it("reset() restores the boundary, because a reset happens at one", function()
		local engine = engine_mod.new()
		local trigger = string.rep("a", BUFFER_MAX_CHARS)
		engine:load_mappings({ { trigger = trigger, replacement = "X", is_word = true,
			auto_expand = true, is_case_sensitive = true, is_case_sensitive_strict = true } })

		_feed(engine, string.rep("a", BUFFER_MAX_CHARS + 1))
		engine:reset()
		helpers.assert_true(_feed(engine, trigger) ~= nil,
			"a reset follows a focus change, an Escape or a final_result expansion, so what "
			.. "is typed next genuinely starts a word and the trigger must fire again")
	end)

end)




-- ==========================================================
-- ==========================================================
-- ======= 7/ Inter-Key Trigger Timing =======================
-- ==========================================================
-- ==========================================================

--- Feeds the four-character timing fixture and returns its match.
--- @param times table Four monotonic timestamps in milliseconds.
--- @return table
local function _timed_abcd(times)
	local engine = engine_mod.new()
	engine:load_mappings({ {
		trigger = "abcd", replacement = "X", auto_expand = true,
		is_case_sensitive = true, is_case_sensitive_strict = true,
	} })
	local result
	for index, char in ipairs({ "a", "b", "c", "d" }) do
		result = engine:on_char(char, { typed_at_ms = times[index] })
	end
	return result
end

helpers.describe("shared hotstring engine — expansion delay (last letter to expander)", function()
	helpers.it("rejects a pause between the last letter and the expander", function()
		local result = _timed_abcd({ 0, 100, 200, 1300 })
		helpers.assert_not_nil(result, "the matcher must expose the completed candidate")
		helpers.assert_eq(result.expander_gap_ms, 1100,
			"the interval is the last letter to the expander, the magic key here")
		helpers.assert_true(not DelayRules.within_expansion_delay(result, 0.75, 0),
			"a pause before the expander must expire the trigger")
	end)

	helpers.it("ignores a pause earlier in the trigger", function()
		for pause_after = 1, 2 do
			local times = { 0, 100, 200, 300 }
			for index = pause_after + 1, 3 do times[index] = times[index] + 1000 end
			times[4] = times[3] + 100
			local result = _timed_abcd(times)
			helpers.assert_eq(result.expander_gap_ms, 100,
				"only the last letter to the expander counts (pause after letter " .. pause_after .. ")")
			helpers.assert_true(DelayRules.within_expansion_delay(result, 0.75, 0),
				"a slow start must not expire a trigger whose expander came promptly")
		end
	end)

	helpers.it("accepts the configured boundary", function()
		local result = _timed_abcd({ 0, 750, 1500, 2250 })
		helpers.assert_eq(result.expander_gap_ms, 750)
		helpers.assert_true(DelayRules.within_expansion_delay(result, 0.75, 0),
			"the configured boundary is inclusive")
	end)

	helpers.it("reset clears both text and timing history", function()
		local engine = engine_mod.new()
		engine:load_mappings({ {
			trigger = "abcd", replacement = "X", auto_expand = true,
			is_case_sensitive = true, is_case_sensitive_strict = true,
		} })
		engine:on_char("a", { typed_at_ms = 0 })
		engine:reset()
		local result
		for index, char in ipairs({ "a", "b", "c", "d" }) do
			result = engine:on_char(char, { typed_at_ms = 1000 + index * 100 })
		end
		helpers.assert_eq(result.expander_gap_ms, 100,
			"a click, control key or focus reset must discard the earlier timestamp")
		helpers.assert_true(DelayRules.within_expansion_delay(result, 0.75, 0),
			"fresh post-reset typing must remain eligible")
	end)

	-- Stamped by os.time() * 1000, the clock the Linux daemon falls back to
	-- without luv: keys typed together read 1000 ms apart when the second turns
	-- over between them, and the 0.75 s default delay dropped the trigger.
	helpers.it("a whole-second clock turning over between two keys is no pause", function()
		local result = _timed_abcd({ 5000, 5000, 5000, 6000 })
		helpers.assert_eq(result.expander_gap_ms, 1000, "the second boundary reads as a 1000 ms gap")
		helpers.assert_true(DelayRules.within_expansion_delay(result, 0.75, 1000),
			"a gap no wider than the clock's resolution may be no pause at all")
		helpers.assert_true(not DelayRules.within_expansion_delay(result, 0.75, 0),
			"on an exact clock the same gap is a real pause")
	end)

	helpers.it("a whole-second clock still expires a pause it can prove", function()
		local result = _timed_abcd({ 5000, 5000, 5000, 7000 })
		helpers.assert_true(not DelayRules.within_expansion_delay(result, 0.75, 1000),
			"two seconds apart on that clock is more than a second of real pause")
	end)

	helpers.it("refuses a missing or negative clock resolution", function()
		local result = _timed_abcd({ 0, 100, 200, 300 })
		for _, resolution in ipairs({ -1, "0", false }) do
			helpers.assert_throws(function() DelayRules.within_expansion_delay(result, 0.75, resolution) end,
				"a resolution of " .. tostring(resolution) .. " must be refused")
		end
		helpers.assert_throws(function() DelayRules.within_expansion_delay(result, 0.75) end,
			"a caller that names no clock resolution must be refused")
	end)
end)


-- ==========================================================
-- ==========================================================
-- ======= 8/ Shared time-gate corpus ========================
-- ==========================================================
-- ==========================================================

--- The shared time-gate vectors (the expansion delay is the time between the
--- last letter of the input and the expander), replayed through the engine.
local function _time_gate_vectors()
	local this = debug.getinfo(1, "S").source:gsub("^@", "")
	local linux_root = this:match("^(.*[/\\])tests[/\\]")
	local handle = assert(io.open(linux_root .. "../_shared/tests/corpus/hotstrings/time_gate_vectors.json", "r"))
	local raw = handle:read("*a")
	handle:close()
	return require("core.text.engine.json").decode(raw).vectors
end

helpers.describe("shared hotstring engine — time-gate corpus (time-gate-corpus)", function()
	for _, vector in ipairs(_time_gate_vectors()) do
		-- Case-conform is a registration mode of the magic-key family, not another
		-- interval: its star vector is the same interval as the plain one.
		helpers.it(vector.id .. " (time-gate-corpus)", function()
			local engine = engine_mod.new()
			local mapping = { trigger = vector.trigger, replacement = "out" }
			if vector.ends_with_magic then
				mapping.auto_expand = true
			else
				mapping.auto_expand = false
				mapping.is_case_sensitive = true
				mapping.is_case_sensitive_strict = true
			end
			if vector.case_conform then
				mapping.is_case_sensitive = nil
				mapping.is_case_sensitive_strict = nil
			else
				mapping.is_case_sensitive = true
				mapping.is_case_sensitive_strict = true
			end
			engine:load_mappings({ mapping })
			local result
			for _, key in ipairs(vector.typed) do
				local untimed = vector.reference_time_missing and key.char == vector.reference_char
				result = engine:on_char(key.char, { typed_at_ms = (not untimed) and key.down_ms or nil })
			end
			result = engine:on_char(vector.expander.char, {
				typed_at_ms = vector.expander.down_ms,
				is_terminator = not vector.ends_with_magic,
				terminator_consumed = false,
			})
			helpers.assert_not_nil(result, "the typed text must complete the trigger")
			if vector.reference_time_missing then
				helpers.assert_nil(result.expander_gap_ms, "no reference time, no interval")
			else
				helpers.assert_eq(result.expander_gap_ms, vector.elapsed_ms,
					"the interval is the reference character to the expander")
			end
			-- The driver's own gate: the shared rule, the registry's multiplier, and
			-- the complex flags the vector declares for the reference key and the expander.
			local reference = vector.typed[#vector.typed]
			helpers.assert_eq(
				require("hotstrings.engine.expansion_delay").allows(result, vector.delay_s, 0,
					vector.expander.complex == true, reference.complex == true, nil),
				vector.fires, "the delay gate verdict")
		end)
	end
end)

helpers.describe("shared hotstring engine — Backspace edits the buffer", function()

	local function type_into(e, text)
		local result
		for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do result = e:on_char(ch) end
		return result
	end

	helpers.it("a corrected typo still completes its trigger", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, trigger = "btw", replacement = "by the way" } })
		type_into(e, "btx")
		e:backspace()
		local result = type_into(e, "w")
		helpers.assert_true(result ~= nil and result.trigger == "btw",
			"Backspace used to wipe the whole buffer, so b-t-x-Backspace-w expanded nothing")
	end)

	helpers.it("Backspace on an empty buffer means the text continues something unseen", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, is_word = true, trigger = "adn", replacement = "ADN" } })
		e:backspace()
		helpers.assert_nil(type_into(e, "adn"),
			"a word-only trigger must not fire after deleting into text the engine never saw")
		e:reset()
		helpers.assert_true(type_into(e, "adn") ~= nil, "a genuine reset is a word boundary again")
	end)

	helpers.it("a reset away from a boundary refuses word-only triggers", function()
		local e = engine_mod.new()
		e:load_mappings({ { auto_expand = true, is_word = true, trigger = "adn", replacement = "ADN" } })
		e:reset(false)
		helpers.assert_nil(type_into(e, "adn"),
			"after an arrow key the caret may sit mid-word")
	end)

end)

helpers.describe("shared hotstring engine — atomic catalogue publication", function()
	local function mapping(trigger)
		return { trigger = trigger, replacement = trigger .. "-result", auto_expand = true,
			is_case_sensitive_strict = true }
	end

	local function match(engine, text)
		engine:reset()
		local result
		for ch in text:gmatch(".") do result = engine:on_char(ch) end
		return result and result.replacement
	end

	helpers.it("invalid input refuses without destroying the active catalogue", function()
		local engine = engine_mod.new()
		engine:load_mappings({ mapping("old") })
		local committed = engine:load_mappings(false)
		helpers.assert_eq(match(engine, "old"), "old-result", "refused replacement keeps old engine")
		helpers.assert_eq(committed, false, "explicit refusal")
		helpers.assert_eq(engine:mapping_state().generation, 1, "refusal does not publish")
	end)

	helpers.it("a compilation exception cannot publish a partially compiled catalogue", function()
		local engine = engine_mod.new()
		engine:load_mappings({ mapping("old") })
		local reason = helpers.assert_throws(function()
			engine:load_mappings({ mapping("new"), false })
		end, "malformed mapping must propagate its compilation failure")
		helpers.assert_true(tostring(reason):find("boolean", 1, true) ~= nil, "actual invalid row failure")
		helpers.assert_eq(match(engine, "old"), "old-result", "old mapping survives failed compilation")
		helpers.assert_nil(match(engine, "new"), "partial replacement is never visible")
		helpers.assert_eq(engine:mapping_state().generation, 1, "exception does not publish")
	end)

	helpers.it("sorting failure preserves the old catalogue and exposes its reason", function()
		local engine = engine_mod.new()
		engine:load_mappings({ mapping("old") })
		local original_sort = table.sort
		table.sort = function() error("catalogue-sort-refused") end
		local reason = helpers.assert_throws(function()
			local ok, failure = pcall(function() engine:load_mappings({ mapping("new") }) end)
			table.sort = original_sort
			if not ok then error(failure) end
		end, "sort refusal propagates")
		helpers.assert_true(tostring(reason):find("catalogue-sort-refused", 1, true) ~= nil, "exact refusal")
		helpers.assert_eq(match(engine, "old"), "old-result", "failed sort preserves old runtime")
		helpers.assert_nil(match(engine, "new"), "failed sort cannot install new runtime")
	end)

	helpers.it("successful publication acknowledges replacement and reports detached counts", function()
		local engine = engine_mod.new()
		helpers.assert_eq(engine:mapping_state().generation, 0, "unpublished engine")
		helpers.assert_eq(engine:load_mappings({ mapping("old") }), true, "initial publication")
		helpers.assert_eq(engine:load_mappings({ mapping("new"), mapping("few") }), true, "replacement")
		helpers.assert_nil(match(engine, "old"), "old mapping removed")
		helpers.assert_eq(match(engine, "new"), "new-result", "new mapping consumed by actual engine")
		local state = engine:mapping_state()
		helpers.assert_eq(state.generation, 2, "one generation per publication")
		helpers.assert_eq(state.mappings, 2, "source mappings")
		helpers.assert_eq(state.entries, 2, "compiled entries")
		helpers.assert_eq(state.buckets, 1, "shared tail bucket")
		state.generation, state.entries = 99, 99
		helpers.assert_eq(engine:mapping_state().generation, 2, "detached readback generation")
		helpers.assert_eq(engine:mapping_state().entries, 2, "detached readback count")
	end)

	helpers.it("an empty catalogue is an acknowledged clear and can be replaced again", function()
		local engine = engine_mod.new()
		engine:load_mappings({ mapping("old") })
		helpers.assert_eq(engine:load_mappings({}), true, "clear publication")
		helpers.assert_nil(match(engine, "old"), "clear removes actual match")
		local state = engine:mapping_state()
		helpers.assert_eq(state.generation, 2, "clear counts as publication")
		helpers.assert_eq(state.mappings, 0, "clear mapping count")
		helpers.assert_eq(state.entries, 0, "clear entry count")
		helpers.assert_eq(state.buckets, 0, "clear bucket count")
		helpers.assert_eq(engine:load_mappings({ mapping("old") }), true, "explicit restoration")
		helpers.assert_eq(match(engine, "old"), "old-result", "restored old mapping really executes")
	end)
end)

helpers.describe("shared hotstring engine — erasing what was typed starts a word (bs-word-start)", function()

	local function type_into(e, text)
		local result
		for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do result = e:on_char(ch) end
		return result
	end

	local function word_start_engine()
		local e = engine_mod.new()
		e:load_mappings({
			{ auto_expand = true, is_word = true, trigger = "c★", replacement = "c’est" },
			{ auto_expand = true, is_word = true, trigger = "j★", replacement = "j’ai" },
			{ auto_expand = true, is_word = true, trigger = "ct★", replacement = "c’était" },
		})
		return e
	end

	helpers.it("bs-word-start: the Backspace that erases every typed letter puts the caret at a word start", function()
		for _, probe in ipairs({ "c★", "C★", "j★", "J★", "ct★", "Ct★" }) do
			local e = word_start_engine()
			e:reset(false)
			type_into(e, "ab")
			e:backspace()
			e:backspace()
			local result = type_into(e, probe)
			helpers.assert_true(result ~= nil, probe .. " must expand after « ab » was erased")
		end
	end)

	helpers.it("bs-word-start: a correction keeps the word open", function()
		local e = word_start_engine()
		type_into(e, "ab")
		e:backspace()
		helpers.assert_nil(type_into(e, "c★"), "« ac★ » is inside a word")
	end)

	helpers.it("bs-word-start: a Backspace past the typed letters makes the start unknown again", function()
		local e = word_start_engine()
		type_into(e, "ab")
		e:backspace()
		e:backspace()
		e:backspace()
		helpers.assert_nil(type_into(e, "c★"), "the third Backspace deleted text the engine never saw")
	end)

	helpers.it("bs-word-start: at the start of an empty line a Backspace deletes nothing", function()
		local e = word_start_engine()
		e:reset(true, true)
		type_into(e, "c★")
		for _ = 1, 6 do e:backspace() end
		helpers.assert_true(type_into(e, "C★") ~= nil,
			"six Backspaces over « c’est » at an empty prompt keep the word start (ledger of 2026-10-21)")
		local plain = word_start_engine()
		plain:reset(true)
		plain:backspace()
		helpers.assert_nil(type_into(plain, "c★"), "an ordinary word start promises no empty line")
		local unknown = word_start_engine()
		unknown:reset(false, true)
		unknown:backspace()
		helpers.assert_nil(type_into(unknown, "c★"), "no line start without a known boundary")
	end)

	helpers.it("bs-word-start: a pause keeps the empty line and forgets a typed word", function()
		local e = word_start_engine()
		e:reset(true, true)
		helpers.assert_eq(e:reset_after_pause(), false, "an empty buffer at a word start has nothing to forget")
		e:backspace()
		helpers.assert_true(type_into(e, "c★") ~= nil, "the empty line survived the pause")
		local typed = word_start_engine()
		typed:reset(true, true)
		type_into(typed, "ab")
		helpers.assert_eq(typed:reset_after_pause(), true, "a typed word is forgotten")
		typed:backspace()
		helpers.assert_nil(type_into(typed, "c★"), "the forgotten word still sits left of the caret")
	end)
end)

-- A no-break space typed inside a trigger counts as a space on every OS
-- (maintainer decision HSE-003, 2026-11-12), as the macOS registry's
-- add_with_space_variants made it there first.
helpers.describe("shared engine: a no-break space inside a trigger", function()
	local Engine = require("hotstrings.engine.matcher")
	--- The replacement a typed text fires, or nil.
	local function fired(text)
		local engine = Engine.new()
		engine:load_mappings({ { trigger = "la notre", replacement = "la nôtre", is_word = true, auto_expand = true } })
		engine:reset(true, true)
		local result
		for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
			local match = engine:on_char(char)
			if match then result = match; engine:apply_expansion(match) end
		end
		return result
	end

	helpers.it("(hse-003-nbsp-trigger) fires on a no-break or narrow no-break space as on a space", function()
		for _, space in ipairs({ " ", "\194\160", "\226\128\175" }) do
			local match = fired("la" .. space .. "notre")
			helpers.assert_true(match ~= nil, "fires with " .. string.format("%q", space))
			helpers.assert_eq(match.replacement, "la nôtre")
		end
	end)

	helpers.it("(hse-003-nbsp-trigger) a trigger starting with a space keeps no variant", function()
		local engine = Engine.new()
		engine:load_mappings({ { trigger = " ab", replacement = "x", is_word = false, auto_expand = true } })
		engine:reset(true, true)
		engine:on_char("q")
		local match = engine:on_char("\194\160") or engine:on_char("a") or engine:on_char("b")
		helpers.assert_nil(match, "a word-boundary guard is typed with a plain space only")
	end)
end)
