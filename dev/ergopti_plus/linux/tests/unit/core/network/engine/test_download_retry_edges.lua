--- tests/unit/core/network/engine/test_download_retry_edges.lua

--- ==============================================================================
--- MODULE: Download Retry Policy Boundaries
--- DESCRIPTION:
--- Hand-computed answers of the shared retry policy at its limits: each field a
--- damaged policy file can break, the doubling delays and their cap, the resume
--- offset, and what one failure leaves in the record for the next.
--- ==============================================================================

local helpers = require("tests.helpers")
local Retry = require("core.network.engine.download_retry")

--- A small policy whose delays are easy to compute by hand: 10, 20, 40, 70, 70.
--- @param changes table|nil Fields to replace; the string "absent" removes one.
--- @return table
local function data(changes)
	local value = { schema_version = 1, max_failures_without_progress = 6, max_attempts = 9, first_delay_ms = 10,
		max_delay_ms = 70, idle_timeout_ms = 1000, http_statuses = { 503 }, refused_reasons = { "file" } }
	for key, change in pairs(changes or {}) do
		if change == "absent" then value[key] = nil else value[key] = change end
	end
	return value
end

--- @param changes table|nil
--- @param total number|nil
--- @return table state
local function start(changes, total)
	return Retry.new(assert(Retry.admit(data(changes))), total or 100)
end

helpers.describe("download retry: admission of the policy file", function()
	helpers.it("indexes the values the file declares", function()
		helpers.assert_eq(Retry.admit(data()), { max_failures = 6, max_attempts = 9, first_delay_ms = 10,
			max_delay_ms = 70, idle_timeout_ms = 1000, statuses = { [503] = true }, reasons = { file = true } })
	end)

	helpers.it("admits the least value of each count and nothing below it", function()
		for _, key in ipairs({ "max_failures_without_progress", "max_attempts", "first_delay_ms" }) do
			helpers.assert_not_nil(Retry.admit(data({ [key] = 1 })), key)
			for _, wrong in ipairs({ 0, 1.5, "3", "absent" }) do
				helpers.assert_nil(Retry.admit(data({ [key] = wrong })), key .. "=" .. tostring(wrong))
			end
		end
		helpers.assert_not_nil(Retry.admit(data({ max_delay_ms = 10 })))
		helpers.assert_nil(Retry.admit(data({ max_delay_ms = 9 })))
		helpers.assert_nil(Retry.admit(data({ idle_timeout_ms = 999 })))
	end)

	helpers.it("refuses another schema and lists that are not lists", function()
		for _, change in ipairs({ { schema_version = 2 }, { schema_version = "absent" }, { http_statuses = "absent" },
			{ http_statuses = 503 }, { refused_reasons = "absent" }, { refused_reasons = 1 } }) do
			helpers.assert_nil(Retry.admit(data(change)))
		end
		helpers.assert_nil(Retry.admit("policy"))
	end)
end)

helpers.describe("download retry: delays", function()
	helpers.it("doubles from the first delay up to the cap", function()
		local state, answer = start(), nil
		for index, delay in ipairs({ 10, 20, 40, 70, 70 }) do
			answer, state = Retry.next(state, { received = 0, answered = true })
			helpers.assert_eq(answer, { delay_ms = delay, offset = 0 }, "failure " .. index)
			helpers.assert_eq(state.attempts, index)
			helpers.assert_eq(state.failures, index)
		end
		answer = Retry.next(state, { received = 0, answered = true })
		helpers.assert_nil(answer, "the sixth failure without progress gives up")
	end)

	helpers.it("starts from an empty record, where one byte is already progress", function()
		local policy = assert(Retry.admit(data()))
		helpers.assert_eq(Retry.new(policy, 100), { policy = policy, total = 100, attempts = 0, failures = 0, best = 0,
			answered = false, ranges = true })
		local _, state = Retry.next(Retry.new(policy, 100), { received = 0, answered = true })
		_, state = Retry.next(state, { received = 1, answered = true })
		helpers.assert_eq({ state.failures, state.best }, { 1, 1 })
	end)

	helpers.it("starts the delays again only when more bytes than ever arrived", function()
		local state = start()
		local _
		_, state = Retry.next(state, { received = 30, answered = true })
		_, state = Retry.next(state, { received = 30, answered = true })
		helpers.assert_eq(state.failures, 2, "the same bytes are no progress")
		_, state = Retry.next(state, { received = 20, answered = true })
		helpers.assert_eq({ state.failures, state.best }, { 3, 30 }, "fewer bytes do not lower the best")
		local answer
		answer, state = Retry.next(state, { received = 31, answered = true })
		helpers.assert_eq({ state.failures, state.best, answer.delay_ms }, { 1, 31, 10 })
	end)
end)

helpers.describe("download retry: where the next attempt starts", function()
	helpers.it("resumes at the received bytes, and from zero when the file is already whole", function()
		for _, case in ipairs({ { 99, 99 }, { 100, 0 }, { 101, 0 } }) do
			local answer = Retry.next(start(), { received = case[1], answered = true })
			helpers.assert_eq(answer.offset, case[2], "received " .. case[1])
		end
	end)

	helpers.it("never resumes again once a server refused ranges", function()
		local answer, state = Retry.next(start(), { received = 10, answered = true, ranges = false })
		helpers.assert_eq(answer.offset, 0)
		answer = Retry.next(state, { received = 20, answered = true, ranges = true })
		helpers.assert_eq(answer.offset, 0)
	end)
end)

helpers.describe("download retry: failures worth another attempt", function()
	helpers.it("gives up at once without an answer, and waits once one was seen", function()
		local answer, state = Retry.next(start(), { received = 0 })
		helpers.assert_nil(answer)
		helpers.assert_eq(state.answered, false)
		helpers.assert_eq(state.attempts, 1, "the refused attempt is recorded")
		answer, state = Retry.next(start(), { received = 0, answered = true })
		helpers.assert_not_nil(answer)
		helpers.assert_not_nil((Retry.next(state, { received = 0, answered = false })))
	end)

	helpers.it("retries only a listed HTTP status, and reads status zero as none", function()
		helpers.assert_not_nil((Retry.next(start(), { received = 0, status = 503 })))
		helpers.assert_nil((Retry.next(start(), { received = 0, status = 404, answered = true })))
		helpers.assert_nil((Retry.next(start(), { received = 0, status = 1, answered = true })))
		helpers.assert_not_nil((Retry.next(start(), { received = 0, status = 0, answered = true })))
	end)

	helpers.it("never retries a refused reason, and retries another one", function()
		helpers.assert_nil((Retry.next(start(), { received = 5, answered = true, reason = "file" })))
		helpers.assert_not_nil((Retry.next(start(), { received = 5, answered = true, reason = "reset" })))
	end)

	helpers.it("stops at the attempt bound even while bytes arrive", function()
		local answer, state = Retry.next(start({ max_attempts = 2 }), { received = 1, answered = true })
		helpers.assert_not_nil(answer)
		helpers.assert_nil((Retry.next(state, { received = 2, answered = true })))
	end)
end)
