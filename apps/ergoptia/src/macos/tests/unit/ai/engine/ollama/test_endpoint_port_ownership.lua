--- tests/unit/ai/engine/ollama/test_endpoint_port_ownership.lua

--- ==============================================================================
--- MODULE: Ollama Endpoint Port Ownership Tests
--- DESCRIPTION:
--- Drives ai/engine/ollama/endpoint.lua over an in-memory storage that can
--- refuse any operation: which ports are accepted, when the former shared
--- override is moved, kept or dropped, and what a refused write leaves behind.
---
--- ROOT CAUSE ENCODED:
--- Ergopti's daemon must never meet a user's own Ollama on the stock port, and
--- a refused storage write must not lose the user's chosen port.
--- ==============================================================================

local helpers = require("tests.helpers")

local STOCK, OWNED = 11434, 11435
local LEGACY, KEY = "llm.ollama_port", "llm.ollama_owned_port"

--- Runs a scenario over a fresh endpoint owner.
--- @param world table { stored, defaults, fail = { get|set|delete = "raise"|"refuse" } }
--- @param scenario function Receives (Endpoint, world).
local function with_endpoint(world, scenario)
	helpers.with_fresh_modules({ "ai.engine", "core.fs.adapters.storage", "core.logger.engine.logger",
		"ai.engine.ollama.endpoint" }, function()
		world.stored, world.fail, world.reads, world.logs = world.stored or {}, world.fail or {}, {}, {}
		if world.defaults == nil then world.defaults = { llm_ollama_port = STOCK, llm_ollama_owned_port = OWNED } end
		if world.defaults then package.loaded["ai.engine"] = { DEFAULT_STATE = world.defaults } end
		local function refused(operation)
			if world.fail[operation] == "raise" then error(world.raised or (operation .. " raised")) end
			return world.fail[operation] == "refuse"
		end
		package.loaded["core.fs.adapters.storage"] = {
			get = function(key)
				world.reads[key] = (world.reads[key] or 0) + 1
				refused("get")
				return world.stored[key]
			end,
			set = function(key, value)
				if refused("set") then return false end
				world.stored[key] = value
				return true
			end,
			delete = function(key)
				if refused("delete") then return false end
				world.stored[key] = nil
				return true
			end,
		}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "error" }) do
			logger[level] = function(tag, template, ...)
				world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(template, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		scenario(require("ai.engine.ollama.endpoint"), world)
	end)
end

helpers.describe("Ollama endpoint accepted ports", function()
	for _, case in ipairs({
		{ 1024, 1024 }, { 65535, 65535 }, { "11500", 11500 },
		{ 1023, OWNED }, { 65536, OWNED }, { 11500.5, OWNED }, { "text", OWNED }, { STOCK, OWNED },
	}) do
		helpers.it("resolves a stored override " .. tostring(case[1]) .. " to " .. case[2], function()
			with_endpoint({ stored = { [KEY] = case[1] } }, function(Endpoint)
				helpers.assert_eq(Endpoint.get_port(), case[2])
				helpers.assert_eq(Endpoint.get_base_url(), "http://127.0.0.1:" .. case[2])
				helpers.assert_eq(Endpoint.read_port_override(), case[2] ~= OWNED and case[2] or nil)
			end)
		end)
	end

	for _, case in ipairs({ { 1024, true }, { 65535, true }, { "12000", true }, { 1023, false }, { 65536, false },
		{ 12000.5, false }, { "text", false } }) do
		helpers.it((case[2] and "takes " or "refuses ") .. "a shared default of " .. tostring(case[1]), function()
			with_endpoint({ defaults = { llm_ollama_port = STOCK, llm_ollama_owned_port = case[1] } },
				function(Endpoint, world)
					helpers.assert_eq(Endpoint.get_default_port(), case[2] and tonumber(case[1]) or OWNED)
					helpers.assert_eq(#world.logs, case[2] and 0 or 1)
				end)
		end)
	end

	helpers.it("uses the owned emergency port and says so before the shared defaults are loaded", function()
		with_endpoint({ defaults = false }, function(Endpoint, world)
			helpers.assert_eq(Endpoint.get_default_port(), 11435)
			helpers.assert_eq(world.logs[1].level, "error")
			helpers.assert_contains(world.logs[1].text, "llm_ollama_owned_port")
			helpers.assert_eq(world.logs[1].tag, "llm.ollama_endpoint")
		end)
	end)

	helpers.it("refuses a shared default that is the stock port", function()
		with_endpoint({ defaults = { llm_ollama_port = STOCK, llm_ollama_owned_port = STOCK } }, function(Endpoint)
			local ok, err = pcall(Endpoint.get_default_port)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "must differ")
		end)
	end)

	helpers.it("ignores an override that storage cannot read", function()
		with_endpoint({ stored = { [KEY] = 11500 }, fail = { get = "raise" } }, function(Endpoint)
			helpers.assert_nil(Endpoint.read_port_override())
			helpers.assert_eq(Endpoint.get_port(), OWNED)
		end)
		-- Whatever a failed read raised is no stored port, even a number
		with_endpoint({ fail = { get = "raise" }, raised = 11500 }, function(Endpoint)
			helpers.assert_nil(Endpoint.read_port_override())
		end)
	end)

	helpers.it("names the unreachable requirement failure", function()
		with_endpoint({}, function(Endpoint)
			helpers.assert_eq(Endpoint.UNREACHABLE, "ollama_unreachable")
		end)
	end)
end)

