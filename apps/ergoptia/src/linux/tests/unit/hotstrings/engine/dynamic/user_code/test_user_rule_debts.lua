--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_rule_debts.lua

--- ==============================================================================
--- MODULE: Programmable Rule Debts
--- DESCRIPTION:
--- What the rule owner does with native ports that refuse, answer late or are
--- not what they claim: each owed retirement is asked once per retry, a finished
--- or stale operation leaves nothing behind, and nothing is typed twice.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("hotstrings.engine.dynamic.user_code_core")
local World = require("tests.unit.hotstrings.engine.dynamic.user_code.user_rule_world")

local function requested(w)
	helpers.assert_eq(w.owner.request("x@c"), true)
	return w
end

--- A table that can be called but is no function, counting its calls.
local function callable(calls)
	return setmetatable({}, { __call = function() calls[#calls + 1] = true; return true end })
end

helpers.describe("programmable owner: a completed operation", function()
	helpers.it("types nothing on a second completion and reads as cancelled", function()
		local w = requested(World.ready())
		helpers.assert_eq(w.context.cancelled(), false)
		helpers.assert_eq(w.done("t"), true)
		helpers.assert_eq(w.context.cancelled(), true)
		helpers.assert_eq(w.done("t"), false)
		helpers.assert_eq(#w.committed, 1)
	end)

	helpers.it("types nothing as done when the commit itself retired the generation", function()
		local w = requested(World.ready())
		w.on_commit = function() w.owner.invalidate("t") end
		helpers.assert_eq(w.done("t"), false)
		helpers.assert_eq(table.concat(w.retired, " "), "stale-completion")
	end)

	helpers.it("owes nothing for a completion the input no longer admits", function()
		local w = requested(World.ready())
		w.current = false
		helpers.assert_eq(w.done("t"), false)
		helpers.assert_eq(w.owner.scope_snapshot().quiescent, true)
		helpers.assert_eq(table.concat(w.retired, " "), "stale-completion")
	end)

	helpers.it("owes nothing when a report moves the input before the commit", function()
		local w = requested(World.ready())
		w.on_report = function() w.current = false end
		helpers.assert_eq(w.done(1), false)
		helpers.assert_eq(#w.committed, 0)
		helpers.assert_eq(w.owner.scope_snapshot().quiescent, true)
		helpers.assert_eq(table.concat(w.retired, " "), "stale-completion")
	end)
end)

helpers.describe("programmable owner: a refused retirement", function()
	--- A commit and the retirement after it both refused, then a late completion.
	local function owed()
		local w = requested(World.ready())
		w.commit, w.retire_answer = "false", false
		helpers.assert_eq(w.done("t"), false)
		helpers.assert_eq(table.concat(w.retired, " "), "output-refused")
		return w
	end

	helpers.it("is asked again for the reason it was first refused", function()
		local w = owed()
		w.done("t")
		helpers.assert_eq(w.retired[#w.retired], "output-refused")
	end)

	helpers.it("is owed once however often it is refused", function()
		local w = owed()
		w.done("t")
		local asked = #w.retired
		helpers.assert_eq(w.owner.invalidate("t"), false)
		helpers.assert_eq(#w.retired - asked, 1)
	end)

	helpers.it("is over as soon as one retry is accepted", function()
		local w = owed()
		w.retire_answer = true
		w.done("t")
		local asked = #w.retired
		helpers.assert_eq(w.owner.invalidate("t"), true)
		helpers.assert_eq(#w.retired, asked)
		helpers.assert_eq(w.owner.preview("x@c").id, "a")
	end)

	helpers.it("never arises without a retirement port", function()
		local reports = {}
		local owner = Core.new({
			capture = function() return "capture" end,
			current = function() return true end,
			invoke = function() return { start = function() return false end, cancel = function() return true end } end,
			commit = function() return true end,
			report = function(kind) reports[#reports + 1] = kind; return true end,
		})
		owner.reload({ { id = "a", suffix = "@c", preview = "A", callback = print } },
			{ path = "/p", present = true, content = "c" })
		owner.set_enabled(true)
		helpers.assert_eq(owner.request("x@c"), false)
		helpers.assert_eq(table.concat(reports, " "), "launch-refused")
		helpers.assert_eq(owner.preview("x@c").id, "a")
	end)
end)

helpers.describe("programmable owner: an output receipt", function()
	--- Completes one request whose commit hands back `receipt`.
	local function completed(receipt)
		local w = requested(World.ready())
		w.receipt = receipt
		return w, w.done("t")
	end

	helpers.it("owes an operation that is not cancelled by a function", function()
		local calls, settled = {}, false
		local w = completed({ cancel = callable(calls), is_settled = function() return settled end,
			on_settled = function() return true end })
		helpers.assert_eq(#calls, 0)
		helpers.assert_nil(w.owner.preview("x@c"))
		settled = true
		helpers.assert_eq(w.owner.invalidate("t"), true)
	end)

	helpers.it("owes an operation whose settlement is not asked of a function", function()
		local calls = {}
		local w = completed({ cancel = function() return true end, is_settled = callable(calls),
			on_settled = function() return true end })
		helpers.assert_eq(#calls, 0)
		helpers.assert_nil(w.owner.preview("x@c"))
	end)

	helpers.it("owes an operation that cannot be cancelled until it settles", function()
		local asked = 0
		local w = completed({ is_settled = function() asked = asked + 1; return asked > 1 end,
			on_settled = function() return true end })
		helpers.assert_nil(w.owner.preview("x@c"))
		helpers.assert_eq(w.owner.invalidate("t"), true)
	end)

	helpers.it("keeps a refused cancellation owed even if the output settles during it", function()
		local settled = false
		local w = requested(World.ready())
		w.commit = "false"
		w.receipt = { cancel = function() settled = true; return false end,
			is_settled = function() return settled end, on_settled = function() return true end }
		helpers.assert_eq(w.done("t"), false)
		helpers.assert_nil(w.owner.preview("x@c"))
		helpers.assert_eq(w.owner.invalidate("t"), true)
	end)

	helpers.it("owes a cancellation once when the subscription itself retires it", function()
		local cancels, w = 0, nil
		w = requested(World.ready())
		w.receipt = { cancel = function() cancels = cancels + 1; return false end,
			is_settled = function() return false end,
			on_settled = function() w.owner.invalidate("t"); return true end }
		helpers.assert_eq(w.done("t"), false)
		local before = cancels
		w.owner.invalidate("t")
		helpers.assert_eq(cancels - before, 1)
	end)
end)

helpers.describe("programmable owner: a refused cancellation", function()
	helpers.it("is reported with the transition that asked for it", function()
		for _, transition in ipairs({
			{ "reload", function(w) w.reload() end },
			{ "enabled", function(w) w.owner.set_enabled(false) end },
			{ "stop", function(w) w.owner.stop() end },
			{ "configuration inverse", function(w) w.owner.scope_restore(w.owner.scope_snapshot()) end },
		}) do
			local w = requested(World.ready())
			w.cancel_answer = false
			transition[2](w)
			helpers.assert_eq(w.reports[1], "cancellation-refused " .. transition[1])
		end
	end)

	helpers.it("keeps the rules out of sight until it is accepted", function()
		local w = requested(World.ready())
		w.cancel_answer = false
		w.owner.invalidate("t")
		helpers.assert_nil(w.owner.preview("x@c"))
		helpers.assert_eq(w.owner.request("x@c"), false)
	end)

	helpers.it("shows nothing of a quarantined source, switched on or not", function()
		local w = World.ready()
		helpers.assert_eq(w.owner.refuse_source(), true)
		helpers.assert_eq(w.owner.set_enabled(true), true)
		helpers.assert_nil(w.owner.preview("x@c"))
		helpers.assert_nil(w.owner.preview(nil))
	end)
end)

helpers.describe("programmable owner: what an invocation answers", function()
	helpers.it("refuses an answer that is no operation, cancelling nothing", function()
		local cancels, started = 0, 0
		local function cancel() cancels = cancels + 1; return true end
		local answers = {
			function() return nil end,
			function() return { cancel = cancel } end,
			function()
				return { cancel = cancel, start = setmetatable({}, { __call = function() started = started + 1 end }) }
			end,
		}
		for index, answer in ipairs(answers) do
			local w = World.ready({ invoke = answer })
			helpers.assert_eq(w.owner.request("x@c"), false, tostring(index))
			helpers.assert_eq(w.reports[1], "launch-refused a", tostring(index))
		end
		helpers.assert_eq(cancels + started, 0)
	end)
end)
