--- tests/unit/dictionary/test_word_downloads_fetch.lua

--- ==============================================================================
--- MODULE: Word Downloads (Linux) — The End Of A Download
--- DESCRIPTION:
--- Every download handed to the word files is answered once, whatever the
--- transfer does: one left without an answer kept every other language waiting
--- until the next start.
--- ==============================================================================

local helpers = require("tests.helpers")
local Recorder = require("tests.lua.dictionary.recorder")

local DOWNLOADS = "dictionary.engine.word_downloads"
local HTTP = "core.network.adapters.http_client"
local WORD_FILES = "dictionary.engine.word_files"

--- A transfer whose end is told to its listener, or refused as `answers` says.
local function transfer(answers)
	local operation = { canceled = 0 }
	function operation:is_settled() return answers.settled == true end
	function operation:settled_result() return answers.result end
	function operation:on_settled(listener) operation.listener = listener; return answers.follow() end
	function operation:cancel() operation.canceled = operation.canceled + 1; return true end
	return operation
end

--- What the word files are answered for one download over that transfer.
local function fetched(operation)
	local told, fetch = {}, nil
	Recorder.with_modules({ [DOWNLOADS] = false, [WORD_FILES] = { new = function(deps) fetch = deps.fetch; return {} end },
		[HTTP] = { download = function() return true, operation end } }, function()
		require(DOWNLOADS).files({ languages = {} }, nil, function() end, function() end)
		fetch("https://example.org/words-fr.gz", "/data/words-fr.gz", 10, function(...) told[#told + 1] = { ... } end)
	end)
	return told
end

helpers.describe("word downloads: the end of a download", function()
	helpers.it("answers a failure, and stops the transfer, when its end cannot be followed", function()
		for _, follow in ipairs({ function() return false end, function() error("boom") end }) do
			local operation = transfer({ follow = follow })
			helpers.assert_eq(fetched(operation), { { false, "its end could not be followed" } })
			helpers.assert_eq(operation.canceled, 1)
		end
	end)

	helpers.it("answers once, when the transfer settles", function()
		local answers = { follow = function() return true end, result = { ok = true, status = 200 } }
		local operation = transfer(answers)
		local told = fetched(operation)
		helpers.assert_eq(told, {})
		answers.settled = true
		operation.listener()
		operation.listener()
		helpers.assert_eq({ told, operation.canceled }, { { { true } }, 0 })
	end)
end)
