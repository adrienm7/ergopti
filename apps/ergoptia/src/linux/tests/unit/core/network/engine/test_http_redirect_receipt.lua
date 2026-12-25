--- tests/unit/core/network/engine/test_http_redirect_receipt.lua

--- ==============================================================================
--- MODULE: Single-Hop Redirect Receipt And Response Header Frames
--- DESCRIPTION:
--- Renders the --write-out format as curl does and reads the frame back, then
--- breaks one native observation at a time: each must leave the result without a
--- receipt. Header frames are literal HTTP bytes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Receipt = require("core.network.engine.http_redirect_receipt")

local eq = helpers.assert_eq
local START, TARGET = "https://updates.example/start", "https://cdn.example/final"


-- =====================================
-- =====================================
-- ======= 1/ Native Frame =============
-- =====================================
-- =====================================

--- Expands a --write-out format as curl does for one finished hop.
--- @param format string
--- @param values table { effective, redirect, json, location }
--- @return string stderr
local function render(format, values)
	return (format:gsub("%%{([%w_]+)}", function(name)
		return ({ stderr = "", url_effective = values.effective, redirect_url = values.redirect, json = values.json })[name]
	end):gsub("%%header{location}", function() return values.location or "" end))
end

--- A table's own copy with some fields replaced.
--- @param base table
--- @param change table|nil
--- @return table
local function with(base, change)
	local copy = {}
	for name, value in pairs(base) do copy[name] = value end
	for name, value in pairs(change or {}) do copy[name] = value end
	return copy
end

--- One JSON value as curl prints it: "null" stands for an explicit null.
--- @param value any
--- @return string
local function literal(value)
	if type(value) ~= "string" then return tostring(value) end
	return value == "null" and value or string.format("%q", value)
end

