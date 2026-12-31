--- tests/unit/hotstrings/engine/injector/test_injector_a_admission.lua

--- ==============================================================================
--- MODULE: Plan And Destination Admissions Around The Erase
--- DESCRIPTION:
--- The layout plan and the retained destination are retired at each fence of one
--- transaction: preflight, first key, and each key after it. A refusal must
--- come before the trigger is erased whenever it is already knowable then.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.injector_a_world")
local Errors = require("diagnostics._generated.adapter_errors")

local STALE = Errors.PROGRAMMABLE_PUBLICATION_STALE
local PLAN = "layout plan is no longer current"

--- Injects over one erased character under a retained destination, running
--- `arm(w, injector, publication)` after the preflight.
local function armed(w, injector, arm)
	local publication = World.publication(w)
	injector.set_output_observer(function() end, function() arm(w, injector) end)
	return injector.inject(1, "a", false, nil, publication)
end

local function refused(w, result, reason)
	helpers.assert_eq(result.ok, false)
	helpers.assert_eq(result.error, reason)
	helpers.assert_eq(w.events, {}, "the trigger is still there")
end

--- A plan check refusing only the live (`live`) or only the cached reads.
local function plan_refusing(mode_cached, answer)
	return function(_, cached)
		if (cached == true) == mode_cached then return answer() end
	end
end

local ANSWERS = {
	{ "answers no", function() return false end },
	{ "raises", function() error("keymap gone", 0) end },
}

helpers.describe("injector: a plan that went stale", function()
	for _, mode in ipairs({ { "cached", true }, { "live", false } }) do
		for _, answer in ipairs(ANSWERS) do
			helpers.it("refuses at preflight when the " .. mode[1] .. " check " .. answer[1], function()
				World.with(nil, function(w, injector)
					local retired = false
					injector.set_output_observer(function() end, function() retired = true end)
					w.on.plan_current = plan_refusing(mode[2], answer[2])
					local result = injector.inject(1, "a")
					refused(w, result, PLAN)
					helpers.assert_eq(result.failed_phase, "replacement preflight")
					helpers.assert_eq(retired, false, "nothing was mutated, so no typed buffer is retired")
				end)
			end)
		end
	end

	helpers.it("erases nothing once the plan retired after the preflight", function()
		World.with(nil, function(w, injector)
			local result = armed(w, injector, function() w.on.plan_current = plan_refusing(true, ANSWERS[1][2]) end)
			refused(w, result, PLAN)
		end)
	end)

	helpers.it("seals the plan in RAM after the destination fence of each key", function()
		World.with(nil, function(w, injector)
			local publication = World.publication(w)
			w.on["30:0"] = function()
				w.on.publication_cached = function()
					w.on.plan_current = plan_refusing(true, ANSWERS[1][2])
				end
			end
			local result = injector.inject(0, "a", false, ".", publication)
			helpers.assert_eq(result.error, PLAN)
			helpers.assert_eq(w.events, { "30:1", "30:0" })
		end)
	end)
end)

helpers.describe("injector: the seals between two observations", function()
	helpers.it("queries the hook for nothing once the cached check moved the channel", function()
		World.with(nil, function(w, injector)
			local result = armed(w, injector, function()
				w.on.plan_current = function() injector._set_uinput(World.channel(w)) end
			end)
			refused(w, result, "replacement preparation is no longer current")
			helpers.assert_eq(w.calls.held_text, nil)
		end)
	end)

	helpers.it("queries the hook for nothing once an owner changed after the preflight", function()
		World.with(nil, function(w, injector)
			local result = armed(w, injector, function() injector._set_uinput(World.channel(w)) end)
			refused(w, result, "replacement preparation is no longer current")
			helpers.assert_eq(w.calls.held_text, nil)
			helpers.assert_eq(w.calls.publication_cached, 2, "a moved channel is refused before the field is asked")
		end)
	end)

	helpers.it("checks no plan once the cached fence moved the channel", function()
		World.with(nil, function(w, injector)
			local checks
			local result = armed(w, injector, function()
				checks = w.calls.current_cached
				w.on.publication_cached = function() injector._set_uinput(World.channel(w)) return true end
			end)
			refused(w, result, "replacement preparation is no longer current")
			helpers.assert_eq(w.calls.current_cached, checks)
		end)
	end)

	helpers.it("asks no cached fence once the live plan check moved the channel", function()
		World.with(nil, function(w, injector)
			local publication = World.publication(w)
			w.on.plan_current = plan_refusing(false, function() injector._set_uinput(World.channel(w)) end)
			helpers.assert_eq(injector.inject(1, "a", false, nil, publication).ok, false)
			helpers.assert_eq(w.calls.publication_cached, nil)
		end)
	end)

	helpers.it("checks no plan once the live field read moved the channel", function()
		World.with(nil, function(w, injector)
			local publication = World.publication(w)
			w.on.publication_current = function() injector._set_uinput(World.channel(w)) return true end
			helpers.assert_eq(injector.inject(1, "a", false, nil, publication).ok, false)
			helpers.assert_eq(w.calls.current_live, nil)
		end)
	end)
end)

