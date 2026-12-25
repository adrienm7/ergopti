--- tests/unit/ai/engine/runtime/test_serversb_model_delete.lua

--- ==============================================================================
--- MODULE: Linux Ollama Model Delete Edge Tests
--- DESCRIPTION:
--- Drives the transport contract, the failure reasons, the cancel receipts and
--- the unknown-state slot of the owned DELETE through a scripted HTTP port.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.local_servers.model_delete"
local Doubles = require("tests.support.ai.engine.module_doubles").new(MODULE)
local replace, restore = Doubles.replace, Doubles.restore
local ORIGIN = "http://127.0.0.1:11434"

--- A transport operation whose closure the scenario scripts.
--- @param transport table Scripted faults.
--- @return table operation
local function scripted_operation(transport)
	local listeners = {}
	local operation = { closed = false, cancels = 0, started = not transport.refuse_start }
	function operation:settle()
		self.closed = true
		for _, heard in ipairs(listeners) do heard() end
	end
	function operation:cancel()
		self.cancels = self.cancels + 1
		if transport.cancel_raises then error("kill refused") end
		if transport.silent_cancel then self.closed = true else self:settle() end
		return self.closed
	end
	function operation:on_settled(heard)
		if not self.closed then table.insert(listeners, heard) else heard() end
		return true
	end
	operation.is_settled = function(self) return self.closed end
	return operation
end

