--- _shared/tests/lua/layouts/sources/source_store_operations_contract.lua

--- ==============================================================================
--- MODULE: Layout Source Store Operations Contract
--- DESCRIPTION:
--- What the layout editor's save, reopen and download do to the disk and answer
--- to the page, and what the emulation picker is told of the saved sources: the
--- order of the writes, the first failure stopping the rest, the stale compiled
--- form removed, and every saved source listed with why it cannot be emulated.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.layouts.sources.source_store_fixture")

local FOLDER = "/config/sources/"

--- Collects the answers of an operation, each as an array.
local function collector()
	local answers = {}
	return answers, function(...) answers[#answers + 1] = { n = select("#", ...), ... } end
end

--- Reopening the last source.
local function open_cases(helpers, Store)
	--- Opens over a disk holding the given files.
	local function open(files, overrides)
		local operations, disk, trace = Fixture.store(Store, overrides)
		for name, text in pairs(files) do disk[FOLDER .. name] = text end
		local answers, on_done = collector()
		operations.open(on_done)
		helpers.assert_eq(#answers, 1, "the page is answered once")
		return answers[1][1], trace.levels
	end

	helpers.it("sends the last source with the store's folder, or the folder alone", function()
		local data, levels = open({ last = "a.toml \n", ["a.toml"] = "é = 1" })
		helpers.assert_eq(data, { folder = FOLDER, filename = "a.toml", text = "é = 1" })
		helpers.assert_eq(levels, {})
		data, levels = open({ ["a.toml"] = "x" })
		helpers.assert_eq(data, { folder = FOLDER })
		helpers.assert_eq(levels, {}, "a first start is not a failure")
		helpers.assert_eq(Fixture.store(Store).folder(), FOLDER, "the drivers open that folder too")
	end)

	helpers.it("sends no text, and says so in the log, when the last source is unusable", function()
		local cut = { read_bounded = function() return "a = ", "too_large" end }
		local no_text = { read_bounded = function() return nil, "ok" end }
		for label, case in pairs({
			missing = { { last = "a.toml" } }, not_utf8 = { { last = "a.toml", ["a.toml"] = "\233" } },
			navigation = { { last = "nav.toml", ["nav.toml"] = "x" } }, other_type = { { last = "a.keylayout", ["a.keylayout"] = "x" } },
			folder = { { last = "../a.toml", ["../a.toml"] = "x" } }, cut_short = { { last = "a.toml", ["a.toml"] = "x" }, cut },
			no_text = { { last = "a.toml", ["a.toml"] = "x" }, no_text },
			pointer_unreadable = { { last = "a.toml", ["a.toml"] = "x" }, { read = function() return nil end } },
		}) do
			local data, levels = open(case[1], case[2])
			helpers.assert_eq(data, { folder = FOLDER }, label)
			helpers.assert_eq(levels, { "error" }, label)
		end
	end)
end

--- Saving a file of the editor.
local function save_cases(helpers, Store)
	--- Saves one payload; returns the answer and what happened.
	local function save(payload, overrides, files)
		overrides = overrides or {}
		overrides.encode_json = overrides.encode_json or require("core.text.engine.json").encode
		local operations, disk, trace = Fixture.store(Store, overrides)
		for name, text in pairs(files or {}) do disk[FOLDER .. name] = text end
		local answers, on_done = collector()
		operations.save(payload, on_done)
		helpers.assert_eq(#answers, 1, "the page is answered once")
		return answers[1], trace, disk
	end

	helpers.it("writes a source, then its compiled form, then the pointer to it", function()
		local answer, trace, disk = save({ filename = "a.toml", text = "x", compiled = { keylayout = "<k/>", emulation = "{}" } })
		helpers.assert_eq(answer, { n = 4, true, nil, FOLDER .. "a.toml", "a.toml" })
		helpers.assert_eq(trace.events,
			{ "write " .. FOLDER .. "a.toml", "write " .. FOLDER .. "a.compiled.json", "write " .. FOLDER .. "last" })
		helpers.assert_eq(disk[FOLDER .. "a.toml"], "x")
		helpers.assert_eq(disk[FOLDER .. "a.compiled.json"],
			'{"emulation":"{}","format":"compiled-x","keylayout":"<k/>","version":3}')
		helpers.assert_eq(disk[FOLDER .. "last"], "a.toml\n")
		helpers.assert_eq(trace.levels, { "info" })
		local _, _, refused = save({ filename = "a.toml", text = "x", compiled = { refused = true } })
		helpers.assert_eq(refused[FOLDER .. "a.compiled.json"], '{"format":"compiled-x","refused":true,"version":3}')
	end)

	helpers.it("removes the compiled form of an older text of the source", function()
		local answer, trace = save({ filename = "a.toml", text = "y" }, nil, { ["a.compiled.json"] = "old" })
		helpers.assert_eq(answer[1], true)
		helpers.assert_eq(trace.events,
			{ "write " .. FOLDER .. "a.toml", "delete " .. FOLDER .. "a.compiled.json", "write " .. FOLDER .. "last" })
		_, trace = save({ filename = "a.toml", text = "y" })
		helpers.assert_eq(#trace.events, 2, "nothing to remove")
	end)

	helpers.it("writes an export alone", function()
		for _, name in ipairs({ "nav.toml", "a.keylayout" }) do
			local answer, trace = save({ filename = name, text = "x" }, nil, { ["nav.compiled.json"] = "kept" })
			helpers.assert_eq(answer, { n = 4, true, nil, FOLDER .. name, name })
			helpers.assert_eq(trace.events, { "write " .. FOLDER .. name })
		end
	end)

	helpers.it("writes nothing of a refused request", function()
		for _, case in ipairs({
			{ { filename = "../a.toml", text = "x" }, "plain lowercase name" },
			{ { filename = "a.toml", text = "x", compiled = {} }, "compiled keylayout" },
			{ { filename = "a.keylayout", text = "x", compiled = { refused = true } }, "only a layout source" },
			{ { filename = "nav.toml", text = "x", compiled = {} }, "only a layout source" },
		}) do
			local answer, trace = save(case[1])
			helpers.assert_eq({ answer[1], answer[2], answer[4] }, { false, "bad_file" }, case[2])
			helpers.assert_contains(answer[3], case[2])
			helpers.assert_eq(trace.events, {}, case[2])
			helpers.assert_eq(trace.levels, { "warn" }, case[2])
		end
	end)

	helpers.it("stops at the first write that fails and reports it", function()
		for position, name in ipairs({ "a.toml", "a.compiled.json", "last" }) do
			local tried = {}
			local answer, trace = save({ filename = "a.toml", text = "x", compiled = { refused = true } }, {
				write = function(path)
					tried[#tried + 1] = path
					if path == FOLDER .. name then return false, "disk full" end
					return true
				end,
			})
			helpers.assert_eq(answer, { n = 4, false, "not_written", "disk full", "a.toml" }, name)
			helpers.assert_eq(#tried, position, "nothing is written after " .. name)
			helpers.assert_eq(trace.levels, { "error" }, name)
		end
		local answer, trace = save({ filename = "a.toml", text = "x" }, { delete = function() return false end },
			{ ["a.compiled.json"] = "old" })
		helpers.assert_eq({ answer[1], answer[2], answer[4] }, { false, "not_written", "a.toml" })
		helpers.assert_eq(answer[3], "cannot delete " .. FOLDER .. "a.compiled.json", "the file left behind is named")
		helpers.assert_eq(trace.events, { "write " .. FOLDER .. "a.toml" }, "the pointer is not moved")
	end)
end

--- Downloads of the editor.
local function export_cases(helpers, Store)
	--- Exports a.zip ("PK") over a disk holding the given paths.
	local function export(overrides, paths, payload)
		local operations, disk, trace = Fixture.store(Store, overrides)
		for _, path in ipairs(paths or {}) do disk[path] = "taken" end
		local answers, on_done = collector()
		operations.export(payload or { filename = "a.zip", data = "UEs=" }, on_done)
		helpers.assert_eq(#answers, 1, "the page is answered once")
		return answers[1], trace, disk
	end
	local function downloads(folder, reason) return function() return folder, reason end end

	helpers.it("writes the bytes under the first free name of the Downloads folder", function()
		local answer, trace, disk = export({ downloads_dir = downloads("/d//") }, { "/d//", "/d/a.zip" })
		helpers.assert_eq(answer, { n = 4, true, nil, nil, "/d/a (2).zip" })
		helpers.assert_eq(disk["/d/a (2).zip"], "PK")
		helpers.assert_eq(trace.events, { "write /d/a (2).zip" })
		helpers.assert_eq(trace.levels, { "info" })
	end)

	helpers.it("writes nothing without a destination, a free name or a valid request", function()
		for _, case in ipairs({
			{ {}, {}, "not_written", "names no Downloads folder" },
			{ { downloads_dir = downloads(nil, "HOME is not set") }, {}, "not_written", "HOME is not set" },
			{ { downloads_dir = downloads("/d") }, {}, "not_written", "/d does not exist" },
			{ { downloads_dir = downloads("/d") }, { "/d", "/d/a.zip", "/d/a (2).zip", "/d/a (3).zip" }, "not_written",
				"every name for a.zip is taken in /d" },
		}) do
			local answer, trace = export(case[1], case[2])
			helpers.assert_eq({ answer[1], answer[2], answer[4] }, { false, case[3] }, case[4])
			helpers.assert_contains(answer[3], case[4])
			helpers.assert_eq(trace.events, {}, case[4])
			helpers.assert_eq(trace.levels, { "error" }, case[4])
		end
		local answer, trace = export({ downloads_dir = downloads("/d") }, { "/d" }, { filename = "a.exe", data = "UEs=" })
		helpers.assert_eq({ answer[1], answer[2], answer[4] }, { false, "bad_file" })
		helpers.assert_contains(answer[3], "type")
		helpers.assert_eq({ trace.events, trace.levels }, { {}, { "warn" } })
	end)

	helpers.it("reports a download the disk refuses", function()
		local answer, trace = export({ downloads_dir = downloads("/d"), write = function() return false, "disk full" end }, { "/d" })
		helpers.assert_eq(answer, { n = 4, false, "not_written", "disk full", nil })
		helpers.assert_eq(trace.levels, { "error" })
	end)
end

--- A store with the ports the emulation picker needs. A source's text names the
--- layout it declares; "broken" does not parse.
local function picker_store(Store, files, overrides)
	local Json = require("core.text.engine.json")
	local ports = {
		list_names = function(folder)
			if folder ~= FOLDER then return nil, nil end
			local names = {}
			for name in pairs(files) do names[#names + 1] = name end
			table.sort(names)
			return names
		end,
		decode_toml = function(text)
			if text == "broken" then error("line 1") end
			if text == "flat" then return nil end
			return { layout = text ~= "nameless" and { name = text } or nil }
		end,
		decode_json = function(text) return Json.decode(text) or error("not JSON") end,
	}
	for port, value in pairs(overrides or {}) do ports[port] = value end
	local operations, disk, trace = Fixture.store(Store, ports)
	for name, text in pairs(files) do disk[FOLDER .. name] = text end
	return operations, trace
end

local COMPILED = '{"format":"compiled-x","version":3,"keylayout":"<k/>","emulation":"{}"}'

-- Compiled files the picker must not emulate, whatever is wrong with them.
local UNUSABLE = {
	format = '{"format":"other","version":3,"keylayout":"<k/>"}',
	version = '{"format":"compiled-x","version":2,"keylayout":"<k/>"}',
	content = '{"format":"compiled-x","version":3}',
	syntax = "{",
	scalar = "5",
	size = COMPILED .. (" "):rep(64 * 4 - #COMPILED + 1),
}

--- Checks that a missing port is reported at the line that forgot it.
local function assert_blames_caller(helpers, call, expected)
	local ok, err = pcall(call)
	helpers.assert_eq(ok, false, expected)
	helpers.assert_contains(err, "source_store_operations_contract.lua")
	helpers.assert_contains(err, expected)
end

--- A bounded read that answers one file its own way, the others from a table.
local function reading(files, name, text, status)
	return function(path)
		if path == FOLDER .. name then return text, status end
		return files[path:sub(#FOLDER + 1)], "ok"
	end
end

--- What the picker lists.
local function saved_cases(helpers, Store)
	helpers.it("lists every saved source with its name and why it cannot be emulated", function()
		local operations, trace = picker_store(Store, {
			["a.toml"] = "Mine", ["a.compiled.json"] = COMPILED .. (" "):rep(64 * 4 - #COMPILED),
			["b.toml"] = "Plain", ["c.toml"] = "Neo", ["c.compiled.json"] = '{"format":"compiled-x","version":3,"refused":true}',
			["nav.toml"] = "Nav", ["d.keylayout"] = "K", ["Copy of a.toml"] = "Copy",
		})
		helpers.assert_eq(operations.saved("Mine"), {
			{ file = "a.toml", name = "Mine", emulable = true, composed = true },
			{ file = "b.toml", name = "Plain", emulable = false, composed = false, reason = "not_compiled" },
			{ file = "c.toml", name = "Neo", emulable = false, composed = false, reason = "refused" },
		})
		helpers.assert_eq(trace.levels, {}, "a source saved without a compiled form is not a problem")
	end)

	helpers.it("lists a source it cannot read under its file name", function()
		for label, text in pairs({ syntax = "broken", scalar = "flat", nameless = "nameless", blank = " \t",
			size = ("x"):rep(65) }) do
			local operations, trace = picker_store(Store, { ["a.toml"] = text, ["a.compiled.json"] = COMPILED })
			helpers.assert_eq(operations.saved(text),
				{ { file = "a.toml", name = "a.toml", emulable = false, composed = false, reason = "unreadable" } }, label)
			helpers.assert_eq(trace.levels, { "warn" }, label)
		end
		local cut = picker_store(Store, { ["a.toml"] = "Mine" }, { read_bounded = function() return "Mi", "too_large" end })
		helpers.assert_eq(cut.saved()[1].reason, "unreadable", "a text cut short is not read")
		local none = picker_store(Store, { ["a.toml"] = "Mine" }, { read_bounded = function() return nil, "ok" end })
		helpers.assert_eq(none.saved()[1].reason, "unreadable", "no text is not read")
		local numbered = picker_store(Store, { ["a.toml"] = "x" }, { decode_toml = function() return { layout = { name = 5 } } end })
		helpers.assert_eq(numbered.saved()[1].reason, "unreadable", "a name is a text")
	end)

	helpers.it("lists a source whose compiled form is unusable as not compiled", function()
		for label, compiled in pairs(UNUSABLE) do
			local operations, trace = picker_store(Store, { ["a.toml"] = "Mine", ["a.compiled.json"] = compiled })
			helpers.assert_eq(operations.saved(),
				{ { file = "a.toml", name = "Mine", emulable = false, composed = false, reason = "not_compiled" } }, label)
			helpers.assert_eq(trace.levels, { "warn" }, label)
		end
	end)

	helpers.it("lists nothing without a folder, and raises when the folder cannot be read", function()
		local empty = picker_store(Store, {}, { list_names = function() return nil, nil end })
		helpers.assert_eq(empty.saved(), {})
		local operations, trace = picker_store(Store, {}, { list_names = function() return nil, "denied" end })
		helpers.assert_eq({ pcall(operations.saved) }, { false, "the saved layout sources could not be listed: denied" })
		helpers.assert_eq(trace.levels, { "error" })
		for _, port in ipairs({ "list_names", "decode_toml", "decode_json" }) do
			local unported = picker_store(Store, {}, { [port] = false })
			assert_blames_caller(helpers, function() unported.saved() end, "env." .. port .. " is required")
		end
		assert_blames_caller(helpers, function() Store.new({ settings = {} }) end, "env.read_bounded is required")
	end)
end

--- What the picker emulates.
local function payload_cases(helpers, Store)
	helpers.it("gives the composer a saved source with what was compiled from it", function()
		local operations = picker_store(Store, { ["a.toml"] = "é", ["a.compiled.json"] = COMPILED })
		helpers.assert_eq({ operations.saved_payload("a.toml") }, { { source = "é", keylayout = "<k/>", emulation = "{}" } })
	end)

	helpers.it("opens a saved source again without what was compiled from it", function()
		local operations = picker_store(Store, { ["a.toml"] = "é", ["l.toml"] = "\233" })
		helpers.assert_eq({ operations.saved_text("a.toml") }, { "é" })
		for _, case in ipairs({ { nil, "not a saved layout source name" }, { "../a.toml", "not a saved layout source name" },
			{ "none.toml", "none.toml is unreadable (absent)" }, { "l.toml", "l.toml is unreadable" } }) do
			local text, detail = operations.saved_text(case[1])
			helpers.assert_eq(text, nil, tostring(case[1]))
			helpers.assert_contains(detail, case[2])
		end
	end)

	helpers.it("says why a saved source is not emulated", function()
		local files = { ["a.toml"] = "A", ["nav.toml"] = "N", ["nav.compiled.json"] = COMPILED, ["l.toml"] = "\233",
			["l.compiled.json"] = COMPILED, ["r.toml"] = "R", ["big.toml"] = ("x"):rep(65),
			["r.compiled.json"] = '{"format":"compiled-x","version":3,"refused":true}' }
		local operations = picker_store(Store, files)
		for _, case in ipairs({ { nil, "not a saved layout source name" }, { "../a.toml", "not a saved layout source name" },
			{ "nav.toml", "not a saved layout source name" }, { "none.toml", "the saved layout source none.toml is unreadable (absent)" },
			{ "big.toml", "unreadable (too_large)" }, { "l.toml", "l.toml is unreadable" },
			{ "a.toml", "the saved layout source a.toml has no compiled form" }, { "r.toml", "cannot emulate r.toml" } }) do
			local payload, detail = operations.saved_payload(case[1])
			helpers.assert_eq(payload, nil, tostring(case[1]))
			helpers.assert_contains(detail, case[2])
		end
	end)

	helpers.it("emulates nothing from a file read in part or not at all", function()
		local files = { ["a.toml"] = "A", ["a.compiled.json"] = COMPILED }
		for name, text in pairs(files) do
			for _, answer in ipairs({ { text, "too_large" }, { nil, "ok" } }) do
				local operations = picker_store(Store, files, { read_bounded = reading(files, name, answer[1], answer[2]) })
				local payload, detail = operations.saved_payload("a.toml")
				helpers.assert_eq(payload, nil, name)
				helpers.assert_contains(detail, "unreadable (" .. answer[2] .. ")", name)
			end
		end
	end)

	helpers.it("says what is wrong with an unusable compiled form", function()
		for label, expected in pairs({ format = "version 3", version = "version 3", syntax = "version 3", scalar = "version 3",
			content = "compiled keylayout", size = "unreadable (too_large)" }) do
			local operations = picker_store(Store, { ["a.toml"] = "A", ["a.compiled.json"] = UNUSABLE[label] })
			local payload, detail = operations.saved_payload("a.toml")
			helpers.assert_eq(payload, nil, label)
			helpers.assert_contains(detail, expected, label)
		end
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Store = require("layouts.engine.composer.source_store")
	helpers.describe("layout source store operations (shared contract)", function()
		open_cases(helpers, Store)
		save_cases(helpers, Store)
		export_cases(helpers, Store)
		saved_cases(helpers, Store)
		payload_cases(helpers, Store)
	end)
end

return M
