--- tests/unit/core/lifecycle/engine/test_engine_ollama_cleanup_receipt.lua

--- ==============================================================================
--- MODULE: Managed Cleanup Receipts Exact Contract
--- DESCRIPTION:
--- The fresh cleanup result, the immutable original pending result and the
--- handoff anchor: each accepted shape, then every single deviation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Receipt = require("core.lifecycle.engine.core.managed_ollama_cleanup_receipt")

local NONCE = "12345678-abcd-4321-abcd-123456789abc"
local ORIGINAL = "ABCDEF12-abcd-4321-abcd-123456789abc"
local OP, COMMIT, SHA, SHB = string.rep("a1", 16), string.rep("b2", 20), string.rep("c3", 32), string.rep("d4", 32)

local function changed(base, changes)
	for key, change in pairs(changes or {}) do
		if change == "absent" then base[key] = nil else base[key] = change end
	end
	return base
end

local function padded(raw, size) return raw .. string.rep(" ", size - #raw) end

local function expected(changes)
	return changed({ nonce = NONCE, original_nonce = ORIGINAL, operation = OP, authority_sha256 = SHA,
		window_sha256 = SHB }, changes)
end

local function cleanup(changes)
	return changed({ version = 1, nonce = NONCE, original_nonce = ORIGINAL, original_worker_status = 78,
		operation = OP, authority_sha256 = SHA, window_sha256 = SHB, state = "retired", worker_status = 0,
		request_reaped = true, daemon_operation_retired = true, source_admitted = true, listener_bound = true }, changes)
end

local CLEANUP_FIELDS = { "version", "nonce", "original_nonce", "original_worker_status", "operation",
	"authority_sha256", "window_sha256", "state", "worker_status", "request_reaped", "daemon_operation_retired",
	"source_admitted", "listener_bound" }
local CLEANUP_RAW = Json.encode(cleanup())

local function receive(value, callback_status, wanted)
	return Receipt.receive(CLEANUP_RAW, function() return value end, wanted or expected(),
		callback_status or value.worker_status)
end

helpers.describe("cleanup worker receipt (engine-cleanup-receipt)", function()
	helpers.it("classifies retired and pending results", function()
		helpers.assert_eq(Receipt.receive(CLEANUP_RAW, Json.decode, expected(), 0), "retired")
		helpers.assert_eq(receive(cleanup({ worker_status = 130 })), "retired")
		helpers.assert_eq(receive(cleanup({ state = "pending", daemon_operation_retired = false,
			worker_status = 78 })), "pending")
	end)

	helpers.it("refuses a state that contradicts its retirement or status", function()
		for _, value in ipairs({
			cleanup({ worker_status = 78 }),
			cleanup({ daemon_operation_retired = false }),
			cleanup({ state = "pending", daemon_operation_retired = false }),
			cleanup({ state = "pending", worker_status = 78 }),
			cleanup({ state = "other" }),
			cleanup({ state = "other", worker_status = 78, daemon_operation_retired = false }),
		}) do
			helpers.assert_nil(receive(value))
		end
		for _, status in ipairs({ 1, 64, 124 }) do
			helpers.assert_nil(receive(cleanup({ worker_status = status })), "status " .. status)
		end
	end)

	helpers.it("refuses any field that deviates", function()
		for _, change in ipairs({
			{ version = 2 }, { original_worker_status = 0 }, { worker_status = 130 }, { request_reaped = false },
			{ source_admitted = false }, { listener_bound = 1 }, { nonce = ORIGINAL }, { original_nonce = NONCE },
			{ operation = OP:reverse() }, { authority_sha256 = SHB }, { window_sha256 = SHA },
			{ version = "absent" },
		}) do
			helpers.assert_nil(receive(cleanup(change), 0), next(change))
		end
		helpers.assert_nil(receive(cleanup({ extra = 1 })))
	end)

	helpers.it("validates the expected bindings before decoding", function()
		local decoded = 0
		local function decode() decoded = decoded + 1; return cleanup() end
		for _, change in ipairs({
			{ nonce = NONCE:sub(2) }, { nonce = NONCE .. "a" }, { nonce = "_" .. NONCE:sub(2) }, { nonce = 36 },
			{ original_nonce = "short" }, { original_nonce = NONCE }, { operation = OP:sub(2) },
			{ operation = OP:upper() }, { authority_sha256 = SHA:sub(2) }, { window_sha256 = SHB .. "0" },
			{ operation = "absent" },
		}) do
			helpers.assert_nil(Receipt.receive(CLEANUP_RAW, decode, expected(change), 0), next(change))
		end
		for _, args in ipairs({
			{ 5, decode, expected(), 0 }, { CLEANUP_RAW, "d", expected(), 0 }, { CLEANUP_RAW, decode, "e", 0 },
			{ CLEANUP_RAW .. "\\", decode, expected(), 0 }, { padded(CLEANUP_RAW, 4097), decode, expected(), 0 },
			{ CLEANUP_RAW, decode, expected(), 1 },
		}) do
			helpers.assert_nil(Receipt.receive(args[1], args[2], args[3], args[4]))
		end
		helpers.assert_eq(decoded, 0)
		helpers.assert_eq(Receipt.maximum_bytes, 4096)
		helpers.assert_eq(Receipt.receive(padded(CLEANUP_RAW, 4096), decode, expected(), 0), "retired")
	end)

	helpers.it("requires each key once and a decoded table", function()
		for _, field in ipairs(CLEANUP_FIELDS) do
			local twice = CLEANUP_RAW .. ' "' .. field .. '" :1'
			local without = CLEANUP_RAW:gsub('"' .. field .. '":', '"_":', 1)
			for _, raw in ipairs({ twice, without }) do
				helpers.assert_nil(Receipt.receive(raw, function() return cleanup() end, expected(), 0), field)
			end
		end
		helpers.assert_nil(Receipt.receive(CLEANUP_RAW, function() error(cleanup()) end, expected(), 0))
		helpers.assert_nil(Receipt.receive(CLEANUP_RAW, function() return "x" end, expected(), 0))
	end)
end)

local function pending(changes)
	return changed({ version = 1, nonce = ORIGINAL, state = "pending", worker_status = 78, source_admitted = true,
		listener_bound = true, request_reaped = true, daemon_operation_retired = false, operation = OP,
		source_commit = COMMIT, binary_sha256 = SHA, asset_sha256 = SHB }, changes)
end

local PENDING_FIELDS = { "version", "nonce", "state", "worker_status", "source_admitted", "listener_bound",
	"request_reaped", "daemon_operation_retired", "operation", "source_commit", "binary_sha256", "asset_sha256" }
local PENDING_RAW = Json.encode(pending())

local function original(value)
	return Receipt.original_pending(PENDING_RAW, function() return value end, ORIGINAL)
end

helpers.describe("original pending receipt (engine-cleanup-receipt)", function()
	helpers.it("returns the decoded pending proof itself", function()
		local value = pending()
		helpers.assert_true(rawequal(original(value), value))
		helpers.assert_eq(Receipt.original_pending(PENDING_RAW, Json.decode, ORIGINAL), pending())
	end)

	helpers.it("refuses any field that deviates", function()
		for _, change in ipairs({
			{ version = 2 }, { nonce = NONCE }, { state = "retired" }, { worker_status = 0 },
			{ source_admitted = false }, { listener_bound = false }, { request_reaped = 1 },
			{ daemon_operation_retired = true }, { operation = "" }, { source_commit = COMMIT:sub(2) },
			{ binary_sha256 = SHA .. "0" }, { asset_sha256 = SHB:upper() }, { operation = "absent" },
		}) do
			helpers.assert_nil(original(pending(change)), next(change))
		end
		helpers.assert_nil(original(pending({ extra = 1 })))
	end)

	helpers.it("refuses an unusable request, a duplicate key or a bad decoder", function()
		local function decode() return pending() end
		for _, args in ipairs({
			{ 5, decode, ORIGINAL }, { PENDING_RAW, 1, ORIGINAL }, { PENDING_RAW, decode, "short" },
			{ PENDING_RAW .. "\\", decode, ORIGINAL }, { padded(PENDING_RAW, 4097), decode, ORIGINAL },
			{ PENDING_RAW, function() error(pending()) end, ORIGINAL }, { PENDING_RAW, function() return 1 end, ORIGINAL },
		}) do
			helpers.assert_nil(Receipt.original_pending(args[1], args[2], args[3]))
		end
		helpers.assert_not_nil(Receipt.original_pending(padded(PENDING_RAW, 4096), decode, ORIGINAL))
		for _, field in ipairs(PENDING_FIELDS) do
			local twice = PENDING_RAW .. ' "' .. field .. '" :1'
			local without = PENDING_RAW:gsub('"' .. field .. '":', '"_":', 1)
			helpers.assert_nil(Receipt.original_pending(twice, decode, ORIGINAL), field)
			helpers.assert_nil(Receipt.original_pending(without, decode, ORIGINAL), field)
		end
	end)
end)

local PATH = "/private/anchor"
local DIR = PATH .. ".operation"

local function anchor(mutate)
	local value = { version = 1, nonce = ORIGINAL, operation = OP,
		directory = { path = DIR, device = "0", inode = "12345678901234567890" },
		authority = { path = DIR .. "/authority.json", device = "10", inode = "7", sha256 = SHA },
		window = { path = DIR .. "/window.json", device = "1", inode = "8", sha256 = SHB } }
	if mutate then mutate(value) end
	return value
end

--- Written by hand: an encoder may escape the path separators, which the
--- receiver refuses.
local ANCHOR_RAW = string.format('{"version":1,"nonce":"%s","operation":"%s","directory":{"path":"%s","device":"0",'
	.. '"inode":"12345678901234567890"},"authority":{"path":"%s/authority.json","device":"10","inode":"7","sha256":"%s"},'
	.. '"window":{"path":"%s/window.json","device":"1","inode":"8","sha256":"%s"}}', ORIGINAL, OP, DIR, DIR, SHA, DIR, SHB)

local function read(value)
	return Receipt.anchor(ANCHOR_RAW, function() return value end, ORIGINAL, OP, PATH)
end

helpers.describe("handoff anchor (engine-cleanup-receipt)", function()
	helpers.it("returns the exact decoded anchor", function()
		local value = anchor()
		helpers.assert_true(rawequal(read(value), value))
		helpers.assert_eq(Receipt.anchor(ANCHOR_RAW, Json.decode, ORIGINAL, OP, PATH), anchor())
	end)

	helpers.it("refuses any deviation of the envelope or directory", function()
		for index, mutate in ipairs({
			function(v) v.version = 2 end, function(v) v.nonce = NONCE end, function(v) v.operation = SHA end,
			function(v) v.extra = 1 end, function(v) v.version = nil end, function(v) v.directory = "d" end,
			function(v) v.directory.extra = 1 end, function(v) v.directory.device = nil end,
			function(v) v.directory.path = PATH end, function(v) v.directory.device = 1 end,
			function(v) v.directory.device = "01" end, function(v) v.directory.device = "" end,
			function(v) v.directory.device = "1a" end, function(v) v.directory.device = string.rep("1", 21) end,
			function(v) v.directory.inode = "0" end, function(v) v.directory.inode = "x" end,
		}) do
			helpers.assert_nil(read(anchor(mutate)), "case " .. index)
		end
		helpers.assert_nil(read("text"))
	end)

	helpers.it("refuses any deviation of the authority or window file", function()
		for _, name in ipairs({ "authority", "window" }) do
			for index, mutate in ipairs({
				function(f) f.extra = 1 end, function(f) f.sha256 = nil end, function(f) f.path = DIR .. "/other.json" end,
				function(f) f.device = "-1" end, function(f) f.inode = "0" end, function(f) f.inode = 8 end,
				function(f) f.sha256 = SHA:sub(2) end,
			}) do
				helpers.assert_nil(read(anchor(function(v) mutate(v[name]) end)), name .. " case " .. index)
			end
			helpers.assert_nil(read(anchor(function(v) v[name] = "file" end)), name)
		end
	end)

	helpers.it("refuses an unusable request or a decoder that raises", function()
		local decoded = 0
		local function decode() decoded = decoded + 1; return anchor() end
		for _, args in ipairs({
			{ 5, decode, ORIGINAL, OP, PATH }, { ANCHOR_RAW .. "\\", decode, ORIGINAL, OP, PATH },
			{ padded(ANCHOR_RAW, 4097), decode, ORIGINAL, OP, PATH }, { ANCHOR_RAW, "d", ORIGINAL, OP, PATH },
			{ ANCHOR_RAW, decode, "short", OP, PATH }, { ANCHOR_RAW, decode, ORIGINAL, OP:sub(2), PATH },
			{ ANCHOR_RAW, decode, ORIGINAL, OP, 5 }, { ANCHOR_RAW, decode, ORIGINAL, OP, "private/anchor" },
		}) do
			helpers.assert_nil(Receipt.anchor(args[1], args[2], args[3], args[4], args[5]))
		end
		helpers.assert_eq(decoded, 0)
		helpers.assert_not_nil(Receipt.anchor(padded(ANCHOR_RAW, 4096), decode, ORIGINAL, OP, PATH))
		helpers.assert_nil(Receipt.anchor(ANCHOR_RAW, function() error(anchor()) end, ORIGINAL, OP, PATH))
	end)

	helpers.it("counts every key of the raw bytes", function()
		for _, field in ipairs({ "version", "nonce", "operation", "directory", "authority", "window",
				"path", "device", "inode", "sha256" }) do
			local twice = ANCHOR_RAW .. ' "' .. field .. '" :1'
			local without = ANCHOR_RAW:gsub('"' .. field .. '":', '"_":', 1)
			for _, raw in ipairs({ twice, without }) do
				helpers.assert_nil(Receipt.anchor(raw, function() return anchor() end, ORIGINAL, OP, PATH), field)
			end
		end
	end)
end)
