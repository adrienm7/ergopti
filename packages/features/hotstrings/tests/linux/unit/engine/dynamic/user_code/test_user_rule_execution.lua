--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_rule_execution.lua

--- ==============================================================================
--- MODULE: Programmable Rule Execution
--- DESCRIPTION:
--- One request from the typed suffix to its committed output, and every point
--- where it is refused or abandoned.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.hotstrings.engine.dynamic.user_code.user_rule_world")

local function last(list) return list[#list] end

helpers.describe("programmable execution: admission", function()
	helpers.it("runs only for an enabled, published, matching suffix", function()
		local w = World.new()
		helpers.assert_eq(w.owner.request("x@c"), false, "nothing published")
		w.reload()
		helpers.assert_eq(w.owner.request("x@c"), false, "not enabled")
		helpers.assert_nil(w.owner.preview("x@c"))
		helpers.assert_eq(w.owner.set_enabled(true), true)
		helpers.assert_eq(w.owner.request("x@d"), false)
		helpers.assert_eq(w.owner.request(nil), false)
		helpers.assert_eq(w.owner.request("x@c"), true)
		helpers.assert_eq(w.started, 1)
		helpers.assert_eq(w.context.id, "a")
		helpers.assert_eq(w.context.suffix, "@c")
		helpers.assert_eq(w.context.cancelled(), false)
	end)

	helpers.it("previews metadata without the callback", function()
		local w = World.ready()
		local row = w.owner.preview("x@c")
		helpers.assert_eq(row.id, "a")
		helpers.assert_eq(row.suffix, "@c")
		helpers.assert_eq(row.preview, "A")
		helpers.assert_nil(row.callback)
		local listed = w.owner.rules()
		helpers.assert_eq(#listed, 1)
		helpers.assert_eq(listed[1].id, "a")
		helpers.assert_eq(listed[1].preview, "A")
		helpers.assert_nil(listed[1].callback)
		helpers.assert_eq(w.started, 0)
	end)

	helpers.it("refuses a request without a capture", function()
		for _, capture in ipairs({ "error", "nil", "false", "invalidate" }) do
			local w = World.ready()
			w.capture = capture
			helpers.assert_eq(w.owner.request("x@c"), false, capture)
			helpers.assert_eq(w.started, 0)
		end
	end)

	helpers.it("refuses a launch that does not start", function()
		for _, case in ipairs({ { "invoke", "error" }, { "invoke", "text" }, { "invoke", "no_start" },
			{ "invoke", "no_cancel" }, { "start", "error" }, { "start", "false" }, { "start", "yes" } }) do
			local w = World.ready()
			w[case[1]] = case[2]
			helpers.assert_eq(w.owner.request("x@c"), false, case[2])
			helpers.assert_eq(last(w.reports), "launch-refused a")
			helpers.assert_eq(last(w.retired), "launch-refused")
			helpers.assert_eq(w.cancels, case[1] == "start" and 1 or 0)
			if case[1] == "start" then helpers.assert_eq(w.done("late"), false) end
			helpers.assert_eq(#w.committed, 0)
			helpers.assert_eq(w.owner.scope_snapshot().quiescent, true)
		end
	end)

	helpers.it("cancels an operation invalidated while it was built", function()
		local w = World.ready()
		w.invoke = "invalidate"
		helpers.assert_eq(w.owner.request("x@c"), false)
		helpers.assert_eq(w.cancels, 1)
		helpers.assert_eq(w.started, 0)
		helpers.assert_eq(last(w.retired), "stale-launch")
	end)

	helpers.it("retains a cancellation refused at launch and blocks until it succeeds", function()
		for _, case in ipairs({ { "start", "false" }, { "invoke", "invalidate" } }) do
			local w = World.ready()
			w[case[1]], w.cancel_answer = case[2], false
			helpers.assert_eq(w.owner.request("x@c"), false)
			w.invoke, w.start = nil, nil
			helpers.assert_eq(w.owner.request("x@c"), false, "cancellation debt blocks")
			helpers.assert_eq(w.owner.invalidate("why"), false)
			helpers.assert_eq(last(w.reports), "cancellation-refused why")
			w.cancel_answer = true
			helpers.assert_eq(w.owner.invalidate("again"), true)
			helpers.assert_eq(w.owner.request("x@c"), true)
		end
	end)
end)

helpers.describe("programmable execution: completion", function()
	local function completed(result, failure)
		local w = World.ready()
		w.owner.request("x@c")
		local answer = w.done(result, failure)
		return w, answer
	end

	helpers.it("commits a text, a boolean or nothing", function()
		for _, pair in ipairs({ { "éa", "éa" }, { true, true }, { false, false }, { nil, false } }) do
			local w, answer = completed(pair[1])
			helpers.assert_eq(answer, true)
			helpers.assert_eq(w.committed[1].result, pair[2])
			helpers.assert_eq(#w.reports, 0)
			helpers.assert_eq(#w.retired, 0)
		end
	end)

	helpers.it("reports a failed or invalid result and commits nothing to type", function()
		for _, value in ipairs({ "", "\255", 4, {} }) do
			local w = completed(value)
			helpers.assert_eq(w.reports[1], "invalid-result a")
			helpers.assert_eq(w.committed[1].result, false)
		end
		local w = completed("text", "boom")
		helpers.assert_eq(w.reports[1], "execution-failed a")
		helpers.assert_eq(w.committed[1].result, false)
	end)

	helpers.it("reports nothing about a stale completion", function()
		local w = World.ready()
		w.owner.request("x@c")
		w.owner.invalidate("t")
		helpers.assert_eq(w.done("a", "boom"), false)
		helpers.assert_eq(#w.reports, 0)
	end)

	helpers.it("completes a ticket only once", function()
		local w = completed("a")
		helpers.assert_eq(w.done("b"), false)
		helpers.assert_eq(#w.committed, 1)
		helpers.assert_eq(last(w.retired), "stale-completion")
		w.done("c")
		helpers.assert_eq(#w.retired, 1, "a retired ticket is released once")
	end)
end)

helpers.describe("programmable execution: abandoned completion", function()
	helpers.it("drops a completion whose context moved", function()
		for _, move in ipairs({ "invalidate", "disable", "current_false", "current_yes", "current_error" }) do
			local w = World.ready()
			w.owner.request("x@c")
			if move == "invalidate" then w.owner.invalidate("t")
			elseif move == "disable" then w.owner.set_enabled(false)
			elseif move == "current_false" then w.current = false
			elseif move == "current_yes" then w.current = "yes"
			else w.current = "error" end
			helpers.assert_eq(w.context.cancelled(), true, move)
			helpers.assert_eq(w.done("a"), false, move)
			helpers.assert_eq(#w.committed, 0)
			helpers.assert_eq(last(w.retired), "stale-completion")
		end
	end)

	helpers.it("drops a completion invalidated while it was reported", function()
		local w = World.ready()
		w.owner.request("x@c")
		w.on_report = function() w.owner.invalidate("t") end
		helpers.assert_eq(w.done("text", "boom"), false)
		helpers.assert_eq(#w.committed, 0)
	end)

	helpers.it("refuses an output the native side does not acknowledge", function()
		for _, commit in ipairs({ "false", "yes", "error" }) do
			local w = World.ready()
			w.commit = commit
			w.owner.request("x@c")
			helpers.assert_eq(w.done("a"), false, commit)
			helpers.assert_eq(last(w.reports), "output-refused a")
			helpers.assert_eq(last(w.retired), "output-refused")
			helpers.assert_eq(w.committed[1].publication.current(), false)
		end
		local w = World.ready()
		w.receipt = "queued"
		w.owner.request("x@c")
		helpers.assert_eq(w.done("a"), false)
		helpers.assert_eq(last(w.reports), "output-refused a")
	end)

	helpers.it("reports a refused output when the commit itself moved the owner", function()
		for _, commit in ipairs({ "true", "false", "error" }) do
			local w = World.ready()
			w.commit = commit
			w.on_commit = function() w.owner.invalidate("t") end
			w.owner.request("x@c")
			helpers.assert_eq(w.done("a"), false, commit)
			helpers.assert_eq(last(w.retired), "stale-completion")
			helpers.assert_eq(#w.reports, commit == "true" and 0 or 1)
			helpers.assert_eq(w.committed[1].publication.current(), false)
		end
	end)
end)
