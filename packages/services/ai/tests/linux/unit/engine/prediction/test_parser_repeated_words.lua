--- tests/unit/ai/engine/prediction/test_parser_repeated_words.lua

--- ==============================================================================
--- MODULE: Words A Reply Repeats
--- DESCRIPTION:
--- Regression: what is left of an untagged reply once the words the person typed
--- are taken out, whatever blanks and punctuation surround them on either side.
--- The spaces inside the reply's guillemets do not break while the typed ones do:
--- the same « Bonjour » was one word on one side and three on the other, and the
--- quotation was typed twice. Mirrors the Windows test of the same name.
--- ==============================================================================

local helpers = require("tests.helpers")
local Overlap = require("ai.engine.api.parser_overlap")

--- Writes ~ for a no-break space and ^ for a narrow one.
local function text(shown)
	return (shown:gsub("~", "\194\160"):gsub("%^", "\226\128\175"))
end

helpers.describe("parser repeated words", function()
	-- Typed text, reply, what is new
	local CASES = {
		{ "Il a dit « Bonjour »", "«~Bonjour~» et il part", "et il part" },
		{ "Il a dit « Bonjour » ", "«~Bonjour~» et il part", "et il part" },
		{ "Il a dit « Bonjour »", "Bonjour~» et il part", "et il part" },
		{ "Il a dit « Bonjour", "«~Bonjour~» et il part", "~» et il part" },
		{ "Il a dit « Bonjour~", "«~Bonjour~» et il part", "» et il part" },
		{ "Il a dit «", "«~Bonjour~»", "~Bonjour~»" },
		{ "Il a dit « ", "«~Bonjour~»", "Bonjour~»" },
		{ "Il a dit «~", "«Bonjour", "Bonjour" },
		{ "«", "«~Bonjour", "~Bonjour" },
		{ "Il a dit", "«~Bonjour~»", "«~Bonjour~»" },
		{ "Il a dit «", "»~Bonjour", "»~Bonjour" },
		{ "Il a dit »", "«~Bonjour", "«~Bonjour" },
		{ "Il a dit «Oui", "«~Bonjour", "«~Bonjour" },
		{ "Tu viens ?", "Tu viens^? Oui", "Oui" },
		{ "Tu viens?", "Tu viens^? Oui", "Oui" },
		{ "Tu viens", "Tu viens^? Oui", "^? Oui" },
		{ "Tu viens ?!", "viens^?! Oui", "Oui" },
		{ "Tu viens ?", "viens^! Oui", "viens^! Oui" },
		{ "Le chat !", "Chat noir", "Chat noir" },
		{ "Le chat!", "Chat noir", "noir" },
		{ "Le chat,", "chat, noir", "noir" },
		{ "Le chat,", "chat noir", "noir" },
		{ "a - b", "a b  c", "c" },
		{ "je  vais", "JE VAIS au", "au" },
		{ "vais", "je vais", "je vais" },
		{ "a a", "a a b", "b" },
		{ "a b", "a", "a" },
		{ "", "a", "a" },
		{ "a", "", "" },
		{ "?", "? a", "? a" },
		{ "a", "a", "" },
		{ "Bonjour", "bonjour» le monde", "le monde" },
		{ "Le chat -", "chat, - noir", "noir" },
		{ "Le chat, -", "chat, - noir", "noir" },
		{ "Chat,", "chat , noir", "noir" },
		{ "Le chat !", "chat !", "" },
		{ "Il a dit «", " «~Bonjour", "~Bonjour" },
	}
	for _, case in ipairs(CASES) do
		helpers.it(("leaves <%s> of <%s> after <%s>"):format(case[3], case[2], case[1]), function()
			helpers.assert_eq(Overlap.strip_repeated(text(case[1]), text(case[2]), 21), text(case[3]))
		end)
	end

	helpers.it("refuses a text that is not UTF-8", function()
		helpers.assert_eq(pcall(Overlap.strip_repeated, "\255", "a", 21), false)
		local accepted, reason = pcall(Overlap.strip_repeated, "a", "\255", 21)
		helpers.assert_eq(accepted, false)
		helpers.assert_contains(reason, "repeated words require valid UTF-8")
	end)
end)
