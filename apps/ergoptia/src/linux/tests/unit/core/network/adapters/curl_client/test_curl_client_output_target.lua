--- tests/unit/core/network/adapters/curl_client/test_curl_client_output_target.lua

--- ==============================================================================
--- MODULE: Curl Client Archive Output
--- DESCRIPTION:
--- A release archive goes from curl's stdout to a file the caller owns, one write
--- at a time. A small in-memory lease stands for that file: these cases pin the
--- pause, the resume, the byte limit and every way the transfer is given up.
--- ==============================================================================

package.loaded["tests.support.core.network.http_client_curl_fixture"] = nil
package.loaded["tests.support.core.network.curl_client_ports"] = nil
local helpers = require("tests.helpers")
local Ports = require("tests.support.core.network.curl_client_ports")
local EventLoop = require("core.events.loop")
local OutputTarget = require("core.network.engine.http_output_target")

local URL = "https://api.example/archive"
local SAFE = 9007199254740991

--- Starts one archive transfer over an in-memory lease.
--- @param config table|nil { options, native, base, admit, bind, bound, on_cancel }
--- @return table h { client, state, lease, target, ticket, operation, results, notices, input, writes, cancels, eofs }
local function start(config)
	config = config or {}
	local h = { results = {}, notices = {}, writes = {}, cancels = 0, eofs = 0, ticket = {}, admitted = true }
	h.client, h.state = Ports.client(config.native)
	local lease = {}
	function lease:bind_input(_, producer, input)
		h.producer, h.input = producer, input
		if config.bound then config.bound(producer) end
		return config.bind ~= false
	end
	function lease:write(_, chunk, acknowledge) h.writes[#h.writes + 1] = { chunk = chunk, ack = acknowledge }; return true end
	function lease:write_pending() return false end
	function lease:resume_admit(_, final)
		if config.admit then config.admit(h) end
		return h.admitted and (final == nil or final() == true)
	end
	function lease:eof() h.eofs = h.eofs + 1; return true end
	function lease:cancel()
		h.cancels = h.cancels + 1
		if config.on_cancel and h.cancels == 1 then config.on_cancel(h) end
	end
	function lease:failure() return h.failure end
	function lease:bytes() return 0 end
	function lease:on_settled() return true end
	if config.base then lease.base = function() return config.base end end
	h.target = assert(OutputTarget.create(lease, h.ticket))
	h.options = { method = "GET", buffered = false, timeout_ms = 1000, max_download_bytes = 10, output_target = h.target,
		on_native_terminal = function(result) h.notices[#h.notices + 1] = result end }
	for key, value in pairs(config.options or {}) do if value == "<absent>" then h.options[key] = nil else h.options[key] = value end end
	h.operation = h.client.dispatch_owned(URL, {}, config.body, h.options, nil, function(result) h.results[#h.results + 1] = result end)
	return h
end

--- Ends curl after its whole answer.
--- @param h table
--- @param code string|nil
local function finish(h, code)
	h.state.stdout(nil)
	h.state.stderr("\nERGOPTI_HTTP_STATUS:" .. (code or "200") .. "\n"); h.state.stderr(nil)
	h.state.exit(0)
end

helpers.describe("curl client: archive admission", function()
	local invalid = "native archive output target is invalid"
	for _, case in ipairs({
		{ name = "a whole limit", options = { max_download_bytes = 1 } },
		{ name = "the largest exact limit", options = { max_download_bytes = SAFE } },
		{ name = "one above it", options = { max_download_bytes = SAFE + 1 }, reason = invalid },
		{ name = "no limit", options = { max_download_bytes = "<absent>" }, reason = invalid },
		{ name = "a zero limit", options = { max_download_bytes = 0 }, reason = invalid },
		{ name = "a fractional limit", options = { max_download_bytes = 1.5 }, reason = invalid },
		{ name = "a textual limit", options = { max_download_bytes = "10" }, reason = invalid },
		{ name = "a limit that is no number", options = { max_download_bytes = 0 / 0 }, reason = invalid },
		{ name = "another method", options = { method = "HEAD" }, reason = invalid },
		{ name = "a buffered answer", options = { buffered = true }, reason = invalid },
		{ name = "a request body", body = "x", reason = invalid },
		{ name = "a second output", options = { output_path = "/d/file" }, reason = invalid },
		{ name = "a compared file", options = { etag_compare = "/c/in" }, reason = invalid },
		{ name = "a saved file", options = { etag_save = "/c/out" }, reason = invalid },
		{ name = "followed redirects", options = { follow_redirects = true }, reason = invalid },
	}) do
		helpers.it("curl-archive-admission: " .. case.name, function()
			local h = start(case)
			helpers.assert_eq(h.operation.started, case.reason == nil)
			helpers.assert_eq(h.results, case.reason and { { ok = false, status = 0, body = "", error = case.reason } } or {})
			helpers.assert_eq(#h.state.requests, case.reason and 0 or 1)
		end)
	end

	helpers.it("curl-archive-admission: the target needs an owned request", function()
		local h = start()
		local fresh = start({ bind = false })
		helpers.assert_eq(fresh.operation.started, false, "a lease that refuses the reader starts nothing")
		helpers.assert_eq(fresh.results, { { ok = false, status = 0, body = "", error = "archive output binding refused" } })
		helpers.assert_eq(#fresh.state.requests, 0)
		local client, state = Ports.client()
		h.options.output_target = assert(OutputTarget.create({ bind_input = print, write = print, write_pending = print, resume_admit = print,
			eof = print, cancel = print, failure = print, bytes = print, on_settled = function() return true end }, {}))
		h.options.owner, h.options.on_native_terminal = "boolean", nil
		local answer
		helpers.assert_eq(client.postStream(URL, {}, "", h.options, nil, function(result) answer = result end), false)
		helpers.assert_eq({ answer.error, #state.handles }, { invalid, 0 })
	end)

	helpers.it("curl-archive-admission: a kept part is resumed and counts against the limit", function()
		local h = start({ base = 7 })
		helpers.assert_contains(table.concat(h.state.options.args, " "), "--continue-at 7 --max-filesize 10")
		h.state.stdout("abc")
		helpers.assert_eq(#h.writes, 1, "seven kept bytes and three new ones fit in ten")
		local over = start({ base = 7 })
		over.state.stdout("abcd")
		helpers.assert_eq({ #over.writes, over.notices[1].error }, { 0, "archive output exceeds limit" })
	end)
end)

helpers.describe("curl client: archive transfer", function()
	helpers.it("curl-archive: each chunk is written before the next is read", function()
		local wakes, wake = 0, EventLoop.wake
		EventLoop.wake = function() wakes = wakes + 1 end
		local ok, err = pcall(function()
			local progress = {}
			local h = start({ options = { on_progress = function(bytes) progress[#progress + 1] = bytes end } })
			local stdout = h.state.handles[2]
			for index, chunk in ipairs({ "abcd", "efghij" }) do
				h.state.stdout(chunk)
				helpers.assert_eq(h.writes[index].chunk, chunk)
				helpers.assert_eq(Ports.count(h.state, "read_stop", stdout), index, "reading stops during the write")
				helpers.assert_eq(Ports.count(h.state, "read_start", stdout), index)
				helpers.assert_eq(wakes, index - 1)
				h.writes[index].ack(true)
				helpers.assert_eq(Ports.count(h.state, "read_start", stdout), index + 1, "and starts again after it")
				helpers.assert_eq(wakes, index, "the loop is woken for bytes already in the pipe")
			end
			helpers.assert_eq(progress, { 4, 10 }, "progress is the total received")
			finish(h)
			helpers.assert_eq(h.results, { { ok = true, status = 200, body = "" } })
			helpers.assert_eq({ h.eofs, h.cancels }, { 1, 0 }, "a finished file is kept")
			helpers.assert_true(h.operation:is_settled())
		end)
		EventLoop.wake = wake
		if not ok then error(err, 0) end
	end)

	helpers.it("curl-archive: a raising progress receiver is reported and the transfer goes on", function()
		local h = start({ options = { on_progress = function() error("caller defect") end } })
		h.state.stdout("ab")
		helpers.assert_eq(h.state.levels.error, 1)
		h.writes[1].ack(true); finish(h)
		helpers.assert_true(h.results[1].ok)
	end)

	helpers.it("curl-archive: a result waits for the last write", function()
		local h = start()
		h.state.stdout("ab"); finish(h)
		helpers.assert_eq({ #h.results, #h.notices }, { 0, 0 })
		h.writes[1].ack(true)
		helpers.assert_eq(h.results, { { ok = true, status = 200, body = "" } })
	end)

	helpers.it("curl-archive: a failed last write fails the request with its cause", function()
		local h = start()
		h.state.stdout("ab"); finish(h)
		h.writes[1].ack(false, { backend = "native_fs", native_errno = "ENOSPC", private = {} })
		helpers.assert_eq(h.results, { { ok = false, status = 0, body = "", error = "archive output write failed",
			failure_receipt = { backend = "native_fs", native_errno = "ENOSPC" } } })
		helpers.assert_true(h.cancels > 0, "a broken file is given up")
	end)

	for _, case in ipairs({
		{ name = "a chunk above the limit", chunk = "abcdefghijk", reason = "archive output exceeds limit" },
		{ name = "a chunk that is no text", chunk = 12, reason = "archive output exceeds limit" },
		{ name = "a chunk during a write", first = "ab", chunk = "cd", reason = "archive output refused" },
	}) do
		helpers.it("curl-archive: " .. case.name .. " ends the transfer", function()
			local h = start()
			if case.first then h.state.stdout(case.first) end
			h.state.stdout(case.chunk)
			helpers.assert_eq(h.state.kills[1], { pid = -4321, signal = "sigterm" })
			helpers.assert_eq(h.notices, { { ok = false, status = 0, body = "", error = case.reason } })
			helpers.assert_true(h.cancels > 0)
			if case.first then h.writes[1].ack(true) end
			h.state.exit(0, 15)
			helpers.assert_eq(h.results, h.notices)
			helpers.assert_true(h.operation:is_settled())
		end)
	end
end)

helpers.describe("curl client: archive transfer given up", function()
	helpers.it("curl-archive: a cancelled transfer publishes nothing and gives the file up", function()
		local h = start()
		helpers.assert_true(h.operation:request_cancel())
		h.state.exit(0, 15)
		helpers.assert_eq({ #h.results, h.operation:is_settled() }, { 0, true })
		helpers.assert_true(h.cancels > 0)
	end)

	helpers.it("curl-archive: a pending write keeps the cancelled request and its poll", function()
		local h = start()
		h.state.stdout("ab")
		h.operation:request_cancel(); h.state.exit(0, 15)
		helpers.assert_eq({ h.operation:is_settled(), h.state.timer.closing }, { false, false })
		h.writes[1].ack(true)
		helpers.assert_eq({ h.operation:is_settled(), h.state.timer.closing }, { true, true })
	end)

	for _, method in ipairs({ "operation", "owner" }) do
		helpers.it("curl-archive: an answer after a refused cancellation (" .. method .. ") is not kept", function()
			local h = start({ native = { kill_failure = true } })
			if method == "operation" then helpers.assert_eq(h.operation:request_cancel(), false)
			else helpers.assert_eq(h.client.cancel(), false) end
			finish(h)
			helpers.assert_true(h.operation:is_settled())
			helpers.assert_true(h.cancels > 0, "the caller no longer wants this file")
			local kept = h.input:continuation_receipt(h.ticket, h.producer, h.results[1])
			if method == "owner" then helpers.assert_eq(kept.cancelled, true) else helpers.assert_eq(#h.results, 0) end
		end)
	end

	helpers.it("curl-archive: a file that gives up during the refusal is observed before it is released", function()
		local observed
		local h = start({ on_cancel = function(h)
			h.operation:on_settled(function() observed = #h.notices end)
			h.operation:request_cancel()
		end })
		h.state.exit(0)
		h.state.stdout("abcdefghijk")
		helpers.assert_eq({ observed, h.operation:is_settled() }, { 1, true })
	end)

	helpers.it("curl-archive: a lease that refuses the start sends nothing", function()
		local h = start({ admit = function(h) h.admitted = false end })
		helpers.assert_eq({ h.operation.started, #h.state.requests, #h.results }, { false, 0, 0 })
		helpers.assert_eq(h.notices, { { ok = false, status = 0, body = "", error = "archive output authorization withdrawn" } })
		helpers.assert_true(h.operation:is_settled())
	end)
end)

helpers.describe("curl client: archive reader", function()
	helpers.it("curl-archive-reader: only the producer with its ticket may abort", function()
		local h = start()
		helpers.assert_eq(h.input:abort({}, h.producer), false)
		helpers.assert_eq(h.input:abort(h.ticket, {}), false)
		helpers.assert_eq(#h.state.kills, 0)
		h.failure = { native_errno = "EIO" }
		helpers.assert_true(h.input:abort(h.ticket, h.producer))
		helpers.assert_eq(h.state.kills[1], { pid = -4321, signal = "sigterm" })
		helpers.assert_eq(h.notices, { { ok = false, status = 0, body = "", error = "archive output refused", failure_receipt = { native_errno = "EIO" } } })
		h.state.exit(0, 15)
		helpers.assert_eq(h.results, h.notices)
		helpers.assert_eq(h.input:abort(h.ticket, h.producer), false, "a settled request has nothing to abort")
	end)

	helpers.it("curl-archive-reader: its close is known only after the native answer", function()
		local h = start({ native = { defer_close = true } })
		local seen = 0
		local function listener() seen = seen + 1 end
		helpers.assert_eq(h.input:on_reader_closed({}, h.producer, listener), false)
		helpers.assert_eq(h.input:on_reader_closed(h.ticket, {}, listener), false)
		helpers.assert_eq(h.input:on_reader_closed(h.ticket, h.producer, "no function"), false)
		helpers.assert_true(h.input:on_reader_closed(h.ticket, h.producer, function() error("listener defect") end))
		helpers.assert_true(h.input:on_reader_closed(h.ticket, h.producer, listener))
		finish(h)
		helpers.assert_eq({ seen, h.input:reader_closed(h.ticket, h.producer) }, { 0, false })
		h.state.ack_closes()
		helpers.assert_eq({ seen, h.input:reader_closed(h.ticket, h.producer) }, { 1, true })
		helpers.assert_eq({ h.input:reader_closed({}, h.producer), h.input:reader_closed(h.ticket, {}) }, { false, false })
		helpers.assert_true(h.input:on_reader_closed(h.ticket, h.producer, listener), "a late listener is answered at once")
		helpers.assert_eq(seen, 2)
	end)

	helpers.it("curl-archive-reader: cancelling inside a listener settles only after it returned", function()
		-- Only the poll timer answers its close at once: the listener is all that is left.
		local h = start({ native = { defer_close = true, hook = function(fake)
			local close = fake.close
			fake.close = function(handle, callback)
				if handle.kind ~= "timer" then return close(handle, callback) end
				handle.closing = true
				callback()
			end
		end } })
		local inside
		h.input:on_reader_closed(h.ticket, h.producer, function()
			h.operation:request_cancel()
			inside = h.operation:is_settled()
		end)
		finish(h)
		-- The reader answers last, so nothing else holds the request back.
		for _ = 1, 2 do
			for _, close in ipairs(h.state.closes) do
				if close.handle ~= h.state.handles[2] and not close.acknowledged then close.acknowledged = true; close.callback() end
			end
		end
		h.state.ack_closes()
		h.state.ack_closes()
		helpers.assert_eq({ inside, h.operation:is_settled(), #h.results }, { false, true, 0 })
	end)

	helpers.it("curl-archive-reader: a close answered at once is heard too", function()
		local h = start()
		local seen = 0
		h.input:on_reader_closed(h.ticket, h.producer, function() seen = seen + 1 end)
		finish(h)
		helpers.assert_eq({ seen, h.input:reader_closed(h.ticket, h.producer) }, { 1, true })
	end)
end)

helpers.describe("curl client: archive continuation and resume", function()
	helpers.it("curl-archive-reader: a continuation needs the exact finished result", function()
		local h = start({ native = { defer_close = true } })
		h.state.stdout("abc"); h.writes[1].ack(true); finish(h)
		h.state.ack_closes(); h.state.ack_closes()
		helpers.assert_true(h.operation:is_settled())
		local result = h.results[1]
		helpers.assert_eq(h.input:continuation_receipt(h.ticket, h.producer, result),
			{ result = result, reader_eof = true, physical_settled = true, cancelled = false, received_bytes = 3 })
		helpers.assert_nil(h.input:continuation_receipt({}, h.producer, result))
		helpers.assert_nil(h.input:continuation_receipt(h.ticket, {}, result))
		helpers.assert_nil(h.input:continuation_receipt(h.ticket, h.producer, { ok = true, status = 200, body = "" }), "an equal copy is not the result")
	end)

	helpers.it("curl-archive-reader: no continuation before the request is settled or its input ended", function()
		local h = start({ native = { defer_close = true } })
		finish(h)
		helpers.assert_nil(h.input:continuation_receipt(h.ticket, h.producer, h.notices[1]))
		local cut = start()
		cut.state.stdout("abcdefghijk"); cut.state.exit(0, 15)
		helpers.assert_true(cut.operation:is_settled())
		helpers.assert_nil(cut.input:continuation_receipt(cut.ticket, cut.producer, cut.results[1]))
	end)

	for shape in pairs(Ports.REFUSALS) do
		helpers.it("curl-archive-reader: a pause refused with " .. shape .. " writes nothing", function()
			-- The first stop belongs to stdin, once its config is written.
			local h = start({ native = { hook = Ports.refuse("read_stop", shape, 2) } })
			h.state.stdout("ab")
			helpers.assert_eq({ #h.writes, h.notices[1].error }, { 0, "archive output refused" })
		end)
		helpers.it("curl-archive-reader: a resume refused with " .. shape .. " gives the file up", function()
			local h = start({ native = { hook = Ports.refuse("read_start", shape, 3) } })
			h.state.stdout("ab"); h.writes[1].ack(true)
			helpers.assert_true(h.cancels > 0)
		end)
	end

	helpers.it("curl-archive-reader: it is live and may resume only while curl's output is open", function()
		local h = start()
		helpers.assert_true(h.input:live())
		helpers.assert_eq(h.input:resume(), false, "nothing was paused")
		helpers.assert_true(h.input:pause())
		helpers.assert_true(h.input:resume())
		helpers.assert_eq(h.input:resume(), false, "one pause allows one resume")
		h.state.stdout(nil)
		helpers.assert_eq({ h.input:live(), h.input:pause(), h.input:resume() }, { false, false, false })
	end)

	helpers.it("curl-archive-reader: a reader another owner closes is not resumed", function()
		local h = start()
		h.state.stdout("ab")
		h.state.handles[2].closing = true
		h.writes[1].ack(true)
		helpers.assert_eq(Ports.count(h.state, "read_start", h.state.handles[2]), 1)
		helpers.assert_true(h.cancels > 0)
	end)
end)

helpers.describe("curl client: permission of an archive transfer", function()
	helpers.it("curl-archive-permission: once refused it is not asked again", function()
		local answer, asked = true, 0
		local h = start({ options = { authorized = function() asked = asked + 1; return answer end } })
		helpers.assert_true(h.input:live())
		answer = false
		helpers.assert_eq(h.input:live(), false)
		answer = true
		local before = asked
		helpers.assert_eq({ h.input:live(), asked }, { false, before })
	end)

	helpers.it("curl-archive-permission: a question inside the question is refused, not asked", function()
		local asked, inside, h = 0, nil, nil
		h = start({ options = { authorized = function()
			asked = asked + 1
			if h then inside = h.input:live() end
			return true
		end } })
		local before = asked
		helpers.assert_true(h.input:live())
		helpers.assert_eq({ inside, asked }, { false, before + 1 })
	end)

	helpers.it("curl-archive-permission: a transfer cancelled while it is set up asks nothing more and starts nothing", function()
		for _, deferred in ipairs({ true, false }) do
			local asked, before, bound = 0, nil, nil
			local native = { defer_close = deferred, hook = function(fake)
				local arm = fake.timer_start
				fake.timer_start = function(...)
					local accepted = arm(...)
					if not before then before = asked; bound:request_cancel() end
					return accepted
				end
			end }
			local h = start({ native = native, bound = function(producer) bound = producer end,
				options = { authorized = function() asked = asked + 1; return true end } })
			helpers.assert_eq({ h.operation.started, #h.state.requests, #h.results, asked - before }, { false, 0, 0, 0 })
			h.state.ack_closes(); h.state.ack_closes()
			helpers.assert_true(h.operation:is_settled())
		end
	end)
end)
