--- tests/unit/ai/engine/agent/test_connectors_handoff_behaviour.lua

--- ==============================================================================
--- MODULE: AI Agent Connectors Handoff (Linux)
--- DESCRIPTION:
--- Hands actions to the desktop and drives run() to its end: each refusal, the
--- temporary files, and which job still blocks the shutdown.
--- ==============================================================================

local helpers = require("tests.helpers")
local Agent = require("ai.engine.agent.agent")
local Logger = require("core.logger.engine.shim")
local World = require("tests.support.ai.agent_connectors_world")

local REMINDER = World.REMINDER
local MAIL = World.MAIL
local TOOL = World.TOOL
local config = World.config
local patched = World.patched
local with_connectors = World.with_connectors
local fakes = World.fakes





-- ==================================
-- ==================================
-- ======= 1/ Desktop handoff =======
-- ==================================
-- ==================================

helpers.describe("agent connectors: the desktop handoff", function()
	for _, case in ipairs({
		{ name = "an exit status", result = { ok = false, code = 4 }, reason = "xdg-email failed: exit code 4" },
		{ name = "a named error", result = { ok = false, code = 4, error = "boom" }, reason = "xdg-email failed: boom" },
		{ name = "a truthy ok", result = { ok = "yes", code = 0 }, reason = "xdg-email failed: exit code 0" },
		{ name = "a bare answer", result = "gone", reason = "xdg-email failed: gone" },
	}) do
		helpers.it("reports " .. case.name .. " once, with its reason", function()
			local deps, world = fakes()
			with_connectors(deps, function(Connectors, outcomes, done)
				Connectors.run(config(), MAIL, done)
				world.runs[1].operation.answer(case.result)
				world.runs[1].operation.answer(case.result)
				helpers.assert_eq(outcomes, { { ok = false, reason = case.reason } })
			end)
		end)
	end

	helpers.it("says why a refused launcher did not start, then holds no debt", function()
		local deps, world = fakes({ run = function() return nil, "no launcher" end })
		with_connectors(deps, function(Connectors, outcomes, done)
			helpers.assert_eq(Connectors.run(config(), REMINDER, done), false)
			helpers.assert_eq(outcomes, { { ok = false, reason = "xdg-open could not start: no launcher" } })
			helpers.assert_eq(world.removed, { "/owned/private/task.ics", "/owned/private" },
				"a calendar file nobody will read goes at once")
			helpers.assert_eq(Connectors.cleanup(), true)
		end)
	end)

	helpers.it("reports a refused launcher once, even when it answers later", function()
		local answer
		local deps = fakes({ run = function(_, _, _, callback)
			answer = callback
			return nil, "watcher refused", { on_settled = function() return true end }
		end })
		with_connectors(deps, function(Connectors, outcomes, done)
			helpers.assert_eq(Connectors.run(config(), MAIL, done), false)
			answer({ ok = true, code = 0 })
			helpers.assert_eq(outcomes, { { ok = false, reason = "xdg-email could not start: watcher refused" } })
		end)
	end)

	helpers.it("lets a launcher error reach the caller", function()
		local deps = fakes({ run = function() error("launcher broke", 0) end })
		with_connectors(deps, function(Connectors, outcomes, done)
			local ok, why = pcall(Connectors.run, config(), MAIL, done)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(why, "launcher broke")
			helpers.assert_eq(outcomes, {})
		end)
	end)

	helpers.it("looks for xdg-email by that name, and falls back to the mailto: link", function()
		local asked = {}
		local deps, world = fakes({ has_command = function(name) asked[#asked + 1] = name; return false end })
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), MAIL, done)
		end)
		helpers.assert_eq(asked, { "xdg-email" })
		helpers.assert_eq(world.runs[1].executable, "xdg-open")
		helpers.assert_eq(world.runs[1].args, { Agent.mailto(MAIL) })
	end)
end)

