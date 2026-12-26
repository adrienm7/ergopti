-- tests/unit/core/lifecycle/engine/receipts/test_engine_ollama_receipt_edges.lua

--- ==============================================================================
--- MODULE: Managed Ollama Receipt Edge Contract
--- DESCRIPTION:
--- Receipt bytes whose keys are not real JSON keys, refusals that must come
--- before anything is read, and the custody answers around a daemon's end.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Cleanup = require("core.lifecycle.engine.core.managed_ollama_cleanup_receipt")
local Daemon = require("core.lifecycle.engine.core.managed_ollama_daemon_receipt")
local Lifecycle = require("core.lifecycle.engine.core.managed_ollama_daemon_lifecycle")

local NONCE = "12345678-abcd-4321-abcd-123456789abc"
local ORIGINAL = "ABCDEF12-abcd-4321-abcd-123456789abc"
local OP, COMMIT, SHA, SHB = string.rep("a1", 16), string.rep("b2", 20), string.rep("c3", 32), string.rep("d4", 32)
local PATH = "/private/anchor"
local DIR = PATH .. ".operation"

local function cleanup()
	return { version = 1, nonce = NONCE, original_nonce = ORIGINAL, original_worker_status = 78, operation = OP,
		authority_sha256 = SHA, window_sha256 = SHB, state = "retired", worker_status = 0, request_reaped = true,
		daemon_operation_retired = true, source_admitted = true, listener_bound = true }
end

local function expected()
	return { nonce = NONCE, original_nonce = ORIGINAL, operation = OP, authority_sha256 = SHA, window_sha256 = SHB }
end

local function pending()
	return { version = 1, nonce = ORIGINAL, state = "pending", worker_status = 78, source_admitted = true,
		listener_bound = true, request_reaped = true, daemon_operation_retired = false, operation = OP,
		source_commit = COMMIT, binary_sha256 = SHA, asset_sha256 = SHB }
end

local function anchor()
	return { version = 1, nonce = ORIGINAL, operation = OP,
		directory = { path = DIR, device = "0", inode = "5" },
		authority = { path = DIR .. "/authority.json", device = "10", inode = "7", sha256 = SHA },
		window = { path = DIR .. "/window.json", device = "1", inode = "8", sha256 = SHB } }
end

local ANCHOR_RAW = string.format('{"version":1,"nonce":"%s","operation":"%s","directory":{"path":"%s","device":"0",'
	.. '"inode":"5"},"authority":{"path":"%s/authority.json","device":"10","inode":"7","sha256":"%s"},'
	.. '"window":{"path":"%s/window.json","device":"1","inode":"8","sha256":"%s"}}', ORIGINAL, OP, DIR, DIR, SHA, DIR, SHB)

-- Each reader with its exact bytes and a decoder that accepts them.
local READERS = {
	cleanup = { raw = Json.encode(cleanup()), read = function(raw, decode)
		return Cleanup.receive(raw, decode or cleanup, expected(), 0)
	end },
	original = { raw = Json.encode(pending()), read = function(raw, decode)
		return Cleanup.original_pending(raw, decode or pending, ORIGINAL)
	end },
	anchor = { raw = ANCHOR_RAW, read = function(raw, decode)
		return Cleanup.anchor(raw, decode or anchor, ORIGINAL, OP, PATH)
	end },
}

helpers.describe("cleanup receipt bytes (engine-receipt-edges)", function()
	helpers.it("refuses a key that lost its opening quote or its colon", function()
		for name, reader in pairs(READERS) do
			helpers.assert_true(reader.read(reader.raw) ~= nil, name)
			local seen, keys = {}, 0
			for field in reader.raw:gmatch('"([%w_]+)":') do
				if not seen[field] then keys = keys + 1 end
				seen[field] = true
			end
			helpers.assert_true(keys >= 6, name .. " has its keys scanned")
			for field in pairs(seen) do
				local key = '"' .. field .. '":'
				local unquoted = reader.raw:gsub(key, 'x_' .. field .. '":', 1)
				local bare = reader.raw:gsub(key, '"' .. field .. '" ', 1)
				helpers.assert_nil(reader.read(unquoted), name .. " " .. field)
				helpers.assert_nil(reader.read(bare), name .. " " .. field)
			end
		end
	end)

	helpers.it("refuses an escape at the very first byte", function()
		for name, reader in pairs(READERS) do helpers.assert_nil(reader.read("\\" .. reader.raw), name) end
	end)

	helpers.it("refuses a callable table where a decoder function is required", function()
		for name, reader in pairs(READERS) do
			local value = ({ cleanup = cleanup, original = pending, anchor = anchor })[name]
			helpers.assert_nil(reader.read(reader.raw, setmetatable({}, { __call = value })), name)
		end
	end)

	helpers.it("refuses an anchor that decodes to a bare number", function()
		local ok, result = pcall(READERS.anchor.read, ANCHOR_RAW, function() return 1 end)
		helpers.assert_eq(ok, true, tostring(result))
		helpers.assert_nil(result)
	end)
end)

