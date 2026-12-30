--- tests/unit/ai/engine/agent/test_connectors_debt_outcomes.lua

--- ==============================================================================
--- MODULE: AI Agent Connectors, What Is Still Owed
--- DESCRIPTION:
--- A program which closes oddly, answers late or twice, or resists its
--- cancellation is accounted for once, and the files it could still read are
--- deleted exactly when nothing owes them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logger = require("core.logger.engine.shim")
local World = require("tests.support.ai.agent_connectors_world")

local REMINDER, MAIL, TOOL = World.REMINDER, World.MAIL, World.TOOL
local config, fakes, with_connectors = World.config, World.fakes, World.with_connectors





-- =============================
-- =============================
-- ======= 1/ User tools =======
-- =============================
-- =============================

helpers.describe("agent connectors: how a tool ends", function()
	helpers.it("says nothing about a tool which closed without an answer, even if one comes later", function()
		local deps, world = fakes()
		with_connectors(deps, function(Connectors, outcomes, done)
			Connectors.run(config(), TOOL, done)
			world.tools[1].operation.close()
			helpers.assert_eq(outcomes, {})
			world.tools[1].operation.answer({ ok = true, code = 0 })
			helpers.assert_eq(outcomes, {}, "a retired tool is not reported again")
			helpers.assert_true(Connectors.shutdown())
		end)
	end)

	helpers.it("reports an answer which comes after an unannounced close", function()
		local deps, world = fakes()
		world.shape = function(operation) operation.on_settled = function() return true end end
		with_connectors(deps, function(Connectors, outcomes, done)
			Connectors.run(config(), TOOL, done)
			world.tools[1].operation.close()
			helpers.assert_eq(outcomes, {})
			world.tools[1].operation.answer({ ok = true, code = 0 })
			helpers.assert_eq(outcomes, { { ok = true } })
		end)
	end)

	helpers.it("keeps owing a tool whose start raised without a reason", function()
		local deps = fakes({ run_tool = function() error() end })
		with_connectors(deps, function(Connectors, outcomes, done)
			helpers.assert_eq(Connectors.run(config(), TOOL, done), false)
			helpers.assert_eq(outcomes, {}, "the tool may be running: it is not reported as refused")
			helpers.assert_eq(Connectors.shutdown(), false)
		end)
	end)

	helpers.it("logs no failure after a delivered success, late or immediate", function()
		local errors = {}
		World.patched({ { Logger, "error", function(_, message) errors[#errors + 1] = message end } }, function()
			local deps, world = fakes({ run = function(_, _, _, callback)
				callback({ ok = true, code = 0 }); return { started = true }
			end })
			with_connectors(deps, function(Connectors, outcomes, done)
				Connectors.run(config(), TOOL, done)
				world.tools[1].operation.answer({ ok = true, code = 0 })
				world.tools[1].operation.close()
				Connectors.run(config(), MAIL, done)
				helpers.assert_eq(outcomes, { { ok = true }, { ok = true } })
			end)
		end)
		helpers.assert_eq(errors, {})
	end)
end)

helpers.describe("agent connectors: how a tool is canceled", function()
	helpers.it("cancels again, before run() returns, a tool which resisted a stop once", function()
		local Connectors, operation
		local deps = fakes({ run_tool = function(_, _, _, callback)
			Connectors.shutdown()
			operation = World.new_operation(callback)
			function operation:cancel()
				self.cancels = self.cancels + 1
				if self.cancels == 1 then error("still starting") end
				self.close()
				return true
			end
			return operation
		end })
		with_connectors(deps, function(module, outcomes, done)
			Connectors = module
			helpers.assert_eq(module.run(config(), TOOL, done), false)
			helpers.assert_eq(operation:is_settled(), true, "nothing is left running for a later pass")
			helpers.assert_eq(outcomes, {})
		end)
	end)

	helpers.it("does not cancel a tool which another cancellation already closed", function()
		local operations = {}
		local deps, world = fakes()
		world.shape = function(operation)
			operations[#operations + 1] = operation
			function operation:cancel()
				self.cancels = self.cancels + 1
				for _, one in ipairs(operations) do one.close() end
				return true
			end
		end
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), TOOL, done)
			Connectors.run(config(), TOOL, done)
			helpers.assert_true(Connectors.shutdown())
			helpers.assert_eq(operations[1].cancels + operations[2].cancels, 1)
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Desktop programs =======
-- ===================================
-- ===================================

helpers.describe("agent connectors: how a desktop program ends", function()
	helpers.it("ignores a launcher which answers again after a stop", function()
		local attempts = 0
		local deps, world = fakes({ remove = function() attempts = attempts + 1; return false end })
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), REMINDER, done)
			Connectors.shutdown()
			world.runs[1].operation.answer({ ok = true, code = 0 })
			helpers.assert_eq(attempts, 2, "the file, then its folder")
			world.runs[1].operation.answer({ ok = true, code = 0 })
			helpers.assert_eq(attempts, 2)
		end)
	end)

	helpers.it("holds the launcher's handle until it answers", function()
		local handles, answer = setmetatable({}, { __mode = "v" }), nil
		local deps = fakes({ run = function(_, _, _, callback)
			answer = callback
			handles[1] = { started = true }
			return handles[1]
		end })
		with_connectors(deps, function(Connectors, outcomes, done)
			Connectors.run(config(), MAIL, done)
			collectgarbage("collect"); collectgarbage("collect")
			helpers.assert_true(handles[1] ~= nil, "a collected handle would lose the child process")
			answer({ ok = true, code = 0 })
			helpers.assert_eq(outcomes, { { ok = true } })
		end)
	end)

	helpers.it("drops an immediate answer when the stop comes before run() returns", function()
		local Connectors
		local deps = fakes({ run = function(_, _, _, callback)
			callback({ ok = true, code = 0 })
			Connectors.shutdown()
			return { started = true }
		end })
		with_connectors(deps, function(module, outcomes, done)
			Connectors = module
			helpers.assert_eq(module.run(config(), MAIL, done), false)
			helpers.assert_eq(outcomes, {})
		end)
	end)

	helpers.it("still counts an action being prepared after an earlier one ended", function()
		local Connectors, during
		local deps = fakes({ random_hex = function() during = Connectors.shutdown(); return "00ff" end })
		with_connectors(deps, function(module, _, done)
			Connectors = module
			module.run(config(), MAIL, done)
			module.run(config(), REMINDER, done)
			helpers.assert_eq(during, false, "the stop waits for the action under way")
			helpers.assert_true(module.shutdown())
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ Calendar files =======
-- =================================
-- =================================

helpers.describe("agent connectors: the calendar file of a refused write", function()
	helpers.it("is deleted by its path when the writer's receipt cannot be called", function()
		local deps, world = fakes({ write_file = function() return true, "removed", nil, true end })
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), REMINDER, done)
			world.runs[1].operation.answer({ ok = true, code = 0 })
			helpers.assert_true(Connectors.cleanup())
			helpers.assert_eq(world.removed, { "/owned/private/task.ics", "/owned/private" })
		end)
	end)

	helpers.it("frees an earlier file which resisted twice: before, at the failure, then at the end", function()
		local folders, attempts, written = 0, 0, true
		local deps, world = fakes({
			private_dir = function() folders = folders + 1; return "/owned/" .. folders end,
			write_file = function() return written end,
			remove = function(path)
				if path ~= "/owned/1/task.ics" then return true end
				attempts = attempts + 1
				return attempts >= 3
			end,
		})
		with_connectors(deps, function(Connectors, _, done)
			Connectors.run(config(), REMINDER, done)
			world.runs[1].operation.answer({ ok = true, code = 0 })
			written = false
			helpers.assert_eq(Connectors.run(config(), REMINDER, done), false)
			helpers.assert_eq(attempts, 3, "the failed action leaves no calendar file behind")
		end)
	end)

	helpers.it("never touches a file someone else put there first", function()
		local uv = require("luv")
		local folder = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-agent-XXXXXX"))
		local path = folder .. "/task.ics"
		local file = assert(io.open(path, "wb")); file:write("theirs"); file:close()
		local ok, why = xpcall(function()
			local shipped = {}
			local deps = fakes({ private_dir = function() return folder end, remove = os.remove })
			with_connectors(shipped, function() end)
			local write_file = shipped.write_file
			deps.write_file = function(...) return write_file(...) end
			with_connectors(deps, function(Connectors, outcomes, done)
				helpers.assert_eq(Connectors.run(config(), REMINDER, done), false)
				helpers.assert_eq(outcomes, { { ok = false, reason = "the calendar file could not be written" } })
			end)
			local kept = assert(io.open(path, "rb"), "their file was deleted")
			helpers.assert_eq(kept:read("*a"), "theirs"); kept:close()
		end, debug.traceback)
		os.remove(path); os.remove(folder)
		if not ok then error(why, 0) end
	end)
end)
