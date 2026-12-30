--- tests/unit/hotstrings/engine/common/personal/test_damaged_line_load.lua

--- ==============================================================================
--- MODULE: A Damaged Line of the Personal File Costs Only Itself (Linux)
--- DESCRIPTION:
--- One line the reader refuses used to refuse the whole personal file, and at
--- startup every hotstring with it. The loader now registers every other line,
--- names the damaged one by its number and leaves the file as it is.
--- ==============================================================================

local helpers = require("tests.helpers")

local LOGGER = "core.logger.engine.logger"
local RELOADED = { "hotstrings.engine.loader", "hotstrings.engine.catalogue.readable_source", "hotstrings.engine.catalogue.damaged_files" }

local DAMAGED = {
	{ name = "a half character", line = '"secretword" = { output = "\\uD800" }' },
	{ name = "a forbidden escape", line = '"secretword" = "bad \\q"' },
	{ name = "a literal text never closed", line = "\"secretword\" = { output = 'unclosed }" },
	{ name = "a literal key never closed by an equals sign", line = "'secretword = 'x'" },
	{ name = "a text going on after its closing apostrophe",
		line = "'secretword' = { output = 'it''s', is_word = true }" },
	{ name = "a trigger written twice", line = '"zzfirst" = { output = "secretword" }' },
	{ name = "a line cut short after its equals sign", line = '"secretword" =' },
	{ name = "an equals sign without a name", line = "= secretword =" },
	{ name = "a text without its quotes", line = '"secretword" = by the way' },
	{ name = "a line that is no assignment", line = "secretword [" },
}

local function row(trigger)
	return '"' .. trigger .. '" = { output = "y", is_word = false, auto_expand = false }'
end

local function source(damaged)
	return table.concat({ "[_meta]", 'sections_order = ["a"]', "[[a]]", row("zzfirst"), damaged, row("zzlast"), "" }, "\n")
end

local function write(path, content)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(content))
	assert(handle:close())
end

local function read(path)
	local handle = assert(io.open(path, "rb"))
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Loads one file named `name` holding `content`, with every log line kept.
local function load(name, content, body)
	local directory = os.tmpname()
	os.remove(directory)
	assert(os.execute("mkdir -p '" .. directory .. "'"))
	local path = directory .. "/" .. name
	write(path, content)
	local lines, previous = {}, {}
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "warn", "error" }) do
		logger[level] = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
	end
	for _, module in ipairs(RELOADED) do previous[module], package.loaded[module] = package.loaded[module], nil end
	previous[LOGGER], package.loaded[LOGGER] = package.loaded[LOGGER], logger
	local ok, problem = pcall(function()
		body(require("hotstrings.engine.loader").load_catalogue({ path }), path, table.concat(lines, "\n"))
	end)
	for _, module in ipairs(RELOADED) do package.loaded[module] = previous[module] end
	package.loaded[LOGGER] = previous[LOGGER]
	os.remove(path)
	os.remove(directory)
	if not ok then error(problem, 0) end
end

