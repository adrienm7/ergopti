--- tests/unit/core/network/engine/test_managed_http_protocol_bounds.lua

--- ==============================================================================
--- MODULE: Managed HTTP Worker Protocol Bounds
--- DESCRIPTION:
--- The worker's protocol at and on both sides of each of its bounds, with the
--- exact answer every malformed stream gets. test_managed_http_protocol.lua
--- proves the ordinary exchanges; a bound off by one there would refuse the
--- largest legal frame, or read a truncated pipe as an answer, unseen.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Protocol = require("core.network.engine.managed_http_protocol")

local URL = "https://api.test/releases"

--- One frame as ManagedHTTPFrame.encode writes it.
local function frame(tag, payload) return string.pack(">I4", #payload + 1) .. string.char(tag) .. payload end

local HEAD = '{"version":1,"status":200,"headers":[]}'
local DONE = frame(67, '{"version":1,"success":true,"reason":"complete"}')
local FAILED = frame(67, '{"version":1,"success":false,"reason":"offline"}')

--- Asserts the complete refusal of one decoded stream.
local function refuses(bytes, reason)
	helpers.assert_eq(table.pack(Protocol.decode(bytes)), { nil, reason, n = 2 })
end

helpers.describe("managed_http_protocol: request bounds", function()
	local NO_URL = "the managed HTTP worker needs an absolute https URL"
	local NO_SECONDS = "the managed HTTP worker needs a positive whole number of seconds"
	local NOT_TEXT = "request headers must be strings"
	for _, case in ipairs({
		{ "no URL", nil, {}, 5, NO_URL },
		{ "a numeric URL", 5, {}, 5, NO_URL },
		{ "a URL without a host", "https:///path", {}, 5, NO_URL },
		{ "a URL with a blank host", "https:// host", {}, 5, NO_URL },
		{ "a URL with text before its scheme", "xhttps://api.test/", {}, 5, NO_URL },
		{ "a plain HTTP URL", "http://api.test/", {}, 5, NO_URL },
		{ "zero seconds", URL, {}, 0, NO_SECONDS },
		{ "negative seconds", URL, {}, -1, NO_SECONDS },
		{ "a float of seconds", URL, {}, 5.0, NO_SECONDS },
		{ "seconds as text", URL, {}, "5", NO_SECONDS },
		{ "a positional header", URL, { "text/plain" }, 5, NOT_TEXT },
		{ "a numeric header value", URL, { Accept = 1 }, 5, NOT_TEXT },
	}) do
		helpers.it("refuses " .. case[1], function()
			helpers.assert_eq(table.pack(Protocol.encode_request(case[2], case[3], case[4])), { nil, case[5], n = 2 })
		end)
	end

	helpers.it("names a header given twice under two spellings", function()
		local request, reason = Protocol.encode_request(URL, { ACCEPT = "a", accept = "b" }, 5)
		helpers.assert_nil(request)
		helpers.assert_eq(reason:lower(), "duplicate request header accept")
	end)

	helpers.it("takes one second and hosts without a path", function()
		helpers.assert_eq(Json.decode((Protocol.encode_request("https://a", nil, 1))), { version = 1, url = "https://a",
			method = "GET", headers = {}, timeout = 1, idle_timeout = 1, direct = false })
	end)

	helpers.it("takes the worker's 128 headers, in name order, and not one more", function()
		local headers, expected = {}, {}
		for index = 1, 128 do
			local name = string.format("X-%03d", index)
			headers[name], expected[index] = "v" .. index, { name, "v" .. index }
		end
		helpers.assert_eq(Json.decode((Protocol.encode_request(URL, headers, 5))).headers, expected)
		headers["X-129"] = "v"
		helpers.assert_eq(table.pack(Protocol.encode_request(URL, headers, 5)), { nil, "too many request headers", n = 2 })
	end)

	helpers.it("takes a request of exactly 65536 bytes and not one more", function()
		local bare = #Protocol.encode_request(URL, { Pad = "" }, 5)
		local largest = Protocol.encode_request(URL, { Pad = ("x"):rep(65536 - bare) }, 5)
		helpers.assert_eq(#largest, 65536)
		helpers.assert_eq(table.pack(Protocol.encode_request(URL, { Pad = ("x"):rep(65537 - bare) }, 5)),
			{ nil, "the request does not fit the worker's input bound", n = 2 })
	end)
end)

helpers.describe("managed_http_protocol: frame bounds", function()
	helpers.it("keeps the worker's published bounds and tags", function()
		helpers.assert_eq({ Protocol.TAG_HEAD, Protocol.TAG_BODY, Protocol.TAG_TERMINAL }, { 72, 68, 67 })
		helpers.assert_eq({ Protocol.MAXIMUM_PAYLOAD, Protocol.MAXIMUM_HEADERS }, { 65536, 128 })
	end)

	for _, case in ipairs({
		{ "nil", nil, "no worker output" },
		{ "a table", {}, "no worker output" },
		{ "no byte", "", "no terminal frame" },
		{ "one byte", "\0", "a truncated frame prefix" },
		{ "a prefix without its tag", "\0\0\0\1", "a truncated frame prefix" },
		-- Five bytes are the smallest frame: a tag with no payload
		{ "an empty terminal frame", "\0\0\0\1C", "a malformed terminal frame" },
		{ "an empty head frame", "\0\0\0\1H", "a malformed response head" },
		{ "a zero length", "\0\0\0\0" .. DONE, "a frame length out of bounds" },
		{ "a length past the bound", "\0\1\0\1D" .. ("x"):rep(65536), "a frame length out of bounds" },
		{ "a frame one byte short", DONE:sub(1, -2), "a truncated frame" },
		{ "a frame one byte long", FAILED .. "\0", "a truncated frame prefix" },
		{ "a body before its head", frame(68, "x") .. DONE, "a body chunk before the response head" },
		{ "a second head", frame(72, HEAD) .. frame(72, HEAD) .. DONE, "a second or late response head" },
		{ "a head after the body", frame(72, HEAD) .. frame(68, "x") .. frame(72, HEAD) .. DONE,
			"a second or late response head" },
		{ "a second terminal", FAILED .. FAILED, "a frame after the terminal frame" },
		{ "a body after the terminal", frame(72, HEAD) .. DONE .. frame(68, "x"), "a frame after the terminal frame" },
		{ "an unknown tag", frame(66, "x") .. DONE, "an unknown frame tag 66" },
		{ "a head alone", frame(72, HEAD), "no terminal frame" },
		{ "a success without a head", DONE, "a success without a response head" },
	}) do
		helpers.it("refuses " .. case[1], function() refuses(case[2], case[3]) end)
	end

	helpers.it("reads the largest legal frame whole", function()
		local chunk = ("y"):rep(65535)
		helpers.assert_eq(Protocol.decode(frame(72, HEAD) .. frame(68, chunk) .. frame(68, "") .. frame(68, "z") .. DONE),
			{ status = 200, headers = {}, body = chunk .. "z", terminal = { success = true, reason = "complete" } })
	end)

	helpers.it("reads a failure with and without a head", function()
		helpers.assert_eq(Protocol.decode(FAILED), { body = "", terminal = { success = false, reason = "offline" } })
		helpers.assert_eq(Protocol.decode(frame(72, '{"version":1,"status":206,"headers":[["Etag","v1"]]}')
			.. frame(68, "ab") .. FAILED), { status = 206, headers = { Etag = "v1" }, body = "ab",
			terminal = { success = false, reason = "offline" } })
	end)
end)

helpers.describe("managed_http_protocol: the response head", function()
	for _, status in ipairs({ 100, 599 }) do
		helpers.it("admits status " .. status, function()
			local response = Protocol.decode(frame(72, '{"version":1,"status":' .. status .. ',"headers":[]}') .. DONE)
			helpers.assert_eq(response.status, status)
		end)
	end
	for _, payload in ipairs({
		"{", "5", "[]",
		'{"version":2,"status":200,"headers":[]}',
		'{"status":200,"headers":[]}',
		'{"version":1,"status":99,"headers":[]}',
		'{"version":1,"status":600,"headers":[]}',
		'{"version":1,"status":"200","headers":[]}',
		'{"version":1,"status":200.5,"headers":[]}',
		'{"version":1,"headers":[]}',
		'{"version":1,"status":200}',
		'{"version":1,"status":200,"headers":"Etag"}',
		'{"version":1,"status":200,"headers":["Etag"]}',
		'{"version":1,"status":200,"headers":[5]}',
		'{"version":1,"status":200,"headers":[["Etag"]]}',
		'{"version":1,"status":200,"headers":[["Etag","v","w"]]}',
		'{"version":1,"status":200,"headers":[[1,"v"]]}',
		'{"version":1,"status":200,"headers":[["Etag",1]]}',
		'{"version":1,"status":200,"headers":[["Etag","v"],["Etag","v"]]}',
	}) do
		helpers.it("refuses the head " .. payload, function()
			refuses(frame(72, payload) .. DONE, "a malformed response head")
		end)
	end
end)

helpers.describe("managed_http_protocol: the terminal frame", function()
	for _, payload in ipairs({
		"{", "5",
		'{"version":2,"success":false,"reason":"offline"}',
		'{"version":1,"success":"false","reason":"offline"}',
		'{"version":1,"reason":"offline"}',
		'{"version":1,"success":false}',
		'{"version":1,"success":false,"reason":5}',
		'{"version":1,"success":false,"reason":""}',
		'{"version":1,"success":false,"reason":"Offline"}',
		'{"version":1,"success":false,"reason":"off line"}',
		'{"version":1,"success":false,"reason":"offline","native_refusal_stage":5}',
		'{"version":1,"success":false,"reason":"offline","native_refusal_stage":"native_"}',
		'{"version":1,"success":false,"reason":"offline","native_refusal_stage":"pac_fetch"}',
		'{"version":1,"success":false,"reason":"offline","native_refusal_stage":"native_PAC"}',
		-- The flag and the reason must agree, both ways
		'{"version":1,"success":true,"reason":"offline"}',
		'{"version":1,"success":false,"reason":"complete"}',
	}) do
		helpers.it("refuses the terminal " .. payload, function()
			refuses(frame(72, HEAD) .. frame(67, payload), "a malformed terminal frame")
		end)
	end

	helpers.it("keeps a closed refusal stage", function()
		helpers.assert_eq(Protocol.decode(frame(67, '{"version":1,"success":false,"reason":"http_x",'
			.. '"native_refusal_stage":"native_pac_fetch"}')).terminal,
			{ success = false, reason = "http_x", stage = "native_pac_fetch" })
	end)
end)

helpers.describe("managed_http_protocol: the port result", function()
	for _, case in ipairs({ { 199, false }, { 200, true }, { 299, true }, { 300, false } }) do
		helpers.it("answers status " .. case[1] .. " with ok " .. tostring(case[2]), function()
			helpers.assert_eq(Protocol.result(0, frame(72, '{"version":1,"status":' .. case[1] .. ',"headers":[["A","b"]]}')
				.. frame(68, "x") .. DONE), { ok = case[2], status = case[1], body = "x", headers = { A = "b" } })
		end)
	end

	helpers.it("names the exit status with each failure", function()
		helpers.assert_eq(Protocol.result(75, nil), { ok = false, status = 0, headers = {},
			error = "the managed HTTP worker exited 75 with no worker output" })
		helpers.assert_eq(Protocol.result(1, frame(72, HEAD) .. DONE), { ok = false, status = 0, headers = {},
			error = "the managed HTTP worker exited 1 after a complete answer" })
		helpers.assert_eq(Protocol.result(74, frame(67, '{"version":1,"success":false,"reason":"http"}')),
			{ ok = false, status = 0, headers = {}, error = "native http (exit 74)",
				failure_receipt = { backend = "urlsession", stage = "http", failure_provenance = "unknown" } })
		helpers.assert_eq(Protocol.result(74, frame(67, '{"version":1,"success":false,"reason":"forged",'
			.. '"native_refusal_stage":"native_task"}')), { ok = false, status = 0, headers = {},
			error = "native forged at native_task (exit 74)", failure_receipt = {} })
	end)
end)

helpers.describe("managed_http_protocol: receipts", function()
	--- A receipt of the worker's own session.
	local function session(stage, provenance, extra)
		local receipt = { backend = "urlsession", stage = stage, failure_provenance = provenance }
		for key, value in pairs(extra or {}) do receipt[key] = value end
		return receipt
	end
	local function file(stage) return { backend = "native_fs", stage = stage, failure_provenance = "unknown" } end
	local EXPECTED = {
		offline = session("connect", "verified", { network_status = "disconnected" }),
		certificate = session("tls", "verified", { tls_verification = "enforced", tls_status = "untrusted_certificate" }),
		proxy = session("proxy_resolve", "verified", { proxy_resolution_status = "unavailable" }),
		connect = session("connect", "verified", { network_status = "unreachable" }),
		deadline = session("http", "verified", { network_status = "timed_out" }),
		http = session("http", "unknown"),
		file_create = file("file_create"),
		file_write = file("file_write"),
		file_publish = file("file_rename"),
		cleanup = file("file_remove"),
	}
	for reason, receipt in pairs(EXPECTED) do
		helpers.it("proves exactly what " .. reason .. " names", function()
			helpers.assert_eq(Protocol.failure_receipt(reason), receipt)
			helpers.assert_eq(Protocol.fact_receipt("native:" .. reason), receipt)
		end)
	end

	--- The receipt of a curl exit status.
	local function curl(exit_code, stage, provenance)
		return { backend = "curl", stage = stage, failure_provenance = provenance, curl_exit = exit_code,
			tls_verification = "enforced" }
	end
	for _, case in ipairs({
		{ "curl:5", curl(5, "proxy_resolve", "verified") },
		{ "curl:60", curl(60, "tls", "verified") },
		{ "curl:4", curl(4, "connect", "unknown") },
		{ "curl:6", curl(6, "connect", "unknown") },
		{ "curl:0", curl(0, "connect", "unknown") },
		{ "curl:", {} }, { "curl:-5", {} }, { "curl:5 ", {} }, { " curl:5", {} }, { "xnative:offline", {} },
		{ "native:off-line", {} }, { "native:", {} }, { "native:forged", {} }, { "offline", {} }, { "", {} },
		{ 5, {} }, { nil, {} },
	}) do
		helpers.it("reads the fact " .. helpers.inspect(case[1]), function()
			helpers.assert_eq(Protocol.fact_receipt(case[1]), case[2])
		end)
	end

	helpers.it("proves nothing for a reason that is no text", function()
		helpers.assert_eq({ Protocol.failure_receipt(nil), Protocol.failure_receipt(5), Protocol.failure_receipt({}) },
			{ {}, {}, {} })
	end)
end)

return true