helpers.describe("agent connectors: the desktop handoff: immediate answers", function()
	helpers.it("delivers an immediate answer after run() has finished preparing", function()
		local order = {}
		local deps = fakes({ run = function(_, _, _, callback)
			callback({ ok = false, code = 2 })
			order[#order + 1] = "launched"
			return { started = true }
		end })
		with_connectors(deps, function(Connectors)
			local accepted = Connectors.run(config(), MAIL, function(ok, reason)
				order[#order + 1] = tostring(ok) .. ":" .. tostring(reason)
			end)
			helpers.assert_true(accepted)
		end)
		helpers.assert_eq(order, { "launched", "false:xdg-email failed: exit code 2" })
	end)

	helpers.it("logs an immediate completion callback which raises", function()
		local errors = {}
		patched({ { Logger, "error", function(_, message) errors[#errors + 1] = message end } }, function()
			local deps = fakes({ run = function(_, _, _, callback)
				callback({ ok = true, code = 0 }); return { started = true }
			end })
			with_connectors(deps, function(Connectors)
				helpers.assert_true(Connectors.run(config(), MAIL, function() error("caller bug") end))
			end)
		end)
		helpers.assert_eq(errors, { "Agent connector completion callback failed." })
	end)
end)





-- ==================================
-- ==================================
-- ========== 2/ Admission ==========
-- ==================================
-- ==================================

--- Writes one reminder whose writer returned an owned-removal receipt, lets
--- the handoff finish, then cleans up.
local function cleanup_receipt(remove_owned, target_kind, body)
	local previous = package.loaded["core.fs.engine.native_directory"]
	package.loaded["core.fs.engine.native_directory"] = { target_kind = target_kind }
	local ok, why = xpcall(function()
		local deps, world = fakes()
		deps.write_file = function() return true, remove_owned, nil, true end
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), REMINDER, done)
			world.runs[1].operation.answer({ ok = true, code = 0 })
			body(Connectors, world)
		end)
	end, debug.traceback)
	package.loaded["core.fs.engine.native_directory"] = previous
	if not ok then error(why, 0) end
end

helpers.describe("agent connectors: run() and its temporary files", function()
	for _, case in ipairs({
		{ name = "a missing callback", action = MAIL, done = false, message = "on_done must be a function" },
		{ name = "a missing action", action = false, done = true, message = "an action is required" },
		{ name = "an unknown type", action = { type = "fax" }, done = true, message = "unknown action type fax" },
	}) do
		helpers.it("refuses " .. case.name .. " by name and stays usable", function()
			with_connectors((fakes()), function(Connectors, outcomes, done)
				local ok, why = pcall(Connectors.run, config(), case.action or nil, case.done and done or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(why), "agent_connectors.run: " .. case.message)
				helpers.assert_eq(outcomes, {})
				helpers.assert_true(Connectors.shutdown(), "a refused call leaves no admission open")
			end)
		end)
	end

	helpers.it("releases the calendar file of a preparation which raised", function()
		local deps, world = fakes({ run = function() error("launcher broke", 0) end })
		with_connectors(deps, function(Connectors, _, done)
			-- A raising launcher leaves its handoff pending, so the file stays.
			helpers.assert_eq(pcall(Connectors.run, config(), REMINDER, done), false)
			helpers.assert_eq(world.removed, {})
		end)
		deps, world = fakes({ write_file = function() error("disk broke", 0) end })
		with_connectors(deps, function(Connectors, _, done)
			helpers.assert_eq(pcall(Connectors.run, config(), REMINDER, done), false)
			helpers.assert_eq(world.removed, { "/owned/private/task.ics", "/owned/private" })
		end)
	end)

	for _, case in ipairs({
		{ name = "a matching image", image = function() return true end, ok = true },
		{ name = "a different image", image = function() return false end, ok = false },
		{ name = "a truthy image answer", image = function() return "yes" end, ok = false },
		{ name = "a raising image check", image = function() error("refused") end, ok = false },
	}) do
		helpers.it("opens the calendar file only after " .. case.name, function()
			local checked
			local deps, world = fakes()
			deps.write_file = function(_, content)
				return true, nil, function(expected) checked = expected == content; return case.image() end, true
			end
			with_connectors(deps, function(Connectors, outcomes, done)
				helpers.assert_eq(Connectors.run(config(), REMINDER, done), case.ok)
				helpers.assert_eq(checked, true, "the written bytes are the ones proved")
				helpers.assert_eq(#world.runs, case.ok and 1 or 0)
				helpers.assert_eq(outcomes, case.ok and {}
					or { { ok = false, reason = "the calendar file could not be written" } })
			end)
		end)
	end

	helpers.it("does not turn a failed write into a success with a matching image", function()
		local deps, world = fakes()
		deps.write_file = function() return false, nil, function() return true end, true end
		with_connectors(deps, function(Connectors, _, done)
			helpers.assert_eq(Connectors.run(config(), REMINDER, done), false)
			helpers.assert_eq(#world.runs, 0)
		end)
	end)

	helpers.it("releases only the folder when the writer says it owns no file", function()
		local deps, world = fakes()
		deps.write_file = function() return false, nil, nil, false end
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), REMINDER, done)
			helpers.assert_eq(world.removed, { "/owned/private" })
		end)
	end)
end)

helpers.describe("agent connectors: run() and its temporary files: stop during preparation", function()
	helpers.it("releases its folder before returning when a stop arrived during preparation", function()
		local Connectors
		local deps, world = fakes({ private_dir = function() Connectors.shutdown(); return "/owned/private" end })
		with_connectors(deps, function(module, _, done)
			Connectors = module
			helpers.assert_eq(module.run(config(), REMINDER, done), false)
			helpers.assert_eq(world.removed, { "/owned/private" })
		end)
	end)

	helpers.it("removes the calendar file when its launcher ends after a stop", function()
		local deps, world = fakes()
		with_connectors(deps, function(Connectors, outcomes, done)
			Connectors.run(config(), REMINDER, done)
			Connectors.shutdown()
			helpers.assert_eq(world.removed, {}, "the launcher may still be reading it")
			world.runs[1].operation.answer({ ok = true, code = 0 })
			helpers.assert_eq(world.removed, { "/owned/private/task.ics", "/owned/private" },
				"no later shutdown pass is needed")
			helpers.assert_eq(outcomes, {})
		end)
	end)

	helpers.it("offers no tool once stopping, even from its cache", function()
		with_connectors((fakes()), function(Connectors)
			helpers.assert_eq(Connectors.tools(config()), { "tool" })
			Connectors.shutdown()
			helpers.assert_eq(Connectors.tools(config()), {})
		end)
	end)

	helpers.it("removes a calendar file through its creation receipt, never by path", function()
		local calls = 0
		cleanup_receipt(function() calls = calls + 1; return true end,
			function() error("must not be asked") end, function(Connectors, world)
				helpers.assert_eq(Connectors.cleanup(), true)
				helpers.assert_eq(calls, 1)
				helpers.assert_eq(world.removed, { "/owned/private" })
			end)
	end)

	for _, case in ipairs({
		{ name = "a refused receipt over an absent file", receipt = function() return false end,
			kind = function() return nil, nil, "ENOENT" end, gone = true },
		{ name = "a truthy receipt over a present file", receipt = function() return "yes" end,
			kind = function() return "file" end, gone = false },
		{ name = "a raising receipt over an unreadable file", receipt = function() error("refused") end,
			kind = function() return nil, nil, "EACCES" end, gone = false },
		{ name = "a refused receipt and a raising check", receipt = function() return false end,
			kind = function() error("refused") end, gone = false },
		{ name = "a refused receipt over a kind with a stale code", receipt = function() return false end,
			kind = function() return "file", nil, "ENOENT" end, gone = false },
	}) do
		helpers.it("decides absence after " .. case.name, function()
			local warnings = {}
			patched({ { Logger, "warn", function(_, message) warnings[#warnings + 1] = message end } }, function()
				cleanup_receipt(case.receipt, case.kind, function(Connectors)
					helpers.assert_eq(Connectors.cleanup(), case.gone)
				end)
			end)
			helpers.assert_eq(warnings, case.gone and {}
				or { "A temporary calendar file could not be deleted; it is retried later." })
		end)
	end
end)

helpers.describe("agent connectors: run() and its temporary files: retries", function()
	for _, case in ipairs({
		{ name = "an already absent file", file = { nil, "absent", 2 }, dir = true, gone = true },
		{ name = "a refused file removal", file = { nil, "denied", 13 }, dir = true, gone = false },
		{ name = "a refused folder removal", file = { true }, dir = false, gone = false },
	}) do
		helpers.it("retries later after " .. case.name .. " only when something remains", function()
			local healed, attempts = false, 0
			local deps, world = fakes()
			deps.remove = function(path)
				attempts = attempts + 1
				if healed then return true end
				if path:sub(-4) == ".ics" then return case.file[1], case.file[2], case.file[3] end
				return case.dir
			end
			with_connectors(deps, function(Connectors, _, done)
				Connectors.run(config(), REMINDER, done)
				world.runs[1].operation.answer({ ok = true, code = 0 })
				helpers.assert_eq(Connectors.cleanup(), case.gone)
				helpers.assert_eq(attempts, 2)
				healed = true
				helpers.assert_eq(Connectors.cleanup(), true)
				helpers.assert_eq(attempts, case.gone and 2 or 4)
			end)
		end)
	end

	helpers.it("keeps the file while its launcher runs", function()
		local deps, world = fakes()
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), REMINDER, done)
			helpers.assert_eq(Connectors.cleanup(), false)
			helpers.assert_eq(world.removed, {})
		end)
	end)

	helpers.it("keeps the file while a tool runs", function()
		local deps, world = fakes()
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), REMINDER, done)
			world.runs[1].operation.answer({ ok = true, code = 0 })
			Connectors.run(config(), TOOL, done)
			helpers.assert_eq(Connectors.cleanup(), false)
			helpers.assert_eq(world.removed, {})
		end)
	end)

	helpers.it("refuses to swap boundaries while a job is owed", function()
		for _, action in ipairs({ TOOL, MAIL }) do
			local deps, world = fakes()
			with_connectors(deps, function(Connectors, _, done)
				Connectors.run(config(), action, done)
				local ok, why = pcall(Connectors._set_deps_for_test, {})
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(why), "still own cleanup debt")
				local job = (world.tools[1] or world.runs[1]).operation
				job.answer({ ok = true, code = 0 }); job.close()
				Connectors._set_deps_for_test({})
			end)
		end
	end)

	helpers.it("forgets the pending files and the tools cache with new boundaries", function()
		local deps, world = fakes()
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), REMINDER, done)
			world.runs[1].operation.answer({ ok = true, code = 0 })
			Connectors.tools(config())
			local next_deps, next_world = fakes()
			Connectors._set_deps_for_test(next_deps)
			Connectors.cleanup()
			helpers.assert_eq(next_world.removed, {})
			Connectors.tools(config())
			helpers.assert_eq(next_world.listed, 1)
		end)
	end)
