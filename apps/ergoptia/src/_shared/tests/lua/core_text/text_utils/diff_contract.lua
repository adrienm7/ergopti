--- _shared/tests/lua/core_text/text_utils/diff_contract.lua

--- ==============================================================================
--- MODULE: Text Utilities Diff Contract
--- DESCRIPTION:
--- Pins text_utils.diff_strings, the overlay diff between what the user typed and
--- a prediction, on both Lua runners. Each pair is chosen for one decision: which
--- of several equally short edits is shown, what counts as the new tail, what a
--- deletion marks, and where the displayed text starts.
--- ==============================================================================

local M = {}

-- The three looks a chunk can have in the overlay.
local function kept(text) return { text = text, color = "grey", type = "equal" } end
local function changed(text) return { text = text, color = "green", type = "insert" } end
local function added(text) return { text = text, color = "orange", type = "insert" } end

--- The overlay diff of a prediction.
--- @param helpers table Driver test API.
local function register_diff(helpers)
	local TextUtils = require("core.text.engine.utils_core")

	--- Checks a list of { old, new, promise, chunks } rows.
	local function check(rows)
		for _, row in ipairs(rows) do
			helpers.assert_eq(TextUtils.diff_strings(row[1], row[2]), row[4],
				string.format("%q to %q: %s", row[1], row[2], row[3]))
		end
	end

	helpers.describe("text_utils: diff_strings", function()
		helpers.it("shows nothing without a visible change", function()
			check({
				{ "", "", "two empty texts", {} },
				{ "été", "été", "the same text", {} },
				{ "abc", "", "a full deletion leaves no character to mark", {} },
				{ "xyz", "z", "a deletion at the start has no character before it", {} },
				{ "a bc", "abc", "a deleted space marks nothing", {} },
			})
			helpers.assert_eq(TextUtils.diff_strings(12, "123"), {}, "a number is no old text")
			helpers.assert_eq(TextUtils.diff_strings("12", 123), {}, "a number is no new text")
			helpers.assert_eq(TextUtils.diff_strings(nil, nil), {}, "nil is no text")
		end)

		helpers.it("shows a continuation as an addition", function()
			check({
				{ "", "été", "everything is new", { added("été") } },
				{ "a", "ab", "one new character", { kept("a"), added("b") } },
				{ "bonjour", "bonjour toi", "the word being continued stays visible", { kept("bonjour"), added(" toi") } },
			})
		end)

		helpers.it("marks replacements and inner insertions as changed, and the new tail as added", function()
			check({
				{ "x", "y", "a replacement", { changed("y") } },
				{ "x", "yz", "a replacement longer than the text", { changed("yz") } },
				{ "ecole", "école", "an accent", { changed("é"), kept("cole") } },
				{ "bonjor", "bonjour", "an inner insertion", { kept("bonjo"), changed("u"), kept("r") } },
				{ "abc", "xabc", "an insertion before everything", { changed("x"), kept("abc") } },
				{ "ab", "xaby", "an insertion at each end", { changed("x"), kept("ab"), added("y") } },
				{ "a", "bac", "one kept character between two insertions", { changed("b"), kept("a"), added("c") } },
				{ "kitten", "sitting", "two replacements and a tail",
					{ changed("s"), kept("itt"), changed("i"), kept("n"), added("g") } },
				{ "ab", "ba", "a swap is two replacements", { changed("ba") } },
			})
		end)

		helpers.it("marks the kept character before a deletion, unless a space was deleted", function()
			check({
				{ "abc", "ab", "a deleted end", { kept("a"), changed("b") } },
				{ "abcd", "axd", "a deletion after a replacement", { changed("ax"), kept("d") } },
				{ "aab", "ba", "a deletion after a kept character that follows a replacement", { changed("ba") } },
				{ "abc", "cb", "a deleted end after a replacement and a kept character", { changed("cb") } },
				{ "a b c", "a c", "a deleted word", { kept("a"), changed(" "), kept("c") } },
				{ "ab c", "abc", "a deleted space", {} },
			})
		end)

		helpers.it("starts at the word that holds the first change", function()
			check({
				{ "le chat", "le chats", "the earlier word is hidden", { kept("chat"), added("s") } },
				{ "l'ami", "l'amie", "an apostrophe starts a word", { kept("ami"), added("e") } },
				{ "l’ami", "l’amie", "a typographic apostrophe starts a word", { kept("ami"), added("e") } },
				-- … shares its first two bytes with ’ and starts no word.
				{ "l…ami", "l…amie", "only whole characters are compared", { kept("l…ami"), added("e") } },
				{ "un chat", "un beau chat", "the change starts a word", { changed("beau "), kept("chat") } },
				{ "a b", "a bc d", "only the last boundary counts", { kept("b"), added("c d") } },
			})
		end)
	end)
end

--- Registers the vectors in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_diff(helpers)
end

return M
