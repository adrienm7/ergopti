--- tests/unit/core/network/engine/managed_http/test_resume.lua

--- ==============================================================================
--- MODULE: Managed Download Resumption Decisions
--- DESCRIPTION:
--- How one failed curl transfer is read for the shared retry policy, where the
--- next attempt starts, and what is done to the file before it. The policy is
--- the shipped rule over small numbers, and the files are real ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local Resume = require("core.network.engine.managed_http_resume")
local Retry = require("core.network.engine.download_retry")

local TOTAL = 100
local IDLE_MS = 4000

--- Admits a small policy.
--- @param refused table|nil The reasons no attempt can mend.
--- @return table policy
local function policy(refused)
	return assert(Retry.admit({ schema_version = 1, max_failures_without_progress = 4, max_attempts = 9,
		first_delay_ms = 1000, max_delay_ms = 8000, idle_timeout_ms = IDLE_MS, http_statuses = { 503 },
		refused_reasons = refused or { "file", "certificate", "integrity" } }))
end

--- Builds a resumption over an owned output that holds given bytes.
--- @param base number|nil The bytes the attempt started after.
--- @param bytes number|nil The bytes held now.
--- @param refused table|nil See policy().
--- @return table resume
--- @return table record Its download, to an owned output.
--- @return table seen { policies, targets, warnings, pauses }
local function owned(base, bytes, refused)
	local target = {}
	local seen = { policies = 0, targets = {}, warnings = {}, pauses = {} }
	local function held(value)
		return function(asked)
			seen.targets[#seen.targets + 1] = rawequal(asked, target)
			return value
		end
	end
	local resume = Resume.new({
		policy = function() seen.policies = seen.policies + 1; return policy(refused) end,
		output = { base = held(base), bytes = held(bytes) },
		warn = function(text) seen.warnings[#seen.warnings + 1] = text end,
		pause = function(delay_ms, callback)
			seen.pauses[#seen.pauses + 1] = { delay_ms = delay_ms, callback = callback }
			return seen.timer
		end,
	})
	return resume, { options = { max_download_bytes = TOTAL, output_target = target } }, seen
end

--- Runs a body over a private folder and removes it, whatever happens.
--- @param body function Called with a path of the folder.
local function with_file(body)
	local directory = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/resume-unit-XXXXXX"))
	local path = directory .. "/part"
	local ok, reason = pcall(body, path)
	os.remove(path); os.remove(path .. ".link")
	assert(uv.fs_rmdir(directory))
	if not ok then error(reason, 0) end
end

--- Writes a file.
--- @param path string
--- @param text string
local function write(path, text)
	local file = assert(io.open(path, "wb"))
	file:write(text); file:close()
end

--- Reads a file.
--- @param path string
--- @return string text
local function read(path)
	local file = assert(io.open(path, "rb"))
	local text = file:read("*a"); file:close()
	return text
end

--- A failed transfer as the curl adapter reports it.
--- @param status number|nil
--- @param curl_exit number|nil
--- @param stage any
--- @return table result
local function failure(status, curl_exit, stage)
	return { ok = false, status = status, failure_receipt = { curl_exit = curl_exit, stage = stage } }
end

helpers.describe("managed download resumption: where the next attempt starts", function()
	-- held: { before the attempt, now }; expected: { disposition, offset }, or false to give up.
	for _, case in ipairs({
		{ name = "a broken 200 continues at its bytes", held = { 0, 30 }, result = failure(200, 56), expected = { "resume", 30 } },
		{ name = "a broken 206 continues at its bytes", held = { 10, 30 }, result = failure(206, 18), expected = { "resume", 30 } },
		{ name = "299 is still an answer", held = { 10, 30 }, result = failure(299, 18), expected = { "resume", 30 } },
		{ name = "300 is not", held = { 10, 30 }, result = failure(300, 18), expected = false },
		{ name = "199 is not", held = { 10, 30 }, result = failure(199, 18), expected = false },
		{ name = "an answer without a byte starts again", held = { 0, 0 }, result = failure(200, 56), expected = { "restart", 0 } },
		{ name = "a file already full starts again", held = { 0, TOTAL }, result = failure(200, 56), expected = { "restart", 0 } },
		{ name = "a file one byte short continues", held = { 0, TOTAL - 1 }, result = failure(200, 56), expected = { "resume", TOTAL - 1 } },
		{ name = "a busy server's page is taken back", held = { 10, 30 }, result = failure(503, 22), expected = { "rewind", 10 } },
		{ name = "a busy server that wrote nothing", held = { 10, 10 }, result = failure(503, 22), expected = { "resume", 10 } },
		{ name = "a lasting refusal ends it", held = { 10, 30 }, result = failure(404, 22), expected = false },
		{ name = "a download never answered ends", held = { 0, 0 }, result = failure(0, 7), expected = false },
		{ name = "a missing status is no answer", held = { 0, 0 }, result = failure(nil, 7), expected = false },
		{ name = "416 asks for the whole file", held = { 10, 30 }, result = failure(416, 22), expected = { "restart", 0 } },
		{ name = "415 is a refusal", held = { 10, 30 }, result = failure(415, 22), expected = false },
		{ name = "417 is a refusal", held = { 10, 30 }, result = failure(417, 22), expected = false },
		{ name = "a refused range asks for the whole file", held = { 10, 30 }, result = failure(200, 33), expected = { "restart", 0 } },
		{ name = "a refused range before any status", held = { 10, 30 }, result = failure(0, 33), expected = { "restart", 0 } },
		{ name = "a refused range under 399", held = { 10, 30 }, result = failure(399, 33), expected = { "restart", 0 } },
		{ name = "a refused range under 400 is the server's refusal", held = { 10, 30 }, result = failure(400, 33), expected = false },
		{ name = "a busy server decides over a refused range", held = { 10, 30 }, result = failure(503, 33), expected = { "rewind", 10 } },
		{ name = "exit 32 is not a refused range", held = { 10, 30 }, result = failure(200, 32), expected = { "resume", 30 } },
		{ name = "exit 34 is not a refused range", held = { 10, 30 }, result = failure(200, 34), expected = { "resume", 30 } },
		{ name = "a transfer without a receipt", held = { 10, 30 }, result = { ok = false, status = 200 }, expected = false },
		{ name = "a receipt that is not a table", held = { 10, 30 }, result = { ok = false, status = 200, failure_receipt = 7 }, expected = false },
		{ name = "a receipt without curl's exit", held = { 10, 30 }, result = failure(200, nil, "curl"), expected = false },
	}) do
		helpers.it(case.name, function()
			local resume, record, seen = owned(case.held[1], case.held[2])
			local answer = resume:answer(record, case.result)
			helpers.assert_eq(answer and { answer.disposition, answer.offset } or false, case.expected)
			helpers.assert_eq(seen.targets, { true, true }, "the held bytes are those of the download's own output")
			helpers.assert_nil(record.retry_state, "asking changes nothing")
			helpers.assert_nil(record.resume_from, "asking changes nothing")
		end)
	end

	helpers.it("names what no attempt can mend by curl's exit or the stage that failed", function()
		local reasons = {}
		for _, code in ipairs({ 51, 58, 59, 60, 66, 77, 82, 83, 90, 91 }) do reasons[code] = "certificate" end
		reasons[23], reasons[63] = "file", "integrity"
		for _, refused in ipairs({ "file", "certificate", "integrity" }) do
			for code = 1, 99 do
				local resume, record = owned(0, 30, { refused })
				local granted = resume:answer(record, failure(200, code)) ~= nil
				helpers.assert_eq(granted, reasons[code] ~= refused, "exit " .. code .. " against " .. refused)
			end
			for stage, reason in pairs({ file_open = "file", file_write = "file", profile_file_ = "", curl = "", file = "" }) do
				local resume, record = owned(0, 30, { refused })
				helpers.assert_eq(resume:answer(record, failure(200, 56, stage)) ~= nil, reason ~= refused,
					"stage " .. stage .. " against " .. refused)
			end
			local resume, record = owned(0, 30, { refused })
			helpers.assert_eq(resume:answer(record, failure(200, 56, 7)) ~= nil, true, "a stage that is no text says nothing")
			helpers.assert_eq(resume:answer(record, failure(200, nil)) ~= nil, refused ~= "file", "no exit against " .. refused)
		end
	end)
end)

helpers.describe("managed download resumption: when it asks the policy", function()
	helpers.it("asks for nothing when the transfer is not a failed file of a known size", function()
		local broken = failure(200, 56)
		local target = {}
		for index, case in ipairs({
			{ options = { max_download_bytes = TOTAL }, result = broken },
			{ options = { output_target = target }, result = broken },
			{ options = { max_download_bytes = "100", output_target = target }, result = broken },
			{ options = { max_download_bytes = TOTAL, output_path = 3 }, result = broken },
			{ options = { max_download_bytes = TOTAL, output_target = target }, result = 7 },
			{ options = { max_download_bytes = TOTAL, output_target = target }, result = { ok = true, status = 200, failure_receipt = { curl_exit = 56 } } },
			{ options = { max_download_bytes = TOTAL, output_target = target }, result = { status = 200, failure_receipt = { curl_exit = 56 } } },
		}) do
			local resume = owned(0, 30)
			local ok, answer = pcall(resume.answer, resume, { options = case.options }, case.result)
			helpers.assert_eq({ ok, answer == nil }, { true, true }, "case " .. index)
		end
	end)

	helpers.it("gives up when the output cannot say what it holds", function()
		for _, held in ipairs({ { nil, 30 }, { 10, nil }, { false, 30 }, { 10, false } }) do
			local resume, record, seen = owned(held[1], held[2])
			helpers.assert_nil(resume:answer(record, failure(200, 56)))
			helpers.assert_eq(seen.policies, 0, "no policy is asked over unknown bytes")
		end
	end)

	helpers.it("carries the granted record from one failure to the next", function()
		local resume, record, seen = owned(10, 30)
		local delays = {}
		for attempt = 1, 4 do
			-- A transfer cut before any answer reports no status.
			local answer = resume:answer(record, failure(attempt == 1 and 200 or nil, 56))
			if answer then
				delays[attempt] = answer.delay_ms
				helpers.assert_eq(answer.successor.attempts, attempt)
				record.retry_state = answer.successor
			else delays[attempt] = false end
		end
		-- Only the first attempt was answered; a lost network is waited for after it.
		helpers.assert_eq(delays, { 1000, 2000, 4000, false })
		helpers.assert_eq(resume:answer(record, failure(200, 56)) == nil, true)
		record.retry_state = nil
		helpers.assert_eq(resume:answer(record, failure(200, 56)).delay_ms, 1000)
		helpers.assert_eq(seen.policies, 1, "the shipped policy is read once, for every download")
	end)
end)

helpers.describe("managed download resumption: a file curl writes itself", function()
	--- Asks about a broken 200 of the file at a path.
	--- @param path string
	--- @param resumed number|nil The bytes the attempt started after.
	--- @param result table|nil
	--- @return table|nil answer
	--- @return table record
	--- @return table resume
	local function ask(path, resumed, result)
		local resume = owned(0, 0)
		local record = { resume_from = resumed, options = { max_download_bytes = TOTAL, output_path = path } }
		return resume:answer(record, result or failure(200, 56)), record, resume
	end

	helpers.it("continues at the size of a plain file, and starts again over anything else", function()
		with_file(function(path)
			helpers.assert_eq(ask(path).disposition, "restart", "no file yet")
			write(path, "0123456789")
			local answer = ask(path)
			helpers.assert_eq({ answer.disposition, answer.offset }, { "resume", 10 })
			assert(uv.fs_symlink(path, path .. ".link"))
			answer = ask(path .. ".link")
			helpers.assert_eq({ answer.disposition, answer.offset }, { "restart", 0 }, "a link is not the file")
		end)
	end)

	helpers.it("counts from the bytes the attempt started after, zero for the first", function()
		with_file(function(path)
			write(path, "0123456789")
			local busy = failure(503, 22)
			local answer = ask(path, 4, busy)
			helpers.assert_eq({ answer.disposition, answer.offset }, { "rewind", 4 })
			answer = ask(path, nil, busy)
			helpers.assert_eq({ answer.disposition, answer.offset }, { "restart", 0 })
		end)
	end)

	helpers.it("cuts the file back only for a rewind, and starts the next attempt at its offset", function()
		with_file(function(path)
			for _, case in ipairs({
				{ "rewind", 4, "0123" }, { "resume", 10, "0123456789" }, { "restart", 0, "0123456789" },
			}) do
				write(path, "0123456789")
				local _, record, resume = ask(path)
				helpers.assert_eq(resume:place(record, { disposition = case[1], offset = case[2] }), true)
				helpers.assert_eq({ record.resume_from, read(path) }, { case[2], case[3] }, case[1])
			end
		end)
	end)

	helpers.it("refuses a rewind the file system does not confirm, and leaves no descriptor open", function()
		with_file(function(path)
			local _, record, resume = ask(path)
			local rewind = { disposition = "rewind", offset = 4 }
			helpers.assert_eq(resume:place(record, rewind), false, "no file to cut")
			helpers.assert_nil(record.resume_from)
			for _, refused in ipairs({ "fs_ftruncate", "fs_close" }) do
				write(path, "0123456789")
				local native, close = uv[refused], uv.fs_close
				local closed = {}
				uv.fs_close = function(descriptor)
					closed[#closed + 1] = close(descriptor)
					if refused == "fs_close" then return nil, "EIO" end
					return closed[#closed]
				end
				if refused == "fs_ftruncate" then uv.fs_ftruncate = function() return nil, "EIO" end end
				local ok, placed = pcall(resume.place, resume, record, rewind)
				uv.fs_close = close
				uv[refused] = native
				helpers.assert_eq({ ok, placed }, { true, false }, refused)
				helpers.assert_eq(closed, { true }, "the descriptor is closed once")
				helpers.assert_nil(record.resume_from, "an unplaced file starts no attempt")
			end
		end)
	end)
end)

helpers.describe("managed download resumption: the attempt it prepares", function()
	helpers.it("bounds the silence of a file's stream and no other", function()
		local resume, record, seen = owned(0, 0)
		local page = {}
		resume:bound({ options = {} }, page)
		helpers.assert_eq({ page, seen.policies }, { {}, 0 }, "a page keeps its own bound")
		local file = {}
		resume:bound(record, file)
		helpers.assert_eq(file, { receive_idle_timeout_ms = IDLE_MS })
		local chosen = { receive_idle_timeout_ms = 7 }
		resume:bound(record, chosen)
		helpers.assert_eq(chosen, { receive_idle_timeout_ms = 7 }, "the caller's own bound stays")
	end)

	helpers.it("hands curl the offset of a file it writes itself", function()
		local resume = owned(0, 0)
		local record = { resume_from = 40, options = {} }
		local path, output = { output_path = "/file" }, {}
		resume:bound(record, path); resume:bound(record, output)
		helpers.assert_eq({ path.resume_from, output.resume_from or false }, { 40, false })
		local first = { output_path = "/file", resume_from = 12 }
		resume:bound({ options = {} }, first)
		helpers.assert_eq(first.resume_from, 12, "a first attempt keeps what its caller asked")
	end)

	helpers.it("waits as granted, and hands the wait over as a child of the download", function()
		local resume, record, seen = owned(0, 0)
		local received = {}
		local function native(name, answer)
			return function(self, argument)
				received[#received + 1] = { name, rawequal(self, seen.timer), argument or false }
				return answer
			end
		end
		seen.timer = { started = "as the timer says", is_settled = native("is_settled", "settled"),
			on_settled = native("on_settled", "observed"), cancel = native("cancel", "cancelled") }
		local successor = { attempts = 2, best = 61 }
		local function resumed() end
		local child = resume:wait(record, { delay_ms = 4999, offset = 57, successor = successor }, resumed)
		helpers.assert_true(rawequal(record.retry_state, successor), "the next failure is judged after this one")
		helpers.assert_eq({ #seen.pauses, seen.pauses[1].delay_ms }, { 1, 4999 })
		helpers.assert_true(rawequal(seen.pauses[1].callback, resumed))
		helpers.assert_eq(child.started, "as the timer says")
		helpers.assert_eq({ child:is_settled(), child:on_settled("listener"), child:request_cancel() }, { "settled", "observed", "cancelled" })
		helpers.assert_eq(received, { { "is_settled", true, false }, { "on_settled", true, "listener" }, { "cancel", true, false } })
		local told = {}
		for number in seen.warnings[1]:gmatch("%d+") do told[#told + 1] = tonumber(number) end
		helpers.assert_eq(told, { 61, TOTAL, 3, 4, 57 }, "bytes held, size, next attempt, whole seconds, start")
		resume:wait(record, { delay_ms = 5000, offset = 57, successor = successor }, resumed)
		helpers.assert_eq(#seen.warnings, 2)
		helpers.assert_true(seen.warnings[2]:find("%f[%d]5 s") ~= nil, "a whole number of seconds is told whole")
	end)

	helpers.it("tells one success for a file continued by a partial answer", function()
		local resume = owned(0, 0)
		for index, case in ipairs({
			{ state = {}, ok = true, status = 206, expected = 200 },
			{ state = {}, ok = true, status = 205, expected = 205 },
			{ state = {}, ok = true, status = 207, expected = 207 },
			{ state = {}, ok = false, status = 206, expected = 206 },
			{ state = nil, ok = true, status = 206, expected = 206 },
		}) do
			local result = { ok = case.ok, status = case.status }
			resume:complete({ retry_state = case.state }, result)
			helpers.assert_eq(result, { ok = case.ok, status = case.expected }, "case " .. index)
		end
	end)
end)

return helpers
