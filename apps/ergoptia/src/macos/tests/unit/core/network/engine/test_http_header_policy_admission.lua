--- tests/unit/core/network/engine/test_http_header_policy_admission.lua

--- ==============================================================================
--- MODULE: Native HTTP Header Policy Admission
--- DESCRIPTION:
--- The exact answers of the header gate: which bytes pass at each bound of the
--- ASCII bridge, which shared inventories are refused, and with which reason.
--- A header that slips through reaches hs.http, which would cut or re-encode it;
--- an inventory read as empty would forbid nothing.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.network.engine.http_header_policy"
local UNAVAILABLE = "HTTP header policy is unavailable"
local INVALID = "HTTP header policy is invalid"
local FORBIDDEN = "HTTP header contains a forbidden byte"
local NOT_ASCII = "HTTP header cannot be represented by the native ASCII bridge"
local NOT_TEXT = "HTTP header names and values must be strings"

--- Runs a scenario over a scripted policy file.
--- @param file table { path = string|nil, content = any, status = any }.
--- @param scenario function fn(policy, reads): reads.n counts the file reads.
local function with_file(file, scenario)
	helpers.with_fresh_modules({ MODULE, "core.fs.engine.paths", "core.fs.adapters.file_system" }, function()
		local reads = { n = 0 }
		package.loaded["core.fs.engine.paths"] = { shared = function(relative)
			helpers.assert_eq(relative, "core/network/data/http/header_policy.json")
			return file.path
		end }
		package.loaded["core.fs.adapters.file_system"] = { read_bounded = function(path, limit)
			helpers.assert_eq({ path, limit }, { file.path, 4096 })
			reads.n = reads.n + 1
			return file.content, file.status
		end }
		scenario(require(MODULE), reads)
	end)
end

--- The complete answer of one validation, its number of values included.
local function answer(policy, name, value) return table.pack(policy.validate(name, value)) end

helpers.describe("http_header_policy: header admission", function()
	for _, case in ipairs({
		{ "plain text", "Accept", "text/plain", nil },
		{ "the highest ASCII byte", "X\127", "v\127", nil },
		{ "an empty value", "X", "", nil },
		{ "a byte the inventory does not name", "X", "\1\9\11", nil },
		{ "a forbidden byte alone in the name", "\0", "v", FORBIDDEN },
		{ "a forbidden byte alone in the value", "X", "\13", FORBIDDEN },
		{ "the last forbidden byte of the name", "X\13", "v", FORBIDDEN },
		{ "the first byte past ASCII in the name", "X\128", "v", NOT_ASCII },
		{ "the first byte past ASCII in the value", "X", "\128", NOT_ASCII },
		{ "the last byte in the name", "X\255", "v", NOT_ASCII },
		{ "the last byte in the value", "X", "v\255", NOT_ASCII },
		{ "a number as the name", 1, "v", NOT_TEXT },
		{ "a number as the value", "X", 1, NOT_TEXT },
	}) do
		helpers.it((case[4] and "refuses " or "admits ") .. case[1], function()
			with_file({ path = "/policy", content = '{"forbidden_bytes":[0,10,13]}', status = "ok" }, function(policy)
				helpers.assert_eq(answer(policy, case[2], case[3]),
					case[4] and { false, case[4], n = 2 } or { true, n = 1 })
			end)
		end)
	end

	helpers.it("reads the inventory once, and only when a header is text", function()
		with_file({ path = "/policy", content = '{"forbidden_bytes":[0]}', status = "ok" }, function(policy, reads)
			policy.validate(nil, "v")
			helpers.assert_eq(reads.n, 0)
			for _ = 1, 3 do policy.validate("X", "v") end
			helpers.assert_eq(reads.n, 1)
		end)
	end)
end)

helpers.describe("http_header_policy: the shared inventory", function()
	for _, case in ipairs({
		{ "no shared tree", { content = '{"forbidden_bytes":[0]}', status = "ok" }, UNAVAILABLE },
		{ "a read that is not ok", { path = "/policy", content = '{"forbidden_bytes":[0]}', status = "too_large" }, UNAVAILABLE },
		{ "a read without bytes", { path = "/policy", status = "ok" }, UNAVAILABLE },
		{ "bytes that are not JSON", { path = "/policy", content = "{", status = "ok" }, INVALID },
		{ "a JSON scalar", { path = "/policy", content = '"text"', status = "ok" }, INVALID },
		{ "no inventory", { path = "/policy", content = "{}", status = "ok" }, INVALID },
		{ "a text inventory", { path = "/policy", content = '{"forbidden_bytes":"abc"}', status = "ok" }, INVALID },
		{ "an empty inventory", { path = "/policy", content = '{"forbidden_bytes":[]}', status = "ok" }, INVALID },
		{ "a negative byte", { path = "/policy", content = '{"forbidden_bytes":[-1]}', status = "ok" }, INVALID },
		{ "a byte past 255", { path = "/policy", content = '{"forbidden_bytes":[256]}', status = "ok" }, INVALID },
		{ "a fractional byte", { path = "/policy", content = '{"forbidden_bytes":[10.5]}', status = "ok" }, INVALID },
		{ "a text byte", { path = "/policy", content = '{"forbidden_bytes":["10"]}', status = "ok" }, INVALID },
		{ "a repeated byte", { path = "/policy", content = '{"forbidden_bytes":[10,13,10]}', status = "ok" }, INVALID },
		{ "a null among the bytes", { path = "/policy", content = '{"forbidden_bytes":[0,10,null,13]}', status = "ok" }, INVALID },
		-- Two holes: the length Lua reports equals the count, so only the index bound sees the last byte
		{ "two nulls among the bytes", { path = "/policy", content = '{"forbidden_bytes":[0,10,null,13,null,1]}', status = "ok" }, INVALID },
		{ "a null before the last byte", { path = "/policy", content = '{"forbidden_bytes":[0,null,13]}', status = "ok" }, INVALID },
	}) do
		helpers.it("refuses every header over " .. case[1], function()
			with_file(case[2], function(policy, reads)
				helpers.assert_eq(answer(policy, "Accept", "text/plain"), { false, case[3], n = 2 })
				local first = reads.n
				helpers.assert_eq(answer(policy, "Accept", "text/plain"), { false, case[3], n = 2 })
				helpers.assert_eq(reads.n, 2 * first, "a refused inventory is never remembered")
			end)
		end)
	end

	helpers.it("reads each byte literally, never as a Lua pattern", function()
		-- 46 is the dot, which matches every byte as a pattern
		with_file({ path = "/policy", content = '{"forbidden_bytes":[46]}', status = "ok" }, function(policy)
			helpers.assert_eq(answer(policy, "Accept", "text"), { true, n = 1 })
			helpers.assert_eq(answer(policy, "a.b", "text"), { false, FORBIDDEN, n = 2 })
			helpers.assert_eq(answer(policy, "Accept", "a.b"), { false, FORBIDDEN, n = 2 })
		end)
	end)

	helpers.it("admits both ends of the byte range", function()
		with_file({ path = "/policy", content = '{"forbidden_bytes":[0,255]}', status = "ok" }, function(policy)
			helpers.assert_eq(answer(policy, "X", "\0"), { false, FORBIDDEN, n = 2 })
			helpers.assert_eq(answer(policy, "X", "\255"), { false, FORBIDDEN, n = 2 })
			helpers.assert_eq(answer(policy, "X", "\1"), { true, n = 1 })
		end)
	end)
end)

return true
