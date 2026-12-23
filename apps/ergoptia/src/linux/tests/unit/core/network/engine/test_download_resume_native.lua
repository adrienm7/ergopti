--- tests/unit/core/network/engine/test_download_resume_native.lua

--- ==============================================================================
--- MODULE: Interrupted Download Resumption
--- DESCRIPTION:
--- Downloads a file through the actual HTTP client and the actual curl from a
--- local server that breaks its stream, as GitHub did three seconds into the
--- download of Ollama (2026-12-23): one broken stream ended the installation.
--- The waits of the shipped policy are shortened; its rules are the shipped ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")

local BODY = {}
for index = 1, 60000 do BODY[index] = string.char(index * 7 % 251) end
BODY = table.concat(BODY)
local CUT = 25000
local WAIT_LIMIT_NS = 20 * 1e9

--- Serves one scripted answer per request, on the loop the client runs on.
--- @param answers table One function (offset, requested) -> status, headers, bytes per request.
local function serve(answers)
	local server = assert(uv.new_tcp())
	assert(server:bind("127.0.0.1", 0))
	local requests = {}
	server:listen(16, function()
		local client = uv.new_tcp()
		server:accept(client)
		local text = ""
		client:read_start(function(_, chunk)
			if not chunk then if not client:is_closing() then client:close() end return end
			text = text .. chunk
			if not text:find("\r\n\r\n", 1, true) then return end
			client:read_stop()
			local offset = tonumber(text:match("[Rr]ange: bytes=(%d+)%-"))
			requests[#requests + 1] = { offset = offset, path = text:match("^GET (%S+)") }
			local head, bytes = answers[math.min(#requests, #answers)](offset)
			client:write(head .. "\r\n" .. bytes, function() if not client:is_closing() then client:close() end end)
		end)
	end)
	return { requests = requests, url = "http://127.0.0.1:" .. server:getsockname().port .. "/file",
		close = function() server:close() end }
end

local function whole(length)
	return function() return "HTTP/1.1 200 OK\r\nContent-Length: " .. #BODY .. "\r\nConnection: close\r\n", BODY:sub(1, length) end
end
local function rest(length)
	return function(offset)
		return string.format("HTTP/1.1 206 Partial Content\r\nContent-Range: bytes %d-%d/%d\r\nContent-Length: %d\r\nConnection: close\r\n",
			offset, #BODY - 1, #BODY, #BODY - offset), BODY:sub(offset + 1, length)
	end
end
local function refused(status)
	return function()
		local page = "<html>busy</html>"
		return "HTTP/1.1 " .. status .. " Refused\r\nContent-Length: " .. #page .. "\r\nConnection: close\r\n", page
	end
end
local function redirected(location)
	return function() return "HTTP/1.1 302 Found\r\nLocation: " .. location .. "\r\nContent-Length: 0\r\nConnection: close\r\n", "" end
end

--- Runs the loop until the predicate holds.
local function await(predicate)
	local limit = uv.hrtime() + WAIT_LIMIT_NS
	while not predicate() do
		assert(uv.hrtime() < limit, "the download never ended")
		uv.run("once")
	end
end

--- Builds a client of its own whose waits last some milliseconds.
local function with_client(body)
	local name = "core.network.adapters.http_client"
	local kept = package.loaded[name]
	package.loaded[name] = nil
	local Retry = require("core.network.engine.download_retry")
	local admit = Retry.admit
	Retry.admit = function(data)
		local policy = assert(admit(data))
		policy.first_delay_ms, policy.max_delay_ms = 5, 20
		return policy
	end
	local client = require(name)
	local ok, reason = pcall(body, client)
	client.shutdown()
	package.loaded[name], Retry.admit = kept, admit
	if not ok then error(reason, 0) end
end

--- Downloads through the owned output the Ollama archive uses.
--- @return table result
--- @return string bytes What the file holds.
local function download_owned(client, url, progress)
	local Output = require("updater.engine.archive_output")
	local Target = require("core.network.engine.http_output_target")
	local directory = assert(uv.fs_mkdtemp("/tmp/ergopti-resume-XXXXXX"))
	local original = uv.fs_write
	local descriptor
	uv.fs_write = function(fd, ...) descriptor = fd; return original(fd, ...) end
	local lease = assert(Output.native().reserve(directory, {}, function() return true end,
		require("core.logger.engine.monotonic").now_ms() + 20000))
	local result
	local operation = client.download_output_owned(url, {}, assert(Target.create(lease, assert(lease:begin()))), {
		authorized = function() return true end, timeout_ms = 20000, follow_redirects = true,
		max_download_bytes = #BODY, on_progress = progress,
	}, function(value) result = value end)
	await(function() return result ~= nil and operation:is_settled() end)
	uv.fs_write = original
	local bytes = ""
	if descriptor then
		local file = assert(io.open("/proc/self/fd/" .. descriptor, "rb"))
		bytes = file:read("*a"); file:close()
	end
	lease:cancel()
	await(function() return lease:is_settled() end)
	assert(uv.fs_rmdir(directory))
	return result, bytes
end

--- Downloads to a path, as the private Python and the AppImage do.
local function download_path(client, url)
	local path = os.tmpname()
	local result
	local _, operation = client.download(url, {}, path, { timeout_ms = 20000, max_download_bytes = #BODY },
		function(value) result = value end)
	await(function() return result ~= nil and operation:is_settled() end)
	local file = assert(io.open(path, "rb"))
	local bytes = file:read("*a"); file:close(); os.remove(path)
	return result, bytes
end

local CASES = {
	{ name = "a stream cut half way continues where it stopped",
		answers = { whole(CUT), rest() }, offsets = { false, CUT }, ok = true },
	{ name = "each new cut continues further",
		answers = { whole(CUT), rest(CUT + 5000), rest() }, offsets = { false, CUT, CUT + 5000 }, ok = true },
	{ name = "a server that sends the whole file again is followed from the start",
		answers = { whole(CUT), whole(), whole() }, offsets = { false, CUT, false }, ok = true },
	{ name = "a busy server's page never enters the file",
		answers = { whole(CUT), refused(503), rest() }, offsets = { false, CUT, CUT }, ok = true },
	{ name = "a refusal is told at once",
		answers = { refused(404) }, offsets = { false }, ok = false },
	{ name = "a server that keeps breaking before a new byte is given up on",
		answers = { whole(CUT), rest(0) }, offsets = { false, CUT, CUT, CUT, CUT }, ok = false },
}

helpers.describe("an interrupted download", function()
	for _, case in ipairs(CASES) do
		for name, download in pairs({ ["owned output"] = download_owned, path = download_path }) do
			helpers.it("(download-resume) " .. case.name .. ", to an " .. name, function()
				with_client(function(client)
					local server = serve(case.answers)
					local result, bytes = download(client, server.url)
					server.close()
					local offsets = {}
					for index, request in ipairs(server.requests) do offsets[index] = request.offset or false end
					helpers.assert_eq(offsets, case.offsets, "the offsets asked for")
					helpers.assert_eq(result.ok, case.ok)
					if case.ok then
						helpers.assert_eq(result.status, 200, "a continued file is one success")
						helpers.assert_true(bytes == BODY, "the file is whole, byte for byte")
					end
				end)
			end)
		end
	end

	helpers.it("(download-resume) each attempt starts from the first URL and counts the bytes already held", function()
		with_client(function(client)
			local server
			local seen, falling = 0, false
			server = serve({ function() return redirected(server.url .. "-signed-1")() end, whole(CUT),
				function() return redirected(server.url .. "-signed-2")() end, rest() })
			local result, bytes = download_owned(client, server.url, function(received)
				falling = falling or received < seen
				seen = received
			end)
			server.close()
			local paths = {}
			for index, request in ipairs(server.requests) do paths[index] = request.path end
			helpers.assert_eq(paths, { "/file", "/file-signed-1", "/file", "/file-signed-2" })
			helpers.assert_true(result.ok and bytes == BODY)
			helpers.assert_eq(seen, #BODY, "the progress reaches the whole size")
			helpers.assert_eq(falling, false, "the progress never goes back")
		end)
	end)

	helpers.it("(download-resume) an offline computer is told at once", function()
		with_client(function(client)
			local server = serve({ whole() })
			server.close()
			local result = download_owned(client, server.url)
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.failure_receipt.curl_exit, 7)
		end)
	end)

	helpers.it("(download-resume) a cancellation ends the wait", function()
		with_client(function(client)
			local server = serve({ whole(CUT) })
			local path, result = os.tmpname(), nil
			local _, operation = client.download(server.url, {}, path,
				{ timeout_ms = 20000, max_download_bytes = #BODY, owner = "resume-cancel" }, function(value) result = value end)
			await(function() return #server.requests >= 2 end)
			client.cancel("resume-cancel")
			await(function() return operation:is_settled() end)
			server.close(); os.remove(path)
			helpers.assert_nil(result, "a cancelled download tells nothing")
		end)
	end)
end)
