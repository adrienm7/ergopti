--- _shared/tests/lua/core_text/toml_writer/documents_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Documents Contract
--- DESCRIPTION:
--- The exact hotstrings document the shared writer produces from a data structure.
---
--- FEATURES & RATIONALE:
--- 1. Complete payloads are compared, not fragments: the AutoHotkey editor and
---    the readers share this on-disk format, so one stray line is a regression.
--- 2. Numbers are chosen so Lua 5.4 and LuaJIT print them alike; a float with an
---    integral value would read "15.0" on one runtime and "15" on the other.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local pack, TARGET = Fixture.pack, Fixture.TARGET
local HEADER_KEY = "menu.hotstrings.personal_header"





-- =========================
-- =========================
-- ======= 1/ Layout =======
-- =========================
-- =========================

--- Writes one document through an adapter and returns the bytes it received.
local function render(helpers, data, options)
	local adapter, calls = Fixture.recording_adapter(nil, { write = true })
	local payload
	Fixture.with_writer(options or {}, function(writer)
		local result = pack(writer.write(TARGET, data, adapter))
		payload = calls[1] and calls[1][2]
		helpers.assert_eq(result, { count = 3, true, nil, payload }, "a commit returns the committed payload")
		helpers.assert_eq(calls, { { name = "write", count = 2, TARGET, payload } }, "one unconditional publication")
	end)
	return payload
end

local function lines(...) return table.concat({ ... }, "\n") end

local function full_configuration(helpers)
	local eq = helpers.assert_eq
	eq(render(helpers, {
		meta = { description = 'My "own" list', delay = 0.5, color = "#ff\"00", show_tooltip = true, priority = 7.9,
			section_delays = { zeta = 250, alpha = 0.25, [3] = 9, text = "no" } },
		sections_order = { "first", "-", "second", "missing", 12, "scalar" },
		sections = {
			first = { description = "The first", entries = { { trigger = "a", output = "b" }, { trigger = "c", output = "d" } } },
			second = { description = 5 },
			scalar = "not a section",
			["-"] = { entries = { { trigger = "never", output = "written" } } },
		},
	}), lines(
		"[_meta]",
		'description = "My \\"own\\" list"',
		"delay = 0.5",
		'color = "#ff\\"00"',
		"show_tooltip = true",
		"priority = 7",
		'sections_order = ["first", "-", "second", "missing", "scalar"]',
		"[_meta.sections]",
		'first = "The first"',
		'second = "second"',
		"[_meta.section_delays]",
		"alpha = 0.25",
		"zeta = 250",
		"[[first]]",
		'"a" = { output = "b", is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false }',
		'"c" = { output = "d", is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false }',
		"[[second]]"
	))
end

