--- tests/unit/platform/focus/atspi/test_answer_wait.lua

--- ==============================================================================
--- MODULE: Focus Answer Wait Tests
--- DESCRIPTION:
--- An expansion waits for the accessibility worker before its erase and again
--- before its text. The wait ends with the answer: it is a sleep on the worker's
--- pipe, not a poll of it every millisecond.
--- ==============================================================================

local helpers = require("tests.helpers")
local Watch = require("platform.focus.atspi_focus_watch")

helpers.describe("native focus answer wait (expansion-focus-wait)", function()
	local ok_ffi = pcall(require, "ffi")
	helpers.it("sleeps until the worker writes, not to the end of a fixed pause", function()
		if not ok_ffi then return end
		local name, create = debug.getupvalue(Watch.new, 2)
		assert(name == "native_transport", "test must exercise the actual native transport")
		local uv = require("luv")
		local transport = create()
		assert(not transport.error, transport.error)
		local function waited(longest_ms)
			local started = uv.hrtime()
			transport.wait(longest_ms)
			return (uv.hrtime() - started) / 1e6
		end
		local ok, err = pcall(function()
			-- Held open, as the worker holds it: a FIFO without a writer reports a hangup.
			local writer = assert(uv.fs_open(transport.events_path, "w", 384))
			local quiet = waited(30)
			helpers.assert_true(quiet >= 25, "nothing to read: waited " .. quiet .. " ms of 30")
			assert(uv.fs_write(writer, "{}\n"))
			-- A ceiling far above any scheduling delay: only a wait that ignores the
			-- answer reaches it.
			local answered = waited(10000)
			helpers.assert_true(answered < 5000, "an answer already there was waited for: " .. answered .. " ms")
			helpers.assert_eq(transport.read(), "{}\n")
			assert(uv.fs_close(writer))
		end)
		transport.close()
		transport.cleanup()
		if not ok then error(err, 0) end
	end)

	helpers.it("asks for one wait per answer, bounded by the budget", function()
		local now, waits, sent = 1000, {}, 0
		local queue = {}
		local function answer(kind, fields)
			sent = sent + 1
			local message = { kind = kind, sequence = sent, request = fields.request or 0, at_ms = now,
				role = 61, active_scope = true, bus = ":1.1", path = "/field" }
			queue[#queue + 1] = require("core.text.engine.json").encode(message) .. "\n"
		end
		local requested = 0
		local watch = Watch.new({ now_ms = function() return now end,
			create_transport = function() return {
				close = function() return true end, cleanup = function() return true end,
				command = function() return "worker", {} end,
				read = function() if #queue == 0 then return nil, "again" end; return table.remove(queue, 1) end,
				request = function(number) requested = number; return true end,
				wait = function(longest_ms)
					waits[#waits + 1] = longest_ms
					now = now + 3
					answer("snapshot", { request = requested })
				end,
			} end,
			start_process = function() return { started = true, on_settled = function() end,
				is_running = function() return true end, is_settled = function() return true end, cancel = function() end } end })
		assert(watch.start())
		answer("ready", {})
		assert(watch.pump())
		helpers.assert_eq(watch.barrier(20).role, 61)
		helpers.assert_eq(waits, { 20 }, "the answer ends the only wait")
	end)
end)
