--- tests/unit/keyboard/engine/install_reports/test_install_step_log_lines.lua

--- ==============================================================================
--- MODULE: Remap Engine Install Step Log Lines
--- DESCRIPTION:
--- Pins each line of keyboard/engine/runtime/install_step_log.lua: how an event
--- opens, ends or adds one, and the words, duration, size and speed it shows.
--- ==============================================================================

local helpers = require("tests.helpers")
local StepLog = require("keyboard.engine.runtime.install_step_log")

local PREFIX = "karabiner.install_progress."

--- Words that echo their key and arguments, so a test reads every field.
local WORDS = {
	format = function(key, ...)
		local parts = { (key:gsub("^karabiner%.install_progress%.", "")) }
		for _, value in ipairs({ ... }) do parts[#parts + 1] = tostring(value) end
		return table.concat(parts, "|")
	end,
	step_label = function(step) return "step:" .. step end,
	reason = function(reason) return "because " .. tostring(reason) end,
	log_path = function() return "/logs/today.log" end,
}

--- Builds a log whose clock the test moves.
--- @return table log
--- @return table clock { at }.
local function new_log()
	local clock = { at = 100 }
	return StepLog.new(function() return clock.at end), clock
end

--- Applies events, one second apart.
--- @param events table Events in order.
--- @return table log
local function after(events)
	local log, clock = new_log()
	for _, event in ipairs(events) do
		clock.at = clock.at + 1
		log.apply(event)
	end
	return log
end

--- The text of one rendered line.
--- @param line table One line of log.lines().
--- @param now number|nil Clock seconds.
--- @return string text
local function text_of(line, now)
	return StepLog.render({ line }, now or 0, WORDS)[1].text
end

--- The message of a refused call, without the position the runner puts before it.
--- @param fn function Call expected to raise.
--- @return string message
local function refusal(fn)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, "the call had to raise")
	return (tostring(err):gsub("^[^\n]-%.lua:%d+: ", ""))
end





-- ==================================
-- ==================================
-- ======= 1/ Events To Lines =======
-- ==================================
-- ==================================

helpers.describe("install step log: events", function()
	helpers.it("ends the running line as done when a step or an action follows", function()
		local log = after({
			{ kind = "step", step = "download", transfer = { path = "/tmp/a", bytes = 5000 } },
			{ kind = "step", step = "install" },
			{ kind = "note", note = "admin_password", outcome = "running" },
			{ kind = "note", note = "files_copied", outcome = "running" },
		})
		helpers.assert_eq(log.lines(), {
			{ kind = "step", name = "download", state = "done", started = 101, ended = 102, total = 5000, bytes = 0 },
			{ kind = "step", name = "install", state = "done", started = 102, ended = 103 },
			{ kind = "note", name = "admin_password", state = "done", started = 103, ended = 104 },
			{ kind = "note", name = "files_copied", state = "running", started = 104 },
		})
	end)

	helpers.it("settles the last line of an action, or adds one that never ran", function()
		local log = after({
			{ kind = "step", step = "install" },
			{ kind = "note", note = "files_copied", outcome = "running" },
			{ kind = "note", note = "files_copied", outcome = "running" },
			{ kind = "note", note = "files_copied", outcome = "failed" },
			{ kind = "note", note = "services_started", outcome = "done" },
		})
		helpers.assert_eq(log.lines(), {
			{ kind = "step", name = "install", state = "done", started = 101, ended = 102 },
			{ kind = "note", name = "files_copied", state = "done", started = 102, ended = 103 },
			{ kind = "note", name = "files_copied", state = "failed", started = 103, ended = 104 },
			{ kind = "note", name = "services_started", state = "done", started = 105, ended = 105 },
		})
	end)

	helpers.it("settles an action opened by the first line, never a step of the same name", function()
		local log = after({
			{ kind = "note", note = "install", outcome = "running" },
			{ kind = "step", step = "install" },
			{ kind = "note", note = "install", outcome = "failed" },
		})
		helpers.assert_eq(log.lines(), {
			{ kind = "note", name = "install", state = "failed", started = 101, ended = 103 },
			{ kind = "step", name = "install", state = "running", started = 102 },
		})
	end)

	helpers.it("ends the session's lines with each outcome", function()
		local running = { kind = "step", step = "install" }
		for kind, case in pairs({
			done = { state = "done", outcome = { kind = "outcome", state = "done", started = 102, ended = 102 } },
			failed = { state = "failed", reason = "why",
				outcome = { kind = "outcome", state = "failed", started = 102, ended = 102, reason = "why" } },
			cancelled = { state = "cancelled" },
			released = { state = "done" },
			unknown = { running = true },
		}) do
			local lines = after({ running, { kind = kind, reason = "why" } }).lines()
			helpers.assert_eq(lines, {
				{ kind = "step", name = "install", state = case.state or "running", started = 101,
					ended = not case.running and 102 or nil, reason = case.reason },
				case.outcome,
			}, kind)
		end
	end)

	helpers.it("ends the running step even below an action that was already over", function()
		local log = after({ { kind = "step", step = "install" }, { kind = "note", note = "files_copied", outcome = "done" },
			{ kind = "cancelled" } })
		helpers.assert_eq(log.lines()[1].state, "cancelled")
		helpers.assert_eq(log.lines()[2].state, "done")
	end)
end)

