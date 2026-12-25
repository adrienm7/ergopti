--- _shared/tests/lua/core_text/toml_reader/files_contract.lua

--- ==============================================================================
--- MODULE: TOML Reader Files Contract
--- DESCRIPTION:
--- Fixes what the hotstring reader does with a file: its stream, its cache
--- provider, its log, and the order its entries are registered in. The stream and
--- the logger are replaced in a private copy of the reader, so both drivers
--- replay the same cases without touching a disk.
---
--- FEATURES & RATIONALE:
--- 1. Log levels, not wording: a refused file must warn or fail loudly, a parse
---    must report its end. The text of the messages is free to change.
--- ==============================================================================

local M = {}

local Fixtures = require("tests.lua.core_text.toml_reader.fixtures")

local READER = "core.text.engine.toml_codec.reader"
local LOGGER = "core.logger.engine.logger"
local SHIM = "core.logger.engine.shim"
local SOURCE_OPEN = "core.text.engine.toml_codec.source_open"
local LOG_TAG = "toml_reader"
local PATH = "/controlled/hotstrings.toml"

local ENTRY = '"a" = { output = "b" }\n'
local SNAPSHOT = '[[one]]\n"snapshot" = { output = "b" }\n'

--- Builds a logger that records the level of every message in order.
--- @param calls table Receives one `{ level, tag, text }` per message.
--- @return table logger
local function recording_logger(calls)
	return setmetatable({}, { __index = function(_, level)
		return function(tag, text) calls[#calls + 1] = { level = level, tag = tag, text = text } end
	end })
end

--- Lists the levels of the recorded messages, checking each one's tag.
--- @param calls table
--- @return string levels Space-separated levels in order.
local function levels(calls)
	local names = {}
	for _, call in ipairs(calls) do
		assert(call.tag == LOG_TAG, "a reader message carries the reader's tag, got " .. tostring(call.tag))
		names[#names + 1] = call.level
	end
	return table.concat(names, " ")
end

--- Runs `body` with a private reader whose named modules are replaced.
--- @param replacements table Module name -> value seen by the private reader.
--- @param body function Receives the private reader.
local function with_reader(replacements, body)
	local previous = { [READER] = package.loaded[READER] or false }
	for name in pairs(replacements) do previous[name] = package.loaded[name] or false end
	for name, value in pairs(replacements) do package.loaded[name] = value end
	package.loaded[READER] = nil
	local ok, failure = pcall(function() body(require(READER)) end)
	for name, value in pairs(previous) do package.loaded[name] = value or nil end
	if not ok then error(failure, 0) end
end

--- Builds a source stream over fixed text.
--- @param state table `{ text, lines_raise, close }`; records `opened` and `closed`.
--- @return table opener Replacement of the source_open module.
local function controlled_source(state)
	state.opened, state.closed = {}, 0
	return { open = function(path)
		state.opened[#state.opened + 1] = path
		if state.open then return state.open() end
		return {
			lines = function()
				local iterate = state.text:gmatch("([^\n]*)\n")
				return function()
					local line = iterate()
					if line == nil and state.lines_raise then error("read refused") end
					return line
				end
			end,
			close = function()
				state.closed = state.closed + 1
				if state.close then return state.close() end
				return true
			end,
		}
	end }
end

--- Parses one controlled file with a private reader.
--- @param state table Stream behaviour, plus an optional `provider`.
--- @return table document
--- @return boolean committed
--- @return string log_levels
local function parse(state, path)
	local calls, document, committed = {}, nil, nil
	with_reader({ [LOGGER] = recording_logger(calls), [SOURCE_OPEN] = controlled_source(state) }, function(reader)
		reader.set_cache_provider(state.provider)
		document, committed = reader.parse(path or PATH)
	end)
	return document, committed, levels(calls)
end

--- Pins when a file is committed, and what is reported.
--- @param helpers table The driver's test helpers.
local function register_streams(helpers)
	local Reader = require(READER)

	helpers.describe("TOML reader files", function()
		helpers.it("(toml-reader-files) commits a file read and closed whole, and reports it", function()
			local state = { text = "[[one]]\n" .. ENTRY }
			local document, committed, log = parse(state)
			helpers.assert_eq(committed, true)
			helpers.assert_eq(document, Reader.parse_text(state.text), "a file reads as its text does")
			helpers.assert_eq(state.opened, { PATH })
			helpers.assert_eq(state.closed, 1, "the stream is closed once")
			helpers.assert_eq(log, "debug info")
		end)

		helpers.it("(toml-reader-files) commits nothing it could not open, read, close or accept", function()
			local text = "[[one]]\n" .. ENTRY
			for label, case in pairs({
				absent = { { open = function() return nil, "absent" end }, "debug warn", 0 },
				open_raises = { { open = function() error("refused") end }, "debug warn", 0 },
				read_raises = { { text = text, lines_raise = true }, "debug error", 1 },
				close_fails = { { text = text, close = function() return nil end }, "debug error", 1 },
				close_raises = { { text = text, close = function() error("refused") end }, "debug error", 1 },
				damaged = { { text = text .. "[one\n" }, "debug error", 1 },
			}) do
				local state, stores = case[1], 0
				state.provider = { capture_source = function() return {} end, store = function() stores = stores + 1 end }
				local document, committed, log = parse(state)
				helpers.assert_eq(committed, false, label)
				helpers.assert_eq(document, Fixtures.empty_document(), label .. " gives no partial document")
				helpers.assert_eq(log, case[2], label .. " is reported")
				helpers.assert_eq(state.closed, case[3], label .. " closes an open stream")
				helpers.assert_eq(stores, 0, label .. " is never cached")
			end
		end)

		helpers.it("(toml-reader-files) asks neither the cache nor the disk for a path that is not text", function()
			local asked = 0
			local function count() asked = asked + 1 end
			local state = { text = "", provider = { load = count, capture_source = count, store = count } }
			local document, committed, log = parse(state, 5)
			helpers.assert_eq(committed, false)
			helpers.assert_eq(document, Fixtures.empty_document())
			helpers.assert_eq(asked, 0)
			helpers.assert_eq(state.opened, {})
			helpers.assert_eq(log, "")
		end)

		helpers.it("(toml-reader-files) falls back to the shared logger when the driver has none", function()
			local calls = {}
			with_reader({ [LOGGER] = "no logger", [SHIM] = recording_logger(calls),
				[SOURCE_OPEN] = controlled_source({ text = "" }) }, function(reader) reader.parse(PATH) end)
			helpers.assert_eq(levels(calls), "debug info")
		end)
	end)
end

--- Pins what the cache provider is asked and given.
--- @param helpers table The driver's test helpers.
local function register_cache(helpers)
	helpers.describe("TOML reader files", function()
		helpers.it("(toml-reader-files) serves a complete cached document without opening the file", function()
			local cached = { sections = { marker = true }, source_entries = {} }
			local paths = {}
			local state = { text = "", provider = { load = function(path) paths[#paths + 1] = path; return cached end } }
			local document, committed, log = parse(state)
			helpers.assert_true(document == cached, "the provider's own table")
			helpers.assert_eq(committed, true)
			helpers.assert_eq(paths, { PATH })
			helpers.assert_eq(state.opened, {})
			helpers.assert_eq(log, "")
		end)

		helpers.it("(toml-reader-files) parses the file when the cache has no complete document", function()
			for label, load in pairs({
				miss = function() return nil end, text = function() return "cached" end, raises = function() error("refused") end,
				no_source_order = function() return { sections = {} } end,
				damaged_source_order = function() return { sections = {}, source_entries = "x" } end,
				not_a_function = 5,
			}) do
				local state = { text = "[[one]]\n" .. ENTRY, provider = { load = load } }
				local document, committed = parse(state)
				helpers.assert_eq(committed, true, label)
				helpers.assert_eq(document.sections_order, { "one" }, label)
				helpers.assert_eq(state.opened, { PATH }, label)
			end
		end)

		helpers.it("(toml-reader-files) stores a parse only against the receipt of the bytes it read", function()
			local receipt = {}
			local function captured(path) assert(path == PATH, "the captured path"); return receipt end
			local function snapshot(path, token)
				assert(path == PATH and token == receipt, "the snapshot of the captured receipt")
				return SNAPSHOT
			end
			for label, case in pairs({
				-- provider hooks, trigger read, files opened, documents stored
				snapshot = { { capture_source = captured, read_snapshot = snapshot }, "snapshot", 0, 1 },
				no_snapshot_hook = { { capture_source = captured }, "a", 1, 1 },
				refused_snapshot = { { capture_source = captured, read_snapshot = function() return nil end }, "a", 1, 0 },
				raising_snapshot = { { capture_source = captured, read_snapshot = function() error(SNAPSHOT, 0) end }, "a", 1, 0 },
				invalid_snapshot_hook = { { capture_source = captured, read_snapshot = 5 }, "a", 1, 0 },
				no_receipt = { { capture_source = function() return nil end, read_snapshot = function() return SNAPSHOT end }, "a", 1, 0 },
				raising_receipt = { { capture_source = function() error("refused") end }, "a", 1, 0 },
				invalid_receipt_hook = { { capture_source = 5 }, "a", 1, 0 },
				no_receipt_hook = { {}, "a", 1, 0 },
			}) do
				local state, stored = { text = "[[one]]\n" .. ENTRY, provider = case[1] }, {}
				state.provider.store = function(...) stored[#stored + 1] = { ... } end
				local document, committed = parse(state)
				helpers.assert_eq(committed, true, label)
				helpers.assert_eq(document.sections.one.entries[1].trigger, case[2], label .. " reads the right bytes")
				helpers.assert_eq(#state.opened, case[3], label .. " files opened")
				helpers.assert_eq(#stored, case[4], label .. " documents stored")
				if stored[1] then
					helpers.assert_eq(stored[1][1], PATH, label)
					helpers.assert_true(stored[1][2] == document, label .. " stores the returned document")
					helpers.assert_true(stored[1][3] == receipt, label .. " stores the captured receipt")
				end
			end
		end)

		helpers.it("(toml-reader-files) keeps a parse its cache cannot store", function()
			for _, store in ipairs({ function() error("read-only") end, 5 }) do
				local document, committed, log = parse({ text = "[[one]]\n" .. ENTRY,
					provider = { capture_source = function() return {} end, store = store } })
				helpers.assert_eq(committed, true)
				helpers.assert_eq(document.sections_order, { "one" })
				helpers.assert_eq(log, "debug info")
			end
		end)
	end)
end

--- Pins the order in which entries are registered.
--- @param helpers table The driver's test helpers.
local function register_registration_order(helpers)
	local Reader = require(READER)

	helpers.describe("TOML reader registration order", function()
		local data = {
			sections_order = { "b", "-", "a" }, source_entries = { { section = "a", index = 1 } },
			sections = { a = { entries = { "x", "y" } }, b = { entries = { "z" } } },
		}
		local by_section = { { section = "b", index = 1 }, { section = "a", index = 1 }, { section = "a", index = 2 } }

		helpers.it("(toml-reader-registration) follows the file for autocorrection and the sections elsewhere", function()
			helpers.assert_true(Reader.registration_order(data, "autocorrection") == data.source_entries, "the file's own order")
			helpers.assert_eq(Reader.registration_order(data, "personal"), by_section)
			data.registration_order = "sections"
			helpers.assert_eq(Reader.registration_order(data, "autocorrection"), by_section, "a document may ask for its sections' order")
			data.registration_order = nil
			local failure = helpers.assert_throws(function() Reader.registration_order({ sections = {} }, "autocorrection") end)
			helpers.assert_contains(tostring(failure), "hotstring source order is unavailable")
			helpers.assert_eq(Reader.registration_order({ sections = {} }, "personal"), {}, "a document without an order has no record")
		end)

		helpers.it("(toml-reader-registration) counts the caller's entries where given, holes included", function()
			helpers.assert_eq(Reader.registration_order(data, "personal", { a = { [3] = "x", [1] = "y", note = "z" } }), {
				{ section = "b", index = 1 }, { section = "a", index = 1 }, { section = "a", index = 2 }, { section = "a", index = 3 },
			})
			helpers.assert_eq(Reader.registration_order(data, "personal", { a = {}, b = {} }), {})
		end)
	end)
end

--- Pins what a keymap receives from a file.
--- @param helpers table The driver's test helpers.
local function register_loading(helpers)
	helpers.describe("TOML reader keymap loading", function()
		local TEXT = '[_meta]\nsections_order = ["b", "-", "a"]\n[[a]]\n"1" = { output = "x", is_word = true }\n'
			.. '[[b]]\n"2" = { output = "y", auto_expand = true }\n"3" = { output = "z", is_case_sensitive = true }\n'

		helpers.it("(toml-reader-load) registers every entry in section order and returns their number", function()
			local calls, added = {}, {}
			with_reader({ [LOGGER] = recording_logger(calls), [SOURCE_OPEN] = controlled_source({ text = TEXT }) }, function(reader)
				helpers.assert_eq(reader.load(PATH, { add = function(...) added[#added + 1] = { ... } end }), 3)
			end)
			helpers.assert_eq(added, {
				{ "2", "y", { is_word = false, auto_expand = true, is_case_sensitive = false } },
				{ "3", "z", { is_word = false, auto_expand = false, is_case_sensitive = true } },
				{ "1", "x", { is_word = true, auto_expand = false, is_case_sensitive = false } },
			})
			helpers.assert_eq(levels(calls), "debug debug info info")
			helpers.assert_contains(calls[4].text, "3", "the end of the load reports its count")
		end)

		helpers.it("(toml-reader-load) goes on after a refused entry and over a section without entries", function()
			local seen = {}
			local cached = { sections_order = { "none", "a" }, source_entries = {}, sections = {
				none = { entries = "x" }, a = { entries = { { trigger = "1" }, { trigger = "2" } } } } }
			with_reader({ [LOGGER] = recording_logger({}) }, function(reader)
				reader.set_cache_provider({ load = function() return cached end })
				reader.load(PATH, { add = function(trigger) seen[#seen + 1] = trigger; error("refused") end })
			end)
			helpers.assert_eq(seen, { "1", "2" })
		end)

		helpers.it("(toml-reader-load) reads nothing without a path and a keymap that can register", function()
			local state, calls = { text = TEXT }, {}
			with_reader({ [LOGGER] = recording_logger(calls), [SOURCE_OPEN] = controlled_source(state) }, function(reader)
				local keymap = { add = function() end }
				for label, arguments in pairs({
					no_path = { nil, keymap }, number_path = { 5, keymap }, no_keymap = { PATH, nil },
					text_keymap = { PATH, "keymap" }, no_add = { PATH, {} }, invalid_add = { PATH, { add = true } },
				}) do
					helpers.assert_eq(reader.load(arguments[1], arguments[2]), 0, label)
				end
			end)
			helpers.assert_eq(state.opened, {})
			helpers.assert_eq(levels(calls), "")
		end)
	end)
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	register_streams(helpers)
	register_cache(helpers)
	register_registration_order(helpers)
	register_loading(helpers)
end

return M