local function mistyped_parts(helpers)
	local eq = helpers.assert_eq
	local empty = lines("[_meta]", 'description = "<' .. HEADER_KEY .. '>"', "sections_order = []")
	for index, data in ipairs({ false, "text", {}, { sections_order = "s", sections = "s", meta = "m" }, { meta = {} },
		{ sections = { s = { entries = {} } } },
		{ meta = { delay = "1", color = 5, show_tooltip = "yes", priority = "high", section_delays = "none" } },
		{ meta = { section_delays = {} } }, { meta = { section_delays = { [1] = 2, name = "slow" } } } }) do
		eq(render(helpers, data), empty, "document " .. index)
	end
	eq(render(helpers, nil), empty, "no data at all")
	-- Enough names that no table order looks sorted by chance.
	local delays, sorted_lines = {}, { "[_meta]", 'description = "d"', "sections_order = []", "[_meta.section_delays]" }
	for index = 1, 26 do
		local name = string.char(96 + index)
		delays[name], sorted_lines[#sorted_lines + 1] = index, name .. " = " .. index
	end
	eq(render(helpers, { meta = { description = "d", section_delays = delays } }), table.concat(sorted_lines, "\n"))
	eq(render(helpers, { meta = { description = "d", section_delays = { only = 40 } } }),
		lines("[_meta]", 'description = "d"', "sections_order = []", "[_meta.section_delays]", "only = 40"))
	-- A separator is an order mark only, even when a section borrows its name.
	eq(render(helpers, { meta = { description = "d" }, sections_order = { "-" }, sections = { ["-"] = { entries = {} } } }),
		lines("[_meta]", 'description = "d"', 'sections_order = ["-"]'))
	eq(render(helpers, { meta = { description = "d", show_tooltip = false }, sections_order = { "s" }, sections = { s = 1 } }),
		lines("[_meta]", 'description = "d"', "show_tooltip = false", 'sections_order = ["s"]'))
end

local function description_language(helpers)
	local eq = helpers.assert_eq
	local function description(raw, locale, header)
		local text = render(helpers, { meta = { description = raw } }, { locale = locale, text = { [HEADER_KEY] = header } })
		return text:match('\ndescription = (.-)\nsections_order = %[%]$')
	end
	local localized = { fr = "Mes raccourcis", de = "Meine" }
	eq(description(localized, "de"), '"Meine"')
	eq(description(localized, "es"), '"Mes raccourcis"', "French is the fallback language")
	eq(description({ de = "Meine" }, "es"), '"<' .. HEADER_KEY .. '>"', "then the generic header")
	eq(description({ fr = 42 }, "fr"), '"42"')
	eq(description("plain", "de"), '"plain"')
	eq(description(42, "de"), '"<' .. HEADER_KEY .. '>"')
	-- A translation that answers nothing leaves an empty description.
	eq(description(nil, "de", false), '""')
end





-- ==========================
-- ==========================
-- ======= 2/ Entries =======
-- ==========================
-- ==========================

--- The document of one entry in section "s", reduced to its entry line.
local function entry_line(helpers, entry)
	local text = render(helpers, { meta = { description = "d" }, sections_order = { "s" }, sections = { s = { entries = { entry } } } })
	local head = lines("[_meta]", 'description = "d"', 'sections_order = ["s"]', "[_meta.sections]", 's = "s"', "[[s]]")
	helpers.assert_eq(text:sub(1, #head), head, "the entry sits under its section")
	return text:sub(#head + 2)
end

local function entry_fields(helpers)
	local eq = helpers.assert_eq
	local plain = '"t" = { output = "o", is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false'
	local function with(fields) fields.trigger, fields.output = "t", "o"; return entry_line(helpers, fields) end
	for index, case in ipairs({
		{ {}, plain .. " }" },
		{ { is_word = true }, (plain:gsub("is_word = false", "is_word = true")) .. " }" },
		{ { auto_expand = true }, (plain:gsub("auto_expand = false", "auto_expand = true")) .. " }" },
		{ { is_case_sensitive = true }, (plain:gsub("is_case_sensitive = false", "is_case_sensitive = true")) .. " }" },
		{ { final_result = true }, (plain:gsub("final_result = false", "final_result = true")) .. " }" },
		{ { is_case_sensitive_strict = true }, plain .. ", is_case_sensitive_strict = true }" },
		{ { is_case_sensitive_strict = 1 }, plain .. " }" },
		{ { template = true }, plain .. ", template = true }" },
		{ { template = 1 }, plain .. " }" },
		{ { enabled = false }, plain .. ", enabled = false }" },
		{ { enabled = true }, plain .. " }" },
		{ { alternatives = { "x", "y" }, pick = "random" }, plain .. ', alternatives = ["x", "y"], pick = "random" }' },
		{ { priority = 7.9 }, plain .. ", priority = 7 }" },
		{ { priority = "12" }, plain .. ", priority = 12 }" },
		{ { priority = "high" }, plain .. " }" },
		{ { is_case_sensitive_strict = true, template = true, enabled = false, pick = "all", priority = 3 },
			plain .. ', is_case_sensitive_strict = true, template = true, enabled = false, pick = "all", priority = 3 }' },
	}) do eq(with(case[1]), case[2], "entry " .. index) end
	-- A row the readers could not address is left out, its neighbours stay.
	for index, row in ipairs({ "text", 5, { output = "o" }, { trigger = 1, output = "o" }, { trigger = "t" }, { trigger = "t", output = 1 } }) do
		eq(entry_line(helpers, row), "", "malformed row " .. index)
	end
	eq(render(helpers, { meta = { description = "d" }, sections_order = { "s" }, sections = { s = { entries = "none" } } }),
		lines("[_meta]", 'description = "d"', 'sections_order = ["s"]', "[_meta.sections]", 's = "s"', "[[s]]"))
end

local function key_tokens(helpers)
	local eq = helpers.assert_eq
	local function output(text, template)
		return entry_line(helpers, { trigger = "t", output = text, template = template }):match('output = (.-), is_word')
	end
	for alias, canonical in pairs({
		esc = "Escape", escape = "Escape", bs = "BackSpace", backspace = "BackSpace", del = "Delete", delete = "Delete",
		["return"] = "Enter", enter = "Enter", left = "Left", right = "Right", up = "Up", down = "Down",
		home = "Home", ["end"] = "End", tab = "Tab", ESC = "Escape", BackSpace = "BackSpace",
		F13 = "F13", ["enter 2"] = "enter 2", ["key:left"] = "key:left",
	}) do
		eq(output("a{" .. alias .. "}b"), '"a{' .. canonical .. '}b"', "command token {" .. alias .. "}")
		eq(output("a{" .. alias .. "}b", true), '"a{' .. alias .. '}b"', "a template keeps its own {" .. alias .. "}")
	end
	local raw = "1\r\n2\r3\n4\t5\"6\\7{}"
	eq(output(raw), '"1{Enter}2{Enter}3{Enter}4{Tab}5\\"6\\\\7{}"')
	eq(output(raw, true), '"1{enter}2{enter}3{enter}4{tab}5\\"6\\\\7{}"', "a template gets its own line and tab tokens")
	eq(output("a{esc}{esc}\n\n", nil), '"a{Escape}{Escape}{Enter}{Enter}"', "every occurrence is rewritten")
	local text = entry_line(helpers, { trigger = '"{esc}\t', output = "o" })
	eq(text:match("^(.-) = "), '"\\"{Escape}{Tab}"', "triggers use the same spelling")
end

function M.register(helpers)
	local it = helpers.it
	helpers.describe("toml writer documents: layout", function()
		it("writer documents a full configuration in one fixed order", function() full_configuration(helpers) end)
		it("writer documents tolerate absent or mistyped parts", function() mistyped_parts(helpers) end)
		it("writer documents the description of the interface language", function() description_language(helpers) end)
	end)
	helpers.describe("toml writer documents: entries", function()
		it("writer documents every entry flag and optional field", function() entry_fields(helpers) end)
		it("writer documents one spelling for every key token", function() key_tokens(helpers) end)
	end)
end

return M