--- curl's %{json} for one hop, in its order: "absent" leaves a field out.
--- @param change table|nil Replaced fields.
--- @return string
local function packet_json(change)
	local packet = with({ http_code = 302, response_code = 302, exitcode = 0, num_redirects = 0, url_effective = START,
		redirect_url = TARGET }, change)
	local fields = {}
	for _, name in ipairs({ "http_code", "response_code", "exitcode", "num_redirects", "url_effective", "redirect_url" }) do
		if packet[name] ~= "absent" then fields[#fields + 1] = string.format('"%s":%s', name, literal(packet[name])) end
	end
	return "{" .. table.concat(fields, ",") .. "}"
end

--- One finished hop: its native request and the result it answers.
--- @param change table|nil Replaced fields: request, packet, json, raw, resumed, location, trailer.
--- @return table request
--- @return table result
local function hop(change)
	change = change or {}
	local json = change.json or packet_json(change.packet)
	local printed = with({ effective = START, redirect = TARGET, json = json, location = change.location }, change.raw)
	local trailer = change.trailer or "\nERGOPTI_PROXY_STATUS:200:1\n\nERGOPTI_HTTP_STATUS:302\n"
	local request = with({ single_hop_redirect = true, single_hop_receipt_bytes = #json, single_hop_url_bytes = #START,
		exited = true, stdout_eof = true, stderr_eof = true, exit_code = 0, exit_signal = 0, resumed = change.resumed,
		stderr_tail = "curl: diagnostic" .. render(Receipt.write_out(change.resumed == true), printed) .. trailer }, change.request)
	return request, { ok = false, status = 302, body = "body" }
end

--- The receipt attached to one hop; the result itself must come back.
--- @param change table|nil As for hop.
--- @return table|nil receipt
local function attached(change)
	local request, result = hop(change)
	assert(rawequal(Receipt.attach(request, result), result), "the native result keeps its identity")
	eq(result.body, "body")
	return result.redirect_receipt
end

helpers.describe("single-hop redirect receipt", function()
	helpers.it("asks curl for its own final frame on stderr, with the Location only for a resumption", function()
		local frame = "%{stderr}\nERGOPTI_GET_REDIRECT_JSON:\n%{url_effective}\n%{redirect_url}\n%{json}\n"
		eq(Receipt.write_out(false), frame)
		eq(Receipt.write_out(true), "%{stderr}\nRESUMED_HOP_LOCATION:%header{location}" .. frame)
	end)
	helpers.it("allows exactly the longest frame a resumption can print", function()
		local url, json = ("u"):rep(40), ("j"):rep(90)
		eq(Receipt.allowance(#json, #url), #render(Receipt.write_out(true),
			{ effective = url, redirect = url, location = url, json = json }))
	end)
	helpers.it("admits one complete hop, its URLs and frame exactly at their bounds", function()
		local expected = { format = "curl-single-hop-v1", http_status = 302, curl_exit = 0, num_redirects = 0,
			effective_url = START, redirect_url = TARGET }
		for _, trailer in ipairs({ "", "\nERGOPTI_HTTP_STATUS:302\n", "\nERGOPTI_HTTP_STATUS:302", "\nERGOPTI_PROXY_STATUS:000:?\n",
			"\nERGOPTI_PROXY_STATUS:407:0\n\nERGOPTI_HTTP_STATUS:302\n" }) do
			eq(attached({ trailer = trailer }), expected, trailer)
		end
		eq(attached({ packet = { response_code = "absent" } }), expected)
	end)
	helpers.it("bounds each raw URL and the JSON by one byte", function()
		local long = START .. "x"
		eq(attached({ packet = { url_effective = long }, raw = { effective = long } }), nil)
		eq(attached({ packet = { redirect_url = long }, raw = { redirect = long } }), nil)
		eq(attached({ packet = { redirect_url = START }, raw = { redirect = START } }).redirect_url, START)
		local request, result = hop()
		request.single_hop_receipt_bytes = request.single_hop_receipt_bytes - 1
		eq(Receipt.attach(request, result).redirect_receipt, nil)
	end)
	helpers.it("leaves every unfinished, failed or unrequested hop without a receipt", function()
		for _, case in ipairs({ { "single_hop_redirect", false }, { "exited", false }, { "exited", 1 }, { "stdout_eof", false },
			{ "stderr_eof", false }, { "exit_code", 7 }, { "exit_code", -1 }, { "exit_signal", 15 }, { "exit_signal", -1 },
			{ "stderr_tail", "" } }) do
			eq(attached({ request = { [case[1]] = case[2] } }), nil, case[1])
		end
	end)
	helpers.it("refuses JSON that contradicts the raw fields or the reported status", function()
		for _, packet in ipairs({ { http_code = 301 }, { response_code = 301 }, { exitcode = 7 }, { num_redirects = 1 },
			{ num_redirects = -1 }, { url_effective = "https://other.example/" }, { url_effective = 7 }, { url_effective = "absent" },
			{ redirect_url = "https://other.example/" }, { redirect_url = 7 }, { redirect_url = "absent" }, { redirect_url = "null" } }) do
			eq(attached({ packet = packet }), nil, helpers.inspect(packet))
		end
		for _, json in ipairs({ "7", "{", '"text"' }) do eq(attached({ json = json }), nil, json) end
		eq(attached({ trailer = "\nERGOPTI_HTTP_STATUS:302\nlater diagnostic\n" }), nil, "the frame must be the last one")
		local request, result = hop()
		request.stderr_tail = request.stderr_tail:gsub("\nERGOPTI_GET", "xERGOPTI_GET")
		eq(Receipt.attach(request, result).redirect_receipt, nil, "a marker inside a line is another program's text")
	end)
	helpers.it("reads a null target as none only when the raw field is empty too", function()
		eq(attached({ packet = { redirect_url = "null" }, raw = { redirect = "" } }).redirect_url, "")
		eq(attached({ packet = { redirect_url = "" }, raw = { redirect = "" } }).redirect_url, "")
		eq(attached({ packet = { redirect_url = false }, raw = { redirect = "" } }), nil)
		eq(attached({ packet = { redirect_url = "absent" }, raw = { redirect = "" } }), nil)
	end)
end)

helpers.describe("single-hop redirect decoder", function()
	helpers.it("needs a usable JSON decoder and never a guessed packet", function()
		local real = require("core.text.engine.json")
		local restore = helpers.keep_loaded({ "core.text.engine.json" })
		local preload = package.preload["core.text.engine.json"]
		local ok, err = pcall(function()
			local function decoded_by(json, change)
				package.loaded["core.text.engine.json"] = json
				return attached(change)
			end
			eq(decoded_by({ decode = real.decode }).redirect_url, TARGET, "a decoder without a lossless form still serves")
			eq(decoded_by({ decode = real.decode }, { packet = { redirect_url = "null" }, raw = { redirect = "" } }), nil,
				"a decoder that cannot tell null from absent proves no missing target")
			eq(decoded_by({ decode = function() error("lossy") end, decode_lossless = real.decode_lossless }).redirect_url, TARGET)
			eq(decoded_by({}), nil)
			eq(decoded_by({ decode = "text" }), nil)
			eq(decoded_by({ decode_lossless = function(text) error(real.decode(text)) end }), nil)
			eq(decoded_by("text"), nil)
			eq(decoded_by(true), nil, "a module that returned nothing is no decoder")
			package.preload["core.text.engine.json"] = function() error("absent decoder") end
			eq(decoded_by(nil), nil)
		end)
		package.preload["core.text.engine.json"] = preload
		restore()
		if not ok then error(err, 0) end
	end)
end)


-- =====================================
-- =====================================
-- ======= 2/ Resumed Hop ==============
-- =====================================
-- =====================================

--- A resumed request curl left with its range refusal, as a redirect answered it.
--- @param change table|nil As for hop, plus status.
--- @return table request
--- @return table result
local function resumed(change)
	change = change or {}
	change.resumed = change.resumed == nil or change.resumed
	change.packet = change.packet or { exitcode = 33, redirect_url = "null" }
	change.raw = change.raw or { redirect = "" }
	change.location = change.location or TARGET
	change.trailer = "\nERGOPTI_HTTP_STATUS:" .. (change.status or "302") .. "\n"
	local request, result = hop(change)
	if not change.request or change.request.exit_code == nil then request.exit_code = 33 end
	return request, result
end

helpers.describe("redirect answered to a resumed request", function()
	helpers.it("is settled as the complete hop it is", function()
		local request, result = resumed()
		Receipt.settle_exit(request)
		eq(request.exit_code, 0)
		eq(request.native_exit_code, 33)
		eq(Receipt.attach(request, result).redirect_receipt, { format = "curl-single-hop-v1", http_status = 302, curl_exit = 0,
			num_redirects = 0, effective_url = START, redirect_url = TARGET })
	end)
	helpers.it("covers every redirect status and nothing around them", function()
		for status, settled in pairs({ ["299"] = 33, ["300"] = 0, ["399"] = 0, ["400"] = 33, ["206"] = 33 }) do
			local request = resumed({ status = status })
			Receipt.settle_exit(request)
			eq(request.exit_code, settled, status)
		end
		local request = resumed()
		request.stderr_tail = request.stderr_tail:sub(1, -2)
		Receipt.settle_exit(request)
		eq(request.exit_code, 0, "the final newline may be missing")
		request = resumed()
		request.stderr_tail = request.stderr_tail .. "later\n"
		Receipt.settle_exit(request)
		eq(request.exit_code, 33, "a status that is not last proves nothing")
	end)
	helpers.it("leaves every other exit as curl reported it", function()
		for _, change in ipairs({ { request = { single_hop_redirect = false } }, { resumed = false }, { request = { resumed = 1 } },
			{ request = { exit_code = 32 } }, { request = { exit_code = 34 } }, { location = "/final" }, { location = "" },
			{ location = START .. "x" } }) do
			local request = resumed(change)
			local before = request.exit_code
			Receipt.settle_exit(request)
			eq(request.exit_code, before, helpers.inspect(change.request or change.location))
			eq(request.native_exit_code, nil)
			eq(request.resumed_location, nil)
		end
		local request = resumed({ location = START })
		Receipt.settle_exit(request)
		eq(request.resumed_location, START, "an address exactly at the bound is kept")
	end)
	helpers.it("reads the Location only from its own line, directly before the frame", function()
		for _, edit in ipairs({ { "\nRESUMED_HOP", "xRESUMED_HOP" }, { "JSON:\n", "JSON:x\n" }, { "JSON:\n", "JSON:" } }) do
			local request = resumed()
			request.stderr_tail = request.stderr_tail:gsub(edit[1], edit[2])
			Receipt.settle_exit(request)
			eq(request.exit_code, 33, edit[2])
		end
	end)
	helpers.it("never replaces a target curl computed itself, nor the native exit it reported", function()
		local request, result = resumed({ packet = { exitcode = 33 }, raw = { redirect = TARGET } })
		Receipt.settle_exit(request)
		eq(request.exit_code, 0)
		eq(Receipt.attach(request, result).redirect_receipt, nil)
		request, result = resumed({ packet = { exitcode = 0, redirect_url = "null" } })
		Receipt.settle_exit(request)
		eq(Receipt.attach(request, result).redirect_receipt, nil)
	end)
end)


-- =====================================
-- =====================================
-- ======= 3/ Response Headers =========
-- =====================================
-- =====================================

--- Admits every value.
--- @return boolean
local function admit() return true end

helpers.describe("final response header frame", function()
	helpers.it("answers the ETag of the final frame only", function()
		local connect, interim = "HTTP/1.1 200 Connection established\r\n\r\n", "HTTP/1.1 100 Continue\r\nETag: \"old\"\r\n\r\n"
		for _, case in ipairs({
			{ "HTTP/1.1 200 OK\r\nETag: \"a\"\r\n\r\n", { status = 200, present = true, value = '"a"' } },
			{ "HTTP/2 200\r\neTAG:\t W/\"a b\" \t\r\nX: y\r\n\r\n", { status = 200, present = true, value = 'W/"a b"' } },
			{ "HTTP/2 200 \r\nX:\r\n\r\n", { status = 200, present = false } },
			{ connect, { status = 200, present = false } },
			{ "HTTP/2 200\r\n\r\n", { status = 200, present = false } },
			{ connect .. interim .. "HTTP/1.1 200 OK\r\nETag: \"new\"\r\n\r\n", { status = 200, present = true, value = '"new"' } },
			{ interim .. "HTTP/1.1 200 OK\r\nServer: x\r\n\r\n", { status = 200, present = false } },
		}) do
			eq(Receipt.response_etag(case[1], 200, admit), case[2], case[1])
		end
	end)
	helpers.it("refuses frames that are incomplete, malformed, ambiguous or of another status", function()
		for _, bytes in ipairs({ "", "HTTP/1.1 200 OK\r\nETag: a\r\n", "HTTP/1.1 200 OK\r\nETag: a\r\n\r\nHTTP/1.1 200 OK\r\n",
			"HTTP/1.1 304 No\r\nETag: a\r\n\r\n", "HTTP/1.1 200 OK\r\nETag: a\r\nETAG: a\r\n\r\n", "HTTP/1.1 200 OK\r\nETag: \t\r\n\r\n",
			"HTTP/1.1 200 OK\r\nETag : a\r\n\r\n", "HTTP/1.1 200 OK\r\nno colon\r\n\r\n", "HTTP/1.1 200 OK\r\n: a\r\n\r\n",
			"HTTP/1.1 20 OK\r\nETag: a\r\n\r\n", "ICY 200 OK\r\nETag: a\r\n\r\n", "\r\nHTTP/1.1 200 OK\r\nETag: a\r\n\r\n",
			"garbage\r\n\r\nHTTP/1.1 200 OK\r\nETag: a\r\n\r\n", "HTTP/1.1 200 OK\r\nETag: a\r\n\r\nx", 7 }) do
			eq(Receipt.response_etag(bytes, 200, admit), nil, tostring(bytes))
		end
		eq(Receipt.response_etag(nil, 200, admit), nil)
		eq(Receipt.response_etag("HTTP/1.1 200 OK\r\nETag: a\r\n\r\n", 200, nil), nil, "no validator, no value")
	end)
	helpers.it("lets the header policy refuse the exact value it would send back", function()
		local bytes = "HTTP/1.1 200 OK\r\nETag:  \"a\"  \r\n\r\n"
		local seen = {}
		for _, answer in ipairs({ false, "yes" }) do
			eq(Receipt.response_etag(bytes, 200, function(...) seen[#seen + 1] = { ... }; return answer end), nil)
		end
		eq(seen, { { "ETag", '"a"' }, { "ETag", '"a"' } })
	end)
	helpers.it("answers the rate limit of the final frame only", function()
		local limited = "HTTP/2 403\r\nX-RateLimit-Remaining: 0 \r\nx-ratelimit-RESET:\t1700000000\r\nETag\r\n\r\n"
		eq(Receipt.response_rate_limit(limited, 403), { remaining = "0", reset = "1700000000" })
		eq(Receipt.response_rate_limit("HTTP/1.1 200 Connection established\r\n\r\n" .. limited, 403),
			{ remaining = "0", reset = "1700000000" })
		eq(Receipt.response_rate_limit("HTTP/2 403\r\nX-RateLimit-Remaining: 12\r\n\r\n", 403), { remaining = "12" })
		for _, bytes in ipairs({ "", 7, limited:sub(1, -3), limited .. "x", limited .. "HTTP/2 403\r\nX-RateLimit-Reset: 1\r\n\r\n", limited .. "HTTP/2 403\r\n",
			"garbage\r\n\r\n" .. limited, "HTTP/2 403\r\n\r\n", "HTTP/2 403\r\nX-RateLimit-Reset: 1\r\n\r\n",
			"HTTP/2 403\r\nX-RateLimit-Remaining : 1\r\n\r\n" }) do
			eq(Receipt.response_rate_limit(bytes, 403), nil, tostring(bytes))
		end
		eq(Receipt.response_rate_limit(limited, 200), nil)
		eq(Receipt.response_rate_limit(nil, 403), nil)
	end)
end)
