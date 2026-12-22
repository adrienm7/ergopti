--- _shared/tests/lua/hotstrings/editor/typed_word_contract.lua

--- ==============================================================================
--- MODULE: Last Word Typed Contract
--- DESCRIPTION:
--- Replays typed_word_vectors.json for the macOS and Linux suites, against the
--- shared memory with a plain buffer and against each driver's own buffer. The
--- Windows suite replays the same corpus.
--- ==============================================================================

local M = {}

local CHARACTER = "[%z\1-\127\194-\244][\128-\191]*"

--- Splits a text into characters.
--- @param text string
--- @return table characters
function M.characters(text)
	local characters = {}
	for character in text:gmatch(CHARACTER) do characters[#characters + 1] = character end
	return characters
end

--- A clock whose timers run as it advances.
--- @return table clock { now_ms, after, wait }
function M.clock()
	local clock, timers = { ms = 1000 }, {}
	function clock.now_ms() return clock.ms end
	function clock.after(ms, fn) timers[#timers + 1] = { at = clock.ms + ms, fn = fn } end
	function clock.wait(ms)
		clock.ms = clock.ms + ms
		local due = timers
		timers = {}
		for _, timer in ipairs(due) do
			if timer.at <= clock.ms then timer.fn() else timers[#timers + 1] = timer end
		end
	end
	return clock
end

--- The plain buffer: what any driver does with the shared memory.
--- @param cut boolean Whether the buffer lost its start.
--- @return table host One function per kind of step, and word().
function M.plain_host(cut)
	local TypedWord = require("hotstrings.engine.catalogue.typed_word")
	local clock = M.clock()
	local memory = TypedWord.new({ now_ms = clock.now_ms, after = clock.after })
	local characters, private_text, typed_ms = {}, nil, clock.ms

	local function public()
		local text, is_cut = TypedWord.public_part(table.concat(characters), private_text, cut)
		return text, is_cut
	end
	local function empty() characters, private_text = {}, nil end

	local host = { wait_ms = clock.wait, memory = memory }
	function host.type(text)
		for _, character in ipairs(M.characters(text)) do characters[#characters + 1] = character end
		typed_ms = clock.ms
	end
	function host.backspace(times)
		for _ = 1, times do
			if #characters == 0 then memory:backspace() else characters[#characters] = nil end
		end
	end
	function host.expand(expansion)
		for _ = 1, expansion.erase do characters[#characters] = nil end
		host.type(expansion.text)
		if expansion.private then private_text = table.concat(characters) end
	end
	function host.leave(caret)
		local text, is_cut = public()
		memory:leave(text, is_cut, caret, typed_ms)
		empty()
	end
	function host.delete_word()
		local text, is_cut = public()
		memory:delete_word(text, is_cut, typed_ms)
		empty()
	end
	host.gone = empty
	function host.restore(text)
		memory:restored()
		empty()
		host.type(text)
	end
	function host.forget() memory:forget() end
	function host.word()
		local text, is_cut = public()
		return memory:find(text, is_cut, typed_ms)
	end
	return host
end

--- Registers the vector tests.
--- @param helpers table The driver's test helpers.
--- @param name string What is under test.
--- @param new_host function fn(cut) -> host, as M.plain_host; nil skips the vector.
function M.replay(helpers, name, new_host)
	local file = assert(io.open(
		require("core.fs.engine.paths").shared("tests/corpus/hotstrings/typed_word_vectors.json"), "rb"))
	local corpus = require("core.text.engine.json").decode(file:read("*a"))
	file:close()

	helpers.describe("last word typed: " .. name, function()
		helpers.it("replays every shared vector", function()
			helpers.assert_true(#corpus.vectors > 50, "the corpus is read")
			local replayed = 0
			for _, vector in ipairs(corpus.vectors) do
				local host = new_host(vector.cut == true)
				if host then
					for _, step in ipairs(vector.steps) do
						for kind, value in pairs(step) do host[kind](value) end
					end
					local expected = type(vector.word) == "string" and vector.word or "(none)"
					helpers.assert_eq(host.word() or "(none)", expected, vector.id)
					replayed = replayed + 1
				end
			end
			helpers.assert_true(replayed > 40, "the vectors are replayed")
		end)
	end)
end

--- Registers the tests of the shared memory.
--- @param helpers table The driver's test helpers.
function M.run(helpers)
	M.replay(helpers, "shared memory", M.plain_host)

	helpers.describe("last word typed: what is kept in memory", function()
		helpers.it("sets aside the last word only", function()
			local host = M.plain_host(false)
			host.type("a long private sentence, then quick ")
			host.leave("elsewhere")
			helpers.assert_eq(host.memory.kept, "quick ")
		end)

		helpers.it("erases it once its time is over, unasked", function()
			local host = M.plain_host(false)
			host.type("quick")
			host.leave("elsewhere")
			host.wait_ms(200000)
			host.type("fox")
			host.leave("elsewhere")
			host.wait_ms(100000)
			helpers.assert_eq(host.memory.kept, "fox", "the newer word has its own delay")
			host.wait_ms(200000)
			helpers.assert_nil(host.memory.kept)
		end)

		helpers.it("refuses an incomplete setup and an unknown caret", function()
			local TypedWord = require("hotstrings.engine.catalogue.typed_word")
			helpers.assert_eq((pcall(TypedWord.new, { now_ms = os.time })), false)
			helpers.assert_eq((pcall(M.plain_host(false).leave, "somewhere")), false)
		end)
	end)
end

return M