helpers.describe("install step log: what it hands out", function()
	helpers.it("names the actions the install engine reports", function()
		helpers.assert_eq(StepLog.NOTES, require("keyboard.engine.runtime_install_names").NOTE)
	end)

	helpers.it("hands out copies of its lines", function()
		local log = after({ { kind = "step", step = "install" } })
		log.lines()[1].state = "changed"
		helpers.assert_eq(log.lines()[1].state, "running")
	end)

	helpers.it("names what is missing to build or feed it", function()
		helpers.assert_eq(refusal(function() StepLog.new() end), "install_step_log.new(): a clock is required")
		local log = new_log()
		helpers.assert_eq(refusal(function() log.apply("step") end), "install_step_log.apply(): an event is required")
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Download Measure =======
-- ===================================
-- ===================================

helpers.describe("install step log: download measure", function()
	helpers.it("counts the bytes of the running download, never past its size", function()
		local log, clock = new_log()
		log.transfer(10)
		helpers.assert_eq(log.lines(), {}, "nothing to measure yet")
		log.apply({ kind = "step", step = "download", transfer = { path = "/tmp/a", bytes = 5000 } })
		clock.at = 103
		log.transfer(1200)
		log.transfer("1300")
		helpers.assert_eq(log.lines()[1].bytes, 1200)
		helpers.assert_eq(log.lines()[1].measured, 103)
		log.transfer(9000)
		helpers.assert_eq(log.lines()[1].bytes, 5000)
	end)

	helpers.it("measures neither a line without a size nor a line that ended", function()
		local plain = after({ { kind = "step", step = "install" } })
		plain.transfer(10)
		helpers.assert_nil(plain.lines()[1].bytes)
		local ended = after({ { kind = "step", step = "download", transfer = { path = "/tmp/a", bytes = 5000 } },
			{ kind = "released" } })
		ended.transfer(10)
		helpers.assert_eq(ended.lines()[1].bytes, 0)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Words Of A Line =======
-- ==================================
-- ==================================

helpers.describe("install step log: words", function()
	helpers.it("words a step and an action in each state with its duration", function()
		for state, expected in pairs({
			running = "log.running|%s|log.duration|2.5",
			done = "log.done|%s|log.duration|2.0",
			failed = "log.failed|%s|log.duration|2.0|because why",
			cancelled = "log.cancelled|%s|log.duration|2.0",
		}) do
			local ended = state ~= "running" and 102 or nil
			for kind, label in pairs({ step = "step:install", note = "note.install" }) do
				local rendered = StepLog.render({ { kind = kind, name = "install", state = state, started = 100,
					ended = ended, reason = "why" } }, 102.5, WORDS)
				helpers.assert_eq(rendered, { { state = state, text = expected:format(label) } }, kind .. " " .. state)
			end
		end
	end)

	helpers.it("never shows a negative duration", function()
		helpers.assert_eq(text_of({ kind = "step", name = "install", state = "running", started = 100 }, 90),
			"log.running|step:install|log.duration|0.0")
	end)

	helpers.it("shows the download's size and speed since its last measure", function()
		local line = { kind = "step", name = "download", state = "running", started = 100, total = 40e6, bytes = 10e6,
			measured = 104 }
		local running = "log.running|step:download|log.duration|10.0 — log.transfer|"
		helpers.assert_eq(text_of(line, 110), running .. "10.0|40.0|2.5")
		line.measured = nil
		helpers.assert_eq(text_of(line, 110), running .. "10.0|40.0|1.0", "no measure yet: since now")
		line.bytes = nil
		helpers.assert_eq(text_of(line, 110), running .. "0.0|40.0|0.0", "nothing received yet")
	end)

	helpers.it("counts a megabyte as a million bytes", function()
		local line = { kind = "step", name = "download", state = "running", started = 100, total = 2100000, bytes = 1050000 }
		helpers.assert_eq(text_of(line, 101), "log.running|step:download|log.duration|1.0 — log.transfer|1.1|2.1|1.1")
	end)

	helpers.it("shows a finite speed for a measure taken as the download starts", function()
		local line = { kind = "step", name = "download", state = "running", started = 100, total = 40e6, bytes = 1000,
			measured = 100 }
		helpers.assert_eq(text_of(line, 100), "log.running|step:download|log.duration|0.0 — log.transfer|0.0|40.0|1.0")
	end)

	helpers.it("ends with the success sentence or the log's place", function()
		helpers.assert_eq(StepLog.render({
			{ kind = "outcome", state = "done", started = 1, ended = 1 },
			{ kind = "outcome", state = "failed", started = 1, ended = 1, reason = "why" },
		}, 0, WORDS), {
			{ state = "done", text = "done" },
			{ state = "failed", text = "log_hint|/logs/today.log" },
		})
	end)

	helpers.it("asks for every wording under the install's own keys", function()
		local keys = {}
		local words = setmetatable({ format = function(key) keys[#keys + 1] = key; return key end }, { __index = WORDS })
		StepLog.render({ { kind = "note", name = "files_copied", state = "done", started = 0, ended = 1 } }, 0, words)
		helpers.assert_eq(keys, { PREFIX .. "note.files_copied", PREFIX .. "log.duration", PREFIX .. "log.done" })
	end)

	helpers.it("requires every word before it words a line", function()
		helpers.assert_eq(refusal(function() StepLog.render({}, 0, "words") end),
			"install_step_log.render(): words are required")
		for name in pairs(WORDS) do
			local words = {}
			for key, value in pairs(WORDS) do words[key] = value end
			words[name] = "x"
			helpers.assert_eq(refusal(function() StepLog.render({}, 0, words) end),
				"install_step_log.render(): words are required", name)
		end
	end)
end)
