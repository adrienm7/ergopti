--- tests/unit/ai/engine/local_servers/test_discovery_lifecycle_mutation.lua

--- ==============================================================================
--- MODULE: Local Discovery Controller Lifecycle
--- DESCRIPTION:
--- Pins construction refusals, view order changes, sweep fencing, observer
--- containment, cache age and pause bookkeeping of
--- ai.engine.local_servers.discovery.
--- ==============================================================================

local helpers = require("tests.helpers")
local Discovery = require("ai.engine.local_servers.discovery")

local UP = { ok = true, status = 200, body = '{"data":[{"id":"m"}]}' }

--- Builds a controller with a settable clock and recorded ports.
--- @return table world
local function world()
	local w = { clock = 100, max_age = 10, errors = {}, published = {}, settles = {}, tickets = {}, probed = {} }
	w.controller = Discovery.new({ order = { "a", "b" },
		clock = function() return w.clock end, max_age = function() return w.max_age end,
		on_publish = function(fresh, changed) w.published[#w.published + 1] = { fresh = fresh, changed = changed } end,
		on_error = function(kind, detail, id) w.errors[#w.errors + 1] = { kind, detail, id } end })
	w.probe = function(target, settle, ticket)
		w.probed[#w.probed + 1] = target
		w.settles[target.id], w.tickets[target.id] = settle, ticket
		return true
	end
	function w.sweep(on_done, targets)
		return w.controller.sweep(targets or { { id = "a", base_url = "u1" }, { id = "b", base_url = "u2" } },
			w.probe, on_done)
	end
	function w.answer_all()
		w.sweep(); w.settles.a(UP); w.settles.b(UP)
	end
	return w
end





-- =====================================
-- =====================================
-- ======= 1/ Construction =============
-- =====================================
-- =====================================

helpers.describe("local discovery construction", function()
	local function options(overrides)
		local made = { order = {}, clock = os.time, max_age = function() return 1 end }
		for key, value in pairs(overrides) do made[key] = value end
		return made
	end

	helpers.it("refuses each missing or untyped option with its reason", function()
		local cases = {
			{ nil, "options are required" }, { "x", "options are required" },
			{ options({ order = "a" }), "order is required" }, { options({ clock = 1 }), "clock is required" },
			{ options({ max_age = 1 }), "cache age is required" },
			{ options({ identities = "x" }), "identities must be a table" },
			{ options({ identities = false }), "identities must be a table" },
		}
		for _, case in ipairs(cases) do
			local err = helpers.assert_throws(function() Discovery.new(case[1]) end)
			helpers.assert_contains(tostring(err), case[2])
		end
	end)

	helpers.it("detaches the caller's order", function()
		local order = { "a" }
		local controller = Discovery.new(options({ order = order }))
		order[1] = "z"
		controller.sweep({ { id = "a" } }, function(_, settle) settle(UP); return true end)
		helpers.assert_eq(controller.detected(), { "a" })
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ View order ===============
-- =====================================
-- =====================================

helpers.describe("local discovery view order", function()
	helpers.it("refuses malformed orders", function()
		local controller = world().controller
		-- A hole under an unchanged length border
		local holed = { "a", "b", "c", "d", "e" }
		holed[2] = nil
		local cases = {
			{ { "a" }, "yes", "refresh must be boolean" }, { "a", nil, "view order is required" },
			{ { x = "a" }, nil, "must be an array" }, { { [0] = "z", "a" }, nil, "must be an array" },
			{ { "a", [1.5] = "b" }, nil, "must be an array" }, { { "a", [3] = "c" }, nil, "must be" },
			{ holed, nil, "must be complete" }, { { 5 }, nil, "must be unique" },
			{ { "" }, nil, "must be unique" }, { { "a", "a" }, nil, "must be unique" },
		}
		for _, case in ipairs(cases) do
			local err = helpers.assert_throws(function() controller.set_order(case[1], case[2]) end)
			helpers.assert_contains(tostring(err), case[3])
		end
	end)

	helpers.it("keeps the verdicts of an unchanged order", function()
		local w = world()
		w.answer_all()
		helpers.assert_eq(w.controller.set_order({ "a", "b" }), false)
		helpers.assert_eq(w.controller.set_order({ "a", "b" }, false), false)
		helpers.assert_eq(w.controller.detected(), { "a", "b" })
		helpers.assert_eq(w.controller.is_stale(), false)
	end)

	helpers.it("drops the verdicts for a reorder, a resize or a forced refresh", function()
		for _, case in ipairs({ { { "b", "a" } }, { { "a" } }, { { "a", "b", "c" } }, { { "a", "b" }, true } }) do
			local w = world()
			w.answer_all()
			helpers.assert_eq(w.controller.set_order(case[1], case[2]), true)
			helpers.assert_eq(w.controller.result("a"), nil)
			helpers.assert_eq(w.controller.is_stale(), true)
		end
	end)

	helpers.it("publishes the new order", function()
		local w = world()
		w.controller.set_order({ "b", "a" })
		w.answer_all()
		helpers.assert_eq(w.controller.detected(), { "b", "a" })
	end)

	helpers.it("fences the running sweep", function()
		local w = world()
		w.sweep()
		w.controller.set_order({ "a" })
		helpers.assert_eq(w.controller.is_sweeping(), false)
		w.settles.a(UP); w.settles.b(UP)
		helpers.assert_eq(#w.published, 0)
		helpers.assert_eq(w.tickets.a.is_current(), false)
	end)

	helpers.it("keeps only the remaining rows while paused and fences late answers", function()
		local w = world()
		w.answer_all()
		w.controller.pause()
		helpers.assert_eq(w.controller.set_order({ "a", "c" }), true)
		helpers.assert_eq(w.controller.result("a").models, { "m" })
		helpers.assert_eq(w.controller.result("b"), nil)
		helpers.assert_eq(w.controller.result("c"), nil)
		helpers.assert_eq(w.controller.is_held(), true)
		helpers.assert_eq(w.controller.is_sweeping(), false)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Sweeping =================
-- =====================================
-- =====================================

helpers.describe("local discovery sweeping", function()
	helpers.it("refuses malformed arguments", function()
		local controller = world().controller
		local probe = function() return true end
		for _, case in ipairs({ { "t", probe }, { {}, "p" }, { {}, nil } }) do
			local err = helpers.assert_throws(function() controller.sweep(case[1], case[2]) end)
			helpers.assert_contains(tostring(err), "targets and a probe are required")
		end
		local err = helpers.assert_throws(function() controller.sweep({}, probe, "done") end)
		helpers.assert_contains(tostring(err), "on_done must be a function")
	end)

	helpers.it("probes detached copies of every target field", function()
		local w = world()
		local target = { id = "a", base_url = "u", token = "t" }
		w.sweep(nil, { target })
		helpers.assert_true(w.probed[1] ~= target)
		helpers.assert_eq(w.probed[1], { id = "a", base_url = "u", token = "t" })
	end)

	helpers.it("publishes an empty sweep at once", function()
		local w = world()
		local seen
		helpers.assert_eq(w.sweep(function(changed) seen = changed end, {}), true)
		helpers.assert_eq(seen, false)
		helpers.assert_eq(w.published, { { fresh = {}, changed = false } })
		helpers.assert_eq(w.controller.is_sweeping(), false)
		helpers.assert_eq(w.controller.is_stale(), false)
	end)

	helpers.it("publishes only once every target answered, ignoring a double answer", function()
		local w = world()
		helpers.assert_eq(w.sweep(), true)
		w.settles.a(UP); w.settles.a(UP)
		helpers.assert_eq(#w.published, 0)
		helpers.assert_eq(w.controller.result("a"), nil)
		helpers.assert_eq(w.controller.is_sweeping(), true)
		helpers.assert_eq(w.controller.is_stale(), false, "a running sweep is not due again")
		w.settles.b(UP)
		helpers.assert_eq(#w.published, 1)
		helpers.assert_eq(w.published[1].changed, true)
		helpers.assert_eq(w.published[1].fresh, {
			a = { status = "up", base_url = "u1", models = { "m" } },
			b = { status = "up", base_url = "u2", models = { "m" } },
		})
	end)

	helpers.it("expires the logical ticket once answered or superseded", function()
		local w = world()
		w.sweep()
		local first = w.tickets.b
		helpers.assert_eq(w.tickets.a.is_current(), true)
		w.settles.a(UP)
		helpers.assert_eq(w.tickets.a.is_current(), false)
		helpers.assert_eq(first.is_current(), true)
		w.sweep()
		helpers.assert_eq(first.is_current(), false)
	end)

	helpers.it("ignores a superseded answer and serves every waiter with the newest sweep", function()
		local w = world()
		local calls = {}
		w.sweep(function() calls[#calls + 1] = "old" end)
		local stale = w.settles.a
		w.sweep(function() calls[#calls + 1] = "new" end)
		stale({ ok = false, status = 401 })
		w.settles.b(UP)
		helpers.assert_eq(calls, {})
		w.settles.a(UP)
		helpers.assert_eq(calls, { "old", "new" })
		helpers.assert_eq(w.controller.result("a").status, "up")
		w.answer_all()
		helpers.assert_eq(calls, { "old", "new" }, "waiters are consumed once")
	end)
end)

helpers.describe("local discovery sweep waiters and failures", function()
	helpers.it("keeps a waiter added by the publication hook for its own sweep", function()
		local calls, later = 0, {}
		local controller, reentered
		controller = Discovery.new({ order = {}, clock = function() return 0 end, max_age = function() return 1 end,
			on_publish = function()
				if reentered then return end
				reentered = true
				controller.sweep({ { id = "x" } }, function(_, settle) later.settle = settle; return true end,
					function() calls = calls + 1 end)
			end })
		controller.sweep({}, function() return true end)
		helpers.assert_eq(calls, 0)
		later.settle(UP)
		helpers.assert_eq(calls, 1)
	end)

	helpers.it("stops dispatching once a probe starts a newer sweep", function()
		local w = world()
		local seen = {}
		local returned = w.controller.sweep({ { id = "a" }, { id = "b" } }, function(target)
			seen[#seen + 1] = target.id
			w.sweep(nil, { { id = "c" } })
			return true
		end)
		helpers.assert_eq(returned, true)
		helpers.assert_eq(seen, { "a" })
		helpers.assert_eq(#w.probed, 1)
	end)

	helpers.it("settles a refused or raising probe as down and reports it", function()
		local w = world()
		w.controller.sweep({ { id = "a" }, { id = "b" } }, function(target)
			if target.id == "a" then return 1 end
			error("producer broke")
		end)
		helpers.assert_eq(w.controller.result("a").status, "down")
		helpers.assert_eq(w.controller.result("b").status, "down")
		helpers.assert_eq(w.errors[1], { "probe", "the probe was refused", "a" })
		helpers.assert_eq({ w.errors[2][1], w.errors[2][3] }, { "probe", "b" })
		helpers.assert_contains(w.errors[2][2], "producer broke")
		helpers.assert_eq(#w.errors, 2)
	end)

	helpers.it("contains and reports a raising observer and publication hook", function()
		local errors = {}
		local controller = Discovery.new({ order = {}, clock = function() return 0 end,
			max_age = function() return 1 end, on_publish = function() error("hook broke") end,
			on_error = function(kind, detail) errors[#errors + 1] = { kind, detail } end })
		local second
		helpers.assert_eq(controller.sweep({}, function() return true end, function() error("observer broke") end), true)
		controller.sweep({}, function() return true end, function(changed) second = changed end)
		helpers.assert_eq(errors[1][1], "publication")
		helpers.assert_contains(errors[1][2], "hook broke")
		helpers.assert_eq(errors[2][1], "observer")
		helpers.assert_contains(errors[2][2], "observer broke")
		helpers.assert_eq(second, false)
	end)

	helpers.it("survives refusals without an error port", function()
		local controller = Discovery.new({ order = { "a" }, clock = function() return 0 end,
			max_age = function() return 1 end, on_publish = function() error("hook") end })
		controller.sweep({ { id = "a" } }, function() return false end, function() error("observer") end)
		helpers.assert_eq(controller.result("a").status, "down")
	end)
end)





-- =====================================
-- =====================================
-- ======= 4/ Age, pause, resume =======
-- =====================================
-- =====================================

helpers.describe("local discovery cache age and pause", function()
	helpers.it("is due before any sweep and exactly at the maximum age", function()
		local w = world()
		helpers.assert_eq(w.controller.is_stale(), true)
		w.answer_all()
		w.clock = 109.5
		helpers.assert_eq(w.controller.is_stale(), false)
		w.clock = 110
		helpers.assert_eq(w.controller.is_stale(), true)
		w.max_age = 20
		helpers.assert_eq(w.controller.is_stale(), false, "the age is read live")
	end)

	helpers.it("lists only answering rows", function()
		local w = world()
		w.sweep()
		w.settles.a({ ok = false, status = 0, probe_error = true })
		w.settles.b({ ok = false, status = 403 })
		helpers.assert_eq(w.controller.detected(), { "b" })
		helpers.assert_eq(w.controller.result("a").status, "unavailable")
	end)

	helpers.it("invalidation drops callers and tickets but keeps the cache", function()
		local w = world()
		w.answer_all()
		local calls = 0
		w.sweep(function() calls = calls + 1 end)
		local stale_a, stale_b = w.settles.a, w.settles.b
		w.controller.invalidate()
		helpers.assert_eq(w.controller.is_sweeping(), false)
		helpers.assert_eq(w.controller.is_stale(), true)
		stale_a(UP); stale_b(UP)
		helpers.assert_eq(#w.published, 1)
		helpers.assert_eq(w.controller.result("a").status, "up")
		helpers.assert_eq(w.controller.is_held(), false)
		w.answer_all()
		helpers.assert_eq(calls, 0)
	end)

	helpers.it("refuses a non-boolean cut_short and reports transitions", function()
		local w = world()
		local err = helpers.assert_throws(function() w.controller.pause("yes") end)
		helpers.assert_contains(tostring(err), "cut_short must be boolean")
		helpers.assert_eq(w.controller.resume(), false)
		helpers.assert_eq(w.controller.is_paused(), false)
		helpers.assert_eq(w.controller.pause(false), true)
		helpers.assert_eq(w.controller.is_paused(), true)
		helpers.assert_eq(w.controller.pause(true), false)
		helpers.assert_eq(w.controller.is_held(), false, "a refused pause holds nothing")
		helpers.assert_eq(w.controller.resume(), true)
		helpers.assert_eq(w.controller.is_paused(), false)
		helpers.assert_eq(w.controller.is_stale(), true, "never swept stays due after the resume")
	end)

	helpers.it("drops the callers of a sweep the pause cut", function()
		local w = world()
		local calls = 0
		w.sweep(function() calls = calls + 1 end)
		w.controller.pause()
		w.controller.resume()
		w.answer_all()
		helpers.assert_eq(calls, 0)
	end)

	helpers.it("forgets the hold at the resume", function()
		local w = world()
		w.answer_all()
		w.controller.pause(true)
		helpers.assert_eq(w.controller.is_held(), true, "a cut-short scan holds even an idle controller")
		w.controller.resume()
		w.controller.pause()
		helpers.assert_eq(w.controller.is_held(), false)
	end)
end)
