--- _shared/tests/lua/shortcuts/sequence_session_contract.lua

--- Drives the shared sequence session (shortcuts/engine/sequences/session.lua)
--- through fake driver dependencies: the clock, the timer, the action runner,
--- the replay and the which-key display. macOS and Linux register it, so the
--- effects of a decision cannot differ between the two Lua drivers.
--- A session over fake dependencies, with the record of every effect.
local function new_harness(Session, bindings, overrides)
	local h = { now = 0, timers = {}, fired = {}, replayed = {}, shown = {}, hidden = 0, unknown = {}, warnings = {} }
	local options = {
		bindings = bindings, groups = { ["seq-leader-w"] = "Windows" }, leader = "alt_space",
		unknown = "pass", hints_on = true, hint_wait_ms = 400,
		double_window_ms = 300, step_wait_ms = 1500, modifier_tap_max_ms = 500,
	}
	for key, value in pairs(overrides or {}) do options[key] = value end
	h.session = Session.new(options, {
		tag = "test",
		logger = {
			warn = function(_, fmt, ...) h.warnings[#h.warnings + 1] = string.format(fmt, ...) end,
			debug = function() end,
		},
		now = function() return h.now end,
		schedule = function(fn, delay) h.timers[#h.timers + 1] = { at = h.now + delay, fn = fn } end,
		fire = function(action, binding_id) h.fired[#h.fired + 1] = action .. "@" .. binding_id end,
		replay = function(step) h.replayed[#h.replayed + 1] = step end,
		hints_on = function(entries, path) h.shown[#h.shown + 1] = { entries = entries, path = path } end,
		hide_hints = function() h.hidden = h.hidden + 1 end,
		report_unknown = function(path) h.unknown[#h.unknown + 1] = table.concat(path, " ") end,
	})
	--- Advances the clock, running every timer due by then, in order.
	function h.advance(to)
		h.now = to
		local again = true
		while again do
			again = false
			for index, timer in ipairs(h.timers) do
				if timer.at <= to then
					table.remove(h.timers, index)
					timer.fn()
					again = true
					break
				end
			end
		end
	end
	--- Taps a modifier alone: down at `at`, up `hold` ms later.
	function h.tap(role, at, hold)
		h.advance(at)
		h.session:modifier(role, true)
		h.advance(at + (hold or 60))
		h.session:modifier(role, false)
	end
	return h
end

--- Modifiers tapped alone.
local function modifier_taps(helpers, harness)
	helpers.describe("shortcut sequence session: modifiers tapped alone", function()
		helpers.it("(sequence-session) a modifier tapped alone twice fires its double tap", function()
			local h = harness({ { trigger = "double-shift", action = "palette" } })
			h.tap("shift", 0)
			h.tap("shift", 200)
			helpers.assert_eq(h.fired, { "palette@sequence__double-shift" })
		end)

		helpers.it("(sequence-session) Shift held for a capital is no tap", function()
			local h = harness({ { trigger = "double-shift", action = "palette" } })
			h.session:modifier("shift", true)
			h.session:key_down()
			h.advance(80)
			h.session:modifier("shift", false)
			h.tap("shift", 150)
			helpers.assert_eq(h.fired, {})
			h.tap("shift", 300)
			helpers.assert_eq(h.fired, { "palette@sequence__double-shift" })
		end)

		helpers.it("(sequence-session) a modifier held past the lone-tap window is no tap", function()
			local h = harness({ { trigger = "double-shift", action = "palette" } })
			h.tap("shift", 0)
			h.tap("shift", 100, 600)
			helpers.assert_eq(h.fired, {})
		end)

		helpers.it("(sequence-session) a chord of two modifiers is no tap of either", function()
			local h = harness({ { trigger = "double-shift", action = "palette" } })
			for _, at in ipairs({ 0, 200 }) do
				h.advance(at)
				h.session:modifier("primary", true)
				h.session:modifier("shift", true)
				h.advance(at + 50)
				h.session:modifier("shift", false)
				h.session:modifier("primary", false)
			end
			helpers.assert_eq(h.fired, {})
		end)
	end)
end

--- A sequence that waits.
local function waiting_sequences(helpers, harness)
	helpers.describe("shortcut sequence session: a sequence that waits", function()
		helpers.it("(sequence-session) the which-key list shows after its delay, named by group", function()
			local h = harness({
				{ trigger = "seq-leader-w-v", action = "split_vertical" },
				{ trigger = "seq-leader-t", action = "title_case" },
			})
			helpers.assert_true(h.session:press("alt_space"))
			h.advance(399)
			helpers.assert_eq(#h.shown, 0, "no list before the delay")
			h.advance(400)
			helpers.assert_eq(#h.shown, 1)
			helpers.assert_eq(h.shown[1].path, { "leader" })
			helpers.assert_eq(h.shown[1].entries[2].group, "Windows")
			helpers.assert_eq(h.shown[1].entries[1].action, "title_case")
			helpers.assert_true(h.session:press("w"))
			helpers.assert_eq(#h.shown, 2, "the list follows the group")
			helpers.assert_true(h.session:press("v"))
			helpers.assert_eq(h.fired, { "split_vertical@sequence__seq-leader-w-v" })
			helpers.assert_eq(h.hidden, 1, "the list is hidden once the sequence ends")
		end)

		helpers.it("(sequence-session) a quick sequence never shows the list", function()
			local h = harness({ { trigger = "seq-primary_k-s", action = "save" } })
			h.session:press("primary_k")
			h.advance(100)
			h.session:press("s")
			h.advance(2000)
			helpers.assert_eq(#h.shown, 0)
			helpers.assert_eq(h.hidden, 0)
		end)

		helpers.it("(sequence-session) the step timeout ends the wait and hides the list", function()
			local h = harness({ { trigger = "seq-primary_k-s", action = "save" } })
			h.session:press("primary_k")
			h.advance(1000)
			helpers.assert_eq(#h.shown, 1)
			h.advance(1501)
			helpers.assert_eq(h.hidden, 1)
			helpers.assert_true(not h.session:press("s"), "a late step is let through")
		end)

		helpers.it("(sequence-session) a swallowed first press is replayed by the timer", function()
			local h = harness({ { trigger = "double-primary_c", action = "copy_twice", swallow = true } })
			helpers.assert_true(h.session:press("primary_c"))
			h.advance(300)
			helpers.assert_eq(h.replayed, {})
			h.advance(301)
			helpers.assert_eq(h.replayed, { "primary_c" })
		end)
	end)
end

--- Claims, stale timers and refusals.
local function decisions(helpers, harness)
	helpers.describe("shortcut sequence session: claims, stale timers and refusals", function()
		helpers.it("(sequence-session) a tap the tap-hold engine claims is no step and ends the run", function()
			local h = harness({ { trigger = "double-shift", action = "palette" } })
			--- One lone tap of a Shift key, 40 ms long, ending at `at`.
			local function tap(at, claimed)
				h.advance(at - 40)
				h.session:modifier("shift", true, {})
				h.advance(at)
				h.session:modifier("shift", false, { claimed = claimed })
			end
			tap(100, false)
			tap(200, true)
			tap(300, false)
			helpers.assert_eq(h.fired, {}, "free, claimed, free is no double tap")
			tap(400, false)
			helpers.assert_eq(h.fired, { "palette@sequence__double-shift" }, "two free taps in a row are")
		end)

		helpers.it("(sequence-session) a timer armed before a newer decision is stale", function()
			local h = harness({ { trigger = "double-primary_c", action = "copy_twice", swallow = true } })
			h.session:press("primary_c")
			h.advance(100)
			h.session:press("primary_c")
			h.advance(2000)
			helpers.assert_eq(h.replayed, {})
			helpers.assert_eq(h.fired, { "copy_twice@sequence__double-primary_c" })
		end)

		helpers.it("(sequence-session) an unknown continuation is reported when asked", function()
			local h = harness({ { trigger = "seq-primary_k-s", action = "save" } }, { unknown = "report" })
			h.session:press("primary_k")
			helpers.assert_true(h.session:press("x"))
			helpers.assert_eq(h.unknown, { "primary_k x" })
		end)

		helpers.it("(sequence-session) an ordinary key is no candidate while nothing waits", function()
			local h = harness({ { trigger = "seq-primary_k-s", action = "save" } })
			helpers.assert_true(not h.session:is_candidate("v"))
			helpers.assert_true(h.session:is_candidate("k"))
			h.session:press("primary_k")
			helpers.assert_true(h.session:is_candidate("v"))
		end)

		helpers.it("(sequence-session) a binding problem is logged by trigger", function()
			local h = harness({
				{ trigger = "seq-primary_k-s", action = "save" },
				{ trigger = "seq-primary_k-s-t", action = "other" },
			})
			helpers.assert_eq(#h.warnings, 1)
			helpers.assert_true(h.warnings[1]:find("seq-primary_k-s-t", 1, true) ~= nil)
			helpers.assert_true(h.warnings[1]:find("prefix", 1, true) ~= nil)
		end)

		helpers.it("(sequence-session) stop ends the wait, hides the list and refuses input", function()
			local h = harness({ { trigger = "seq-primary_k-s", action = "save" } })
			h.session:press("primary_k")
			h.advance(500)
			h.session:stop()
			helpers.assert_eq(h.hidden, 1)
			h.advance(5000)
			helpers.assert_true(not pcall(h.session.press, h.session, "s"))
		end)
	end)
end

--- @param helpers table Actual driver assertion helpers.
--- @param Session table The shared session module.
--- @return function harness (bindings, overrides) -> a session over fakes, for the release chord's contract.
return function(helpers, Session)
	local function harness(bindings, overrides) return new_harness(Session, bindings, overrides) end
	modifier_taps(helpers, harness)
	waiting_sequences(helpers, harness)
	decisions(helpers, harness)
	return harness
end
