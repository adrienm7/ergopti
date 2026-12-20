--- _shared/tests/lua/hotstrings/inline_completion_erase_contract.lua

--- ==============================================================================
--- MODULE: Inline Completion Erase Vectors Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/hotstrings/inline_completion_erase_vectors.json
--- through a driver's Backspace count for a field that may hold a browser's
--- inline completion: the macOS expander and the Linux injector. The
--- AutoHotkey port replays the same file, so an address bar loses the whole
--- trigger on every driver.
--- ==============================================================================

local M = {}

-- A UTF-8 continuation byte; LuaJIT has no utf8 library.
local CONTINUATION = "[\128-\191]"

--- The code points of a UTF-8 text.
--- @param text string
--- @return integer
local function length(text)
	return select(2, text:gsub("[^\128-\191]", ""))
end

--- Applies Backspaces as a browser field does: the first one clears a selection.
--- @param typed string The text before the caret.
--- @param selected string The selected completion after the caret.
--- @param backspaces integer The Backspaces sent.
--- @return string left The text the field keeps.
local function apply(typed, selected, backspaces)
	local text = typed
	for _ = 1, backspaces do
		if selected ~= "" then
			selected = ""
		elseif text ~= "" then
			text = text:gsub("[^\128-\191]" .. CONTINUATION .. "*$", "")
		end
	end
	return text
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
--- @param corpus_path string Absolute path of inline_completion_erase_vectors.json.
--- @param count function The driver's count, (erase, selected_length) -> backspaces.
--- @param driver string The driver's name, for the case title.
function M.register(helpers, corpus_path, count, driver)
	local Json = require("core.text.engine.json")
	local handle = assert(io.open(corpus_path, "rb"))
	local corpus = Json.decode(handle:read("*a"))
	handle:close()

	helpers.describe("inline completion erase vectors (inline-completion-erase)", function()
		helpers.it("(inline-completion-erase) " .. driver .. " erases every vector's whole trigger", function()
			helpers.assert_true(#corpus.vectors >= 5, "the corpus lists its vectors")
			for _, vector in ipairs(corpus.vectors) do
				local backspaces = count(vector.erase, length(vector.selected))
				helpers.assert_eq(backspaces, vector.backspaces, vector.name)
				helpers.assert_eq(apply(vector.typed, vector.selected, backspaces), vector.left,
					vector.name .. ": what is left")
			end
		end)
	end)
end

return M
