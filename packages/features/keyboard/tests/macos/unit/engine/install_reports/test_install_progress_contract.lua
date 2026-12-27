--- tests/unit/keyboard/engine/install_reports/test_install_progress_contract.lua

--- ==============================================================================
--- MODULE: Remap Engine Install Progress Contract
--- DESCRIPTION:
--- Pins what each call of keyboard/engine/runtime/install_progress.lua answers,
--- publishes and logs: the steps it accepts, who owns the session, how it ends
--- or changes hands, and the message of every refused call.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local TAG = "remap.install_progress"
local MODULES = { "core.logger.engine.logger", "keyboard.engine.runtime.install_progress" }

--- Runs a scenario with a fresh engine, its published events and its log.
--- @param run function fn(Progress, events, lines).
local function with_progress(run)
	helpers.with_fresh_modules(MODULES, function()
		local logger, lines = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		local Progress = require("keyboard.engine.runtime.install_progress")
		local events = {}
		Progress.subscribe(function(event) events[#events + 1] = event end)
		run(Progress, events, lines)
	end)
end

--- The message of a refused call, without the position the runner puts before it.
--- @param fn function Call expected to raise.
--- @return string message
local function refusal(fn)
	return (Log.raised(fn):gsub("^[^\n]-%.lua:%d+: ", ""))
end

--- Asserts the last log line.
--- @param lines table Recorded lines.
--- @param level string Expected level.
--- @param message string Expected message.
local function assert_last_line(lines, level, message)
	helpers.assert_eq(lines[#lines], level .. "|" .. TAG .. "|" .. message)
end





-- ================================
-- ================================
-- ======= 1/ Steps And Log =======
-- ================================
-- ================================

helpers.describe("install progress: steps", function()
	helpers.it("lists the steps in the order the install takes them", function()
		with_progress(function(Progress)
			helpers.assert_eq(Progress.STEPS, { "download", "verify", "install", "activate", "approval" })
			helpers.assert_eq(Progress.STEP_INDEX, { download = 1, verify = 2, install = 3, activate = 4, approval = 5 })
			helpers.assert_eq(Progress.ORIGIN, require("keyboard.engine.runtime_install_names").ORIGIN)
			helpers.assert_eq(Progress.NOTE_OUTCOMES, { running = true, done = true, failed = true })
		end)
	end)

	helpers.it("publishes a step with its place, its transfer and its retry", function()
		with_progress(function(Progress, events, lines)
			local transfer = { path = "/tmp/a.partial", bytes = 1 }
			local retry = function() end
			helpers.assert_true(Progress.step("artifact_fetch", "download", transfer, retry))
			helpers.assert_eq(events[1], { kind = "step", origin = "artifact_fetch", step = "download", index = 1,
				total = 5, transfer = transfer, retry = retry })
			helpers.assert_eq(Progress.current(), { origin = "artifact_fetch", step = "download", index = 1, total = 5 })
			helpers.assert_true(Progress.step("artifact_fetch", "verify"))
			helpers.assert_eq(events[2], { kind = "step", origin = "artifact_fetch", step = "verify", index = 2,
				total = 5, retry = retry }, "the measured file ends with its step, the retry stays")
			helpers.assert_eq(lines, {
				"start|" .. TAG .. "|Remap engine install (artifact_fetch) shown to the user from step download…",
				"info|" .. TAG .. "|Remap engine install (artifact_fetch) at step 1/5: download.",
				"info|" .. TAG .. "|Remap engine install (artifact_fetch) at step 2/5: verify.",
			}, "one session starts once")
		end)
	end)

	helpers.it("refuses a malformed step and says which", function()
		local file = "/tmp/a.partial"
		for label, case in pairs({
			["no origin"] = { nil, "download" },
			["an empty origin"] = { "", "download" },
			["an origin that is no text"] = { 4, "download" },
			["no step"] = { "install", nil },
			["an unknown step"] = { "install", "nonsense" },
			["a transfer that is no table"] = { "install", "download", "x" },
			["a transfer without a path"] = { "install", "download", { bytes = 10 } },
			["a transfer with an empty path"] = { "install", "download", { path = "", bytes = 10 } },
			["a transfer without a size"] = { "install", "download", { path = file } },
			["a transfer of a fractional size"] = { "install", "download", { path = file, bytes = 1.5 } },
			["a transfer of no byte"] = { "install", "download", { path = file, bytes = 0 } },
			["a retry that cannot be called"] = { "install", "download", nil, "again" },
		}) do
			with_progress(function(Progress, events, lines)
				helpers.assert_eq(Progress.step(table.unpack(case, 1, 4)), false, label)
				helpers.assert_eq(#events, 0, label)
				helpers.assert_nil(Progress.current(), label)
				helpers.assert_eq(lines, { "error|" .. TAG .. "|Install progress step refused: origin "
					.. tostring(case[1]) .. ", step " .. tostring(case[2]) .. "." }, label)
			end)
		end
	end)

	helpers.it("keeps the running part's step when another part or an earlier step reports", function()
		with_progress(function(Progress, events, lines)
			Progress.step("install", "install")
			helpers.assert_eq(Progress.step("approval", "approval"), false)
			assert_last_line(lines, "error", "Install progress step approval of approval refused: install is still running.")
			helpers.assert_eq(Progress.step("install", "verify"), false)
			assert_last_line(lines, "error",
				"Install progress step verify of install refused: the session is already at install.")
			helpers.assert_eq(#events, 1)
			helpers.assert_true(Progress.step("install", "install"), "the same step may report again")
			helpers.assert_eq(#events, 2)
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Observers =======
-- ============================
-- ============================

helpers.describe("install progress: observers", function()
	helpers.it("logs a failing observer and still tells the others, each its own copy", function()
		with_progress(function(Progress, events, lines)
			Progress.subscribe(function(event) event.step = "changed"; error("broken observer", 0) end)
			local heard = {}
			Progress.subscribe(function(event) heard[#heard + 1] = event.step end)
			Progress.step("install", "install")
			helpers.assert_eq(events[1].step, "install")
			helpers.assert_eq(heard, { "install" }, "an observer cannot change what the next one reads")
			assert_last_line(lines, "error", "An install progress observer failed: broken observer.")
			helpers.assert_eq(#Log.level(lines, "error"), 1, "the observers that worked are not reported")
		end)
	end)

	helpers.it("unsubscribes exactly the observer that asked", function()
		with_progress(function(Progress, events)
			local heard = 0
			local unsubscribe = Progress.subscribe(function() heard = heard + 1 end)
			Progress.step("install", "install")
			unsubscribe()
			unsubscribe()
			Progress.step("install", "activate")
			helpers.assert_eq(heard, 1)
			helpers.assert_eq(#events, 2, "the first observer still listens")
		end)
	end)

	helpers.it("requires an observer that can be called", function()
		with_progress(function(Progress)
			helpers.assert_eq(refusal(function() Progress.subscribe("x") end),
				"install_progress.subscribe(): an observer function is required")
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ Notes And Ends =======
-- =================================
-- =================================

helpers.describe("install progress: notes and ends", function()
	helpers.it("publishes an action inside the step", function()
		with_progress(function(Progress, events, lines)
			Progress.step("install", "install")
			for index, outcome in ipairs({ "running", "done", "failed" }) do
				helpers.assert_true(Progress.note("install", "files_copied", outcome))
				helpers.assert_eq(events[index + 1], { kind = "note", origin = "install", step = "install", index = 3,
					total = 5, note = "files_copied", outcome = outcome })
				assert_last_line(lines, "info", "Remap engine install (install) action files_copied: " .. outcome .. ".")
			end
		end)
	end)

	helpers.it("refuses an unknown note or outcome, and ignores a part without the session", function()
		with_progress(function(Progress, events, lines)
			helpers.assert_eq(Progress.note("install", "files_copied", "running"), false, "no session runs")
			assert_last_line(lines, "debug", "Install progress note files_copied of install ignored: no session of its own.")
			Progress.step("install", "install")
			helpers.assert_eq(Progress.note("install", "coffee", "running"), false)
			assert_last_line(lines, "error", "Install progress note refused: note coffee, outcome running.")
			helpers.assert_eq(Progress.note("install", "files_copied", "maybe"), false)
			assert_last_line(lines, "error", "Install progress note refused: note files_copied, outcome maybe.")
			helpers.assert_eq(Progress.note("approval", "files_copied", "done"), false)
			assert_last_line(lines, "debug", "Install progress note files_copied of approval ignored: no session of its own.")
			helpers.assert_eq(#events, 1)
		end)
	end)

	helpers.it("ends a session with each outcome and its own log line", function()
		for outcome, case in pairs({
			done = { "success", "Remap engine install (install) finished." },
			released = { "success", "Remap engine install (install) finished its part at step activate." },
			cancelled = { "warn", ("Remap engine install (install) %s by the user at step activate."):format("cancelled") },
			failed = { "warn", "Remap engine install (install) failed at step activate (why): what" },
		}) do
			with_progress(function(Progress, events, lines)
				local failed = outcome == "failed"
				Progress.step("install", "activate")
				helpers.assert_true(Progress.finish("install", outcome, "why", "what"), outcome)
				helpers.assert_eq(events[2], { kind = outcome, origin = "install", step = "activate", index = 4,
					total = 5, reason = failed and "why" or nil, detail = failed and "what" or nil }, outcome)
				assert_last_line(lines, case[1], case[2])
				helpers.assert_nil(Progress.current(), outcome)
			end)
		end
	end)

	helpers.it("ignores the end of a part without the session and refuses an unknown outcome", function()
		with_progress(function(Progress, events, lines)
			helpers.assert_eq(Progress.finish("install", "done"), false)
			assert_last_line(lines, "debug", "Install progress of install ended (done) without a session.")
			Progress.step("install", "install")
			helpers.assert_eq(Progress.finish("approval", "failed"), false)
			assert_last_line(lines, "debug", "Install progress of approval ended (failed) without a session.")
			local message = Log.raised(function()
				local closed = Progress.finish("install", "lost")
				return closed
			end)
			helpers.assert_true(message:find("install_progress.finish(): unknown outcome lost", 1, true) ~= nil, message)
			helpers.assert_true(message:find("test_install_progress_contract.lua:", 1, true) ~= nil,
				"the error points at the caller: " .. message)
			helpers.assert_eq(Progress.current().origin, "install")
			helpers.assert_eq(#events, 1)
		end)
	end)
end)





-- =============================================
-- =============================================
-- ======= 4/ Hand-Over, Yield, Reporter =======
-- =============================================
-- =============================================

helpers.describe("install progress: changing hands", function()
	helpers.it("continues the session under the next part", function()
		with_progress(function(Progress, events, lines)
			helpers.assert_eq(Progress.hand_over("install", "admission"), false)
			assert_last_line(lines, "debug",
				"Install progress hand-over of install to admission ignored: no session of its own.")
			Progress.step("install", "activate")
			helpers.assert_eq(Progress.hand_over("approval", "admission"), false, "only the owner hands over")
			Progress.yield_to("install", "approval")
			helpers.assert_true(Progress.hand_over("install", "admission"))
			assert_last_line(lines, "info", "Remap engine install (install) continues as admission at step activate.")
			helpers.assert_eq(Progress.current(), { origin = "admission", step = "activate", index = 4, total = 5 })
			helpers.assert_eq(Progress.step("approval", "approval"), false, "the hand-over forgets the earlier yield")
			helpers.assert_eq(#events, 1, "nothing is published")
		end)
	end)

	helpers.it("lets the part it yields to take over with its first step", function()
		with_progress(function(Progress, events, lines)
			helpers.assert_eq(Progress.yield_to("admission", "approval"), false)
			assert_last_line(lines, "debug",
				"Install progress yield of admission to approval ignored: no session of its own.")
			Progress.step("admission", "activate", nil, function() end)
			helpers.assert_eq(Progress.yield_to("install", "approval"), false, "only the owner yields")
			helpers.assert_true(Progress.yield_to("admission", "approval"))
			helpers.assert_eq(Progress.step("install", "approval"), false, "no other part takes it")
			helpers.assert_eq(Progress.current().origin, "admission", "the owner still reports until then")
			helpers.assert_true(Progress.step("approval", "approval"))
			helpers.assert_eq(events[2], { kind = "step", origin = "approval", step = "approval", index = 5, total = 5 },
				"the earlier part's retry is not offered for the new one")
			helpers.assert_eq(Log.level(lines, "info")[2],
				"info|" .. TAG .. "|Remap engine install passed from admission to approval.")
			helpers.assert_eq(#Log.level(lines, "start"), 1)
		end)
	end)

	helpers.it("requires a different, named successor", function()
		with_progress(function(Progress)
			for _, call in ipairs({ "hand_over", "yield_to" }) do
				for _, successor in ipairs({ "", "install", 3, false }) do
					helpers.assert_eq(refusal(function() Progress[call]("install", successor) end),
						"install_progress." .. call .. "(): a different successor is required")
				end
			end
		end)
	end)
end)

helpers.describe("install progress: reporter", function()
	helpers.it("binds every report to its origin and answers it", function()
		with_progress(function(Progress, events)
			local retry = function() end
			local reporter = Progress.reporter("install", retry)
			local info = { path = "/tmp/x", bytes = 3 }
			helpers.assert_eq(reporter.done(), false, "no session yet")
			for _, ending in ipairs({ "done", "failed", "cancelled", "released" }) do
				helpers.assert_true(reporter.step("download", info))
				helpers.assert_eq(events[#events].transfer, info)
				helpers.assert_eq(events[#events].retry, retry)
				helpers.assert_true(reporter.note("files_copied", "done"))
				helpers.assert_eq(events[#events].outcome, "done")
				helpers.assert_true(reporter[ending]("why", "what"))
				helpers.assert_eq(events[#events].kind, ending)
				helpers.assert_eq(events[#events].reason, ending == "failed" and "why" or nil)
				helpers.assert_eq(events[#events].detail, ending == "failed" and "what" or nil)
			end
		end)
	end)

	helpers.it("requires an origin and a retry that can be called", function()
		with_progress(function(Progress)
			for _, origin in ipairs({ "", 3, false }) do
				helpers.assert_eq(refusal(function() Progress.reporter(origin) end),
					"install_progress.reporter(): an origin is required")
			end
			helpers.assert_eq(refusal(function() Progress.reporter("install", "again") end),
				"install_progress.reporter(): retry must be a function")
		end)
	end)

	helpers.it("checks an adapter's progress port and names what is missing", function()
		with_progress(function(Progress)
			helpers.assert_nil(Progress.check_reporter(nil, "fetch"))
			helpers.assert_nil(Progress.check_reporter(Progress.reporter("install"), "fetch"))
			local without_note = Progress.reporter("install")
			without_note.note = nil
			helpers.assert_nil(Progress.check_reporter(without_note, "fetch"), "notes are optional")
			helpers.assert_eq(refusal(function() Progress.check_reporter("x", "fetch") end),
				"Invalid fetch port: progress")
			for _, name in ipairs({ "step", "done", "failed", "cancelled", "released", "note" }) do
				local broken = Progress.reporter("install")
				broken[name] = "x"
				helpers.assert_eq(refusal(function() Progress.check_reporter(broken, "fetch") end),
					"Invalid fetch progress port: " .. name)
			end
		end)
	end)
end)
