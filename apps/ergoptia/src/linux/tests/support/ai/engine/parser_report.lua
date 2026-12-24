--- tests/support/ai/engine/parser_report.lua

--- ==============================================================================
--- MODULE: Prediction Parser Report (Test Support)
--- DESCRIPTION:
--- Runs a private instance of the real prediction parser and reports every field
--- of its answer on one line, or its refusal with the reasons it logged, so a
--- test compares the whole outcome at once. The shared parser instance and the
--- shared logger stay in the package cache for the other tests.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local PARSER = "ai.engine.api.parser_core"
local DIFF = "ai.engine.api.parser_diff"
local LOGGER = "core.logger.engine.shim"

M.NBSP  = "\194\160"
M.NNBSP = "\226\128\175"





-- ==================================
-- ==================================
-- ======= 1/ Text Of A Reply =======
-- ==================================
-- ==================================

--- Spells the invisible spaces of a text.
--- @param text string
--- @return string
function M.visible(text)
	return (text:gsub(M.NBSP, "<nbsp>"):gsub(M.NNBSP, "<nnbsp>"):gsub("\n", "<lf>"))
end

--- Builds a tagged reply.
--- @param corrected string Corrected end of the text.
--- @param next_words string Continuation.
--- @return string block
function M.reply(corrected, next_words)
	return "TAIL_CORRECTED: " .. corrected .. "\nNEXT_WORDS: " .. next_words
end





-- ====================================
-- ====================================
-- ======= 2/ Parser And Report =======
-- ====================================
-- ====================================

--- Loads a parser that reports its warnings and errors to a list.
--- @param refusals table Receives "level: message" strings.
--- @return table parser
function M.load_parser(refusals)
	local recorder = helpers.make_logger_stub()
	recorder.warn  = function(_, format, ...) refusals[#refusals + 1] = "warning: " .. format:format(...) end
	recorder.error = function(_, format, ...) refusals[#refusals + 1] = "error: " .. format:format(...) end
	-- The alignment module is loaded with the parser, so both bind the libraries
	-- a test substituted.
	local cached, cached_diff = package.loaded[PARSER], package.loaded[DIFF]
	package.loaded[DIFF] = nil
	local parser = helpers.load_module_with_dependency(PARSER, LOGGER, recorder)
	package.loaded[PARSER], package.loaded[DIFF] = cached, cached_diff
	return parser
end

--- Describes one answer of the parser.
--- @param result table
--- @return string report
local function describe_answer(result)
	local chunks = {}
	for index, chunk in ipairs(result.chunks) do
		chunks[index] = chunk.type .. ":" .. M.visible(chunk.text)
	end
	return ("delete %s, type [%s], new [%s], corrected=%s, regular=%s, rewrite=%s, chunks {%s}"):format(
		tostring(result.deletes), M.visible(result.to_type), M.visible(result.nw), tostring(result.has_corrections),
		tostring(result.disable_bold), tostring(result.rewrite), table.concat(chunks, "|"))
end

--- Creates a parser with its report.
--- @return table parser
--- @return function outcome outcome(full, block, opts, tail) -> string; the
---        whole text is the tail by default.
function M.new()
	local refusals = {}
	local parser = M.load_parser(refusals)
	local function outcome(full, block, opts, tail)
		for index = #refusals, 1, -1 do refusals[index] = nil end
		local result = parser.process_prediction(full, tail or full, block, opts)
		if result == nil then return table.concat({ "refused", unpack(refusals) }, " | ") end
		return describe_answer(result)
	end
	return parser, outcome
end

--- Declares one test per { name, full, block, expected, opts, tail } row.
--- @param outcome function From M.new().
--- @param rows table
function M.each_outcome(outcome, rows)
	for _, row in ipairs(rows) do
		helpers.it(row[1], function()
			helpers.assert_eq(outcome(row[2], row[3], row[5], row[6]), row[4])
		end)
	end
end

return M
