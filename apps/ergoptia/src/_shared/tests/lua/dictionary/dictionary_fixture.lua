--- _shared/tests/lua/dictionary/dictionary_fixture.lua

--- ==============================================================================
--- MODULE: Dictionary Fixture (Shared Tests)
--- DESCRIPTION:
--- Small dictionary data folders written to a temporary directory, so a test
--- of the dictionary layer chooses every frequency, cost and margin itself
--- instead of depending on the shipped word lists.
--- ==============================================================================

local M = {}

local WINDOWS = package.config:sub(1, 1) == "\\"

-- Lower case, upper case and base, as charset.txt spells them.
M.CHARSET = table.concat({
	"# letter upper base", "", "a A a", "b B b", "c C c", "d D d", "e E e", "é É e", "f F f", "o O o", "œ Œ oe", "t T t", "ÿ Ÿ y", "",
}, "\n")

-- « a » and « b » touch each other; « d » touches « e » and « é », whose own
-- lines are absent.
M.NEIGHBOURS = "# letter neighbours\n\na b\nb a\nd eé\n"





-- ===============================
-- ===============================
-- ======= 1/ Data folders =======
-- ===============================
-- ===============================

--- Runs one shell command on a quoted path.
--- @param command string Command for POSIX shells.
--- @param windows_command string Command for cmd.exe.
--- @param path string
local function on_path(command, windows_command, path)
	if WINDOWS then
		os.execute(windows_command .. ' "' .. path:gsub("/", "\\") .. '" >nul 2>nul')
	else
		os.execute(command .. " '" .. path:gsub("'", "'\\''") .. "'")
	end
end

--- Writes files under a new folder, passes the folder to `callback` and
--- removes it, whether the callback raises or not.
--- @param files table Relative path → text; a path may sit in `dictionaries/`.
--- @param callback function Receives the folder's absolute path.
function M.with_files(files, callback)
	local reserved = os.tmpname()
	os.remove(reserved)
	local root = reserved:gsub("\\", "/") .. "_dictionary"
	on_path("mkdir -p", "mkdir", root .. "/dictionaries")
	local ok, failure = pcall(function()
		for name, text in pairs(files) do
			local handle = assert(io.open(root .. "/" .. name, "wb"))
			assert(handle:write(text))
			assert(handle:close())
		end
		callback(root)
	end)
	on_path("rm -rf --", "rmdir /s /q", root)
	if not ok then error(failure, 0) end
end

--- The text of one dictionary file.
--- @param language string Declared language.
--- @param sections table { alphabet, frequent, lexicon, accents, completions }; each
---   section is a list of lines.
--- @return string
function M.dictionary(language, sections)
	local lines = { "# synthetic", "@format 1", "@language " .. language,
		"@alphabet " .. (sections.alphabet or "abcdet"), "@count 1" }
	for _, name in ipairs({ "frequent", "lexicon", "accents", "completions" }) do
		lines[#lines + 1] = "@" .. name
		for _, line in ipairs(sections[name] or {}) do lines[#lines + 1] = line end
	end
	lines[#lines + 1] = "@end"
	return table.concat(lines, "\n") .. "\n"
end

--- The files of a data folder holding `dictionaries` (language → sections).
--- @param dictionaries table
--- @return table
function M.data_files(dictionaries)
	local files = { ["charset.txt"] = M.CHARSET, ["keyboard_neighbours.txt"] = M.NEIGHBOURS }
	for language, sections in pairs(dictionaries) do
		files["dictionaries/" .. language .. ".txt"] = M.dictionary(language, sections)
	end
	return files
end





-- ============================
-- ============================
-- ======= 2/ Constants =======
-- ============================
-- ============================

--- Constants whose four edit costs are all different, so an answer names the
--- cost it was given.
--- @param overrides table|nil Section → key → value.
--- @return table
function M.constants(overrides)
	local constants = {
		correction = { min_word_length = 3, min_edit_word_length = 4, min_candidate_zipf10 = 30, edit_margin_zipf10 = 10,
			cost_adjacent_substitution = 3, cost_transposition = 5, cost_doubled_letter = 2, cost_other_edit = 11,
			cost_unfinished = 20 },
		completion = { min_prefix_length = 3, min_extra_letters = 2, min_zipf10 = 30 },
		ledger = { category = "test_category", correction_section = "test_correction",
			completion_section = "test_completion", accept_label_key = "test.accept" },
		build = { completion_bucket_length = 3 },
		personal = { min_times = 3, prior_words = 2000, candidates = 5, days = 30, most_words = 100, longest = 40,
			quiet_ms = 1000, rows_a_turn = 10, turn_s = 0.1, refresh_s = 60 },
	}
	for section, values in pairs(overrides or {}) do
		for key, value in pairs(values) do constants[section][key] = value end
	end
	return constants
end





-- ===========================================
-- ===========================================
-- ======= 3/ Reader port and refusals =======
-- ===========================================
-- ===========================================

--- Asserts that `callback` raises an error whose text ends with `message`:
--- only a source position may come before it.
--- @param helpers table Test helpers.
--- @param callback function
--- @param message string
function M.raises(helpers, callback, message)
	local failure = tostring(helpers.assert_throws(callback, "expected the error: " .. message))
	helpers.assert_eq(failure:sub(-#message), message, "the end of the error")
end

--- The reader port over the files on disk, as a driver's adapter answers it.
--- @param path string
--- @return string|nil Whole bytes, or nil when the file cannot be opened.
function M.read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = assert(handle:read("*a"))
	assert(handle:close())
	return text
end

--- A reader port over texts held in memory: a module that opened a file itself
--- would not find them.
--- @param files table Absolute path → text.
--- @return function read_file
--- @return table calls Each call's exact arguments, in order.
function M.memory_reader(files)
	local calls = {}
	return function(...)
		calls[#calls + 1] = { n = select("#", ...), ... }
		return files[(...)]
	end, calls
end

--- Runs `callback` while recording the files opened through io.open.
--- @param callback function
--- @return table paths In opening order.
function M.opened_files(callback)
	local native, paths = io.open, {}
	io.open = function(path, mode)
		paths[#paths + 1] = path
		return native(path, mode)
	end
	local ok, failure = pcall(callback)
	io.open = native
	if not ok then error(failure, 0) end
	return paths
end

return M
