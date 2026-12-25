--- _shared/tests/lua/layouts/manager/layout_utils_contract.lua

--- ==============================================================================
--- MODULE: Keymap Utilities Contract
--- DESCRIPTION:
--- What layouts/engine/utils.lua promises its callers: the action tokens of a
--- hotstring output, the text those tokens show, and how an accepted prediction
--- joins what the user already typed without doubling or swallowing a character.
---
--- FEATURES & RATIONALE:
--- 1. A prediction case states the whole answer (deletions and text): a wrong
---    deletion count with the right text still damages the user's sentence.
--- 2. The module is loaded with a logger that records its levels, so a refusal
---    that logs nothing and a trace left open are both seen.
--- ==============================================================================

local M = {}

local ZWSP  = "\226\128\139"
local NBSP  = "\194\160"
local NNBSP = "\226\128\175"
local CURLY = "\226\128\153"

local MODULE = "layouts.engine.utils"
local LOGGER = "core.logger.engine.shim"

-- Forty letters and digits, none repeated: only the whole run can overlap.
local FORTY = "abcdefghijklmnopqrstuvwxyz0123456789;:!?"

--- Runs a callback on a fresh copy of the module and restores the loaded one.
--- @param callback function callback(utils, levels): levels lists the log calls' levels in order.
local function with_utils(callback)
	local previous, previous_logger = package.loaded[MODULE], package.loaded[LOGGER]
	local levels, logger = {}, {}
	for _, level in ipairs({ "debug", "trace", "done", "info", "start", "success", "warn", "error" }) do
		logger[level] = function(source)
			assert(type(source) == "string" and source ~= "", "a log line names its module")
			levels[#levels + 1] = level
		end
	end
	package.loaded[MODULE], package.loaded[LOGGER] = nil, logger
	local ok, err = pcall(function() callback(require(MODULE), levels) end)
	package.loaded[MODULE], package.loaded[LOGGER] = previous, previous_logger
	if not ok then error(err, 0) end
end

--- Registers the replacement tokens and the text they show.
--- @param helpers table The driver's test helpers.
--- @param vocabulary table The decoded send_keys.json.
local function register_tokens(helpers, vocabulary)
	local cases = {
		{ name = "an empty output", repl = "", reads = 0, tokens = {} },
		{ name = "plain text", repl = "déjà vu", reads = 0, tokens = { { kind = "text", value = "déjà vu" } } },
		{ name = "a counted key between two texts", repl = "a{Tab 2}b", reads = 1, tokens = {
			{ kind = "text", value = "a" }, { kind = "key", value = "tab" }, { kind = "key", value = "tab" },
			{ kind = "text", value = "b" } } },
		{ name = "a line break", repl = "a\n", reads = 1,
			tokens = { { kind = "text", value = "a" }, { kind = "key", value = "return" } } },
	}
	helpers.describe("replacement tokens (shared contract)", function()
		for _, case in ipairs(cases) do
			helpers.it("turns " .. case.name .. " into the tokens the emitter plays", function()
				with_utils(function(utils)
					local reads = 0
					local tokens = utils.tokens_from_repl(case.repl, function() reads = reads + 1; return vocabulary end)
					helpers.assert_eq(tokens, case.tokens)
					helpers.assert_eq(reads, case.reads, "the vocabulary is read only for an output that may hold a key")
				end)
			end)
		end

		helpers.it("refuses an output that is not text, as an error", function()
			with_utils(function(utils, levels)
				helpers.assert_eq(utils.tokens_from_repl(12, function() error("no vocabulary is needed") end), {})
				helpers.assert_eq(levels, { "error" })
			end)
		end)

		helpers.it("shows the text tokens alone, in order", function()
			with_utils(function(utils)
				helpers.assert_eq(utils.plain_text({
					{ kind = "text", value = "a" }, { kind = "key", value = "return" }, "stray",
					{ kind = "text", value = 5 }, { kind = "text", value = "b" },
				}), "ab")
				helpers.assert_eq(utils.plain_text({}), "")
				helpers.assert_eq(utils.plain_text(nil), "", "no token list shows no text")
				helpers.assert_eq(utils.plain_text("ab"), "", "a text is not a token list")
			end)
		end)
	end)
end

--- Registers one test per case { name, buffer, deletes, prediction, expected deletes, expected text }.
--- @param helpers table The driver's test helpers.
--- @param title string The suite's name.
--- @param cases table
local function register_predictions(helpers, title, cases)
	helpers.describe(title, function()
		for _, case in ipairs(cases) do
			helpers.it(case[1], function()
				with_utils(function(utils, levels)
					local deletes, text = utils.resolve_prediction_overlap(case[2], case[3], case[4])
					helpers.assert_eq({ deletes = deletes, text = text }, { deletes = case[5], text = case[6] })
					helpers.assert_eq(levels, { "trace", "done" }, "the trace is closed once")
				end)
			end)
		end
	end)
end

--- Registers the predictions that leave the parser's instruction as it is.
--- @param helpers table The driver's test helpers.
local function register_kept(helpers)
	register_predictions(helpers, "predictions kept as given (shared contract)", {
		{ "keeps the deletions of an empty prediction", "salut", 3, "", 3, "" },
		{ "reads a prediction that is not text as empty", "salut", 1, 42, 1, "" },
		{ "reads a missing deletion count as none", "salut", nil, "monde", 0, "monde" },
		{ "reads a deletion count given as text", "salut", "2", "monde", 2, "monde" },
		{ "keeps the instruction before any typing", "", 2, ZWSP .. "monde", 2, ZWSP .. "monde" },
		{ "keeps the instruction without a buffer", nil, 2, ZWSP .. "monde", 2, ZWSP .. "monde" },
		{ "takes a buffer of markers for an empty one", ZWSP, 1, ZWSP .. "monde", 1, ZWSP .. "monde" },
		{ "keeps the deletions when nothing overlaps", "salut", 2, "monde", 2, "monde" },
		{ "drops the markers of a prediction that overlaps nothing", "salut", 0, "mon" .. ZWSP .. "de", 0, "monde" },
		{ "never types a prediction made of markers", "salut", 0, ZWSP, 0, "" },
		{ "keeps the typed word before a prediction that starts a new one", "aime la", 0, " lavande", 0, " lavande" },
		{ "keeps the leading space beside a deletion", "aime ", 2, " la", 2, " la" },
	})
end

--- Registers the predictions that replay the end of the buffer.
--- @param helpers table The driver's test helpers.
local function register_overlaps(helpers)
	local cases = {
		{ "replaces one typed letter", "le p", 0, "petit", 1, "petit" },
		{ "replaces the longest typed run, not the first that matches", "le papa", 0, "papaye", 4, "papaye" },
		{ "replaces the parser's own deletions", "le pet", 1, "petit", 3, "petit" },
		{ "ignores the case of the typed letters", "le PET", 0, "petit", 3, "petit" },
		-- string.lower knows ASCII alone, so « É » never met « é » (overlap-accented-capital).
		{ "ignores the case of a typed accented letter", "une É", 0, "école", 1, "école" },
		{ "ignores the case of a suggested accented letter", "une éco", 0, "École", 3, "École" },
		{ "ignores the case of a typed ligature", "un Œ", 0, "œuf", 1, "œuf" },
		{ "takes a typographic apostrophe for a straight one", "de l" .. CURLY, 0, "l'eau", 2, "l'eau" },
		{ "takes a straight apostrophe for a typographic one", "de l'", 0, "l" .. CURLY .. "eau", 2, "l" .. CURLY .. "eau" },
		{ "counts the marker between two typed letters", "je c" .. ZWSP .. "o", 0, "col", 3, "col" },
		{ "never cuts a ligature in two", "un œ", 0, "elan", 0, "elan" },
		{ "finds an overlap of forty characters", "/" .. FORTY, 0, FORTY .. "/", 40, FORTY .. "/" },
		{ "finds none past forty characters", "/%" .. FORTY, 0, "%" .. FORTY .. "/", 0, "%" .. FORTY .. "/" },
	}
	local accents = { a = "à â ä", e = "é è ê ë", i = "î ï", o = "ô ö", u = "ù û ü", c = "ç", oe = "œ", ae = "æ" }
	for plain, accented_letters in pairs(accents) do
		for accented in accented_letters:gmatch("%S+") do
			cases[#cases + 1] = { "takes a typed " .. accented .. " for " .. plain,
				"z" .. accented, 0, plain .. "z", 1, plain .. "z" }
		end
	end
	register_predictions(helpers, "predictions that replay the typed end (shared contract)", cases)
end

--- Registers the leading space a prediction loses at the join.
--- @param helpers table The driver's test helpers.
local function register_joins(helpers)
	local cases = {
		{ "keeps the space after a word", "mot", 0, " suite", 0, " suite" },
		{ "keeps the space after a full stop", "mot.", 0, " Suite", 0, " Suite" },
		{ "keeps the space after a closing guillemet", "mot»", 0, " suite", 0, " suite" },
		{ "keeps the space after an ellipsis", "mot…", 0, " suite", 0, " suite" },
		{ "drops every leading space", "mot ", 0, " " .. NBSP .. NNBSP .. "suite", 0, "suite" },
		{ "drops a prediction made of one space", "mot ", 0, " ", 0, "" },
		{ "sees the space before a marker", "mot " .. ZWSP, 0, " suite", 0, "suite" },
		{ "keeps a prediction without a leading space", "mot ", 0, "suite de", 0, "suite de" },
	}
	for name, last in pairs({
		["a space"] = " ", ["a tab"] = "\t", ["a no-break space"] = NBSP, ["a narrow no-break space"] = NNBSP,
		["a straight apostrophe"] = "'", ["a typographic apostrophe"] = CURLY, ["a hyphen"] = "-", ["an opening parenthesis"] = "(", ["an opening bracket"] = "[",
	}) do
		cases[#cases + 1] = { "drops the space after " .. name, "mot" .. last, 0, " suite", 0, "suite" }
	end
	register_predictions(helpers, "the space at the join (shared contract)", cases)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param vocabulary_path string Absolute path of send_keys.json.
function M.register(helpers, vocabulary_path)
	local handle = assert(io.open(vocabulary_path, "rb"))
	local vocabulary = assert(require("core.text.engine.json").decode(handle:read("*a")))
	handle:close()
	register_tokens(helpers, vocabulary)
	register_kept(helpers)
	register_overlaps(helpers)
	register_joins(helpers)
end

return M
