--- tests/unit/hotstrings/engine/template/test_template_sequence.lua

--- ==============================================================================
--- MODULE: Template Operation Sequence (macOS)
--- DESCRIPTION:
--- What a rendered template does after the trigger is erased: the tokens typed,
--- the effects run, the waits and ordering fences, cancellation, failures and
--- when a counter is persisted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.template_fixture")

local function world(options) return Fixture.build(helpers, options) end

--- Prepares an execution of hand-written operations.
--- @return table execution
--- @return table seen { ends = { { completed, reason } }, current = { ok, why } }
local function prepare(f, ops, commits)
	local seen = { ends = {}, current = { true } }
	local execution = f.executor.begin({ ok = true, ops = ops, commits = commits or {} }, {
		current = function() return seen.current[1], seen.current[2] end,
		finished = function(completed, reason) seen.ends[#seen.ends + 1] = { completed = completed, reason = reason } end,
	})
	return execution, seen
end

local function run(f, ops, commits)
	local execution, seen = prepare(f, ops, commits)
	local emitted = table.pack(execution.emit())
	execution.settled()
	f.timer.run_all()
	return seen, emitted, execution
end

local function batches(f)
	local parts = {}
	for index, tokens in ipairs(f.batches) do parts[index] = Fixture.describe_tokens(tokens) end
	return table.concat(parts, " // ")
end

local function logged(f, level)
	local parts = {}
	for _, line in ipairs(f.lines) do if line.level == level then parts[#parts + 1] = line.text end end
	return table.concat(parts, "\n")
end

helpers.describe("macOS template sequence: what is typed (template-sequence)", function()
	helpers.it("types text, paste, keys, chords and caret moves as one head batch (template-sequence)", function()
		local f = world()
		local seen, emitted = run(f, { { text = "a" }, { paste = "long" }, { key = "enter", line_break = true },
			{ key = "cmd+enter", line_break = true }, { key = "tab" }, { key = "cmd+shift+left" },
			{ cursor = true, after = "né" }, { text = "z" } })
		helpers.assert_eq(batches(f), "text:a|paste:long|key:return|key:return|key:tab|chord:cmd+shift+left"
			.. "|key:left|key:left|text:z")
		local tokens = f.batches[1]
		helpers.assert_eq(tokens[3].pressed, nil, "a line break is not a pressed key")
		helpers.assert_eq(tokens[4].kind, "key")
		helpers.assert_eq(tokens[5].pressed, true)
		helpers.assert_eq(emitted.n, 4)
		helpers.assert_eq(emitted[1], 9)
		helpers.assert_eq(emitted[4], 0)
		helpers.assert_eq(#seen.ends, 1)
		helpers.assert_eq(seen.ends[1].completed, true)
		helpers.assert_eq(seen.ends[1].reason, nil)
		helpers.assert_true(logged(f, "done"):find("ran 8 operation(s)", 1, true) ~= nil)
	end)

	helpers.it("emits nothing in the replacement when the template starts with an effect (template-sequence)", function()
		local f = world()
		local execution = prepare(f, { { beep = true }, { text = "after" } })
		local emitted = table.pack(execution.emit())
		helpers.assert_eq(emitted.n, 4)
		helpers.assert_eq(emitted[1], 0)
		helpers.assert_eq(emitted[2], "")
		helpers.assert_eq(emitted[3], "")
		helpers.assert_eq(emitted[4], 0)
		helpers.assert_eq(#f.batches, 0)
		helpers.assert_eq(#f.desktop.calls, 0, "nothing runs before the replacement committed")
		execution.settled()
		helpers.assert_eq(#f.desktop.calls, 0, "the first step runs on a timer turn")
		f.timer.run_all()
		helpers.assert_eq(f.desktop.calls[1], "beep")
		helpers.assert_eq(batches(f), "text:after")
	end)

	helpers.it("runs every effect in order with its argument (template-sequence)", function()
		local f = world()
		local seen = run(f, { { notify = "hi" }, { beep = true }, { open = "https://a.b" }, { workflow = "w1" },
			{ text = "x" }, { paste = "p" }, { beep = true } })
		helpers.assert_eq(table.concat(f.desktop.calls, ","), "notify:hi,beep,open:https://a.b,workflow:w1,beep")
		helpers.assert_eq(batches(f), "text:x|paste:p")
		helpers.assert_eq(seen.ends[1].completed, true)
	end)

	helpers.it("stops at the first effect the desktop does not confirm (template-sequence)", function()
		local cases = { { "notify", { notify = "n" }, "notify" }, { "beep", { beep = true }, "beep" },
			{ "open_url", { open = "u" }, "open" }, { "run_workflow", { workflow = "w" }, "workflow" } }
		for _, case in ipairs(cases) do
			local f = world({ desktop = { [case[1]] = function() return "yes" end } })
			local seen = run(f, { case[2], { text = "never" } }, { { counter = "c", value = 3 } })
			helpers.assert_eq(seen.ends[1].completed, false, case[1])
			helpers.assert_eq(seen.ends[1].reason, "failed")
			helpers.assert_eq(#f.batches, 0)
			helpers.assert_eq(f.counters.next_value("c"), 1, "a failed template burns no number")
			helpers.assert_eq(logged(f, "error"), "A template hotstring stopped at operation 1 of 2: the "
				.. case[3] .. " operation was refused.")
		end
	end)

	helpers.it("waits between operations for the written time (template-sequence)", function()
		local f = world()
		local seen = run(f, { { text = "a" }, { wait = 300 }, { text = "b" }, { wait = 1000 }, { beep = true } })
		helpers.assert_eq(batches(f), "text:a // text:b")
		helpers.assert_eq(#f.timer.delays, 3)
		helpers.assert_eq(f.timer.delays[1], 0, "the first step starts at once")
		helpers.assert_eq(f.timer.delays[2], 0.3)
		helpers.assert_eq(f.timer.delays[3], 1)
		helpers.assert_eq(seen.ends[1].completed, true)
	end)
end)

helpers.describe("macOS template sequence: what is typed, part 2 (template-sequence)", function()
	helpers.it("lets the head settle before anything follows it (template-sequence)", function()
		local f = world({ fence = 0.25 })
		run(f, { { text = "a" }, { beep = true }, { text = "b" }, { beep = true }, { text = "c" } })
		helpers.assert_eq(table.concat(f.timer.delays, " "), "0.25 0.25")
		helpers.assert_eq(batches(f), "text:a // text:b // text:c")
		local alone = world({ fence = 0.25 })
		local seen = run(alone, { { text = "a" } })
		helpers.assert_eq(table.concat(alone.timer.delays, " "), "0", "nothing left to order after")
		helpers.assert_eq(seen.ends[1].completed, true)
		local plain = world()
		run(plain, { { text = "a" }, { beep = true }, { text = "b" } })
		helpers.assert_eq(table.concat(plain.timer.delays, " "), "0")
	end)
end)

helpers.describe("macOS template sequence: stops (template-sequence-stop)", function()
	helpers.it("persists the counters only after the whole list ran (template-sequence-stop)", function()
		local f = world({ counters = { t = 1 } })
		local execution = prepare(f, { { text = "a" }, { wait = 100 }, { text = "b" } }, { { counter = "t", value = 2 } })
		execution.emit()
		execution.settled()
		helpers.assert_eq(f.counters.next_value("t"), 2)
		f.timer.run_all()
		helpers.assert_eq(f.counters.next_value("t"), 3)
	end)

	helpers.it("is cancelled when no longer wanted, saying why and how far it got (template-sequence-stop)", function()
		for _, case in ipairs({ { "new_input", "new_input" }, { nil, "cancelled" } }) do
			local f = world()
			local execution, seen = prepare(f, { { text = "a" }, { wait = 100 }, { text = "b" } },
				{ { counter = "t", value = 7 } })
			execution.emit()
			execution.settled()
			f.timer.run_all(1)
			seen.current = { false, case[1] }
			f.timer.run_all()
			helpers.assert_eq(seen.ends[1].completed, false)
			helpers.assert_eq(seen.ends[1].reason, case[2])
			helpers.assert_eq(batches(f), "text:a")
			helpers.assert_eq(f.counters.next_value("t"), 1)
			helpers.assert_eq(logged(f, "warn"),
				"A template hotstring was cancelled after 2 of 3 operation(s): " .. case[2] .. ".")
		end
	end)

	helpers.it("a failed key event ends the sequence with its message (template-sequence-stop)", function()
		local f = world({ emit_fails = 2 })
		local seen = run(f, { { text = "a" }, { beep = true }, { text = "b" }, { beep = true } })
		helpers.assert_eq(seen.ends[1].reason, "failed")
		helpers.assert_eq(logged(f, "error"),
			"A template hotstring stopped at operation 3 of 4: the key event was refused.")
		helpers.assert_eq(table.concat(f.desktop.calls, ","), "beep")
		helpers.assert_eq(#seen.ends, 1)
	end)

	helpers.it("fails when the next step cannot be scheduled (template-sequence-stop)", function()
		for _, answer in ipairs({ { nil, true }, { {}, false } }) do
			local f = world()
			local execution, seen = prepare(f, { { beep = true } })
			f.timer.after = function() return answer[1], answer[2] end
			execution.settled()
			helpers.assert_eq(seen.ends[1].completed, false)
			helpers.assert_eq(seen.ends[1].reason, "failed")
			helpers.assert_true(logged(f, "error"):find("the timer was refused", 1, true) ~= nil)
		end
	end)

	helpers.it("is dropped when the replacement failed (template-sequence-stop)", function()
		local f = world()
		local execution, seen = prepare(f, { { beep = true } })
		execution.abandon()
		helpers.assert_eq(seen.ends[1].completed, false)
		helpers.assert_eq(seen.ends[1].reason, "replacement_failed")
		execution.cancel("later")
		helpers.assert_eq(#seen.ends, 1)
	end)

	helpers.it("a cancel stops the pending step once (template-sequence-stop)", function()
		for _, reason in ipairs({ "paused", false }) do
			local f = world()
			local execution, seen = prepare(f, { { beep = true } })
			execution.settled()
			execution.cancel(reason or nil)
			helpers.assert_eq(f.timer.pending(), 0)
			helpers.assert_eq(seen.ends[1].reason, reason or "cancelled")
			helpers.assert_true(logged(f, "warn"):find("after 0 of 1 operation(s)", 1, true) ~= nil)
			execution.cancel("again")
			f.timer.run_all()
			helpers.assert_eq(#seen.ends, 1)
			helpers.assert_eq(#f.desktop.calls, 0)
		end
	end)
end)

helpers.describe("macOS template sequence: stops, part 2 (template-sequence-stop)", function()
	helpers.it("a cancel still ends the sequence when the timer cannot be stopped (template-sequence-stop)", function()
		local f = world()
		local execution, seen = prepare(f, { { beep = true } })
		execution.settled()
		f.timer.cancel = function() error("gone") end
		execution.cancel("paused")
		helpers.assert_eq(seen.ends[1].reason, "paused")
		f.timer.run_all()
		helpers.assert_eq(#f.desktop.calls, 0, "the late step does nothing")
		helpers.assert_eq(#seen.ends, 1)
	end)

	helpers.it("a stop of the driver cancels every running sequence and no finished one (template-sequence-stop)", function()
		local f = world()
		local done_seen = run(f, { { text = "a" } })
		local first, one = prepare(f, { { text = "b" }, { wait = 100 }, { text = "c" } })
		local second, two = prepare(f, { { beep = true } })
		first.settled()
		second.settled()
		f.executor.stop("driver_stopped")
		helpers.assert_eq(one.ends[1].reason, "driver_stopped")
		helpers.assert_eq(two.ends[1].reason, "driver_stopped")
		helpers.assert_eq(#done_seen.ends, 1)
		f.executor.stop("again")
		helpers.assert_eq(#one.ends, 1)
		f.timer.run_all()
		helpers.assert_eq(#f.desktop.calls, 0)
	end)

	helpers.it("admits a template only when every key, in every branch, can be pressed (template-sequence-stop)", function()
		local f = world()
		local function refused(output)
			local ok, refusal = f.Executor.admit(f.compile(output), f.keys)
			return ok == false and refusal.reason == "unsupported_key" and refusal.name or ok
		end
		helpers.assert_eq(refused("{if:clipboard}a{else}{key:f22}{/if}"), "f22")
		helpers.assert_eq(refused("{if:clipboard}{key:f23}{else}a{/if}"), "f23")
		helpers.assert_eq(refused("{if:clipboard}{key:a}{/if}{key:f24}"), "f24")
		helpers.assert_eq(refused("{repeat:2}{key:b}{/repeat}{key:f21}{key:f22}"), "f21")
		helpers.assert_eq(refused("{if:clipboard}{key:a}{else}{key:b}{/if}{repeat:2}x{/repeat}{date}"), true)
		local ok, refusal = f.Executor.admit(f.compile("a"), f.keys)
		helpers.assert_eq(ok, true)
		helpers.assert_eq(refusal, nil)
	end)
end)

helpers.describe("macOS template sequence: what is left behind (template-sequence-left)", function()
	helpers.it("names an operation of no known kind (template-sequence-left)", function()
		local f = world()
		local ok, err = pcall(prepare, f, { { sing = true } })
		helpers.assert_eq(ok, false)
		helpers.assert_eq(err, "a rendered template operation has no known kind")
	end)

	helpers.it("adds no fence when the head or the list asks for none (template-sequence-left)", function()
		for _, ops in ipairs({ { { beep = true } }, { { text = "a" }, { beep = true } },
			{ { beep = true }, { text = "a" }, { beep = true } } }) do
			local f = world({ fence = "none" })
			run(f, ops)
			helpers.assert_eq(f.timer.delays, { 0 })
		end
	end)

	helpers.it("lets the head settle before a single remaining operation (template-sequence-left)", function()
		local f = world({ fence = 0.25 })
		run(f, { { text = "a" }, { beep = true } })
		helpers.assert_eq(f.timer.delays, { 0.25 })
	end)

	helpers.it("marks a key with modifiers as a chord (template-sequence-left)", function()
		local f = world()
		run(f, { { key = "cmd+v" } })
		helpers.assert_eq(f.batches[1][1].kind, "chord")
	end)

	helpers.it("cancels only a timer that is still pending (template-sequence-left)", function()
		local function counting()
			local f, cancels = world(), { count = 0 }
			local cancel = f.timer.cancel
			f.timer.cancel = function(handle) cancels.count = cancels.count + 1; return cancel(handle) end
			return f, cancels
		end
		local f, cancels = counting()
		local idle = prepare(f, { { beep = true } })
		idle.cancel("paused")
		helpers.assert_eq(cancels.count, 0, "none was armed")
		local pending = prepare(f, { { beep = true } })
		pending.settled()
		pending.cancel("paused")
		pending.cancel("again")
		helpers.assert_eq(cancels.count, 1, "an armed one is cancelled once")
		local done, late = counting()
		local _, _, execution = run(done, { { beep = true } })
		execution.cancel("paused")
		helpers.assert_eq(late.count, 0, "a fired timer is not cancelled")
	end)
end)

helpers.describe("macOS template sequence: what is released (template-sequence-release)", function()
	helpers.it("keeps no finished sequence alive (template-sequence-release)", function()
		local f = world()
		local held = setmetatable({}, { __mode = "v" })
		do
			local _, _, execution = run(f, { { beep = true } })
			held[1] = execution
		end
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_nil(held[1])
	end)
end)
