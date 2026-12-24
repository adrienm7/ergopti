--- _shared/tests/lua/core_text/toml_writer_documents_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Documents Contract
--- DESCRIPTION:
--- The exact hotstrings document the shared writer produces from a data
--- structure, and how a whole-file write commits, creates or refuses it.
---
--- FEATURES & RATIONALE:
--- 1. Complete payloads are compared, not fragments: the AutoHotkey editor and
---    the readers share this on-disk format, so one stray line is a regression.
--- 2. Numbers are chosen so Lua 5.4 and LuaJIT print them alike; a float with an
---    integral value would read "15.0" on one runtime and "15" on the other.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer_publication_contract")
local pack = Fixture.pack
local TARGET = Fixture.TARGET
local HEADER_KEY = "menu.hotstrings.personal_header"
local FAILURE = "Erreur lors de la publication : "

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

--- The document of one entry in section "s", reduced to its entry line.
local function entry_line(helpers, entry)
	local text = render(helpers, { meta = { description = "d" }, sections_order = { "s" }, sections = { s = { entries = { entry } } } })
	local head = lines("[_meta]", 'description = "d"', 'sections_order = ["s"]', "[_meta.sections]", 's = "s"', "[[s]]")
	helpers.assert_eq(text:sub(1, #head), head, "the entry sits under its section")
	return text:sub(#head + 2)
end

local function register_shape(helpers)
	local describe, it, eq = helpers.describe, helpers.it, helpers.assert_eq

	describe("toml writer documents: layout", function()
		it("writer documents a full configuration in one fixed order", function()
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
		end)

		it("writer documents tolerate absent or mistyped parts", function()
			local empty = lines("[_meta]", 'description = "<' .. HEADER_KEY .. '>"', "sections_order = []")
			for index, data in ipairs({ false, "text", {}, { sections_order = "s", sections = "s", meta = "m" }, { meta = {} },
				{ sections = { s = { entries = {} } } },
				{ meta = { delay = "1", color = 5, show_tooltip = "yes", priority = "high", section_delays = "none" } },
				{ meta = { section_delays = {} } }, { meta = { section_delays = { [1] = 2, name = "slow" } } } }) do
				eq(render(helpers, data), empty, "document " .. index)
			end
			eq(render(helpers, nil), empty, "no data at all")
			eq(render(helpers, { meta = { description = "d", section_delays = { only = 40 } } }),
				lines("[_meta]", 'description = "d"', "sections_order = []", "[_meta.section_delays]", "only = 40"))
			-- A separator is an order mark only, even when a section borrows its name.
			eq(render(helpers, { meta = { description = "d" }, sections_order = { "-" }, sections = { ["-"] = { entries = {} } } }),
				lines("[_meta]", 'description = "d"', 'sections_order = ["-"]'))
			eq(render(helpers, { meta = { description = "d", show_tooltip = false }, sections_order = { "s" }, sections = { s = 1 } }),
				lines("[_meta]", 'description = "d"', "show_tooltip = false", 'sections_order = ["s"]'))
		end)

		it("writer documents the description of the interface language", function()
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
		end)
	end)

	describe("toml writer documents: entries", function()
		it("writer documents every entry flag and optional field", function()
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
		end)

		it("writer documents one spelling for every key token", function()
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
		end)
	end)
end

local function register_commits(helpers)
	local describe, it, eq = helpers.describe, helpers.it, helpers.assert_eq
	local DATA = { meta = { description = "d" } }
	local PAYLOAD = lines("[_meta]", 'description = "d"', "sections_order = []")
	local SCHEMA_REFUSAL = "configuration schema admission refused"

	--- Runs one write and returns its values, the adapter calls and log levels.
	local function write(adapter, calls, options, ...)
		local arguments, result, levels, text = pack(...), nil, nil, nil
		Fixture.with_writer(options or {}, function(writer, env)
			result = pack(writer.write(TARGET, DATA, adapter, arguments[1], arguments[2], arguments[3]))
			levels = env.take_levels(); text = env.last_text
		end)
		return result, calls and Fixture.call_names(calls), levels, text
	end

	describe("toml writer documents: commits", function()
		it("writer documents refuse an invalid path before any work", function()
			local adapter, calls = Fixture.recording_adapter(nil, { write = true })
			Fixture.with_writer({}, function(writer, env)
				for _, path in ipairs({ "", 7, false }) do
					eq(pack(writer.write(path, DATA, adapter)), { count = 2, false, "Invalid path provided." })
					eq(env.take_levels(), "error")
				end
			end)
			eq(calls, {})
		end)

		it("writer documents reach the disk and report their failure to the user", function()
			for _, mode in ipairs({ "native", "stdio" }) do
				local disk = Fixture.virtual_disk({ [TARGET] = "old" }, mode)
				local result, _, levels = write(nil, nil, { disk = disk })
				eq(result, { count = 3, true, nil, PAYLOAD }); eq(disk.files, { [TARGET] = PAYLOAD }); eq(levels, "debug info")
				disk = Fixture.virtual_disk({ [TARGET] = "old" }, mode)
				disk.faults.rename = function() return nil, "held" end
				local text
				result, _, levels, text = write(nil, nil, { disk = disk })
				eq(result, { count = 2, false, FAILURE .. "rename failed: held" }); eq(disk.files, { [TARGET] = "old" })
				eq(levels, "debug error"); helpers.assert_contains(text, "rename failed: held")
			end
		end)

		it("writer documents honour the source a caller read", function()
			local adapter, calls = Fixture.recording_adapter("old", { write = true, write_if_unchanged = true })
			local result, names = write(adapter, calls, nil, nil, { status = "ok", content = "old" })
			eq(result, { count = 3, true, nil, PAYLOAD }); eq(names, "read_with_status write_if_unchanged")
			adapter, calls = Fixture.recording_adapter("newer", { write = true })
			result, names = write(adapter, calls, nil, nil, { status = "ok", content = "old" })
			eq(result, { count = 2, false, FAILURE .. "source changed before publication: ok" }); eq(names, "read_with_status")
			-- Without a source the write is unconditional, whatever the adapter offers.
			adapter, calls = Fixture.recording_adapter("old", { write = true, write_if_unchanged = true })
			result, names = write(adapter, calls)
			eq(result, { count = 3, true, nil, PAYLOAD }); eq(names, "write")
		end)

		it("writer documents create a file only when it is absent", function()
			local created = { count = 3, true, nil, PAYLOAD }
			for index, case in ipairs({
				{ Fixture.answer(true), created },
				{ Fixture.answer(false, "exists"), { count = 3, true } },
				{ Fixture.answer(false, "error", "read-only folder"), { count = 2, false, FAILURE .. "read-only folder" } },
				{ Fixture.answer(false, "error"), { count = 2, false, FAILURE .. "error" } },
				{ Fixture.answer(1, "unproven"), { count = 2, false, FAILURE .. "unproven" } },
			}) do
				local adapter, calls = Fixture.recording_adapter(nil, { create_if_absent = case[1], write = true })
				local result, names = write(adapter, calls, nil, true)
				eq(result, case[2], "creation " .. index); eq(names, "create_if_absent", "creation " .. index)
				eq(calls[1], { name = "create_if_absent", count = 2, TARGET, PAYLOAD })
			end
			-- A driver without a creation method still creates an absent file.
			local plain, plain_calls = Fixture.recording_adapter(nil, { write = true })
			eq((write(plain, nil, nil, true)), created); eq(Fixture.call_names(plain_calls), "read_with_status write")
			local disk = Fixture.virtual_disk({}, "stdio")
			eq((write(nil, nil, { disk = disk }, true)), created); eq(disk.files, { [TARGET] = PAYLOAD })
			-- It must refuse an existing one: a creation never replaces the user's file.
			local kept = { count = 2, false, FAILURE .. "source changed before publication: ok" }
			plain, plain_calls = Fixture.recording_adapter("the user's own", { write = true })
			eq((write(plain, nil, nil, true)), kept); eq(Fixture.call_names(plain_calls), "read_with_status")
			for _, mode in ipairs({ "native", "stdio" }) do
				disk = Fixture.virtual_disk({ [TARGET] = "the user's own" }, mode)
				eq((write(nil, nil, { disk = disk }, true)), kept, mode)
				eq(disk.files, { [TARGET] = "the user's own" }, mode)
				-- Nor may a source the caller read turn the creation into a replacement.
				eq((write(nil, nil, { disk = disk }, true, { status = "ok", content = "the user's own" })), kept, mode)
				eq(disk.files, { [TARGET] = "the user's own" }, mode)
			end
			for raised, cause in pairs({ ["create broke"] = "create broke", [true] = "true" }) do
				local adapter, calls = Fixture.recording_adapter(nil, { create_if_absent = Fixture.raiser(raised), write = true })
				local result, names = write(adapter, calls, nil, true)
				eq(result, { count = 2, false, FAILURE .. cause }, "a raised value never acknowledges and names its cause")
				eq(names, "create_if_absent")
			end
			-- Only a literal request takes the creation route.
			for _, request in ipairs({ false, 1 }) do
				local adapter, calls = Fixture.recording_adapter(nil, { create_if_absent = true, write = true })
				local result, names = write(adapter, calls, nil, request)
				eq(result, created); eq(names, "write")
			end
		end)

		it("writer documents create a registered configuration through its journal", function()
			-- An existing current file is acknowledged and never rewritten.
			local journal = Fixture.open_journal()
			local adapter, calls = Fixture.recording_adapter("current", { create_if_absent = true, write_if_unchanged_admitted = true })
			local result, names, levels = write(adapter, calls, { journal = journal }, true)
			eq(result, { count = 3, true }); eq(names, "read_with_status"); eq(levels, "debug info")
			eq(journal.calls, { { path = TARGET, status = "ok", content = "current", candidate = "current", operation = "publish", adapter = adapter } })

			-- An absent one is created through the admitted publication.
			journal = Fixture.open_journal()
			adapter, calls = Fixture.recording_adapter(nil, { create_if_absent = true, write_if_unchanged_admitted = true })
			result, names = write(adapter, calls, { journal = journal }, true)
			eq(result, { count = 3, true, nil, PAYLOAD }, "a creation returns the payload it committed")
			eq(names, "read_with_status read_with_status write_if_unchanged_admitted")
			eq({ calls[3][2], calls[3][3] }, { PAYLOAD, { status = "absent" } })
			eq(journal.calls[1], { path = TARGET, status = "absent", candidate = PAYLOAD, operation = "publish", adapter = adapter })
			adapter = Fixture.recording_adapter(nil, { write_if_unchanged_admitted = Fixture.answer(false, "held") })
			eq((write(adapter, nil, { journal = Fixture.open_journal() }, true)), { count = 2, false, FAILURE .. "held" })

			-- An unreadable one keeps the read failure.
			for index, case in ipairs({ { Fixture.answer(nil, "error", "locked"), "locked" }, { Fixture.answer(nil, "error"), "classified read failed" } }) do
				adapter, calls = Fixture.recording_adapter(nil, { read_with_status = case[1], write_if_unchanged_admitted = true })
				result, names = write(adapter, calls, { journal = Fixture.open_journal() }, true)
				eq(result, { count = 2, false, case[2] }, "unreadable " .. index); eq(names, "read_with_status")
			end

			for index, change in ipairs({
				function(j) j.refuse.read = true end, function(j) j.refuse.publish = true end, function(j) j.closed.publish = false end,
			}) do
				journal = Fixture.open_journal(); change(journal)
				adapter, calls = Fixture.recording_adapter("current", { create_if_absent = true, write_if_unchanged_admitted = true })
				result, names = write(adapter, calls, { journal = journal }, true)
				eq(result, { count = 2, false, SCHEMA_REFUSAL }, "journal refusal " .. index)
				eq(names, index == 1 and "" or "read_with_status", "journal refusal " .. index)
			end
			-- An acknowledged file must still be admitted when it is acknowledged.
			journal = Fixture.open_journal()
			local checks = 0
			local capture = journal.capture
			journal.capture = function(...)
				local _, snapshot = capture(...)
				return function() checks = checks + 1; return checks == 1 end, snapshot
			end
			adapter = Fixture.recording_adapter("current", {})
			eq(write(adapter, nil, { journal = journal }, true)[1], false, "an admission lost after the read acknowledges nothing")
		end)

		it("writer documents refuse to create after the journal was replaced", function()
			local journal = Fixture.open_journal()
			local adapter, calls = Fixture.recording_adapter("current", {})
			Fixture.with_writer({ journal = journal }, function(writer)
				package.loaded["settings.engine.migration.migrate"] = {}
				eq(pack(writer.write(TARGET, DATA, adapter, true)), { count = 2, false, SCHEMA_REFUSAL })
			end)
			eq(calls, {}, "a replaced journal is refused before any read")
		end)

		it("writer documents keep the user's own bytes when asked to", function()
			local source = '# my notes\n[_meta]\ndescription = "d"\nsections_order = ["s"]\n[_meta.sections]\ns = "s"\n[[s]]\n"t" = "old" # why\n'
			local data = { meta = { description = "d" }, sections_order = { "s" },
				sections = { s = { description = "s", entries = {
					{ trigger = "t", output = "a\nb{esc}", is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false } } } } }
			local expected = { status = "ok", content = source }
			local function preserve(flag, template, given)
				local adapter, calls = Fixture.recording_adapter(source, { write = true, write_if_unchanged = true })
				local result
				data.sections.s.entries[1].template = template
				Fixture.with_writer({}, function(writer)
					result = pack(writer.write(TARGET, data, adapter, false, given or expected, flag))
				end)
				return result, calls
			end
			local result, calls = preserve(true)
			local committed = calls[#calls][2]
			eq(result, { count = 3, true, nil, committed })
			helpers.assert_contains(committed, "# my notes\n"); helpers.assert_contains(committed, "# why\n")
			helpers.assert_contains(committed, "a{Enter}b{Escape}", "the same token spelling applies")
			result, calls = preserve(true, true)
			helpers.assert_contains(calls[#calls][2], "a{enter}b{esc}", "a template keeps its tokens")
			result, calls = preserve(1)
			helpers.assert_true(not result[3]:find("# my notes", 1, true), "only a literal request preserves the source")
			result, calls = preserve(true, nil, { status = "error" })
			eq(result, { count = 2, false, "invalid-personal-model" }); eq(calls, {})
		end)
	end)
end

function M.register(helpers)
	register_shape(helpers)
	register_commits(helpers)
end

return M
