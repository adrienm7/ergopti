--- tests/unit/gestures/engine/actions/desktop/test_pointer_owners.lua

--- ==============================================================================
--- MODULE: Pointer Actions over Their Own Owners (macOS)
--- DESCRIPTION:
--- Where a click lands, which native owners the actions use when none is handed
--- in, and what each refusal answers and leaves in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local RecordingLogger = require("tests.support.gestures.recording_logger")

local TAG = "gestures.pointer_actions"
local OWNED = { "gestures.engine.pointer_actions", "shortcuts.adapters.mouse_control",
	"platform.input.synthetic_click", "platform.input.synthetic_input", "core.logger.engine.logger" }

--- Loads the module with the pointer at (640, 480) over recording native owners.
--- @param body function fn(Pointer, world, log), world.calls in order.
local function with_pointer(body)
	helpers.with_fresh_modules(OWNED, function()
		local logger, log = RecordingLogger.new()
		local world = { calls = {}, clicked = true, event = {}, posted = true, notes = 0 }
		world.deps = { note_click = function() world.notes = world.notes + 1 end }
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["shortcuts.adapters.mouse_control"] = { getPos = function() return { x = 640, y = 480 } end }
		package.loaded["platform.input.synthetic_click"] = { click_as = function(...)
			world.calls[#world.calls + 1] = { "click", ... }
			return world.clicked, world.detail
		end }
		package.loaded["platform.input.synthetic_input"] = {
			prepare_scroll_event = function(...)
				world.calls[#world.calls + 1] = { "prepare", ... }
				return world.event, world.detail
			end,
			post_mouse_event = function(event)
				world.calls[#world.calls + 1] = { "post", event }
				return world.posted, world.post_detail
			end,
		}
		body(require("gestures.engine.pointer_actions"), world, log)
	end)
end

helpers.describe("pointer actions over the driver's native owners (macOS)", function()
	helpers.it("a click lands where the pointer is, and says nothing", function()
		with_pointer(function(Pointer, world, log)
			helpers.assert_eq(Pointer.run("double_click", world.deps), true)
			helpers.assert_eq(world.calls, { { "click", "pointer_action", 640, 480, "left", 2 } })
			helpers.assert_eq(world.notes, 1)
			log.assert_silent(TAG)
		end)
	end)

	helpers.it("a scroll posts the event it prepared, and says nothing", function()
		with_pointer(function(Pointer, world, log)
			world.event = { id = "wheel" }
			helpers.assert_eq(Pointer.run("scroll_left", world.deps), true)
			helpers.assert_eq(world.calls, { { "prepare", "pointer_action", 3, 0 }, { "post", world.event } })
			helpers.assert_eq(world.notes, 0)
			log.assert_silent(TAG)
		end)
	end)

	helpers.it("a refused click is reported with its action and its reason", function()
		with_pointer(function(Pointer, world, log)
			world.clicked, world.detail = false, "tap refused"
			helpers.assert_eq(Pointer.run("right_click", world.deps), false)
			helpers.assert_eq(world.notes, 0)
			log.assert_one("error", TAG, "right_click", "tap refused")
		end)
	end)

	helpers.it("a wheel event that cannot be built is reported and never posted", function()
		with_pointer(function(Pointer, world, log)
			world.event, world.detail = nil, "no event source"
			helpers.assert_eq(Pointer.run("scroll_up", world.deps), false)
			helpers.assert_eq(#world.calls, 1)
			log.assert_one("error", TAG, "scroll_up", "no event source")
		end)
	end)

	helpers.it("a wheel event that cannot be posted is reported with the reason of the post", function()
		with_pointer(function(Pointer, world, log)
			world.posted, world.post_detail = false, "post refused"
			helpers.assert_eq(Pointer.run("scroll_down", world.deps), false)
			log.assert_one("error", TAG, "scroll_down", "post refused")
		end)
	end)

	helpers.it("an unknown action is refused by name before any native call", function()
		with_pointer(function(Pointer, world)
			local ok, message = pcall(Pointer.run, "triple_click", world.deps)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(message):find("pointer_actions: unknown action", 1, true) ~= nil, tostring(message))
			helpers.assert_eq(world.calls, {})
		end)
	end)
end)
