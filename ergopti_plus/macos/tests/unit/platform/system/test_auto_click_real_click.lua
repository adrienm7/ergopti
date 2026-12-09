--- tests/unit/platform/system/test_auto_click_real_click.lua

--- ==============================================================================
--- MODULE: Auto-Click Real Click Regression Tests (macOS)
--- DESCRIPTION:
--- Drives the anti-sleep auto-clicker's click port through the production
--- click owner (platform/input/synthetic_click.lua) and the production
--- synthetic input ledger (platform/input/synthetic_input.lua) on the
--- Hammerspoon stub: the click must reach Quartz as a left down then a left
--- up at the target, each owned by the keep-awake session's provenance.
---
--- ROOT CAUSE ENCODED:
--- The auto-click port prepared its mouse events with no options, and the
--- synthetic input ledger refuses a mouse event without a phase ("phase must
--- be a non-empty string"). Every automatic click on a button or a text
--- target was refused before it was posted, so nothing was ever clicked on
--- macOS. The port's tests replaced the ledger by a double that accepted any
--- call, so the refusal never showed.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = {
	"platform.system.auto_click_ports",
	"platform.input.synthetic_click",
	"platform.input.synthetic_input",
	"diagnostics.adapters.event_provenance",
	"gestures.engine.actions_click",
	"platform.focus.secure_field_detector",
	"modules.shortcuts.script_control",
}

--- A fake native for the pure port; the pointer starts at (5, 6).
--- @param moved table Receives every pointer move.
--- @return table native
local function native(moved)
	return {
		frontmost = function() return { window = 7, app_id = "com.microsoft.VSCode" } end,
		session_properties = function() return { CGSSessionScreenIsLocked = false } end,
		mouse_position = function() return { x = 5, y = 6 } end,
		set_mouse_position = function(point) moved[#moved + 1] = point end,
		absolute_time_ns = function() return 0 end,
		preferred_languages = function() return {} end,
	}
end

--- Runs a body with the real click owner and ledger, recording what Quartz receives.
--- @param body function (Ports, posted, provenance, moved)
local function with_real_click(body)
	local event_api = hs.eventtap.event
	local stub_new_mouse_event = event_api.newMouseEvent
	local posted = {}
	event_api.newMouseEvent = function(event_type, position, modifiers)
		local event = stub_new_mouse_event(event_type, position, modifiers)
		event.post = function(self)
			posted[#posted + 1] = { event = self, type = event_type, x = position.x, y = position.y }
			return self
		end
		return event
	end
	local ok, err = pcall(helpers.with_fresh_modules, MODULES, function()
		package.loaded["gestures.engine.actions_click"] = {
			is_left_click_held = function() return false end,
			is_right_click_held = function() return false end,
		}
		package.loaded["platform.focus.secure_field_detector"] = { isSecureField = function() return false end }
		package.loaded["modules.shortcuts.script_control"] = { is_paused = function() return false end }
		local moved = {}
		body(require("platform.system.auto_click_ports"), posted,
			require("diagnostics.adapters.event_provenance"), moved)
	end)
	event_api.newMouseEvent = stub_new_mouse_event
	if not ok then error(err, 0) end
end

helpers.describe("auto-click ports through the real click owner (macOS)", function()
	helpers.it("an automatic click reaches Quartz as a left down then up at the target", function()
		with_real_click(function(Ports, posted, _, moved)
			local ports = Ports.ports(function() end, native(moved))
			helpers.assert_eq(ports.click(140, 260), true, "the click is sent")
			helpers.assert_eq(#posted, 2, "two native events")
			local types = hs.eventtap.event.types
			helpers.assert_eq(posted[1].type, types.leftMouseDown, "a left down first")
			helpers.assert_eq(posted[2].type, types.leftMouseUp, "then a left up")
			helpers.assert_eq(posted[1].x, 140, "at the target's x")
			helpers.assert_eq(posted[2].y, 260, "at the target's y")
			helpers.assert_eq(moved[1].x, 5, "the pointer goes back")
		end)
	end)

	helpers.it("both events carry the keep-awake session's provenance", function()
		with_real_click(function(Ports, posted, Provenance, moved)
			local ports = Ports.ports(function() end, native(moved))
			helpers.assert_eq(ports.click(1, 2), true, "the click is sent")
			for index, record in ipairs(posted) do
				local metadata, status = Provenance.classify(record.event, "test.auto_click")
				helpers.assert_eq(status, Provenance.STATUS_OWNED, "event " .. index .. " is Ergopti's own")
				helpers.assert_eq(metadata.owner, "shortcuts.keep_awake", "event " .. index .. " owner")
			end
		end)
	end)
end)
