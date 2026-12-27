--- tests/unit/core/ui/editors/test_action_picker_text_messages.lua

--- ==============================================================================
--- MODULE: Action Picker Messages as JSON Text (Linux)
--- DESCRIPTION:
--- A message that arrives as JSON text does what the same message does as a
--- table, and a text that holds no message is reported.
---
--- ROOT CAUSE ENCODED:
--- The handlers of a JSON text and of a table were each declared twice, so the
--- text handler called a name that stayed nil and every text message raised.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_picker = require("tests.unit.core.ui.editors.action_picker_window").with_picker

helpers.describe("action picker messages as JSON text (Linux)", function()
	helpers.it("initializes the page that says ready", function()
		with_picker(function(_, fixture)
			fixture.open("Left tap")
			helpers.assert_eq(fixture.post('{"action":"ready"}'), nil)
			helpers.assert_eq(fixture.pushed().title, "Left tap")
		end)
	end)

	helpers.it("reports a text that is not a JSON message, and one that is not an object", function()
		with_picker(function(_, fixture)
			fixture.open("Left tap")
			for index, text in ipairs({ "{", "12", '"confirm"' }) do
				helpers.assert_eq(fixture.post(text), nil)
				helpers.assert_eq(fixture.logged("warn bridge.action_picker The picker page sent a text that is not a JSON message."), index)
			end
			fixture.post('{"action":"confirm","id":"copy"}', { close_owned_window = function() fixture.closed = true return true end })
			helpers.assert_eq({ fixture.picks[1].id, fixture.closed }, { "copy", true })
			helpers.assert_true(fixture.picks[1].state == fixture.state)
		end)
	end)
end)
