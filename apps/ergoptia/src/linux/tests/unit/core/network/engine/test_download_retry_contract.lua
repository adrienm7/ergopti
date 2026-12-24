--- tests/unit/core/network/engine/test_download_retry_contract.lua

--- ==============================================================================
--- MODULE: Download Retry Contract
--- DESCRIPTION:
--- Runs the download retry policy over the shared vector corpus its PowerShell
--- and Python twins answer too.
--- ==============================================================================

local helpers = require("tests.helpers")
local Paths = require("core.fs.engine.paths")
local Json = require("core.text.engine.json")
local Retry = require("core.network.engine.download_retry")

local function read(relative)
	local file = assert(io.open(assert(Paths.shared(relative)), "rb"))
	local bytes = file:read("*a")
	assert(file:close())
	return bytes
end

local vectors = Json.decode(assert(read("tests/corpus/network/download_retry_vectors.json")))
local policy = assert(Retry.admit(Json.decode(assert(read("core/network/data/download_retry.json")))),
	"the shipped policy is admitted")

helpers.describe("shared_download_retry: a download that stopped half way", function()
	for _, case in ipairs(vectors.cases) do
		helpers.it("(download-resume) " .. case.name, function()
			local state = Retry.new(policy, vectors.total)
			for index, failure in ipairs(case.failures) do
				local answer
				answer, state = Retry.next(state, failure)
				local expected = case.answers[index]
				if type(expected) ~= "table" then
					helpers.assert_nil(answer, "failure " .. index .. " gives up")
				else
					helpers.assert_eq(answer, { delay_ms = expected.delay_ms, offset = expected.offset }, "failure " .. index)
				end
			end
		end)
	end

	helpers.it("(download-resume) gives up after the bounded number of attempts, whatever arrived", function()
		local state, answer = Retry.new(policy, 1000), nil
		for attempt = 1, policy.max_attempts do
			answer, state = Retry.next(state, { received = attempt, answered = true })
			helpers.assert_eq(answer ~= nil, attempt < policy.max_attempts, "attempt " .. attempt)
		end
	end)

	helpers.it("(download-resume) refuses a damaged policy file", function()
		helpers.assert_nil(Retry.admit(nil))
		helpers.assert_nil(Retry.admit({ schema_version = 1 }))
	end)
end)
