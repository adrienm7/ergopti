--- tests/unit/metrics/engine/privacy/focus/test_focus_guard_targets.lua

--- ==============================================================================
--- MODULE: Text Destinations The Guard Hands Out
--- DESCRIPTION:
--- An output owner or an AI text target lets text be written into another
--- application. It must lapse as soon as the field, the window, the detector or
--- the policy that proved it stops answering for it.
--- ==============================================================================

local helpers = require("tests.helpers")
local it = helpers.it

local World = require("tests.support.metrics.engine.guard_world")

local TARGET = "atspi::1.7:/a"

local function world(options)
	options = options or {}
	options.opts = options.opts or {}
	if options.opts.window_policy == nil then
		options.opts.window_policy = function() return true end
	end
	return World.new(options)
end

--- A guard whose focused text field is joined and admitted.
local function joined(options)
	local guard, state = world(options)
	state.join()
	return guard, state
end

--- A guard in the window mode, with its retained output owner.
local function window_owned(options)
	local guard, state = world(options)
	helpers.assert_eq(select(2, guard.text_automation()), "window")
	local owner = guard.capture_text_owner()
	helpers.assert_true(owner ~= nil and owner.cached())
	return guard, state, owner
end

helpers.describe("The claimed target of a key", function()
	it("is none before any admission", function()
		local guard = world()
		helpers.assert_eq(guard.admitted_text_identity(), nil)
	end)

	it("is the joined field once admitted, until the detector moves", function()
		local guard, state = joined()
		helpers.assert_eq(guard.blocks_text(), false)
		helpers.assert_eq(guard.admitted_text_identity(), TARGET)
		state.epoch = state.epoch + 1
		helpers.assert_eq(guard.admitted_text_identity(), nil)
	end)

	it("is never one of a protected context, whatever the detector answers", function()
		local guard, state = joined()
		state.protected = true
		state.secure_answer = function() return false end
		guard.blocks_text()
		helpers.assert_eq(guard.admitted_text_identity(), nil)
	end)
end)

helpers.describe("The AI text target", function()
	it("is none for a field the detector calls secure", function()
		local guard, state = joined()
		helpers.assert_eq(guard.focused_text_identity(), TARGET)
		state.secure_answer = function() return true end
		helpers.assert_eq(guard.focused_text_identity(), nil)
		helpers.assert_eq(guard.capture_field_owner(), nil)
	end)

	it("asks the worker nothing once the detector has left the field", function()
		local guard, state = joined()
		state.epoch = state.epoch + 1
		local barriers = #state.barriers
		helpers.assert_eq(guard.focused_text_identity(), nil)
		helpers.assert_eq(#state.barriers, barriers)
	end)

	it("is none when the detector moves while the worker answers", function()
		local guard, state = joined()
		state.on_barrier = function() state.epoch = state.epoch + 1 end
		helpers.assert_eq(guard.focused_text_identity(), nil)
	end)

	it("is not asked again from inside its own question", function()
		local guard, state = joined()
		local inner = "unasked"
		state.on_barrier = function()
			state.on_barrier = nil
			inner = guard.focused_text_identity()
		end
		helpers.assert_eq(guard.focused_text_identity(), TARGET)
		helpers.assert_eq(inner, nil)
	end)
end)

helpers.describe("An output owner of an admitted field", function()
	it("lapses when the field turns secure without moving", function()
		local guard, state = joined()
		local owner = guard.capture_field_owner()
		helpers.assert_true(owner.current())
		state.secure_answer = function() return true end
		helpers.assert_eq(owner.current(), false)
	end)

	it("is refused to a detector that cannot say what it judged, without a query", function()
		local guard, state = joined({ without = { "getVerdict" } })
		local barriers = #state.barriers
		helpers.assert_eq(guard.capture_field_owner(), nil)
		helpers.assert_eq(#state.barriers, barriers)
	end)

	it("is refused over a replaced watcher port, which is not called", function()
		local guard, state = joined()
		local asked = 0
		state.watch.barrier = function() asked = asked + 1; return World.field() end
		helpers.assert_eq(guard.capture_field_owner(), nil)
		helpers.assert_eq(asked, 0)
	end)

	it("is preferred to a window owner once the field is joined", function()
		local guard, state = window_owned()
		state.join()
		local owner = guard.capture_text_owner()
		helpers.assert_true(owner ~= nil)
		helpers.assert_eq(select(2, guard.text_automation()), "field")
		helpers.assert_true(owner.current())
	end)
end)

helpers.describe("An output owner of the window mode", function()
	it("is none for a destination named by an action", function()
		local guard = world()
		guard.text_automation()
		helpers.assert_eq(guard.capture_text_owner(TARGET), nil)
	end)

	it("outlives the first read of the field's context", function()
		local guard, state, owner = window_owned()
		state.notify = false
		guard.refresh(true)
		helpers.assert_true(owner.cached())
	end)

	it("never comes back after a failed read, a retry and a navigation", function()
		local guard, state = world()
		state.notify = false
		guard.refresh(true)
		state.answer(nil, false)
		guard.refresh(true)
		guard.text_automation()
		local owner = guard.capture_text_owner()
		state.now = state.now + 1000
		guard.refresh(true)
		helpers.assert_eq(owner.cached(), false)
		guard.invalidate()
		helpers.assert_eq(owner.cached(), false)
	end)

	it("lapses at a navigation, and then asks the worker nothing", function()
		local guard, state, owner = window_owned()
		guard.invalidate()
		state.now = state.now + 250
		local pumps = state.pumps
		helpers.assert_eq(owner.cached(), false)
		helpers.assert_eq(owner.current(), false)
		helpers.assert_eq(state.pumps, pumps)
	end)

	it("stays lapsed once the mode was published closed", function()
		local allows = true
		local guard, _, owner = window_owned({ opts = { window_policy = function() return allows end } })
		allows = false
		guard.text_automation()
		allows = true
		helpers.assert_eq(owner.cached(), false)
	end)

	it("lapses on a password field seen by a check that published nothing", function()
		local guard, state, owner = window_owned()
		state.notify = false
		state.field = World.field("/pw", World.PASSWORD)
		helpers.assert_true(guard.blocks_text())
		helpers.assert_eq(owner.cached(), false)
	end)

	it("does not answer for a field that was joined meanwhile", function()
		local _, state, owner = window_owned()
		state.join()
		helpers.assert_eq(owner.current(), false)
	end)
end)
