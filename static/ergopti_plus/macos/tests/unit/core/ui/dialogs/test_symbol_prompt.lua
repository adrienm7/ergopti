--- tests/unit/core/ui/dialogs/test_symbol_prompt.lua

--- ==============================================================================
--- MODULE: Wrap Symbol Prompt Tests
--- DESCRIPTION:
--- The « add a wrap symbol » dialog is an NSAlert whose OK follows its field
--- (wrap-symbol-two-chars-2026-12-20): hs.dialog.textPrompt let OK through with
--- any text. These tests pin the script handed to the in-process JavaScript
--- port and how its answer is read back; the test-wrap-symbol-input JS gate
--- replays the script's character rule against the shared corpus.
--- ==============================================================================

local helpers = require("tests.helpers")





-- =========================
-- =========================
-- ======= 1/ Script =======
-- =========================
-- =========================

helpers.describe("wrap symbol prompt script (wrap-symbol-two-chars-2026-12-20)", function()
	helpers.it("gates OK on the field through a text-change observer removed before returning", function()
		local Dialog = helpers.load_with_stubs("core.ui.engine.dialog_util")
		local script = Dialog.symbol_prompt_script("Add a symbol", "One character:", false, "OK", "Cancel")
		helpers.assert_true(script:find("NSControlTextDidChangeNotification", 1, true) ~= nil, "the field is observed")
		helpers.assert_true(script:find("okButton.enabled = ergoptiAcceptsSymbol(", 1, true) ~= nil, "OK follows the rule")
		helpers.assert_true(script:find("center.removeObserver(observer)", 1, true) ~= nil, "no observer outlives the script")
		helpers.assert_true(script:find('"allowEmpty":false', 1, true) ~= nil, script)
	end)

	helpers.it("hands the script the shared rule's ranges and the empty answer of a closing symbol", function()
		local Dialog = helpers.load_with_stubs("core.ui.engine.dialog_util")
		local Input = require("keyboard.engine.wrap_symbol_input")
		local script = Dialog.symbol_prompt_script("Closing symbol", "Empty is symmetric:", true, "OK", "Cancel")
		helpers.assert_true(script:find('"allowEmpty":true', 1, true) ~= nil, script)
		for _, range in ipairs(Input.CLUSTER_EXTENDERS) do
			helpers.assert_true(script:find(string.format("[%d,%d]", range[1], range[2]), 1, true) ~= nil,
				"the script receives the shared range " .. range[1])
		end
	end)
end)





-- =========================
-- =========================
-- ======= 2/ Answer =======
-- =========================
-- =========================

helpers.describe("wrap symbol prompt answer (wrap-symbol-two-chars-2026-12-20)", function()
	local function prompt_answering(...)
		local results = table.pack(...)
		return helpers.load_with_stubs("core.ui.engine.dialog_util", { osascript = { javascript = function()
			return table.unpack(results, 1, results.n)
		end } })
	end

	helpers.it("returns the OK label and the typed text", function()
		local Dialog = prompt_answering(true, '{"button":"ok","value":"\195\169"}')
		local button, text = Dialog.symbol_prompt("Add a symbol", "One character:", false, "OK", "Cancel")
		helpers.assert_eq(button, "OK")
		helpers.assert_eq(text, "\195\169")
	end)

	helpers.it("returns the cancel label and no text when cancelled", function()
		local Dialog = prompt_answering(true, '{"button":"cancel"}')
		local button, text = Dialog.symbol_prompt("Add a symbol", "One character:", false, "OK", "Cancel")
		helpers.assert_eq(button, "Cancel")
		helpers.assert_eq(text, "")
	end)

	helpers.it("raises on a native failure instead of reading it as a cancel", function()
		local Dialog = prompt_answering(false, nil, "private native failure payload")
		local ok, err = pcall(Dialog.symbol_prompt, "Add a symbol", "One character:", false, "OK", "Cancel")
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("the native symbol prompt failed", 1, true) ~= nil)
		helpers.assert_nil(tostring(err):find("private native failure payload", 1, true), "native details stay private")
	end)
end)
