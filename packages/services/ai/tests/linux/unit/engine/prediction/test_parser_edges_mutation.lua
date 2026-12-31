--- tests/unit/ai/engine/prediction/test_parser_edges_mutation.lua

--- ==============================================================================
--- MODULE: Prediction Parser Edges
--- DESCRIPTION:
--- Pins the logs the parser leaves, the deletion limit, the resource limits read
--- from the shared policy, what the streaming thinking filter keeps in memory,
--- and a few corrections made of spacing only.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("tests.support.ai.engine.parser_report")

local PARSER, DIFF = "ai.engine.api.parser_core", "ai.engine.api.parser_diff"
local LOGGER = "core.logger.engine.shim"
local TABLES = "ai.engine.tables_data"

local Parser, outcome = Report.new()

--- Loads a parser that records every log line with its level and module name.
--- @return table parser
--- @return table lines "level module: message" strings.
local function logging_parser()
	local lines = {}
	local recorder = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		recorder[level] = function(module, format, ...)
			lines[#lines + 1] = level .. " " .. module .. ": " .. format:format(...)
		end
	end
	local cached, cached_diff = package.loaded[PARSER], package.loaded[DIFF]
	package.loaded[DIFF] = nil
	local parser = helpers.load_module_with_dependency(PARSER, LOGGER, recorder)
	package.loaded[PARSER], package.loaded[DIFF] = cached, cached_diff
	return parser, lines
end

--- @return string to_type What the reply types after the given text.
local function parser_typed(typed, block)
	return Parser.process_prediction(typed, typed, block, nil).to_type
end





-- =================================
-- =================================
-- ======= 1/ What Is Logged =======
-- =================================
-- =================================

helpers.describe("parser logs", function()
	helpers.it("traces the parse and its raw-text success under its own name", function()
		local parser, lines = logging_parser()
		helpers.assert_eq(parser.process_prediction("a", "a", "b", nil).to_type, " b")
		helpers.assert_eq(lines, {
			"debug " .. PARSER .. ": Parsing model output block…",
			"info " .. PARSER .. ": Fallback text parsed successfully.",
		})
	end)

	helpers.it("traces a small deletion with no visible correction", function()
		local parser, lines = logging_parser()
		local result = parser.process_prediction("go on on", "go on on", Report.reply("go on", "x"), nil)
		helpers.assert_eq(result.deletes, 6)
		helpers.assert_eq(lines[#lines], "debug " .. PARSER .. ": Minor alignment shift (6 del, 5 append) — allowed.")
	end)
end)





-- ===============================================
-- ===============================================
-- ======= 2/ Corrections And Their Limits =======
-- ===============================================
-- ===============================================

helpers.describe("parser correction edges", function()
	local NBSP = Report.NBSP

	helpers.it("curls an apostrophe that only appears once the reply is decoded", function()
		helpers.assert_eq(parser_typed("a", "c&#39;est"), " c’est")
		helpers.assert_eq(parser_typed("a", Report.reply("a", "c&#39;est")), " c’est")
	end)

	helpers.it("erases twenty characters for a short correction, and not one more", function()
		helpers.assert_eq(Parser.process_prediction("go " .. ("a"):rep(20), "go " .. ("a"):rep(20),
			Report.reply("go a", "z"), nil).deletes, 20)
		local typed = "go " .. ("a"):rep(21)
		helpers.assert_eq(outcome(typed, Report.reply("go a", "z")),
			"refused | warning: Safety trip: Blocked deletion of 21 chars.")
	end)

	helpers.it("retypes only what differs of a doubled space", function()
		helpers.assert_eq(outcome("say a  b", Report.reply("say a b", "c")),
			"delete 2, type [b c], new [ c], corrected=true, regular=false, rewrite=false, chunks {insert: |equal:b}")
	end)

	helpers.it("shows the whole spacing put in place of a no-break space", function()
		helpers.assert_eq(outcome("say a" .. NBSP .. " b", Report.reply("say a  b", "c")),
			"delete 3, type [  b c], new [ c], corrected=true, regular=false, rewrite=false, chunks {equal:a|insert:  |equal:b}")
	end)
end)





-- =======================================
-- =======================================
-- ======= 3/ Shared Resource Cap ========
-- =======================================
-- =======================================

helpers.describe("parser resource policy", function()
	--- Runs a body with a parser whose shared policy allows a small grid.
	local function with_grid(cells, body)
		local saved = package.loaded[TABLES]
		package.loaded[TABLES] = {
			parser_limits = function() return { max_operand_bytes = 64, max_grid_cells = cells, max_repeated_words = 8 } end,
		}
		local parser = logging_parser()
		local ok, err = pcall(body, parser)
		package.loaded[TABLES] = saved
		if not ok then error(err, 0) end
	end

	helpers.it("bounds each model text by the grid on its own", function()
		with_grid(16, function(parser)
			local result = parser.process_prediction("abc", "abc", Report.reply("abc", "de"), nil)
			helpers.assert_eq(result.to_type, " de")
		end)
	end)
end)





-- ================================================
-- ================================================
-- ======= 4/ Memory Of The Thinking Filter =======
-- ================================================
-- ================================================

helpers.describe("parser thinking filter memory", function()
	helpers.it("keeps nothing of the thoughts it drops but a partial closing tag", function()
		local filter = Parser.new_thinking_filter()
		helpers.assert_eq(filter:feed("<think>abc"), "")
		helpers.assert_eq(filter._pending, "")
		helpers.assert_eq(filter:feed("def</th"), "")
		helpers.assert_eq(filter._pending, "</th")
		helpers.assert_eq(filter:feed("ink>x"), "x")
		helpers.assert_eq(filter._pending, "")
	end)
end)
