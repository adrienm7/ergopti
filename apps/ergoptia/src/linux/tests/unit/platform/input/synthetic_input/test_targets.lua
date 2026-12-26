--- tests/unit/platform/input/synthetic_input/test_targets.lua

--- ==============================================================================
--- MODULE: What the Clipboard's Formats Are
--- DESCRIPTION:
--- Which advertised formats are the text a writer gives back, and the formats a
--- payload the driver pastes is offered under.
--- ==============================================================================

local h = require("tests.helpers")
local Targets = require("clipboard.adapters.targets")

h.describe("clipboard targets", function()
	h.it("the text, however spelled, and the owner's bookkeeping are text", function()
		for _, target in ipairs({ "UTF8_STRING", "STRING", "TEXT", "COMPOUND_TEXT", "text/plain", "TARGETS", "TIMESTAMP",
			"MULTIPLE", "SAVE_TARGETS", "DELETE", "INSERT_SELECTION", "INSERT_PROPERTY", "text/plain;charset=utf-8",
			"text/plain;charset=UTF-8", "text/plain;charset=utf8", "TEXT/PLAIN ; charset = \"utf-8\"" }) do
			h.assert_eq(Targets.is_text_equivalent(target), true, target)
		end
	end)

	h.it("anything else is a format to keep", function()
		for _, target in ipairs({ "text/html", "image/png", "text/uri-list", "x-special/gnome-copied-files", "utf8_string", "",
			"text/plain;charset=iso-8859-1", "text/plain;charset=utf-16", "text/plain;charset=", "xtext/plain;charset=utf-8",
			"text/plain;charset=utf-8;format=flowed", "text/plaincharset=utf-8" }) do
			h.assert_eq(Targets.is_text_equivalent(target), false, target)
		end
	end)

	h.it("a pasted payload is offered as every kind of text, then as a secret to the histories", function()
		h.assert_eq(Targets.transient("été"), {
			{ name = "text/plain;charset=utf-8", data = "été" }, { name = "UTF8_STRING", data = "été" },
			{ name = "text/plain", data = "été" }, { name = "STRING", data = "été" }, { name = "TEXT", data = "été" },
			{ name = "x-kde-passwordManagerHint", data = "secret" },
		})
		h.assert_eq(Targets.TEXT_NAMES, { ["text/plain;charset=utf-8"] = true, UTF8_STRING = true, ["text/plain"] = true,
			STRING = true, TEXT = true })
	end)
end)