local counter = 0

local function new_task()
	counter = counter + 1
	local task = { settled = false, attempted = false }
	local nonce = string.format("%032x", 0xd000000 + counter)
	local ports = {
		max_protocol_bytes = 1000,
		is_settled = function() return task.settled end,
		was_start_attempted = function() return task.attempted end,
	}
	return task, nonce, ports
end

local function line(nonce, role) return "ERGOPTI_MANAGED_DAEMON_V1 " .. nonce .. " " .. role .. "\n" end

helpers.describe("daemon receipt custody (engine-receipt-edges)", function()
	helpers.it("lets a retired task be collected", function()
		local kept = setmetatable({}, { __mode = "v" })
		do
			local task, nonce, ports = new_task()
			local receiver = assert(Daemon.new(task, nonce, ports))
			task.settled = true
			helpers.assert_eq(receiver.release_unpublished(task), true)
			kept.task = task
		end
		collectgarbage("collect")
		collectgarbage("collect")
		helpers.assert_nil(kept.task)
	end)

	helpers.it("answers a reused settled task as a protocol fault", function()
		local task, nonce, ports = new_task()
		assert(Daemon.new(task, nonce, ports))
		task.settled = true
		local _, other_nonce = new_task()
		local receiver, why = Daemon.new(task, other_nonce, ports)
		helpers.assert_nil(receiver)
		helpers.assert_eq(why, "protocol")
	end)

	helpers.it("observes no READY once the protocol was refused or the daemon retired", function()
		for _, after in ipairs({ "nonsense", "RETIRED 0" }) do
			local task, nonce, ports = new_task()
			local receiver = assert(Daemon.new(task, nonce, ports))
			receiver.feed(task, line(nonce, "ACTIVE") .. line(nonce, "READY"))
			helpers.assert_eq(receiver.ready_observed(task), true)
			receiver.feed(task, line(nonce, after))
			helpers.assert_eq(receiver.ready_observed(task), false, after)
		end
	end)

	helpers.it("keeps the nonce while the start provenance is ambiguous", function()
		for _, first in ipairs({ function() return true end, function() error("unreadable") end }) do
			local task, nonce, ports = new_task()
			local asked = 0
			ports.was_start_attempted = function()
				asked = asked + 1
				if asked == 1 then return first() end
				return false
			end
			local receiver = assert(Daemon.new(task, nonce, ports))
			task.settled = true
			helpers.assert_eq({ receiver.rollback_prepared(task) }, { false, "pending" })
		end
	end)
end)

helpers.describe("daemon settlement answers (engine-receipt-edges)", function()
	helpers.it("answers the transport whether the daemon has been joined", function()
		local task, nonce, ports = new_task()
		local settlement
		ports.cancel = function() return true end
		ports.observe = function(_, reconcile) settlement = reconcile; return true end
		local answered
		ports.start = function() task.attempted = true; answered = settlement(); return true end
		local handle = assert(Lifecycle.new(task, nonce, ports,
			{ on_ready = function() end, on_done = function() end, on_debt = function() end }))
		helpers.assert_eq(handle.start(), true)
		helpers.assert_eq(answered, false)
		helpers.assert_eq(settlement(), false)
		handle.feed(line(nonce, "ACTIVE") .. line(nonce, "READY") .. line(nonce, "RETIRED 0"))
		handle.complete(0, "")
		helpers.assert_eq(handle.isSettled(), false)
		task.settled = true
		helpers.assert_eq(settlement(), true)
		helpers.assert_eq(handle.isSettled(), true)
	end)
end)