helpers.describe("injector: a destination that left", function()
	helpers.it("releases no held modifier once the cached fence refuses", function()
		World.with(nil, function(w, injector)
			w.held.text = { 42 }
			local result = armed(w, injector, function() w.field.cached = false end)
			refused(w, result, STALE)
			helpers.assert_eq(w.calls.held_text, nil)
		end)
	end)

	helpers.it("reads the field a fixed number of times, however long the text", function()
		local reads = {}
		for index, text in ipairs({ "a", "abcabc" }) do
			World.with(nil, function(w, injector)
				helpers.assert_eq(injector.inject(1, text, false, nil, World.publication(w)).ok, true)
				reads[index] = w.calls.publication_current
			end)
		end
		helpers.assert_eq(reads, { 2, 2 }, "a field read costs about a millisecond; keys use the RAM fence")
	end)

	helpers.it("gives CapsLock back after the destination left mid text", function()
		World.with(nil, function(w, injector)
			w.caps = true
			local publication = World.publication(w)
			w.on["30:1"] = function() w.field.cached = false end
			helpers.assert_eq(injector.inject(0, "ab", false, nil, publication).error, STALE)
			helpers.assert_eq(w.events, { "58:1", "58:0", "30:1", "30:0", "58:1", "58:0" })
			helpers.assert_eq(w.stops, {})
		end)
	end)

	helpers.it("releases no modifier of a selected rewrite whose field left before it ran", function()
		World.with(nil, function(w, injector)
			local stage = injector.prepare_selected("a", World.publication(w))
			helpers.assert_eq(stage.prepare(), true)
			w.held.text = { 42 }
			injector.set_output_observer(function() end, function() w.field.current = false end)
			helpers.assert_eq(stage.payload().ok, false)
			helpers.assert_eq(w.events, {})
		end)
	end)

	helpers.it("presses no further key of an output made of keys alone", function()
		World.with(nil, function(w, injector)
			local publication = World.publication(w)
			w.on["105:0"] = function() w.field.cached = false end
			local result = injector.inject_template(0, { { left = 3 } }, publication)
			helpers.assert_eq(result.error, STALE)
			helpers.assert_eq(w.events, { "105:1", "105:0" })
		end)
	end)

	helpers.it("reports success with no error and keeps the reason of a refusal", function()
		World.with(nil, function(w, injector)
			local result = injector.inject(0, "a", true)
			helpers.assert_eq(result.ok, true)
			helpers.assert_eq(result.error, nil)
			w.fail["30:1"] = true
			helpers.assert_eq(injector.inject(0, "a", true).error, "private replacement failed")
			helpers.assert_eq(injector.inject(0, "a", false, nil, {
				current = function() return false end, cached = function() return false end,
			}).error, STALE)
		end)
	end)
end)

helpers.describe("injector: what a transaction reports", function()
	helpers.it("logs only a mutation observer that failed", function()
		World.with(nil, function(w, injector)
			injector.set_output_observer(function() end, function() end)
			injector.inject(0, "a")
			helpers.assert_eq(World.logged(w, "mutation observer"), nil)
		end)
		World.with(nil, function(w, injector)
			injector.set_output_observer(function() end, function() error("buffer gone", 0) end)
			helpers.assert_eq(injector.inject(0, "a").ok, true)
			helpers.assert_true(World.logged(w,
				"error hotstrings.engine.injector The mutation observer failed: buffer gone.") ~= nil)
		end)
	end)

	helpers.it("counts the expansion and each key event it wrote", function()
		World.with(nil, function(w, injector)
			injector.inject(1, "a")
			helpers.assert_eq(w.perf.counts, { ["hotstring.expansions"] = 1, ["output.uinput_events"] = 4 })
			helpers.assert_eq(w.perf.spans[1], "output.uinput_write clock")
			helpers.assert_eq(#w.perf.spans, 4)
			helpers.assert_eq(w.perf.done, { "hotstring.expand trace:hotstring.expand inject(), 4 event(s)" })
		end)
	end)

	helpers.it("marks a failed expansion in its timing line", function()
		World.with(nil, function(w, injector)
			w.fail["30:1"] = true
			injector.inject(0, "a")
			helpers.assert_eq(w.perf.done, { "hotstring.expand trace:hotstring.expand inject(), 1 event(s), failed" })
		end)
	end)

	helpers.it("queues characters only while an injection is in flight", function()
		World.with(nil, function(_, injector)
			injector._queue_char("x")
			helpers.assert_eq(injector._end_injection(), {})
		end)
	end)
end)
