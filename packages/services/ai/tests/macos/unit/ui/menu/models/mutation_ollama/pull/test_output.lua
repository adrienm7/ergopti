--- tests/unit/ai/ui/menu/models/mutation_ollama/pull/test_output.lua

--- ==============================================================================
--- MODULE: Ollama Manager Download Output Tests
--- DESCRIPTION:
--- Pins the text left of raw terminal output, and the percentage and byte
--- counts read from it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Runs = require("tests.support.ai.models_mutation.ollama.ollama_runs")

local with_running = Runs.showing
local shown = Runs.shown





-- ===========================================
-- ===========================================
-- ======= 1/ Download terminal output =======
-- ===========================================
-- ===========================================

local function shows_the_last_printed_line()
	shown({ { "one\ntwo" } }, {
		"window.update(0, nil, nil, two)",
	})
	shown({ { nil, "from errors" } }, {
		"window.update(0, nil, nil, from errors)",
	})
	shown({ { "out ", "then errors" } }, {
		"window.update(0, nil, nil, out then errors)",
	})
	shown({ { "\27[?25l\27[2K\27[1;32mgreen\27[0m" } }, {
		"window.update(0, nil, nil, green)",
	})
	shown({ { "\27[>4;1mmode" } }, {
		"window.update(0, nil, nil, mode)",
	})
	shown({ { "\27]0;window title\7text" } }, {
		"window.update(0, nil, nil, text)",
	})
	shown({ { "\27(Bascii\27)0" } }, {
		"window.update(0, nil, nil, ascii)",
	})
	shown({ { "\27=\200after" } }, {
		"window.update(0, nil, nil, after)",
	})
	shown({ { "a\0b\8c\11d\31e\127f" } }, {
		"window.update(0, nil, nil, abcdef)",
	})
	shown({ { "keeps\ta tab" } }, {
		"window.update(0, nil, nil, keeps\ta tab)",
	})
	shown({ { "over\rwritten" } }, {
		"window.update(0, nil, nil, overwritten)",
	})
end

local function shows_a_chunk_of_one_word()
	for _, word in ipairs({ "pulling", "verifying", "mutated" }) do
		shown({ { word } }, { "window.update(0, nil, nil, " .. word .. ")" })
	end
end

local function ignores_trailing_blanks_and_blank()
	shown({ { "text \t \n" } }, {
		"window.update(0, nil, nil, text)",
	})
	shown({ { "text\n \t \n" } }, {
		"window.update(0, nil, nil, text)",
	})
	shown({ { "one  \n\t\ntwo" } }, {
		"window.update(0, nil, nil, two)",
	})
end

local function shows_nothing_for_an_empty()
	shown({ {} , { "" }, { "\27[2K" }, { "\r\n" } }, {})
end

local function keeps_every_chunk_for_the_verdict()
	with_running(nil, function(w)
		w.returned(w.pull_task.chunk(nil, "requires a newer ", ""))
		w.returned(w.pull_task.chunk(nil, "version of ollama", ""))
		w.pull_task.done(1, "", "")
		helpers.assert_eq(w.log[#w.log], "cancel(runtime_upgrade_required)", "the joined refusal")
	end)
end

local function squeezes_blank_lines_between_two()
	with_running(nil, function(w)
		w.pull_task.done(1, "one \t\n \t\ntwo", "")
		helpers.assert_eq(w.log[4], "error: The Ollama pull of Model failed (code 1): two.", "the last line")
	end)
end

local function stops_reading_once_the_caller()
	local current = true
	with_running(nil, function(w)
		current = false
		w.returned(w.pull_task.chunk(nil, "one", ""))
		w.returned(w.pull_task.chunk(nil, "two", ""))
		w.expect({
			"cancel(stale)",
			"=> false",
			"=> true",
		})
	end, { is_current = function() return current end })
end

helpers.describe("Ollama manager: download terminal output", function()
	helpers.it("shows the last printed line without its terminal codes", shows_the_last_printed_line)
	helpers.it("shows a chunk made of one word, whatever the word", shows_a_chunk_of_one_word)
	helpers.it("ignores trailing blanks and blank lines", ignores_trailing_blanks_and_blank)
	helpers.it("shows nothing for an empty chunk", shows_nothing_for_an_empty)
	helpers.it("keeps every chunk for the verdict", keeps_every_chunk_for_the_verdict)
	helpers.it("squeezes blank lines between two parts of one failure", squeezes_blank_lines_between_two)
	helpers.it("stops reading once the caller left", stops_reading_once_the_caller)
end)





-- =======================================
-- =======================================
-- ======= 2/ Download byte counts =======
-- =======================================
-- =======================================

local function computes_the_percentage_from_the_last()
	shown({ { "OLLAMA_PULL_BYTES 1 4\nOLLAMA_PULL_BYTES 2 4" } }, {
		"window.update(50.0, 2, 4, OLLAMA_PULL_BYTES 2 4)",
	})
	shown({ { "OLLAMA_PULL_BYTES 4 4" } }, {
		"window.update(100.0, 4, 4, OLLAMA_PULL_BYTES 4 4)",
	})
	shown({ { "OLLAMA_PULL_BYTES 0 1" } }, {
		"window.update(0.0, 0, 1, OLLAMA_PULL_BYTES 0 1)",
	})
end

local function ignores_byte_lines_that_cannot()
	shown({ { "OLLAMA_PULL_BYTES 5 4" } }, {
		"window.update(0, nil, nil, OLLAMA_PULL_BYTES 5 4)",
	})
	shown({ { "OLLAMA_PULL_BYTES 0 0" } }, {
		"window.update(0, nil, nil, OLLAMA_PULL_BYTES 0 0)",
	})
	shown({ { "OLLAMA_PULL_BYTES 1" } }, {
		"window.update(0, nil, nil, OLLAMA_PULL_BYTES 1)",
	})
end

local function keeps_the_last_figures_through()
	shown({ { "OLLAMA_PULL_BYTES 3 4" }, { "OLLAMA_PULL_STATUS verifying" } }, {
		"window.update(75.0, 3, 4, OLLAMA_PULL_BYTES 3 4)",
		"window.update(75.0, 3, 4, OLLAMA_PULL_STATUS verifying)",
	})
end

local function never_takes_a_shown_percentage()
	shown({ { "OLLAMA_PULL_BYTES 3 4" }, { "OLLAMA_PULL_BYTES 3 40" }, { "OLLAMA_PULL_BYTES 39 40" } }, {
		"window.update(75.0, 3, 4, OLLAMA_PULL_BYTES 3 4)",
		"window.update(75.0, 3, 40, OLLAMA_PULL_BYTES 3 40)",
		"window.update(97.5, 39, 40, OLLAMA_PULL_BYTES 39 40)",
	})
end

helpers.describe("Ollama manager: download byte counts", function()
	helpers.it("computes the percentage from the last byte line", computes_the_percentage_from_the_last)
	helpers.it("ignores byte lines that cannot be true", ignores_byte_lines_that_cannot)
	helpers.it("keeps the last figures through a status line", keeps_the_last_figures_through)
	helpers.it("never takes a shown percentage back", never_takes_a_shown_percentage)
end)
