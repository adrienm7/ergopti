--- tests/unit/platform/input/keyboard_hook/lifecycle/test_start_refusals.lua

--- ==============================================================================
--- MODULE: When A Capture Must Not Start
--- DESCRIPTION:
--- A grab without a way to put the keys back, without a layout to read them or
--- on the wrong device costs the user the keyboard. Every condition the hook
--- checks first is broken here one at a time: the start is refused, says so,
--- and leaves no device open.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT, MOUSE = "/dev/input/event1", "/dev/input/event2", "/dev/input/event7"

--- The slots still open, sorted.
--- @param w table
--- @return table
local function open_slots(w)
	local open = {}
	for slot in pairs(w.kernel) do open[#open + 1] = slot end
	table.sort(open)
	return open
end

--- Starts a hook after `prepare` and requires a clean refusal.
--- @param name string What is broken.
--- @param options table Session options.
--- @param prepare function|nil Breaks one thing on the world.
--- @param quiet boolean|nil The refusal answers false without an error line.
local function refuses(name, options, prepare, quiet)
	options.idle, options.keyboards = true, options.keyboards or { LEFT, RIGHT }
	Session.run(options, function(w)
		if prepare then prepare(w) end
		local answer = w.hook.start(w.start_options)
		helpers.assert_true(not answer, name .. ": the start must be refused")
		helpers.assert_eq(w.hook.isRunning(), false, name .. ": and nothing runs")
		helpers.assert_eq(open_slots(w), {}, name .. ": no device may stay open")
		if not quiet then helpers.assert_true(w.lines("error") >= 1, name .. ": the reason must be logged") end
	end)
end





-- ====================================
-- ====================================
-- ======= 1/ Before any device =======
-- ====================================
-- ====================================

helpers.describe("keyboard hook: a start refused before it opens a device", function()
	helpers.it("refuses options it cannot honour", function()
		refuses("an unknown layout family", { start = { layout = "dvorak" } })
		refuses("a hold policy that is no function", { start = { onHoldAdmission = true } }, nil, true)
		refuses("an unknown number-row order", { start = { numberRowMode = "sideways" } }, nil, true)
		refuses("a publisher that is no function", { start = { onCaptureReacquired = true } })
		refuses("a grab with no way to put keys back", { start = { onEmitRaw = "emit" } })
	end)

	helpers.it("refuses managed capture when the reader is not the original one", function()
		refuses("a reader loaded before the hook", { managed = true, warm_reader = true })
		refuses("a replaced reader port", { managed = true }, function(w) w.reader.grab = function() return true end end)
	end)

	helpers.it("says that the reader is not the original one", function()
		for _, warm in ipairs({ true, false }) do
			Session.run({ idle = true, managed = true, warm_reader = warm }, function(w)
				if not warm then w.reader.grab = function() return true end end
				w.hook.start(w.start_options)
				helpers.assert_eq(w.said[#w.said], "start(): original Reader authority is unavailable — refusing managed capture.")
			end)
		end
	end)

	helpers.it("needs no right on the output for a recorder", function()
		local function starts(label, prepare)
			Session.run({ idle = true }, function(w)
				prepare(w)
				helpers.assert_eq({ w.hook.start(w.start_options), w.hook.isRunning() }, { true, true }, label)
			end)
		end
		starts("the writer disowns its broker", function(w) w.unbound = true end)
		starts("the broker directory was replaced", function(w) w.brokers.for_channel = function() return w.broker, w.binding end end)
		starts("another broker than the last session's", function(w)
			w.hook.start(w.start_options)
			w.hook.stop()
			w.start_options.outputBroker = w.brokers.controlled()
		end)
	end)

	helpers.it("names the step that failed for a reader it does not own", function()
		Session.run({ idle = true, warm_reader = true }, function(w)
			w.refused.open["keyboard:" .. LEFT] = true
			w.hook.start(w.start_options)
			helpers.assert_eq(w.hook.last_stop(), { deliberate = false, reason = "emergency_stop", detail = "startup source publication refused" })
		end)
	end)

	helpers.it("refuses to capture without a readable layout", function()
		refuses("no keymap", {}, function(w) w.on.is_ready = function() return false end end)
		refuses("a keymap that cannot be reset", {}, function(w)
			w.on.reset_state = function() return false, "no state" end
		end)
	end)

	helpers.it("refuses a missing output broker only when one is required", function()
		refuses("a required broker", { start = { requireOutputBroker = true } }, function(w) w.broker = nil end)
		Session.run({ idle = true }, function(w)
			w.broker = nil
			helpers.assert_eq(w.hook.start(w.start_options), true, "a recorder needs no native broker")
			w.type(LEFT, { 30, 1 })
			helpers.assert_eq(w.hook.held_forwarded_keys(), { 30 }, "and still forwards keys")
		end)
	end)

	helpers.it("refuses managed capture whose output is not the writer's own broker", function()
		refuses("a broker the writer disowns", { managed = true }, function(w) w.unbound = true end)
		refuses("another broker than the writer's", { managed = true }, function(w)
			w.start_options.outputBroker = w.brokers.controlled()
		end)
		refuses("an output that is no longer current", { managed = true }, function(w) w.output.current = false end)
		refuses("an output that cannot be asked", { managed = true }, function(w)
			w.on.output_current = function() error("controlled output failure", 0) end
		end)
	end)
end)

helpers.describe("keyboard hook: the outputs and devices a start refuses", function()
	helpers.it("refuses devices that are missing, unreadable or not keyboards", function()
		refuses("no keyboard at all", { keyboards = {} })
		refuses("the second keyboard is unreadable", {}, function(w) w.refused.available[RIGHT] = true end)
		refuses("the second node is no keyboard", {}, function(w) w.refused.kind[RIGHT] = true end)
		refuses("nothing can tell a keyboard", {}, function(w) w.finder.is_interceptable_key_device = nil end)
		refuses("nor in observe mode", { observe = true }, function(w) w.finder.is_key_device = nil end)
		refuses("a node named by the user", { start = { device = MOUSE } }, function(w) w.refused.kind[MOUSE] = true end)
	end)

	helpers.it("asks each mode's own question about every device", function()
		for observe, question in pairs({ [false] = "interceptable ", [true] = "key " }) do
			Session.run({ observe = observe, idle = true, keyboards = { LEFT, RIGHT } }, function(w)
				helpers.assert_eq(w.hook.start(w.start_options), true)
				helpers.assert_eq(w.validated, { question .. LEFT, question .. RIGHT },
					"a grab takes the whole device, so it needs the stricter answer")
			end)
		end
	end)

	helpers.it("does not start when reading the window ended this start", function()
		refuses("a stop during the start", {}, function(w)
			package.loaded["platform.focus.window_info"].getFocused = function() w.hook.stop() end
		end, true)
	end)
end)





-- ========================================
-- ========================================
-- ======= 2/ While opening devices =======
-- ========================================
-- ========================================

helpers.describe("keyboard hook: a start refused while it opens devices", function()

	helpers.it("closes the first keyboard when the second cannot be opened or grabbed", function()
		for _, warm in ipairs({ false, true }) do
			refuses("an open refused", { warm_reader = warm }, function(w) w.refused.open["keyboard:" .. RIGHT] = true end)
			refuses("a grab refused", { warm_reader = warm }, function(w) w.refused.grab["keyboard:" .. RIGHT] = true end)
		end
		refuses("a managed open refused", { managed = true }, function(w) w.refused.open["keyboard:" .. RIGHT] = true end)
	end)

	helpers.it("closes the opened keyboards when a port raises", function()
		refuses("a raising grab", {}, function(w)
			w.on.grab = function(grab, slot)
				if slot == "keyboard:" .. RIGHT then error("controlled grab failure", 0) end
				return grab(slot)
			end
		end, true)
	end)

	helpers.it("needs the lights of a managed keyboard, not of another", function()
		local function unreadable(w) w.on.active_leds = function() return nil, "no light" end end
		refuses("unreadable lights", { managed = true }, unreadable)
		Session.run({ idle = true }, function(w)
			unreadable(w)
			helpers.assert_eq(w.hook.start(w.start_options), true, "an unmanaged keyboard types without them")
		end)
	end)

	helpers.it("needs a cleanup lease on every managed device", function()
		for _, slot in ipairs({ "keyboard:" .. RIGHT, "pointer:" .. MOUSE }) do
			Session.run({ idle = true, managed = true, keyboards = { LEFT, RIGHT }, pointers = { MOUSE },
				start = { onClick = function() end } }, function(w)
				w.refused.lease[slot] = true
				helpers.assert_eq(w.hook.start(w.start_options), false, "a device nobody could give back")
				helpers.assert_eq({ w.reader.is_open("keyboard:" .. LEFT), w.reader.is_grabbed(slot) }, { false, false }, "is never grabbed")
			end)
		end
		Session.run({ idle = true }, function(w)
			w.refused.lease["keyboard:" .. LEFT] = true
			helpers.assert_eq(w.hook.start(w.start_options), true, "an unmanaged keyboard closes by its slot")
		end)
	end)

	helpers.it("loses a mouse it cannot open, but never in managed capture", function()
		local clicks = { onClick = function() end }
		refuses("a managed mouse", { managed = true, pointers = { MOUSE }, start = clicks }, function(w)
			w.refused.open["pointer:" .. MOUSE] = true
		end, true)
		Session.run({ idle = true, pointers = { MOUSE }, start = clicks }, function(w)
			w.refused.open["pointer:" .. MOUSE] = true
			helpers.assert_eq(w.hook.start(w.start_options), true, "hotstrings expand without a mouse")
			helpers.assert_eq(w.lines("warn"), 1, "and the log says clicks are not seen")
		end)
	end)

end)





-- ====================================
-- ====================================
-- ======= 3/ The opened device =======
-- ====================================
-- ====================================

helpers.describe("keyboard hook: what the opened device must be able to do", function()

	local RELATIVE_AXES = 0x120013 + 4

	helpers.it("refuses to grab a device whose events the output cannot carry", function()
		refuses("a mouse behind a keyboard's path", {}, function(w) w.masks[RIGHT] = RELATIVE_AXES end)
		Session.run({ observe = true, idle = true }, function(w)
			w.masks[LEFT] = RELATIVE_AXES
			helpers.assert_eq(w.hook.start(w.start_options), true, "observing it takes nothing from the desktop")
		end)
	end)

	helpers.it("refuses when the question gets no trustworthy answer", function()
		local function asked(answer) return function(w) w.on.event_capabilities = function(query, slot) return answer(w, query, slot) end end end
		refuses("no answer", {}, asked(function() return nil, "query failed" end))
		refuses("a raising query", {}, asked(function() error("controlled query failure", 0) end))
		refuses("no reader port", {}, function(w) w.reader.event_capabilities = nil end)
		refuses("another reader port", {}, function(w) w.reader.event_capabilities = function() return 3 end end)
		refuses("a port replaced while it answers", {}, asked(function(w, query, slot)
			w.reader.event_capabilities = function() return 3 end
			return query(slot)
		end))
	end)

	helpers.it("refuses when the policy is missing, raises or changes under the question", function()
		refuses("no policy", {}, function(w) w.finder.is_interceptable_event_mask = nil end)
		refuses("a raising policy", {}, function(w)
			w.finder.is_interceptable_event_mask = function() error("controlled policy failure", 0) end
		end)
		refuses("a policy that does not say true", {}, function(w)
			w.finder.is_interceptable_event_mask = function() return "maybe" end
		end)
		refuses("a policy replaced while it answers", {}, function(w)
			w.finder.is_interceptable_event_mask = function()
				w.finder.is_interceptable_event_mask = function() return true end
				return true
			end
		end)
		refuses("a finder replaced while it answers", {}, function(w)
			w.finder.is_interceptable_event_mask = function()
				package.loaded["hotstrings.engine.device_finder"] = { is_interceptable_event_mask = w.finder.is_interceptable_event_mask }
				return true
			end
		end)
	end)

end)