helpers.describe("Ollama endpoint former override migration", function()
	helpers.it("settles at once without a former value and never reads it again", function()
		with_endpoint({}, function(Endpoint, world)
			helpers.assert_eq(Endpoint.migrate_legacy_port(), true)
			helpers.assert_eq(Endpoint.migrate_legacy_port(), true)
			helpers.assert_eq(world.reads[LEGACY], 1)
			helpers.assert_eq(#world.logs, 0)
		end)
	end)

	helpers.it("retries the migration after a read that raised", function()
		with_endpoint({ stored = { [LEGACY] = 11500 }, fail = { get = "raise" } }, function(Endpoint, world)
			helpers.assert_eq(Endpoint.migrate_legacy_port(), false)
			world.fail.get = nil
			helpers.assert_eq(Endpoint.migrate_legacy_port(), true)
			helpers.assert_eq(world.stored[KEY], 11500)
		end)
	end)

	helpers.it("logs a moved port once and settles", function()
		with_endpoint({ stored = { [LEGACY] = "11500" } }, function(Endpoint, world)
			helpers.assert_eq(Endpoint.migrate_legacy_port(), true)
			helpers.assert_eq(world.stored[KEY], 11500, "the port is stored as a number")
			helpers.assert_nil(world.stored[LEGACY])
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_eq(world.logs[1].level, "info")
			helpers.assert_contains(world.logs[1].text, "Moved the Ollama port override 11500")
			helpers.assert_eq(Endpoint.migrate_legacy_port(), true)
			helpers.assert_eq(world.reads[LEGACY], 1)
		end)
	end)

	for _, former in ipairs({ STOCK, "nonsense" }) do
		helpers.it("drops the former value " .. tostring(former) .. " and names the port now used", function()
			with_endpoint({ stored = { [LEGACY] = former } }, function(Endpoint, world)
				helpers.assert_eq(Endpoint.migrate_legacy_port(), true)
				helpers.assert_nil(world.stored[LEGACY])
				helpers.assert_nil(world.stored[KEY])
				helpers.assert_contains(world.logs[1].text, "Dropped the former Ollama port " .. tostring(former))
				helpers.assert_contains(world.logs[1].text, "own port " .. OWNED)
			end)
		end)
	end

	for _, mode in ipairs({ "raise", "refuse" }) do
		helpers.it("keeps the former port when its new home " .. mode .. "s the write", function()
			with_endpoint({ stored = { [LEGACY] = 11500 }, fail = { set = mode } }, function(Endpoint, world)
				helpers.assert_eq(Endpoint.migrate_legacy_port(), false)
				helpers.assert_eq(world.stored[LEGACY], 11500, "the only copy of the user's choice survives")
				helpers.assert_eq(#world.logs, 1)
				helpers.assert_eq(world.logs[1].level, "error")
				helpers.assert_contains(world.logs[1].text, "it stays at 11500")
				world.fail.set = nil
				helpers.assert_eq(Endpoint.migrate_legacy_port(), true)
				helpers.assert_eq(world.stored[KEY], 11500)
			end)
		end)

		helpers.it("stays unsettled when the delete of the former key " .. mode .. "s", function()
			with_endpoint({ stored = { [LEGACY] = STOCK }, fail = { delete = mode } }, function(Endpoint, world)
				helpers.assert_eq(Endpoint.migrate_legacy_port(), false)
				helpers.assert_eq(world.logs[1].level, "error")
				helpers.assert_contains(world.logs[1].text, "Cannot remove")
				world.fail.delete = nil
				helpers.assert_eq(Endpoint.migrate_legacy_port(), true)
				helpers.assert_nil(world.stored[LEGACY])
			end)
		end)
	end
end)