local function triggers(catalogue)
	local out = {}
	for _, mapping in ipairs(catalogue.mappings) do out[#out + 1] = mapping.trigger end
	return table.concat(out, ",")
end

--- What the reader keeps and refuses of a text, on its own.
local function reader_cases()
	helpers.it("keeps the trigger of a skipped line free for a later one", function()
		local Reader = require("core.text.engine.toml_codec.reader")
		for _, junk in ipairs({ "'it''s'", "'it' x" }) do
			local document, committed = Reader.parse_text(source("'a' = { output = " .. junk .. " }\n" .. row("a")))
			helpers.assert_eq(committed, true)
			helpers.assert_eq(#document.sections.a.entries, 3, junk)
			helpers.assert_eq(table.concat(document.refused_lines or {}, ","), "5", junk)
		end
		local _, committed = Reader.parse_text(source('"a" = { output = "x" y, is_word = true }'))
		helpers.assert_eq(committed, false, "the same after a basic text refuses the file")
	end)

	helpers.it("tells no line that TOML accepts, whoever reads it", function()
		local Reader = require("core.text.engine.toml_codec.reader")
		for _, line in ipairs({ '"a" = { is_word = true }', '"a" = 5', '"a" = [1, 2]', '"a" = [\n1,\n2]', '"a" = 2026-12-29',
			'"a" = 2026-12-29 10:20:30', '"a" = 07:32:00', '"a" = +1_000.5e-3', '"a" = 0x1F', '"a" = -inf', '"a" = nan',
			'"a" = true # note', "# = = =", '[other.table]\na.b = 5\nkey = 5\nlist = [1]' }) do
			local document, committed = Reader.parse_text(source(line))
			helpers.assert_eq(committed, true, line)
			helpers.assert_nil(document.refused_lines, line)
		end
	end)

	helpers.it("names a damaged line of the metadata and of a table nobody reads", function()
		local Reader = require("core.text.engine.toml_codec.reader")
		for _, header in ipairs({ "[_meta]", "[_meta.sections]", "[_meta.sections.a]", "[_meta.section_delays]", "[other.table]" }) do
			for _, junk in ipairs({ "broken", "delay =", "= 5", "delay = soon" }) do
				local document, committed = Reader.parse_text(header .. "\n" .. junk .. "\n[[a]]\n" .. row("zzlast") .. "\n")
				helpers.assert_eq(committed, true, header .. " " .. junk)
				helpers.assert_eq(document.refused_lines, { 2 }, header .. " " .. junk)
				helpers.assert_eq(#document.sections.a.entries, 1)
			end
		end
	end)
end

--- What the loader and the Studio make of a whole file.
local function file_cases()
	for _, case in ipairs(DAMAGED) do
		helpers.it("costs only itself: " .. case.name, function()
			local content = source(case.line)
			load("personal_hotstrings.toml", content, function(catalogue, path, logged)
				helpers.assert_eq(catalogue.committed, true, "the startup catalogue is published")
				helpers.assert_eq(triggers(catalogue), "zzfirst,zzlast")
				helpers.assert_true(logged:find("Line(s) 5 ", 1, true) ~= nil, "the line number is told: " .. logged)
				helpers.assert_true(logged:find("secretword", 1, true) == nil, "the text is withheld")
				helpers.assert_eq(read(path), content, "the file keeps its bytes")
			end)
		end)
	end

	helpers.it("shows the Studio the other hotstrings, and writes nothing", function()
		local content = source(DAMAGED[2].line)
		load("personal_hotstrings.toml", content, function(_, path)
			local ports = require("hotstrings.engine.catalogue.studio_ports").ports({
				config = {}, terminators = {}, word_reset = {},
			})
			local document, committed = ports.parse(path)
			helpers.assert_eq(committed, true)
			helpers.assert_eq(#document.sections.a.entries, 2)
			helpers.assert_eq(read(path), content)
		end)
	end)

	helpers.it("leaves a shipped file with such a line refused", function()
		local Paths = require("core.fs.engine.paths")
		local shared = Paths.shared
		-- The temporary folder of the file stands for the shipped catalogue: the one os.tmpname
		-- names, which follows no TMPDIR in LuaJIT.
		local beside = os.tmpname()
		os.remove(beside)
		Paths.shared = function(rel)
			if rel == "hotstrings/data/catalogue" then return beside:match("^(.*)/") end
			return shared(rel)
		end
		local ok, problem = pcall(load, "magickey.toml", source(DAMAGED[1].line), function(catalogue)
			helpers.assert_eq(catalogue.committed, false)
			helpers.assert_eq(#catalogue.mappings, 0)
		end)
		Paths.shared = shared
		if not ok then error(problem, 0) end
	end)
end

helpers.describe("personal file at load: a damaged line (personal-damaged-line-load)", function()
	reader_cases()
	file_cases()
end)
