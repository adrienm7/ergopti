--- tests/unit/ai/engine/local_servers/test_model_delete_mutation.lua

--- ==============================================================================
--- MODULE: Ollama Model Delete Race And Report Tests
--- DESCRIPTION:
--- Orders cancellations, late results and a second removal around one DELETE,
--- and observes the log line each refusal leaves.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ollama_pull_mutation_world")
local Doubles = require("tests.support.ai.engine.module_doubles").new("ai.engine.local_servers.model_delete")

local URL = World.URL
local TAG = "ai.engine.local_servers.model_delete"

--- Runs a scenario over a hand-driven owned DELETE port and a recorded logger.
local function run(scenario)
	local logger, lines = World.logger()
	local world = { lines = lines, deletes = {} }
	package.loaded["ai.engine.bridge"] = nil
	Doubles.replace("core.logger.engine.shim", logger)
	Doubles.replace("core.network.adapters.http_client", {
		delete_owned = function(_, _, _, options, callback)
			local op = { started = not world.refuse, closed = false, listeners = {} }
			function op:is_settled() return self.closed end
			function op:on_settled(listener) self.listeners[#self.listeners + 1] = listener; return true end
			function op:settle()
				self.closed = true
				for _, listener in ipairs(self.listeners) do listener() end
			end
			function op:cancel()
				if world.quiet_cancel then self.closed = true else self:settle() end
				if world.during_cancel then world.during_cancel() end
				return true
			end
			world.deletes[#world.deletes + 1] = { options = options, callback = callback, op = op }
			return op
		end,
	})
	package.loaded["ai.engine.local_servers.model_delete"] = nil
	world.Delete = require("ai.engine.local_servers.model_delete")
	local ok, err = xpcall(function() scenario(world) end, debug.traceback)
	Doubles.restore()
	if not ok then error(err, 0) end
end

local function noop() end

helpers.describe("Ollama model delete: diagnostics", function()
	helpers.it("logs each refusal of a removal under its own tag", function()
		run(function(world)
			helpers.assert_eq(world.Delete.start(URL, "bad tag;rm", noop), false)
			local count, tag = World.count(world.lines, "error", "invalid model tag or callbacks")
			helpers.assert_eq(count, 1)
			helpers.assert_eq(tag, TAG)
			helpers.assert_eq(world.Delete.start("not an origin", "qwen:2b", noop), false)
			helpers.assert_eq(World.count(world.lines, "error", "request body is invalid"), 1)
			helpers.assert_true(world.Delete.start(URL, "qwen:2b", noop))
			helpers.assert_eq(world.Delete.start(URL, "other:1b", noop), false)
			helpers.assert_eq(World.count(world.lines, "warn", "'other:1b' refused: the deletion of 'qwen:2b'"), 1)
		end)
	end)

	helpers.it("logs a removal the transport refused to send", function()
		run(function(world)
			world.refuse = true
			helpers.assert_eq(world.Delete.start(URL, "qwen:2b", noop), false)
			helpers.assert_eq(World.count(world.lines, "warn", "was refused before it was sent"), 1)
		end)
	end)

	helpers.it("logs a removal retired by its caller before publication", function()
		run(function(world)
			local admitted = true
			helpers.assert_true(world.Delete.start(URL, "qwen:2b", noop, function() return admitted end))
			admitted = false
			world.deletes[1].callback({ ok = true })
			world.deletes[1].op:settle()
			helpers.assert_eq(World.count(world.lines, "info", "retired before its result was published"), 1)
		end)
	end)
end)

helpers.describe("Ollama model delete: admission and races", function()
	helpers.it("asks the transport nothing when the caller refuses at the start", function()
		run(function(world)
			local first = true
			helpers.assert_eq(world.Delete.start(URL, "qwen:2b", noop, function()
				if first then first = false; return false end
				return true
			end), false)
			helpers.assert_eq(#world.deletes, 0)
		end)
	end)

	helpers.it("stays silent about a late result of a cancelled removal", function()
		run(function(world)
			-- The settlement notice is delivered after cancel has returned.
			world.quiet_cancel = true
			helpers.assert_true(world.Delete.start(URL, "qwen:2b", noop))
			helpers.assert_true(world.Delete.cancel())
			world.deletes[1].op:settle()
			world.deletes[1].callback({ ok = true })
			helpers.assert_eq(World.count(world.lines, "info", "cancelled."), 1)
			helpers.assert_eq(World.count(world.lines, "info", "retired before its result"), 0)
		end)
	end)

	helpers.it("keeps the slot of a removal started while the cancelled one retires", function()
		run(function(world)
			helpers.assert_true(world.Delete.start(URL, "qwen:2b", noop))
			world.during_cancel = function()
				world.during_cancel = nil
				helpers.assert_true(world.Delete.start(URL, "other:1b", noop))
			end
			world.Delete.cancel()
			helpers.assert_true(world.Delete.is_active(), "the new DELETE still owns the slot")
		end)
	end)

	helpers.it("keeps the slot of a removal started by the consent question that retired this one", function()
		run(function(world)
			local replace_now = false
			helpers.assert_true(world.Delete.start(URL, "qwen:2b", noop, function()
				if replace_now then
					replace_now = false
					world.Delete.cancel()
					world.Delete.start(URL, "other:1b", noop)
				end
				return true
			end))
			world.deletes[1].callback({ ok = true })
			world.deletes[1].op.closed = true
			replace_now = true
			world.deletes[1].op:settle()
			helpers.assert_eq(#world.deletes, 2)
			helpers.assert_true(world.Delete.is_active())
		end)
	end)
end)