end)

helpers.describe("agent connectors: run() and its temporary files: shutdown", function()
	helpers.it("answers the first shutdown only, not a reentrant one", function()
		local inner, Connectors, operation
		local cancels = 0
		local deps, world = fakes()
		world.shape = function(made)
			made.cancel = function()
				cancels = cancels + 1
				if cancels == 1 then inner = Connectors.shutdown() end
				return true
			end
		end
		with_connectors(deps, function(module, _, done)
			Connectors = module
			module.run(config(), TOOL, done)
			operation = world.tools[1].operation
			helpers.assert_eq(module.shutdown(), false)
			helpers.assert_eq(inner, false)
			helpers.assert_eq(cancels, 1, "a reentrant shutdown cancels nothing again")
			operation.close()
			helpers.assert_true(module.shutdown(), "the guard is released after each pass")
		end)
	end)

	helpers.it("does not acknowledge a shutdown whose file cleanup raised", function()
		local broken = true
		local deps, world = fakes({ remove = function()
			if broken then error("filesystem broke") end
			return true
		end })
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), REMINDER, done)
			world.runs[1].operation.answer({ ok = true, code = 0 })
			helpers.assert_eq(Connectors.shutdown(), false)
			broken = false
			helpers.assert_true(Connectors.shutdown(), "a later pass cleans and acknowledges")
		end)
	end)
end)