--- Runs one scenario over a scripted transport and a recording logger.
--- @param scenario function Receives (Delete, transport).
local function run(scenario)
	local transport = { deletes = {}, logs = { info = {}, warn = {}, error = {} } }
	local logger = {}
	for _, level in ipairs({ "info", "warn", "error", "debug" }) do
		logger[level] = function(_, message, ...)
			local rows = transport.logs[level]
			if rows then rows[#rows + 1] = string.format(message, ...) end
		end
	end
	replace("core.logger.engine.shim", logger)
	replace("core.network.adapters.http_client", {
		delete_owned = function(url, headers, body, options, callback)
			if transport.raise then error("native spawn refused") end
			local operation = scripted_operation(transport)
			transport.deletes[#transport.deletes + 1] = { url = url, body = body, options = options,
				callback = callback, operation = operation }
			if transport.during_create then transport.during_create(transport.deletes[#transport.deletes]) end
			if transport.drop_field then operation[transport.drop_field] = nil end
			if transport.return_nothing then return nil end
			return operation
		end,
	})
	package.loaded[MODULE] = nil
	local ok, err = xpcall(function() scenario(require(MODULE), transport) end, debug.traceback)
	restore()
	if not ok then error(err, 0) end
end

--- Starts one removal and records its publications.
local function start(Delete, admission)
	local outcomes = {}
	local dispatched = Delete.start(ORIGIN, "qwen:2b", function(...) outcomes[#outcomes + 1] = { ... } end, admission)
	return dispatched, outcomes
end

helpers.describe("Ollama model delete: published failure reasons", function()
	local cases = {
		{ "no result table", false, "no response from Ollama" },
		{ "the transport's own error", { ok = false, status = 0, error = "timeout" }, "timeout" },
		{ "a status when the error text is empty", { ok = false, status = 502, error = "" }, "HTTP 502" },
		{ "a status without any error", { ok = false, status = 500 }, "HTTP 500" },
		{ "an Ollama body without an error field", { ok = false, status = 500, body = '{"status":"x"}', error = "boom" }, "boom" },
		{ "an empty Ollama error", { ok = false, status = 500, body = '{"error":""}' }, "HTTP 500" },
		{ "a body that is a bare number", { ok = false, status = 418, body = "5" }, "HTTP 418" },
		{ "a body that is not JSON", { ok = false, status = 503, body = "<html>" }, "HTTP 503" },
	}
	for _, case in ipairs(cases) do
		helpers.it("serversb-delete: names " .. case[1], function()
			run(function(Delete, transport)
				local _, outcomes = start(Delete)
				transport.deletes[1].callback(case[2])
				transport.deletes[1].operation:settle()
				helpers.assert_eq(outcomes, { { false, "qwen:2b", case[3] } })
				helpers.assert_eq(transport.logs.warn,
					{ "Ollama model 'qwen:2b' was not deleted: " .. case[3] .. "." })
			end)
		end)
	end

	helpers.it("serversb-delete: publishes once and logs no retirement after a delivered result", function()
		run(function(Delete, transport)
			local _, outcomes = start(Delete)
			local sent = transport.deletes[1]
			sent.callback({ ok = true, status = 200 })
			sent.operation:settle()
			sent.callback({ ok = true, status = 200 })
			helpers.assert_eq(outcomes, { { true, "qwen:2b" } })
			helpers.assert_eq(transport.logs.info, {
				"Deletion of the Ollama model 'qwen:2b' started.",
				"Ollama model 'qwen:2b' deleted.",
			})
			helpers.assert_eq(transport.logs.error, {})
		end)
	end)

	helpers.it("serversb-delete: a raising completion callback is logged and frees the slot", function()
		run(function(Delete, transport)
			helpers.assert_true(Delete.start(ORIGIN, "qwen:2b", function() error("menu gone") end))
			transport.deletes[1].callback({ ok = true, status = 200 })
			transport.deletes[1].operation:settle()
			helpers.assert_eq(#transport.logs.error, 1)
			helpers.assert_contains(transport.logs.error[1], "menu gone")
			helpers.assert_eq(Delete.is_active(), false)
		end)
	end)
end)

helpers.describe("Ollama model delete: admission of a request", function()
	helpers.it("serversb-delete: a callback that is not a function sends nothing", function()
		run(function(Delete, transport)
			helpers.assert_eq(Delete.start(ORIGIN, "qwen:2b", 42), false)
			helpers.assert_eq(#transport.deletes, 0)
			helpers.assert_eq(Delete.is_active(), false)
		end)
	end)

	helpers.it("serversb-delete: a body that cannot be encoded sends nothing", function()
		local Json = require("core.text.engine.json")
		local broken = {}
		for key, value in pairs(Json) do broken[key] = value end
		broken.encode = function() error("encoder refused") end
		replace("core.text.engine.json", broken)
		run(function(Delete, transport)
			helpers.assert_eq((start(Delete)), false)
			helpers.assert_eq(#transport.deletes, 0)
			helpers.assert_eq(Delete.is_active(), false)
		end)
	end)
end)

helpers.describe("Ollama model delete: transport under construction", function()
	helpers.it("serversb-delete: a result delivered during dispatch waits for the settlement", function()
		run(function(Delete, transport)
			local outcomes, early = nil, nil
			local published = {}
			transport.during_create = function(sent)
				sent.callback({ ok = true, status = 200 })
				early = #published
			end
			helpers.assert_true(Delete.start(ORIGIN, "qwen:2b", function(...) published[#published + 1] = { ... } end))
			outcomes = published
			helpers.assert_eq(early, 0, "nothing is published while the transport is being constructed")
			helpers.assert_eq(#outcomes, 0)
			transport.deletes[1].operation:settle()
			helpers.assert_eq(outcomes, { { true, "qwen:2b" } })
		end)
	end)

	helpers.it("serversb-delete: a cancel during dispatch cannot acknowledge an unknown transport", function()
		run(function(Delete, transport)
			local acknowledged
			transport.during_create = function() acknowledged = Delete.cancel() end
			local _, outcomes = start(Delete)
			helpers.assert_eq(acknowledged, false)
			transport.deletes[1].callback({ ok = true, status = 200 })
			transport.deletes[1].operation:settle()
			helpers.assert_eq(outcomes, {})
			helpers.assert_eq(Delete.is_active(), false)
		end)
	end)

	for _, field in ipairs({ "cancel", "is_settled", "on_settled", "started", "raise", "return_nothing" }) do
		helpers.it("serversb-delete: a transport without a usable receipt keeps the slot (" .. field .. ")", function()
			run(function(Delete, transport)
				if field == "raise" or field == "return_nothing" then transport[field] = true
				else transport.drop_field = field end
				local dispatched, outcomes = start(Delete)
				helpers.assert_eq(dispatched, false)
				helpers.assert_eq(Delete.is_active(), true)
				helpers.assert_eq(#transport.logs.error, 1)
				local sent = transport.deletes[1]
				if sent then
					sent.callback({ ok = true, status = 200 })
					helpers.assert_eq(outcomes, {}, "an unknown transport publishes nothing")
				end
				helpers.assert_eq(Delete.cancel(), false, "nothing proves the unknown transport closed")
				helpers.assert_eq(Delete.is_active(), true)
				helpers.assert_eq((start(Delete)), false)
			end)
		end)
	end
end)

helpers.describe("Ollama model delete: cancel receipts", function()
	helpers.it("serversb-delete: a cancel the transport closed at once is acknowledged", function()
		run(function(Delete, transport)
			local _, outcomes = start(Delete)
			helpers.assert_eq(Delete.cancel(), true)
			helpers.assert_eq(Delete.is_active(), false)
			helpers.assert_eq(transport.deletes[1].operation.cancels, 1)
			local logged = #transport.logs.info
			transport.deletes[1].callback({ ok = true, status = 200 })
			helpers.assert_eq(outcomes, {})
			helpers.assert_eq(#transport.logs.info, logged, "a late result of a cancelled removal says nothing")
		end)
	end)

	helpers.it("serversb-delete: a closure without a listener notification still frees the slot", function()
		run(function(Delete, transport)
			transport.silent_cancel = true
			start(Delete)
			helpers.assert_eq(Delete.cancel(), true)
			helpers.assert_eq(Delete.is_active(), false)
			helpers.assert_eq(transport.logs.info[#transport.logs.info],
				"Deletion of the Ollama model 'qwen:2b' cancelled.")
			transport.silent_cancel = false
			helpers.assert_true((start(Delete)))
		end)
	end)

	helpers.it("serversb-delete: a raising cancel retains the slot", function()
		run(function(Delete, transport)
			start(Delete)
			transport.cancel_raises = true
			helpers.assert_eq(Delete.cancel(), false)
			helpers.assert_eq(Delete.is_active(), true)
		end)
	end)
end)
