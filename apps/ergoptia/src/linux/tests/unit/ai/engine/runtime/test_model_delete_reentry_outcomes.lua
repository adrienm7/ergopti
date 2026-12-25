--- tests/unit/ai/engine/runtime/test_model_delete_reentry_outcomes.lua

--- ==============================================================================
--- MODULE: Ollama Model Delete, A Newer Removal During An Older One
--- DESCRIPTION:
--- A settlement question or an admission check can retire the removal and start
--- the next one: the older request must leave the newer one owned. A removal
--- refused before it is sent reaches no transport, and every refusal is logged.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE, HTTP = "ai.engine.local_servers.model_delete", "core.network.adapters.http_client"
local LOGGER = "core.logger.engine.shim"
local ORIGIN = "http://127.0.0.1:11434"
local TAG = " ai.engine.local_servers.model_delete "

--- Runs body(Delete, world) over operations the case settles by hand.
local function with_delete(body)
	local saved = {}
	for _, name in ipairs({ MODULE, HTTP, LOGGER }) do saved[name] = package.loaded[name] end
	local world = { sent = {}, lines = {}, started = true }
	package.loaded[LOGGER] = setmetatable({}, { __index = function(_, level)
		return function(tag, format, ...)
			world.lines[#world.lines + 1] = level .. " " .. tag .. " " .. string.format(format, ...)
		end
	end })
	package.loaded[HTTP] = { delete_owned = function(_, _, _, _, callback)
		local operation = { started = world.started, closed = false, callback = callback }
		local listeners = {}
		function operation.cancel(self)
			self.closed = true
			return true
		end
		function operation.on_settled(_, heard) listeners[#listeners + 1] = heard end
		function operation.settle(self)
			self.closed = true
			for _, heard in ipairs(listeners) do heard() end
		end
		function operation.is_settled(self)
			local hook = world.on_is_settled
			world.on_is_settled = nil
			if hook then hook() end
			return self.closed
		end
		world.sent[#world.sent + 1] = operation
		return operation
	end }
	local ok, err = pcall(function() body(helpers.load_module(MODULE), world) end)
	for _, name in ipairs({ MODULE, HTTP, LOGGER }) do package.loaded[name] = saved[name] end
	assert(ok, err)
end

local function ignore() end

--- Retires the removal in flight and starts the next one.
local function supersede(Delete)
	return function()
		assert(Delete.cancel(), "the older removal retires")
		assert(Delete.start(ORIGIN, "next:1b", ignore), "the newer removal starts")
	end
end

helpers.describe("Ollama model delete reentry", function()
	helpers.it("keeps the newer removal when an admission check supersedes the older one", function()
		with_delete(function(Delete, world)
			local hook
			Delete.start(ORIGIN, "qwen:2b", ignore, function()
				if hook then
					local run = hook
					hook = nil
					run()
				end
				return true
			end)
			hook = supersede(Delete)
			world.sent[1].callback({ ok = true })
			world.sent[1]:settle()
			helpers.assert_eq(#world.sent, 2)
			helpers.assert_eq(Delete.is_active(), true)
		end)
	end)

	helpers.it("keeps the newer removal when a cancellation is superseded while it settles", function()
		with_delete(function(Delete, world)
			Delete.start(ORIGIN, "qwen:2b", ignore)
			world.on_is_settled = supersede(Delete)
			Delete.cancel()
			helpers.assert_eq(#world.sent, 2)
			helpers.assert_eq(Delete.is_active(), true)
		end)
	end)

	helpers.it("says nothing more when a cancelled removal settles late", function()
		with_delete(function(Delete, world)
			Delete.start(ORIGIN, "qwen:2b", ignore)
			Delete.cancel()
			local said = #world.lines
			world.sent[1]:settle()
			helpers.assert_eq(#world.lines, said)
		end)
	end)

end)

helpers.describe("Ollama model delete refusals", function()
	helpers.it("sends nothing for a caller that no longer admits it", function()
		with_delete(function(Delete, world)
			helpers.assert_eq(Delete.start(ORIGIN, "qwen:2b", ignore, function() return false end), false)
			helpers.assert_eq(#world.sent, 0)
			helpers.assert_eq(Delete.is_active(), false)
		end)
	end)

	helpers.it("says why a removal was not started", function()
		with_delete(function(Delete, world)
			Delete.start(ORIGIN, "qwen:2b", ignore)
			Delete.start(ORIGIN, "other:1b", ignore)
			helpers.assert_eq(world.lines[#world.lines],
				"warn" .. TAG .. "Deletion of 'other:1b' refused: the deletion of 'qwen:2b' is still running.")
		end)
		with_delete(function(Delete, world)
			Delete.start(ORIGIN, "bad tag", ignore)
			helpers.assert_eq(world.lines,
				{ "error" .. TAG .. "Model deletion refused: invalid model tag or callbacks." })
		end)
		with_delete(function(Delete, world)
			Delete.start("not an origin", "qwen:2b", ignore)
			helpers.assert_eq(world.lines,
				{ "error" .. TAG .. "Model deletion refused: the Ollama origin or the request body is invalid." })
		end)
		with_delete(function(Delete, world)
			world.started = false
			Delete.start(ORIGIN, "qwen:2b", ignore)
			helpers.assert_eq(world.lines,
				{ "warn" .. TAG .. "Deletion of the Ollama model 'qwen:2b' was refused before it was sent." })
		end)
	end)

	helpers.it("says a removal retired before its result", function()
		with_delete(function(Delete, world)
			local admitted = true
			Delete.start(ORIGIN, "qwen:2b", ignore, function() return admitted end)
			admitted = false
			world.sent[1].callback({ ok = true })
			world.sent[1]:settle()
			helpers.assert_eq(world.lines[#world.lines],
				"info" .. TAG .. "Deletion of the Ollama model 'qwen:2b' retired before its result was published.")
		end)
	end)
end)
