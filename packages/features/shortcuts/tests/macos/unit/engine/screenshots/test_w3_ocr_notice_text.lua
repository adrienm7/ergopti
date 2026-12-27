--- tests/unit/shortcuts/engine/screenshots/test_w3_ocr_notice_text.lua

--- ==============================================================================
--- MODULE: Capture to Text Notice Without a Line Count
--- DESCRIPTION:
--- A notice that reports no line count is shown exactly as translated, even
--- when its translation holds the count's placeholder.
--- ==============================================================================

local helpers = require("tests.helpers")

local SUBJECT = "shortcuts.engine.actions.ocr_capture"
local REPLACED = {
	SUBJECT, "core.logger.engine.shim", "core.fs.adapters.file_system", "core.i18n.engine.i18n",
	"core.ui.engine.notifications", "platform.system.screen_text_ports",
	"shortcuts.engine.actions.auto_click",
}

helpers.describe("capture to text notices", function()
	helpers.it("shows a notice without a line count as translated", function()
		helpers.with_stub_scope(REPLACED, function()
			local notices = {}
			local quiet = {}
			for _, level in ipairs({ "debug", "info", "warn", "error" }) do quiet[level] = function() end end
			package.loaded["core.logger.engine.shim"] = quiet
			package.loaded["core.fs.adapters.file_system"] = { remove_exact = function() return true end }
			package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key .. " {1}" end }
			package.loaded["core.ui.engine.notifications"] = {
				notify = function(body) notices[#notices + 1] = body end,
			}
			package.loaded["platform.system.screen_text_ports"] = { set_clipboard = function() return true end }
			package.loaded["shortcuts.engine.actions.auto_click"] = { vision = function() return {} end }
			package.loaded[SUBJECT] = nil
			local action = require(SUBJECT)
			action.select_region = function(callback) callback(nil, "capture_refused") end
			helpers.assert_eq(action.run(), true)
			helpers.assert_eq(notices, { "ocr_capture.failed {1}" })
		end)
	end)
end)
