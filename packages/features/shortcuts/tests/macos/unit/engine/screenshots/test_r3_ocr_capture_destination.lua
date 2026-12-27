--- tests/unit/shortcuts/engine/screenshots/test_r3_ocr_capture_destination.lua

--- ==============================================================================
--- MODULE: Capture to Text Keeps Its Region as a File
--- DESCRIPTION:
--- The capture flow takes one of two destinations, `clipboard` or `file`. The
--- OCR capture must declare its selected region as a file, so that the flow
--- never copies the image over the text about to be read from it.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = {
	"core.logger.engine.shim",
	"core.fs.adapters.file_system",
	"platform.system.screen_text_ports",
	"shortcuts.engine.actions.auto_click",
	"shortcuts.engine.actions.screen_capture_flow",
	"shortcuts.engine.actions.ocr_capture",
}

helpers.describe("the OCR region capture", function()
	helpers.it("asks the capture flow to keep the region as a file", function()
		helpers.with_fresh_modules(MODULES, function()
			local path, settled, selected, answered = "/tmp/ergopti-ocr-region.png", nil, nil, nil
			package.loaded["core.logger.engine.shim"] = helpers.make_logger_stub()
			package.loaded["core.fs.adapters.file_system"] = { remove_exact = function() return true end }
			package.loaded["shortcuts.engine.actions.auto_click"] = {
				vision = function() return { new_capture_path = function() return path end } end,
			}
			package.loaded["platform.system.screen_text_ports"] = {
				select_region = function(_, on_done)
					selected = on_done
					return true
				end,
			}
			package.loaded["shortcuts.engine.actions.screen_capture_flow"] = {
				OUTCOME_SAVED = "saved",
				OUTCOME_CANCELLED = "cancelled",
				ensure_permission = function() return true end,
				clipboard_mark = function() return 1 end,
				settle = function(capture)
					settled = capture
					return "saved"
				end,
			}
			require("shortcuts.engine.actions.ocr_capture").select_region(function(kept) answered = kept end)
			selected(0, "")
			helpers.assert_eq(settled.destination, "file")
			helpers.assert_eq(answered, path)
		end)
	end)
end)
