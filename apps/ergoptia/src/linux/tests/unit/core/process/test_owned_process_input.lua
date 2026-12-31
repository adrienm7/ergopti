--- tests/unit/core/process/test_owned_process_input.lua

--- ==============================================================================
--- MODULE: An Owned Process Fed by Someone Else
--- DESCRIPTION:
--- A child whose input is a pipe that another owner writes to: the child's end
--- waits for that owner, a failed feed fails the child, and the pipe is closed
--- only when its writer says that it may be.
--- ==============================================================================

local h = require("tests.helpers")
local World = require("tests.support.core.process_world")
local Errors = require("diagnostics._generated.adapter_errors")

local FAILED = Errors.PROCESS_STDIN_FEED_FAILED
-- The native pipe: any userdata serves, no call reaches it.
local PIPE = io.stdout

--- An input owner whose answers are fields of the case.
local function source_of(w)
	local input = { settled = false, closable = true, outcome = { ok = true }, cancels = 0 }
	local function answer(name)
		return function(self)
			assert(self == input.source, "each method is asked of its own source")
			if input[name] == "raise" then error("gone") end
			return input[name]
		end
	end
	input.source = { handle = PIPE, is_settled = answer("settled"), can_close = answer("closable"), result = answer("outcome"),
		cancel = function(self)
			assert(self == input.source)
			input.cancels = input.cancels + 1
			if input.on_cancel then input.on_cancel() end
			error("a refusal of the writer is its own")
		end,
		on_settled = function(self, listener)
			assert(self == input.source)
			input.told = listener
			if input.on_subscribe then return input.on_subscribe() end
			return true
		end }
	--- The writer is over.
	function input.finish(outcome)
		input.settled = true
		if outcome ~= nil then input.outcome = outcome end
		input.told()
	end
	w.input = input
	return input
end

--- The userdata pipe stands in the double by name.
local function name_pipe(w)
	local native = w.native
	local pipe = { kind = "stdin", closing = false }
	w.handles.stdin = pipe
	for _, name in ipairs({ "is_closing", "close" }) do
		local call = native[name]
		native[name] = function(handle, ...) return call(handle == PIPE and pipe or handle, ...) end
	end
end

--- Runs a case over a child fed by such an owner.
local function with_fed(options, body, prepare)
	World.run(function(w)
		name_pipe(w)
		local input = source_of(w)
		local merged = { stdin_owner = input.source }
		for name, value in pairs(options or {}) do merged[name] = value end
		if prepare then prepare(input, w) end
		w.start(merged)
		body(w, input, w.operation)
	end)
end

--- The child's own end, its input aside.
local function end_child(w, code)
	w.absent = true
	w.exit(code or 0, 0)
	w.output("stdout"); w.output("stderr")
	w.acknowledge()
end

h.describe("owned process input: what it accepts", function()
	h.it("(process-input) needs a source, its pipe and each of its methods", function()
		for reason, sources in pairs({ ["invalid stdin owner"] = { false, "x" }, ["native stdin pipe required"] = { {}, { handle = {} }, setmetatable({}, { __index = { handle = PIPE } }) } }) do
			for _, source in ipairs(sources) do
				World.run(function(w)
					w.start({ stdin_owner = source })
					h.assert_eq({ w.operation.error, w.operation:is_settled(), w.done[1].error, w.calls }, { reason, true, reason, {} })
				end)
			end
		end
		for _, name in ipairs({ "cancel", "is_settled", "on_settled", "can_close", "result" }) do
			with_fed(nil, function(w, input)
				h.assert_eq({ w.operation.error, w.operation:is_settled(), input.cancels, w.handles.stdin.closing, w.calls }, { "invalid stdin owner methods", true, 0, false, {} }, name)
			end, function(input) input.source[name] = nil end)
		end
	end)

	h.it("(process-input) gives the pipe to the child as its input", function()
		with_fed(nil, function(w, input, child)
			h.assert_eq({ w.spawn.stdio[1] == PIPE, child:is_running(), w.handles.stdin.closing, input.cancels }, { true, true, false, 0 })
		end)
	end)

	h.it("(process-input) starts nothing for a source that does not promise to tell its end", function()
		for _, subscribe in ipairs({ function() return false end, function() return 1 end, function() error("x") end }) do
			with_fed(nil, function(w, input, child)
				h.assert_eq({ child.error, child:is_settled(), input.cancels, w.program }, { "stdin settlement subscription refused", false, 1 })
				input.finish()
				w.acknowledge()
				h.assert_eq({ child:is_settled(), w.done[1].error, w.settled }, { true, "stdin settlement subscription refused", 1 })
			end, function(input) input.on_subscribe = subscribe end)
		end
	end)

	h.it("(process-input) starts nothing once the feed failed", function()
		with_fed(nil, function(w, _, child)
			w.acknowledge()
			h.assert_eq({ child.error, child.started, w.done[1].error, w.calls }, { FAILED, false, FAILED, { "close stdin" } })
		end, function(input) input.on_subscribe = function() input.finish({ ok = false }); return true end end)
	end)

	h.it("(process-input) starts nothing when the feed fails while the caller is asked", function()
		for lost_at = 1, 3 do
			local asked, input_of = 0, nil
			with_fed({ timeout_ms = 5, authorized = function()
				asked = asked + 1
				if asked == lost_at then input_of.finish({ ok = false }) end
				return true
			end }, function(w, _, child)
				w.acknowledge()
				h.assert_eq({ child.started, w.program, child.result.error, child:is_settled() }, { false, nil, FAILED, true }, "lost at " .. lost_at)
			end, function(input) input_of = input end)
		end
	end)

	h.it("(process-input) refuses the rest of a bad request, and gives the pipe back", function()
		with_fed({ owner = "" }, function(w, input, child)
			h.assert_eq({ child.error, child:is_settled(), input.cancels, w.calls }, { "a process owner is required", false, 1, { "close stdin" } })
			input.finish()
			w.acknowledge()
			h.assert_eq({ child:is_settled(), w.settled }, { true, 1 })
		end)
	end)
end)

