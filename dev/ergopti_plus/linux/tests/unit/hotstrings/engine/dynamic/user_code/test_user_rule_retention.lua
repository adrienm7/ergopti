--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_rule_retention.lua

--- ==============================================================================
--- MODULE: Programmable Publication And Retention
--- DESCRIPTION:
--- A queued output stays guarded until its receipt settles; refused
--- cancellations and retirements are retained; a snapshot restores exactly.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.dynamic.user_code.user_rule_world")

local function last(list) return list[#list] end

--- A native receipt whose settlement the case drives.
local function receipt()
	local r = { settled = false, cancels = 0, cancel_answer = true, settles = true }
	r.port = {
		cancel = function()
			r.cancels = r.cancels + 1
			if r.cancel_answer and r.settles then r.settled = true end
			return r.cancel_answer
		end,
		is_settled = function() return r.settled end,
		on_settled = function(callback) r.callback = callback; return true end,
	}
	return r
end

--- A world with one committed output queued on `r`.
local function queued(extra)
	local w = World.ready(extra)
	local r = receipt()
	w.receipt = r.port
	w.owner.request("x@c")
	assert(w.done("a") == true)
	return w, r, w.committed[1].publication
end

helpers.describe("programmable publication", function()
	helpers.it("guards a queued output until it settles", function()
		local w, r, publication = queued()
		helpers.assert_eq(publication.current(), true)
		helpers.assert_eq(publication.cached(), true)
		helpers.assert_eq(w.owner.scope_snapshot().quiescent, false)
		helpers.assert_eq(r.callback("done"), false, "not settled yet")
		r.settled = true
		helpers.assert_eq(r.callback("done"), true)
		helpers.assert_eq(r.callback("failed"), true)
		helpers.assert_eq(#w.reports, 0)
		helpers.assert_eq(publication.current(), false)
		helpers.assert_eq(publication.cached(), false)
		helpers.assert_eq(w.owner.scope_snapshot().quiescent, true)
	end)

	helpers.it("reports a settled failure", function()
		local w, r = queued()
		r.settled = true
		r.callback("failed")
		helpers.assert_eq(w.reports[1], "output-refused a")
	end)

	helpers.it("closes at once a publication already settled, or without a receipt", function()
		local w = World.ready()
		local r = receipt()
		r.settled = true
		w.receipt = r.port
		w.owner.request("x@c")
		helpers.assert_eq(w.done("a"), true)
		helpers.assert_eq(w.committed[1].publication.current(), false)
		helpers.assert_eq(w.owner.scope_snapshot().quiescent, true)
		w = World.ready()
		w.owner.request("x@c")
		w.done("a")
		helpers.assert_eq(w.committed[1].publication.current(), false)
		helpers.assert_eq(w.committed[1].publication.cached(), false)
	end)
end)

helpers.describe("programmable publication: receipts", function()
	helpers.it("refuses a receipt it cannot follow", function()
		local cases = {
			function(port) port.cancel = nil end, function(port) port.is_settled = nil end,
			function(port) port.on_settled = nil end, function(port) port.on_settled = function() return "yes" end end,
			function(port) port.on_settled = function() error("boom") end end,
		}
		for index, break_it in ipairs(cases) do
			local w = World.ready()
			local r = receipt()
			break_it(r.port)
			w.receipt = r.port
			w.owner.request("x@c")
			helpers.assert_eq(w.done("a"), false, "case " .. index)
			helpers.assert_eq(last(w.reports), "output-refused a")
			helpers.assert_eq(w.committed[1].publication.current(), false)
			-- Without a way to cancel it or to see it settle, the output is retained.
			helpers.assert_eq(w.owner.scope_snapshot().quiescent, index > 2, "case " .. index)
		end
	end)

	helpers.it("asks the publication ports, else the current port", function()
		local seen = {}
		local answers = { current = true, cached = true }
		local w, _, publication = queued({
			publication_current = function(capture, source) seen = { capture, source.path }; return answers.current end,
			publication_cached = function() return answers.cached end,
		})
		w.current = false
		helpers.assert_eq(publication.current(), true)
		helpers.assert_eq(seen[1], "native capture")
		helpers.assert_eq(seen[2], "/p")
		for _, value in ipairs({ false, "yes" }) do
			answers.current, answers.cached = value, value
			helpers.assert_eq(publication.current(), false)
			helpers.assert_eq(publication.cached(), false)
		end
		answers.cached = true
		helpers.assert_eq(publication.cached(), true)
		local fallback, _, unported = queued()
		fallback.current = false
		helpers.assert_eq(unported.current(), false)
		helpers.assert_eq(unported.cached(), true)
	end)
end)

helpers.describe("programmable retention", function()
	helpers.it("cancels a queued output when invalidated", function()
		local w, r, publication = queued()
		helpers.assert_eq(w.owner.invalidate("t"), true)
		helpers.assert_eq(r.cancels, 1)
		helpers.assert_eq(publication.current(), false)
		helpers.assert_eq(w.owner.scope_snapshot().quiescent, true)
	end)

	helpers.it("retains an output whose cancellation or settlement is refused", function()
		for _, refusal in ipairs({ "cancel_answer", "settles" }) do
			local w, r, publication = queued()
			r[refusal] = false
			helpers.assert_eq(w.owner.invalidate("t"), false, refusal)
			helpers.assert_eq(publication.current(), false)
			helpers.assert_eq(w.owner.set_enabled(true), false)
			helpers.assert_eq(w.owner.scope_snapshot().quiescent, false)
			helpers.assert_eq(w.owner.request("x@c"), false)
			r.cancel_answer, r.settles = true, true
			helpers.assert_eq(w.owner.set_enabled(true), true)
			helpers.assert_eq(w.owner.request("x@c"), true)
		end
	end)

	helpers.it("cancels a running ticket when invalidated", function()
		local w = World.ready()
		w.owner.request("x@c")
		helpers.assert_eq(w.owner.scope_snapshot().quiescent, false)
		w.cancel_answer = false
		helpers.assert_eq(w.owner.invalidate("t"), false)
		w.cancel_answer = true
		helpers.assert_eq(w.owner.invalidate("t"), true)
		helpers.assert_eq(w.cancels, 3, "refused, retried by the drain, then acknowledged")
	end)

	helpers.it("retains a refused retirement until it succeeds", function()
		local w = World.ready()
		w.commit, w.retire_answer = "false", false
		w.owner.request("x@c")
		w.done("a")
		helpers.assert_eq(w.reports[1], "retirement-refused a")
		helpers.assert_eq(w.owner.invalidate("t"), false)
		w.retire_answer = true
		helpers.assert_eq(w.owner.invalidate("t"), true)
		local calls = #w.retired
		helpers.assert_eq(w.owner.invalidate("t"), true)
		helpers.assert_eq(#w.retired, calls)
	end)

	helpers.it("does not replace a source while a cancellation is refused", function()
		local w = World.ready()
		w.owner.request("x@c")
		w.cancel_answer = false
		helpers.assert_eq(w.reload(), false)
		helpers.assert_eq(last(w.reports), "cancellation-refused load")
		helpers.assert_eq(w.owner.admitted_count(), 0)
	end)

	helpers.it("stays closed after a refused source and after stop", function()
		local w = World.ready()
		helpers.assert_eq(w.owner.refuse_source(), true)
		helpers.assert_eq(w.owner.count(), 1)
		helpers.assert_eq(w.owner.admitted_count(), 0)
		helpers.assert_eq(w.owner.request("x@c"), false)
		helpers.assert_eq(w.owner.set_enabled("yes"), false)
		w = World.ready()
		helpers.assert_eq(w.owner.stop(), true)
		helpers.assert_eq(w.owner.set_enabled(true), false)
		helpers.assert_eq(w.owner.request("x@c"), false)
		helpers.assert_eq(w.owner.admitted_count(), 0)
		helpers.assert_eq(w.owner.scope_snapshot().stopped, true)
	end)
end)

helpers.describe("programmable retention: retries", function()
	helpers.it("retries a retained output once per invalidation", function()
		local w, r = queued()
		r.cancel_answer = false
		w.owner.invalidate("t")
		local calls = r.cancels
		w.owner.invalidate("t")
		helpers.assert_eq(r.cancels, calls + 1)
	end)

	helpers.it("cancels an output queued by a commit that invalidated", function()
		local w = World.ready()
		local r = receipt()
		w.receipt = r.port
		w.on_commit = function() w.owner.invalidate("t") end
		w.owner.request("x@c")
		helpers.assert_eq(w.done("a"), false)
		helpers.assert_eq(r.cancels, 1)
	end)

	helpers.it("stays closed to a request until a source publishes again", function()
		local w = World.ready()
		w.owner.refuse_source()
		w.owner.set_enabled(true)
		helpers.assert_eq(w.owner.request("x@c"), false)
		w = World.ready()
		w.owner.stop()
		helpers.assert_eq(w.owner.scope_snapshot().enabled, false)
	end)

	helpers.it("asks the native side nothing about a retired ticket or output", function()
		local asked = 0
		local w, _, publication = queued({ publication_current = function() asked = asked + 1; return true end })
		w.owner.request("x@c")
		w.owner.invalidate("t")
		w.asked = nil
		helpers.assert_eq(w.context.cancelled(), true)
		helpers.assert_eq(publication.current(), false)
		helpers.assert_nil(w.asked)
		helpers.assert_eq(asked, 0)
	end)
end)
