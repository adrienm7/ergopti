--- tests/unit/ai/engine/agent/test_connectors_refusals.lua

--- ==============================================================================
--- MODULE: AI Agent Connector Refusal Tests (macOS)
--- DESCRIPTION:
--- Runs ai/engine/agent/connectors.lua with the process launcher and the
--- temporary files faked, and drives every way an action can fail: a process
--- that cannot start, a non-zero exit, an input file that cannot be created,
--- written or removed, an unreadable Shortcuts list and invalid arguments.
--- Each must report exactly one reason and leave no input file behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local LogFixture = require("tests.support.ai.agt_log_fixture")
local Errors = require("diagnostics._generated.adapter_errors")

local MODULES = {
	"ai.engine.agent.connectors", "core.process.adapters.shell_runner",
	"core.fs.adapters.file_system", "core.logger.engine.logger",
}

local INPUT = "/private/tmp/lua_agent_input"

--- Loads the connectors over a fake launcher and file system.
--- @param scenario function Receives (Connectors, world).
--- @param setup table|nil { settled, start_refused, no_temp, append_result,
---        delete_result, delete_raises, open_result }.
local function with_connectors(scenario, setup)
	setup = setup or {}
	helpers.with_fresh_modules(MODULES, function()
		local world = { spawns = {}, removed = {}, opens = {}, starts = 0, deletes = 0 }
		local logger
		logger, world.logs = LogFixture.new()
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.process.adapters.shell_runner"] = {
			spawn = function(executable, args, on_done)
				world.spawns[#world.spawns + 1] = { executable = executable, args = args, on_done = on_done }
				return {
					isSettled = function() return setup.settled == true end,
					start = function()
						world.starts = world.starts + 1
						return not setup.start_refused
					end,
				}
			end,
			open = function(target)
				world.opens[#world.opens + 1] = target
				return setup.open_result
			end,
		}
		package.loaded["core.fs.adapters.file_system"] = {
			create_secure_temp_file = function()
				if setup.no_temp then return nil, "disk full" end
				return INPUT
			end,
			append = function()
				if setup.append_result == nil then return true end
				return setup.append_result
			end,
			delete = function(path)
				-- A delete of nothing leaves no trace in the list
				world.deletes = world.deletes + 1
				world.removed[#world.removed + 1] = path
				if setup.delete_raises then error("delete exploded") end
				if setup.delete_result == nil then return true end
				return setup.delete_result
			end,
		}
		scenario(require("ai.engine.agent.connectors"), world)
	end)
end

--- Runs an action and records every completion.
--- @return boolean started, table outcomes
local function run(Connectors, action)
	local outcomes = {}
	local started = Connectors.run(action, function(ok, detail) outcomes[#outcomes + 1] = { ok = ok, detail = detail } end)
	return started, outcomes
end

local REMINDER = { type = "reminder", title = "x" }
local SHORTCUT = { type = "shortcut", name = "Focus", input = "Bonjour" }

helpers.describe("AI agent connectors that cannot run (macOS)", function()
	helpers.it("reports osascript that cannot be constructed without trying to start it", function()
		with_connectors(function(Connectors, world)
			local started, outcomes = run(Connectors, REMINDER)
			helpers.assert_eq(started, false)
			helpers.assert_eq(world.starts, 0)
			helpers.assert_eq(#outcomes, 1)
			helpers.assert_eq(outcomes[1].ok, false)
			helpers.assert_eq(outcomes[1].detail.reason, Errors.CONNECTOR_OSASCRIPT_NOT_STARTED)
			helpers.assert_true(LogFixture.find(world.logs, "error", "The reminder connector could not be constructed.") ~= nil)
			helpers.assert_true(LogFixture.find(world.logs, "error", "ended before running") ~= nil)
		end, { settled = true })
	end)

	helpers.it("reports osascript that refuses to start", function()
		with_connectors(function(Connectors, world)
			local started, outcomes = run(Connectors, REMINDER)
			helpers.assert_eq(started, false)
			helpers.assert_eq(#outcomes, 1)
			helpers.assert_eq(outcomes[1].detail.reason, Errors.CONNECTOR_OSASCRIPT_NOT_STARTED)
			helpers.assert_true(LogFixture.find(world.logs, "error", "The reminder connector could not start.") ~= nil)
		end, { start_refused = true })
	end)

	helpers.it("removes the input file of a shortcut that never started", function()
		for _, setup in ipairs({ { settled = true }, { start_refused = true } }) do
			with_connectors(function(Connectors, world)
				local started, outcomes = run(Connectors, SHORTCUT)
				helpers.assert_eq(started, false)
				helpers.assert_eq(world.removed[1], INPUT)
				helpers.assert_eq(#world.removed, 1)
				helpers.assert_eq(#outcomes, 1)
				helpers.assert_eq(outcomes[1].ok, false)
				helpers.assert_eq(outcomes[1].detail.reason, Errors.CONNECTOR_SHORTCUTS_NOT_STARTED)
				helpers.assert_true(LogFixture.find(world.logs, "error", "shortcut connector ended before running") ~= nil)
			end, setup)
		end
	end)

	helpers.it("has nothing to remove when a shortcut without input cannot start", function()
		with_connectors(function(Connectors, world)
			local started, outcomes = run(Connectors, { type = "shortcut", name = "Focus" })
			helpers.assert_eq(started, false)
			helpers.assert_eq(world.deletes, 0)
			helpers.assert_eq(outcomes[1].detail.reason, Errors.CONNECTOR_SHORTCUTS_NOT_STARTED)
			helpers.assert_true(LogFixture.find(world.logs, "error", "The shortcut connector could not start.") ~= nil)
		end, { start_refused = true })
	end)
end)

helpers.describe("AI agent shortcut input file (macOS)", function()
	helpers.it("does not run a shortcut whose input file cannot be created", function()
		with_connectors(function(Connectors, world)
			local started, outcomes = run(Connectors, SHORTCUT)
			helpers.assert_eq(started, false)
			helpers.assert_eq(#world.spawns, 0)
			helpers.assert_eq(#outcomes, 1)
			helpers.assert_eq(outcomes[1].ok, false)
			helpers.assert_eq(outcomes[1].detail.reason, Errors.CONNECTOR_NO_INPUT_FILE)
			helpers.assert_true(LogFixture.find(world.logs, "error", "could not be created: disk full") ~= nil)
		end, { no_temp = true })
	end)

	helpers.it("does not run a shortcut whose input was not written, and removes the file", function()
		for _, result in ipairs({ false, "partial" }) do
			with_connectors(function(Connectors, world)
				local started, outcomes = run(Connectors, SHORTCUT)
				helpers.assert_eq(started, false)
				helpers.assert_eq(#world.spawns, 0)
				helpers.assert_eq(world.removed[1], INPUT)
				helpers.assert_eq(#outcomes, 1)
				helpers.assert_eq(outcomes[1].ok, false)
				helpers.assert_eq(outcomes[1].detail.reason, Errors.CONNECTOR_INPUT_NOT_WRITTEN)
				helpers.assert_true(LogFixture.find(world.logs, "error", "input could not be written") ~= nil)
			end, { append_result = result })
		end
	end)

	helpers.it("reports an input file that stayed behind, whether refused or raised", function()
		for _, case in ipairs({ { delete_result = false, said = "false" }, { delete_raises = true, said = "delete exploded" } }) do
			with_connectors(function(Connectors, world)
				local _, outcomes = run(Connectors, SHORTCUT)
				world.spawns[1].on_done(0, "", "")
				helpers.assert_eq(outcomes[1].ok, true, "the shortcut itself ran")
				local line = LogFixture.find(world.logs, "error", "input file could not be removed")
				helpers.assert_true(line ~= nil)
				helpers.assert_true(line.text:find(case.said, 1, true) ~= nil)
			end, case)
		end
	end)

	helpers.it("stays quiet about an input file that was removed", function()
		with_connectors(function(Connectors, world)
			run(Connectors, SHORTCUT)
			world.spawns[1].on_done(0, "", "")
			helpers.assert_eq(LogFixture.count(world.logs, "error"), 0)
			helpers.assert_true(LogFixture.find(world.logs, "success", "shortcut connector completed") ~= nil)
			helpers.assert_true(LogFixture.find(world.logs, "start", "(4 argument(s))") ~= nil)
		end)
	end)
end)

helpers.describe("AI agent connector failures (macOS)", function()
	helpers.it("reports the exit status and the trimmed error of a failed script", function()
		with_connectors(function(Connectors, world)
			local started, outcomes = run(Connectors, REMINDER)
			helpers.assert_eq(started, true)
			world.spawns[1].on_done(2, "", "no writable calendar\n\n")
			helpers.assert_eq(#outcomes, 1)
			helpers.assert_eq(outcomes[1].ok, false)
			helpers.assert_eq(outcomes[1].detail.reason, Errors.CONNECTOR_EXIT_FAILED)
			helpers.assert_eq(outcomes[1].detail.detail, "exit 2: no writable calendar")
			helpers.assert_true(LogFixture.find(world.logs, "error", "failed (exit 2): no writable calendar.") ~= nil)
		end)
	end)

	helpers.it("tolerates a script that left no error text", function()
		with_connectors(function(Connectors, world)
			local _, outcomes = run(Connectors, REMINDER)
			world.spawns[1].on_done(1, "", nil)
			helpers.assert_eq(outcomes[1].detail.detail, "exit 1: ")
		end)
	end)

	helpers.it("recognizes a refused permission by its code or by its sentence alone", function()
		for _, case in ipairs({
			{ type = "calendar", app = "Calendar", stderr = "execution error (-1743)" },
			{ type = "reminder", app = "Reminders", stderr = "Not authorized to send Apple events" },
			{ type = "reminder", app = "Reminders", stderr = "-1743" },
			{ type = "mail", app = "Mail", stderr = "(-1743)" },
		}) do
			with_connectors(function(Connectors, world)
				local _, outcomes = run(Connectors, {
					type = case.type, title = "t", body = "b", start = "2026-01-02T03:04", ["end"] = "2026-01-02T04:04",
				})
				world.spawns[1].on_done(1, "", case.stderr)
				helpers.assert_eq(outcomes[1].ok, false)
				helpers.assert_eq(outcomes[1].detail.reason, Errors.CONNECTOR_AUTOMATION_REFUSED)
				helpers.assert_eq(outcomes[1].detail.permission, case.app)
				helpers.assert_true(LogFixture.find(world.logs, "error", "permission for " .. case.app) ~= nil)
			end)
		end
	end)

	helpers.it("reports the exit status and the trimmed error of a failed shortcut", function()
		with_connectors(function(Connectors, world)
			local _, outcomes = run(Connectors, { type = "shortcut", name = "Focus" })
			world.spawns[1].on_done(3, "", "boom\n")
			helpers.assert_eq(outcomes[1].detail.reason, Errors.CONNECTOR_EXIT_FAILED)
			helpers.assert_eq(outcomes[1].detail.detail, "exit 3: boom")
			helpers.assert_true(LogFixture.find(world.logs, "error", "The shortcut connector failed (exit 3): boom.") ~= nil)
			helpers.assert_eq(world.deletes, 0, "a shortcut without input has no file to remove")
			local other
			_, other = run(Connectors, { type = "shortcut", name = "Focus" })
			world.spawns[2].on_done(4, "", nil)
			helpers.assert_eq(other[1].detail.detail, "exit 4: ")
		end)
	end)

	helpers.it("logs a completed script and announces which connector ran", function()
		with_connectors(function(Connectors, world)
			run(Connectors, REMINDER)
			local start = LogFixture.find(world.logs, "start", "Running the reminder connector (Reminders, ")
			helpers.assert_true(start ~= nil)
			helpers.assert_true(start.text:find(#world.spawns[1].args[2] .. " byte(s)", 1, true) ~= nil)
			helpers.assert_eq(start.tag, "llm.agent_connectors")
			world.spawns[1].on_done(0, "", "")
			helpers.assert_true(LogFixture.find(world.logs, "success", "reminder connector completed") ~= nil)
		end)
	end)
end)

helpers.describe("AI agent connector arguments (macOS)", function()
	helpers.it("refuses a missing action, a missing callback and an unknown type", function()
		with_connectors(function(Connectors, world)
			local function refused(fragment, ...)
				local ok, err = pcall(...)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil, tostring(err))
			end
			refused("an action and on_done are required", Connectors.run, nil, function() end)
			refused("an action and on_done are required", Connectors.run, REMINDER, nil)
			refused("unknown action type teleport", Connectors.run, { type = "teleport" }, function() end)
			refused("a maximum and on_done are required", Connectors.list_tools, "3", function() end)
			refused("a maximum and on_done are required", Connectors.list_tools, 3, nil)
			refused("invalid local time tomorrow", Connectors.run,
				{ type = "reminder", title = "x", due = "tomorrow" }, function() end)
			refused("invalid local time 2026-01-02T03:04Z", Connectors.reminder_script,
				{ title = "x", due = "2026-01-02T03:04Z" })
			helpers.assert_eq(#world.spawns, 0)
		end)
	end)

	helpers.it("omits every optional part an action does not carry", function()
		with_connectors(function(Connectors)
			local calendar = Connectors.calendar_script({
				title = "t", start = "2026-01-02T03:04", ["end"] = "2026-01-02T04:04",
			})
			helpers.assert_true(calendar:find('{summary:"t", start date:startDate, end date:endDate}', 1, true) ~= nil)
			helpers.assert_nil(calendar:find("attendee", 1, true))
			local mail = Connectors.mail_script({ body = "b" })
			helpers.assert_eq(mail, table.concat({
				'tell application "Mail"',
				'\tset newMessage to make new outgoing message with properties {content:"b", visible:true}',
				"\tactivate",
				"end tell",
			}, "\n"))
		end)
	end)
end)

helpers.describe("AI agent shortcuts list (macOS)", function()
	helpers.it("answers nil with the trimmed reason when the listing fails", function()
		with_connectors(function(Connectors, world)
			local calls = {}
			local function done(names) calls[#calls + 1] = { names = names } end
			helpers.assert_eq(Connectors.list_tools(3, done), true)
			world.spawns[1].on_done(5, "Alpha\n", "denied\n")
			helpers.assert_nil(calls[1].names, "a failed listing is not read")
			helpers.assert_true(LogFixture.find(world.logs, "error", "failed (exit 5): denied.") ~= nil)
			Connectors.list_tools(3, done)
			world.spawns[2].on_done(0, nil, nil)
			helpers.assert_eq(#calls, 2)
			helpers.assert_nil(calls[2].names, "a listing without output is no list")
		end)
	end)

	helpers.it("splits any line ending, drops blank names and says how many it kept", function()
		with_connectors(function(Connectors, world)
			local listed
			Connectors.list_tools(5, function(names) listed = names end)
			world.spawns[1].on_done(0, "Alpha\r\n   \r\nBeta\rGamma", "")
			helpers.assert_eq(table.concat(listed, "|"), "Alpha|Beta|Gamma")
			helpers.assert_true(LogFixture.find(world.logs, "info", "3 tool(s)") ~= nil)
		end)
	end)

	helpers.it("answers nil once when the listing cannot start", function()
		for _, setup in ipairs({ { settled = true }, { start_refused = true } }) do
			with_connectors(function(Connectors, world)
				local calls, last = 0, "untouched"
				helpers.assert_eq(Connectors.list_tools(3, function(names) calls, last = calls + 1, names end), false)
				helpers.assert_eq(calls, 1)
				helpers.assert_nil(last)
				helpers.assert_true(LogFixture.find(world.logs, "error", "The shortcuts list could not") ~= nil)
			end, setup)
		end
	end)

	helpers.it("opens the Automation pane and reports whether macOS took it", function()
		for _, case in ipairs({ { result = true, expected = true }, { result = false, expected = false },
			{ result = "handle", expected = false } }) do
			with_connectors(function(Connectors, world)
				helpers.assert_eq(Connectors.open_automation_settings(), case.expected)
				helpers.assert_true(world.opens[1]:find("Privacy_Automation", 1, true) ~= nil)
			end, { open_result = case.result })
		end
	end)
end)