h.describe("owned process input: how it ends", function()
	h.it("(process-input) ends well when the feed and the child do", function()
		with_fed(nil, function(w, input, child)
			w.since()
			input.finish()
			h.assert_eq({ w.since(), child:is_running() }, { { "close stdin" }, true })
			end_child(w)
			h.assert_eq({ w.done[1].ok, w.done[1].error, w.settled, input.cancels }, { true, nil, 1, 1 })
		end)
	end)

	h.it("(process-input) waits for a feed that outlives the child", function()
		with_fed(nil, function(w, input, child)
			end_child(w)
			h.assert_eq({ child:is_settled(), child.result, w.handles.stdin.closing }, { false, nil, false })
			input.finish()
			w.acknowledge()
			h.assert_eq({ child:is_settled(), w.done[1].ok, w.settled }, { true, true, 1 })
		end)
	end)

	h.it("(process-input) may be over before the child is started", function()
		with_fed(nil, function(w, _, child)
			h.assert_eq({ child:is_running(), w.calls[#w.calls] }, { true, "close stdin" })
			end_child(w)
			h.assert_eq(w.done[1].ok, true)
		end, function(input) input.on_subscribe = function() input.finish(); return true end end)
	end)

	h.it("(process-input) fails the child when the feed failed, at once or at its end", function()
		for _, outcome in ipairs({ { ok = false }, {}, { ok = 1 }, "raise", 7 }) do
			with_fed(nil, function(w, input, child)
				input.finish(outcome)
				h.assert_eq({ child:is_running(), child.result.error, input.cancels }, { false, FAILED, 1 })
				w.finish(0, 9)
				h.assert_eq({ w.done[1].error, w.done[1].ok, w.settled }, { FAILED, false, 1 })
			end)
			with_fed(nil, function(w, input)
				input.settled, input.outcome = true, outcome
				end_child(w)
				h.assert_eq({ w.done[1].error, w.done[1].ok }, { FAILED, false }, "a writer that never told")
			end)
		end
	end)

	h.it("(process-input) ignores a writer that says it is over and is not", function()
		for _, settled in ipairs({ false, 1, "raise" }) do
			with_fed(nil, function(w, input, child)
				input.settled = settled
				input.told()
				h.assert_eq({ child:is_running(), child.result, w.handles.stdin.closing }, { true, nil, false })
				input.outcome = { ok = false }
				input.told()
				h.assert_eq({ child:is_running(), child.result }, { true })
			end)
		end
	end)
end)

h.describe("owned process input: stopping it", function()
	h.it("(process-input) stops the writer once when the child is stopped", function()
		with_fed(nil, function(w, input, child)
			input.on_cancel = function() child:cancel() end
			child:cancel()
			child:cancel()
			h.assert_eq({ input.cancels, w.handles.stdin.closing }, { 1, true })
			w.finish(0, 9)
			h.assert_eq(child:is_settled(), false, "the writer is not over")
			input.finish()
			w.acknowledge()
			h.assert_eq({ child:is_settled(), w.settled, w.done }, { true, 1, {} })
		end)
	end)

	h.it("(process-input) closes the pipe only when its writer allows it", function()
		for _, closable in ipairs({ false, 1, "raise" }) do
			with_fed(nil, function(w, input, child)
				input.closable = closable
				input.finish()
				h.assert_eq(w.handles.stdin.closing, false)
				end_child(w)
				h.assert_eq({ child:is_settled(), child.cleanup_error }, { false })
				input.closable = true
				child:cancel()
				w.acknowledge()
				h.assert_eq({ child:is_settled(), w.handles.stdin.closing }, { true, true })
			end)
		end
	end)
end)
