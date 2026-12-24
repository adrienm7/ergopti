--- _shared/tests/lua/core_text/toml_writer_refusals_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Refusals Contract
--- DESCRIPTION:
--- When the shared writer must not touch a file, and what the user and the
--- caller then learn: the session fence, the registered creation rows and sparse
--- defaults, the case-twin notice, and the configuration journal's admission.
---
--- FEATURES & RATIONALE:
--- 1. The case-twin notice is timed: a save and its preflight refuse the same row
---    within one gesture. The clock is a value here, so both sides of the five
---    second bound are checked.
--- 2. The journal double is issued under the migration engine's source name (see
---    the publication fixture) and can withdraw one admission at any step, which
---    the genuine engine only does after a rare replacement.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer_publication_contract")
local pack, answer, raiser = Fixture.pack, Fixture.answer, Fixture.raiser
local TARGET = Fixture.TARGET
local WRITER = "core.text.engine.toml_codec.writer"
local MIGRATE = "settings.engine.migration.migrate"
local FILE_SYSTEM = "core.fs.adapters.file_system"
local BEFORE, AFTER = "[menu]\nsize = 1\n", "[menu]\nsize = 2\n"
local ROW = { section = "menu", key = "size", value = 2 }





-- =============================
-- =============================
-- ======= 1/ Registries =======
-- =============================
-- =============================

local function register_registries(helpers)
	local describe, it, eq = helpers.describe, helpers.it, helpers.assert_eq

	--- Runs a call that must raise on its caller and returns the bare message.
	local function raised(call)
		local text = tostring(helpers.assert_throws(call))
		local position, message = text:match("^(.-):%d+: (.*)$")
		helpers.assert_true(position and position:find("toml_writer_refusals_contract", 1, true), "the error blames the caller: " .. text)
		return message
	end

	describe("toml writer refusals: session fence", function()
		it("writer refusals fence every publication to a path until restart", function()
			Fixture.with_writer({}, function(writer)
				local source = { status = "ok", content = BEFORE }
				local fenced = "writes to this file are refused for the session: newer schema"
				local adapter, calls = Fixture.recording_adapter(BEFORE, { write = true, remove_if_unchanged = true, delete = true })
				helpers.assert_nil(writer.write_refusal(TARGET))
				writer.refuse_writes(TARGET, "newer schema")
				eq(writer.write_refusal(TARGET), "newer schema")
				eq(pack(writer.publish_if_unchanged(TARGET, AFTER, adapter, source)), { count = 2, false, fenced })
				eq(pack(writer.remove_if_unchanged(TARGET, adapter, source)), { count = 2, false, fenced })
				eq({ writer.write(TARGET, {}, adapter) }, { false, "Erreur lors de la publication : " .. fenced })
				eq(calls, {}, "a fenced file is not even read")
				helpers.assert_nil(writer.write_refusal(TARGET .. ".bak"), "a neighbour stays writable")
				eq({ writer.publish_if_unchanged(TARGET .. ".bak", AFTER, adapter, source) }, { true })
				writer.refuse_writes(TARGET, "failed migration")
				eq(writer.write_refusal(TARGET), "failed migration", "the latest reason is the one reported")
			end)
		end)

		it("writer refusals know one path whatever its separators", function()
			Fixture.with_writer({}, function(writer)
				writer.refuse_writes("C:\\Users\\\\me///config.toml", "newer schema")
				for _, spelling in ipairs({ "C:/Users/me/config.toml", "C:\\Users\\me\\config.toml", "C://Users/me\\\\config.toml" }) do
					eq(pack(writer.write_refusal(spelling)), { count = 1, "newer schema" }, spelling)
				end
				helpers.assert_nil(writer.write_refusal("C:/Usersme/config.toml"))
				-- A value that is not a path never borrows a path's refusal.
				writer.refuse_writes("5", "a file named 5"); writer.refuse_writes("nil", "a file named nil")
				helpers.assert_nil(writer.write_refusal(5)); helpers.assert_nil(writer.write_refusal(nil))
			end)
		end)

		it("writer refusals need a path and a reason", function()
			Fixture.with_writer({}, function(writer)
				for index, case in ipairs({ { nil, "why" }, { 5, "why" }, { "", "why" }, { TARGET, nil }, { TARGET, 5 }, { TARGET, "" } }) do
					eq(raised(function() writer.refuse_writes(case[1], case[2]); return nil end),
						"refuse_writes needs a path and a reason", "case " .. index)
				end
				helpers.assert_nil(writer.write_refusal(TARGET))
			end)
		end)
	end)

	describe("toml writer refusals: creation rows", function()
		local STAMP = { { section = "_meta", key = "schema_version", value = 3 }, { section = "_meta", key = "origin", value = "x" },
			{ section = "_meta", key = "fresh", value = false } }

		it("writer refusals registry adds its rows to a file it creates", function()
			Fixture.with_writer({}, function(writer)
				helpers.assert_nil(writer.create_rows(TARGET))
				local rows = {}
				for index, row in ipairs(STAMP) do rows[index] = { section = row.section, key = row.key, value = row.value, extra = 1 } end
				writer.set_create_rows("/virtual//config.toml", rows)
				rows[1].value, rows[4] = 9, { section = "late", key = "late", value = 1 }
				eq(writer.create_rows(TARGET), STAMP, "later edits of the caller's array do not reach the registry")
				local copy = writer.create_rows("\\virtual\\config.toml")
				copy[1].value, copy[2] = 9, nil
				eq(writer.create_rows(TARGET), STAMP, "nor do edits of a returned copy")
				helpers.assert_nil(writer.create_rows("/virtual/other.toml"))
				local adapter = Fixture.recording_adapter(nil, { write = true })
				eq({ writer.batch_write(TARGET, { ROW }, adapter) },
					{ true, nil, "\n[_meta]\nschema_version = 3\norigin = \"x\"\nfresh = false\n\n[menu]\nsize = 2\n" })
				writer.set_create_rows(TARGET, {})
				eq(writer.create_rows(TARGET), {}, "a new registration replaces the old one")
				writer.set_create_rows("5", STAMP); writer.set_create_rows("nil", STAMP)
				helpers.assert_nil(writer.create_rows(5)); helpers.assert_nil(writer.create_rows(nil))
			end)
		end)

		it("writer refusals registry names the malformed creation row", function()
			Fixture.with_writer({}, function(writer)
				for index, case in ipairs({ { nil, STAMP }, { 5, STAMP }, { "", STAMP }, { TARGET, nil }, { TARGET, "rows" } }) do
					eq(raised(function() writer.set_create_rows(case[1], case[2]); return nil end),
						"set_create_rows needs a path and an array of rows", "case " .. index)
				end
				for index, row in ipairs({ "row", 5, { key = "k", value = 1 }, { section = "", key = "k", value = 1 }, { section = 5, key = "k", value = 1 },
					{ section = "s", value = 1 }, { section = "s", key = "", value = 1 }, { section = "s", key = 5, value = 1 },
					{ section = "s", key = "k" }, { section = "s", key = "k", value = {} } }) do
					eq(raised(function() writer.set_create_rows(TARGET, { STAMP[1], row }); return nil end),
						"set_create_rows: row 2 must be { section, key, scalar value }", "row " .. index)
				end
				helpers.assert_nil(writer.create_rows(TARGET), "a refused registration leaves nothing")
			end)
		end)
	end)

	describe("toml writer refusals: sparse defaults", function()
		it("writer refusals registry keeps one neutral-value owner per file", function()
			local function owner(neutral)
				return { has_default = function(path) return path == "menu.size" end,
					sparse_operation = function(_, value)
						return { section = "menu", key = "size", value = value ~= neutral and value or nil, delete = value == neutral or nil }
					end }
			end
			Fixture.with_writer({}, function(writer)
				local first = owner(2)
				writer.set_sparse_defaults("/virtual//config.toml", first)
				writer.set_sparse_defaults(TARGET, first)
				local adapter = Fixture.recording_adapter(BEFORE, { write = true })
				eq({ writer.batch_write(TARGET, { ROW }, adapter) }, { true, nil, "[menu]\n" }, "a neutral value is not stored")
				eq({ writer.batch_write("/virtual/data.toml", { ROW }, adapter) }, { true, nil, AFTER }, "a data file keeps it explicit")
				helpers.assert_contains(helpers.assert_throws(function() writer.set_sparse_defaults(TARGET, owner(1)) end),
					"configuration sparse-default owner cannot be replaced")
				eq({ writer.batch_write(TARGET, { ROW }, adapter) }, { true, nil, "[menu]\n" }, "the first owner stays")
				local complete = "sparse defaults require a configuration path and a complete manifest reader"
				for index, case in ipairs({ { nil, first }, { 5, first }, { "", first }, { "/a", nil }, { "/a", "reader" },
					{ "/a", { has_default = first.has_default } }, { "/a", { sparse_operation = first.sparse_operation } } }) do
					helpers.assert_contains(helpers.assert_throws(function() writer.set_sparse_defaults(case[1], case[2]) end),
						complete, "case " .. index)
				end
			end)
		end)
	end)
end





-- ===================================
-- ===================================
-- ======= 2/ Case-Twin Notice =======
-- ===================================
-- ===================================

local function register_case_twins(helpers)
	local describe, it, eq = helpers.describe, helpers.it, helpers.assert_eq
	local TEXT = { ["dialog.config_save.case_twin"] = "{1} has a twin: {2}!", ["menu.global.clean_unused_keys"] = "Clean" }

	--- Runs body with a refuse(setting key, on_notice) that meets a case twin.
	local function with_twins(options, body)
		Fixture.with_writer({ text = options.text or TEXT }, function(writer, env)
			local shown = {}
			if options.reporter ~= false then
				writer.set_case_twin_reporter(options.reporter or function(...) shown[#shown + 1] = pack(...) end)
			end
			local function refuse(key, on_notice)
				local quoted = '"' .. key .. '"'
				local adapter = { read_with_status = function()
					return "[menu]\n" .. quoted .. " = 1\n" .. quoted:upper() .. " = 2\n", "ok"
				end }
				eq({ writer.prepare_batch(TARGET, { { section = "menu", key = key, value = 3 } }, adapter, nil, nil, on_notice) },
					{ false, "ambiguous batch key identity" })
			end
			body(writer, env, refuse, shown)
		end)
	end

	describe("toml writer refusals: case-twin notice", function()
		it("writer refusals notice names the refused setting literally", function()
			for index, case in ipairs({
				{ "{1} has a twin: {2}!", "menu.A%1B has a twin: Clean!" },
				{ "Use {2} for {1}.", "Use Clean for menu.A%1B." },
				{ "{2} {1}", "Clean menu.A%1B" },
				{ "Only {1}", "Only menu.A%1B" },
				{ "{1}", "menu.A%1B" },
			}) do
				with_twins({ text = { ["dialog.config_save.case_twin"] = case[1], ["menu.global.clean_unused_keys"] = "Clean" } },
					function(writer, env, refuse, shown)
						refuse("a%1b")
						eq(shown, { { count = 2, case[2], nil } }, "template " .. index)
						eq(env.take_levels(), "")
						eq(pack(writer.take_case_twin_notice()), { count = 1, "menu.A%1B" })
						eq(pack(writer.take_case_twin_notice()), { count = 1, nil }, "a notice is taken once")
					end)
			end
			-- A TOML key may spell a placeholder: it is part of the name, not of the text.
			with_twins({}, function(_, _, refuse, shown)
				refuse("a{2}b"); refuse("a{1}b")
				eq({ shown[1][1], shown[2][1] }, { "menu.A{2}B has a twin: Clean!", "menu.A{1}B has a twin: Clean!" })
			end)
			with_twins({ text = { ["dialog.config_save.case_twin"] = "A twin exists" } }, function(writer, env, refuse, shown)
				refuse("key")
				eq(shown, {}, "a notice that cannot name the setting is not shown"); eq(env.take_levels(), "error")
				helpers.assert_contains(env.last_text, "menu.KEY")
				helpers.assert_nil(writer.take_case_twin_notice())
			end)
		end)

		it("writer refusals notice appears once per gesture", function()
			with_twins({}, function(writer, env, refuse, shown)
				local function at(clock, key) env.clock = clock; refuse(key) end
				at(100, "key"); at(100, "key"); eq(#shown, 1, "the preflight and the save show one notice")
				at(104, "key"); eq(#shown, 1, "four seconds later it is the same gesture")
				env.clock = 108
				eq(writer.take_case_twin_notice(), "menu.KEY", "the suppressed refusal still counts as named")
				at(105, "key"); eq(#shown, 2, "the gap runs from the notice, not from the repeat")
				at(106, "other"); eq(#shown, 3, "another setting has its own notice")
				at(105, "other"); eq(#shown, 4, "a clock set back does not hide a notice")
				for _, case in ipairs({ { 0, "menu.OTHER" }, { 4, "menu.OTHER" }, { 5, nil }, { -1, nil } }) do
					at(200, "other"); env.clock = 200 + case[1]
					eq(writer.take_case_twin_notice(), case[2], "taken after " .. case[1] .. " s")
					helpers.assert_nil(writer.take_case_twin_notice(), "a stale notice is dropped too")
				end
			end)
		end)

		it("writer refusals notice is forgotten by the next batch", function()
			with_twins({}, function(writer, _, refuse)
				local function prepare(on_notice, row)
					return writer.prepare_batch(TARGET, { row or ROW }, { read_with_status = answer(BEFORE, "ok") }, nil, nil, on_notice)
				end
				refuse("key"); eq((prepare(nil)), true)
				helpers.assert_nil(writer.take_case_twin_notice(), "the latest ordinary batch had no twin")
				refuse("key"); eq((prepare(function() end)), true)
				eq(writer.take_case_twin_notice(), "menu.KEY", "a page's own batch leaves the historical notice")
			end)
			with_twins({}, function(writer, _, refuse, shown)
				refuse("key")
				local prepared = writer.prepare_batch(TARGET, { { section = "menu", key = "", value = 1 } }, { read_with_status = answer(BEFORE, "ok") })
				eq(prepared, false); eq(#shown, 1, "a refusal without a twin shows none")
				helpers.assert_nil(writer.take_case_twin_notice())
			end)
		end)

		it("writer refusals notice failures leave the generic message to the caller", function()
			for index, case in ipairs({
				{ reporter = false, levels = "" },
				{ reporter = raiser("notification centre gone"), levels = "error", detail = "notification centre gone" },
				{ reporter = answer(false), levels = "error", detail = "false" },
			}) do
				with_twins(case, function(writer, env, refuse)
					local acknowledged = 0
					refuse("key"); refuse("key", function() acknowledged = acknowledged + 1 end)
					eq(acknowledged, 0, "an unshown notice is not acknowledged, case " .. index)
					helpers.assert_nil(writer.take_case_twin_notice(), "case " .. index)
					eq(env.take_levels(), case.levels == "" and "" or "error error")
					if case.detail then helpers.assert_contains(env.last_text, case.detail) end
				end)
			end
			with_twins({ reporter = answer(nil) }, function(writer, _, refuse)
				refuse("key"); eq(writer.take_case_twin_notice(), "menu.KEY", "a reporter need not answer")
			end)
			Fixture.with_writer({}, function(writer)
				for _, reporter in ipairs({ false, "text" }) do
					helpers.assert_contains(helpers.assert_throws(function() writer.set_case_twin_reporter(reporter) end),
						"a case-twin reporter must be a function")
				end
			end)
		end)

		it("writer refusals notice follows the page that asked", function()
			with_twins({}, function(writer, env, refuse, shown)
				local acknowledged = 0
				local function acknowledge() acknowledged = acknowledged + 1 end
				refuse("key", acknowledge); refuse("key", acknowledge)
				eq(#shown, 2, "a page is answered each time"); eq(acknowledged, 2)
				helpers.assert_nil(writer.take_case_twin_notice(), "a page's notice is not the historical one")
				refuse("key"); eq(#shown, 3, "nor does it silence the ordinary notice")
				refuse("key", raiser("page closed")); eq(env.take_levels(), "error", "a failed acknowledgement is only logged")
				refuse("key", {}); eq(#shown, 5, "a page may omit both callbacks")

				local admitted = function() return true end
				refuse("key", { admit = admitted, acknowledge = acknowledge })
				eq(shown[6], { count = 2, "menu.KEY has a twin: Clean!", admitted }, "the reporter receives the page's admission")
				eq(acknowledged, 3)
				local answers = { true, false }
				for index, admit in ipairs({ function() return false end, function() return 1 end, raiser("gone"), "yes",
					setmetatable({}, { __call = function() return true end }),
					function() return table.remove(answers, 1) end }) do
					refuse("key", { admit = admit, acknowledge = acknowledge })
					eq(#shown, 6, "a closed page is not answered, case " .. index); eq(acknowledged, 3)
				end
				eq(answers, {}, "the page is asked again just before the notice")
				eq(env.take_levels(), "")
			end)
		end)
	end)
end





-- ==========================
-- ==========================
-- ======= 3/ Journal =======
-- ==========================
-- ==========================

local function register_journal(helpers)
	local describe, it, eq = helpers.describe, helpers.it, helpers.assert_eq
	local SOURCE = { status = "ok", content = "old" }
	local ADMITTED = { write_if_unchanged_admitted = function(_, _, _, _, admission) return admission() == true, "admission lost" end }

	--- The three replacements after which no earlier admission may stand.
	local REPLACEMENTS = {
		writer = function() package.loaded[WRITER] = {} end,
		migration = function() package.loaded[MIGRATE] = {} end,
		factory = function(journal) journal.owner.writer_admission_factory = function() end end,
	}

	local function admitted_adapter(source)
		return Fixture.recording_adapter(source, { write_if_unchanged_admitted = ADMITTED.write_if_unchanged_admitted })
	end

	describe("toml writer refusals: journal construction", function()
		local function construct(change)
			local journal = Fixture.open_journal()
			change(journal)
			local message
			Fixture.with_writer({ journal = journal, construct = function() message = tostring(helpers.assert_throws(function() require(WRITER) end)) end },
				function() end)
			return message
		end

		it("writer refusals accept only the canonical admission constructor", function()
			for index, case in ipairs({
				{ function(j) j.prepare_owner = function(owner) owner.writer_admission_factory = nil end end, "configuration admission constructor is unavailable" },
				{ function(j) j.prepare_owner = function(owner) setmetatable(owner, { __index = { writer_admission_factory = owner.writer_admission_factory } })
					owner.writer_admission_factory = nil end end, "configuration admission constructor is unavailable" },
				{ function(j) j.prepare_owner = function(owner) owner.writer_admission_factory = function() return owner, j.capture, j.read end end end,
					"configuration admission must come from its canonical constructor" },
				{ function(j) j.issue = function() return {}, j.capture, j.read end end, "configuration admission origin is invalid" },
				{ function(j) j.issue = function(owner) return owner, nil, j.read end end, "configuration admission origin is invalid" },
				{ function(j) j.issue = function(owner) return owner, j.capture, nil end end, "configuration admission origin is invalid" },
			}) do
				helpers.assert_contains(construct(case[1]), case[2], "constructor " .. index)
			end
			local journal = Fixture.open_journal()
			Fixture.with_writer({ journal = journal }, function(writer)
				helpers.assert_true(rawequal(journal.origin, writer), "the journal is issued to this writer")
				local origin, reader, publisher, preparation = journal.ports()
				helpers.assert_true(rawequal(origin, writer))
				eq({ reader, publisher, preparation }, { writer.read_classified, writer.publish_if_unchanged, writer.preparation_admission })
			end)
		end)

		it("writer refusals keep working without a driver logger or translations", function()
			local SHIM = "core.logger.engine.shim"
			for index, loader in ipairs({ raiser("no logger here"), raiser({}), answer(true) }) do
				local records, genuine = {}, package.loaded[SHIM]
				local shim = setmetatable({}, { __index = function(_, level) return function() records[#records + 1] = level end end })
				package.loaded[SHIM] = shim
				local called, detail = pcall(Fixture.with_writer, { modules = { ["core.logger.engine.logger"] = function() return loader() end } },
					function(writer) eq((writer.write("", {})), false) end)
				package.loaded[SHIM] = genuine
				if not called then error(detail, 0) end
				eq(records, { "error" }, "the shared shim logs instead, case " .. index)
			end
			for index, loader in ipairs({ raiser("no translations here"), raiser({}), answer(true) }) do
				local adapter, calls = Fixture.recording_adapter(nil, { write = true })
				Fixture.with_writer({ modules = { ["core.i18n.engine.i18n"] = function() return loader() end } }, function(writer)
					-- Any other language than French would answer another text.
					local localized = setmetatable({ fr = "Mes raccourcis" }, { __index = function() return "another language" end })
					writer.write(TARGET, { meta = { description = localized } }, adapter)
					writer.write(TARGET, {}, adapter)
				end)
				helpers.assert_contains(calls[1][2], 'description = "Mes raccourcis"', "French is the source language, case " .. index)
				helpers.assert_contains(calls[2][2], 'description = "menu.hotstrings.personal_header"', "a key stands for its text, case " .. index)
			end
		end)
	end)

	describe("toml writer refusals: registered reads", function()
		it("writer refusals admit a registered read before and after it", function()
			local function read(change, during)
				local journal = Fixture.open_journal()
				if change then change(journal) end
				local result
				local adapter, calls = Fixture.recording_adapter(nil, { read_with_status = function()
					if during then during(journal) end
					return "old", "ok", "detail"
				end })
				Fixture.with_writer({ journal = journal }, function(writer) result = pack(writer.read_classified(TARGET, adapter)) end)
				return result, #calls
			end
			local reader = "configuration schema reader admission refused"
			local source = "configuration source schema admission refused"
			local result, reads = read()
			eq(result, { count = 3, "old", "ok" }); eq(reads, 1)
			local seen
			result = read(function(j) j.read = function(...)
				local outer = pack(...)
				return function(...) seen = { outer[1], type(outer[2]), ... }; return true end
			end end)
			eq(result[1], "old"); eq(seen, { TARGET, "table", "old", "ok" }, "the journal judges the exact bytes read")
			result, reads = read(function(j) j.refuse.read = true end)
			eq(result, { count = 3, nil, "error", reader }); eq(reads, 0, "a refused destination is not read")
			for index, verdict in ipairs({ false, 1 }) do
				result, reads = read(function(j) j.closed.read = verdict end)
				eq(result, { count = 3, nil, "error", source }, "verdict " .. index); eq(reads, 1)
			end
			for name, replace in pairs(REPLACEMENTS) do
				result, reads = read(function(j)
					local issue = j.read
					j.read = function() replace(j); return issue() end
				end)
				eq(result, { count = 3, nil, "error", reader }, name .. " replaced before the read"); eq(reads, 0)
				result = read(nil, replace)
				eq(result, { count = 3, nil, "error", source }, name .. " replaced during the read")
			end
		end)
	end)

	describe("toml writer refusals: registered publications", function()
		local REFUSED = { count = 2, false, "configuration schema admission refused" }

		--- Publishes over "old" and returns the values and the adapter calls.
		local function publish(options)
			local journal = options.journal or Fixture.open_journal()
			local adapter, calls = admitted_adapter("old")
			if options.adapter then adapter = options.adapter(adapter, journal) or adapter end
			local result
			Fixture.with_writer({ journal = journal }, function(writer)
				if options.before then options.before(adapter, journal) end
				result = pack(writer.publish_if_unchanged(TARGET, "new", adapter, SOURCE, nil, options.admission))
			end)
			return result, calls, journal
		end

		it("writer refusals admit a registered publication up to its last step", function()
			local result, calls, journal = publish({})
			eq(result, { count = 1, true })
			eq(calls[2][3], SOURCE); helpers.assert_true(not rawequal(calls[2][3], SOURCE), "the source is detached from its caller")
			eq({ journal.calls[1].path, journal.calls[1].status, journal.calls[1].content, journal.calls[1].candidate, journal.calls[1].operation },
				{ TARGET, "ok", "old", "new", "publish" })

			journal = Fixture.open_journal(); journal.refuse.publish = true
			result, calls = publish({ journal = journal })
			eq(result, REFUSED); eq(calls, {}, "a refused publication is not even read")
			for index, verdict in ipairs({ false, 1 }) do
				journal = Fixture.open_journal(); journal.closed.publish = verdict
				eq((publish({ journal = journal })), { count = 2, false, "admission lost" }, "final verdict " .. index)
			end
			eq((publish({ admission = function() return true end })), { count = 1, true })
			eq((publish({ admission = function() return false end })), { count = 2, false, "admission lost" }, "the page still decides")

			result, calls = publish({ adapter = function(adapter)
				adapter.write_if_unchanged, adapter.write, adapter.write_if_unchanged_admitted = answer(true), answer(true), nil
			end })
			eq(result, { count = 2, false, "explicit file adapter has no final publication admission" }); eq(calls, {})
			-- An inherited method cannot be captured, so it cannot be trusted either.
			result = publish({ adapter = function(adapter)
				local inherited = adapter.write_if_unchanged_admitted
				adapter.write_if_unchanged_admitted = nil
				setmetatable(adapter, { __index = { write_if_unchanged_admitted = inherited } })
			end })
			eq(result, { count = 2, false, "explicit file adapter has no final publication admission" })
		end)

		it("writer refusals admit a registered file on the shared disk path", function()
			for _, mode in ipairs({ "native", "stdio" }) do
				local disk = Fixture.virtual_disk({ [TARGET] = "old" }, mode)
				Fixture.with_writer({ disk = disk, journal = Fixture.open_journal() }, function(writer)
					eq(pack(writer.publish_if_unchanged(TARGET, "new", nil, SOURCE)), { count = 1, true })
					eq(disk.files, { [TARGET] = "new" })
					eq(pack(writer.remove_if_unchanged(TARGET, nil, { status = "ok", content = "new" })), { count = 1, true })
					eq(disk.files, {})
				end)
			end
		end)

		it("writer refusals leave data files outside the journal", function()
			-- Without a registration nothing depends on which writer is published.
			Fixture.with_writer({}, function(writer)
				package.loaded[WRITER] = {}
				local adapter, calls = Fixture.recording_adapter("old", { write = true })
				eq({ writer.read_classified(TARGET, adapter) }, { "old", "ok" })
				eq((writer.write(TARGET, {}, adapter)), true)
				eq(Fixture.call_names(calls), "read_with_status write")
				adapter, calls = Fixture.recording_adapter(nil, { write = true })
				eq((writer.write(TARGET, {}, adapter, true)), true)
				eq(Fixture.call_names(calls), "read_with_status write")
			end)
		end)

		it("writer refusals drop an admission whose owner was replaced", function()
			for name, replace in pairs(REPLACEMENTS) do
				local journal = Fixture.open_journal()
				journal.on_capture = function() replace(journal) end
				local result, calls = publish({ journal = journal })
				eq(result, REFUSED, name .. " replaced during the capture"); eq(calls, {})
				journal = Fixture.open_journal()
				result = publish({ journal = journal, admission = function() replace(journal); return true end })
				eq(result, { count = 2, false, "admission lost" }, name .. " replaced at the final check")
			end
			for index, change in ipairs({
				function(adapter) adapter.read_with_status = answer("old", "ok") end,
				function(adapter) adapter.write_if_unchanged_admitted = answer(true) end,
				function() package.loaded[FILE_SYSTEM] = {} end,
			}) do
				local owned
				local result = publish({
					before = function(adapter) owned = adapter; package.loaded[FILE_SYSTEM] = adapter end,
					admission = function() change(owned); return true end,
				})
				eq(result, { count = 2, false, "admission lost" }, "adapter change " .. index)
			end
			-- An adapter that never was the native file system owes it nothing.
			local result = publish({ admission = function() package.loaded[FILE_SYSTEM] = {}; return true end })
			eq(result, { count = 1, true })
			result = publish({ before = function(adapter) package.loaded[FILE_SYSTEM] = adapter end })
			eq(result, { count = 1, true })
		end)

		it("writer refusals read a registered file before an unconditional write", function()
			local function write(source, methods, change)
				local journal = Fixture.open_journal()
				if change then change(journal) end
				methods.write_if_unchanged_admitted = ADMITTED.write_if_unchanged_admitted
				local adapter, calls = Fixture.recording_adapter(source, methods)
				local result
				Fixture.with_writer({ journal = journal }, function(writer) result = pack(writer.write(TARGET, {}, adapter)) end)
				return result, calls
			end
			local prefix = "Erreur lors de la publication : "
			-- A destination released after the read keeps that read as its precondition.
			local released, released_calls = write("old", { write_if_unchanged = true, write = true }, function(j) j.released.publish = true end)
			eq(released[1], true); eq(Fixture.call_names(released_calls), "read_with_status read_with_status write_if_unchanged")
			eq(released_calls[3][3], { status = "ok", content = "old" })
			for _, source in ipairs({ "old", false }) do
				local result, calls = write(source or nil, {})
				eq(result[1], true); eq(Fixture.call_names(calls), "read_with_status read_with_status write_if_unchanged_admitted")
				eq(calls[3][3], source and { status = "ok", content = "old" } or { status = "absent" }, "the bytes just read are the precondition")
			end
			local result, calls = write(nil, { read_with_status = answer(nil, "error", "locked") })
			eq(result, { count = 2, false, prefix .. "locked" }); eq(#calls, 1)
			result, calls = write("old", {}, function(j) j.refuse.read = true end)
			eq(result, { count = 2, false, prefix .. "configuration schema admission refused" }); eq(calls, {})
			for name, replace in pairs(REPLACEMENTS) do
				result, calls = write("old", {}, function(j)
					local issue = j.read
					j.read = function() replace(j); return issue() end
				end)
				eq(result, { count = 2, false, prefix .. "configuration schema admission refused" }, name); eq(calls, {}, name)
			end
		end)
	end)

	describe("toml writer refusals: prepared batches", function()
		--- Prepares one registered batch and hands its receipt to body.
		local function with_prepared(body)
			local journal = Fixture.open_journal()
			Fixture.with_writer({ journal = journal }, function(writer)
				local adapter, calls = admitted_adapter(BEFORE)
				local prepared, _, content, source = writer.prepare_batch(TARGET, { ROW }, adapter)
				eq({ prepared, content, source }, { true, AFTER, { status = "ok", content = BEFORE } })
				body(writer, journal, adapter, content, source, calls)
			end)
		end

		it("writer refusals know an authentic preparation from a copy", function()
			with_prepared(function(writer, journal, _, content, source)
				eq(writer.preparation_admission(TARGET, source, content)(), true)
				eq(writer.preparation_admission("/virtual/other.toml", source, content), false, "another destination")
				eq(writer.preparation_admission(TARGET, source, content .. "\n"), false, "another candidate")
				eq(writer.preparation_admission(TARGET, { status = "ok", content = BEFORE }, content), false, "a forged copy")
				for _, missing in ipairs({ false, "text" }) do
					eq(writer.preparation_admission(TARGET, missing, content), false, "no receipt at all")
				end
				eq(writer.preparation_admission(TARGET, nil, content), false, "a missing receipt is refused, not raised")
			end)
			Fixture.with_writer({}, function(writer)
				eq(pack(writer.preparation_admission(TARGET, { status = "ok", content = BEFORE }, AFTER)), { count = 1, nil }, "a data file has no journal")
				eq(pack(writer.preparation_admission(TARGET, nil, AFTER)), { count = 1, nil }, "with or without a source")
			end)
			for index, change in ipairs({
				function(source) source.status = "absent" end,
				function(source) source.content = "edited" end,
				function(source) setmetatable(source, {}) end,
				function(_, writer) writer.preparation_admission = function() end end,
				function(_, _, journal) journal.closed.prepare = false end,
				function(_, _, journal) REPLACEMENTS.writer(journal) end,
				function(_, _, journal) REPLACEMENTS.migration(journal) end,
				function(_, _, journal) REPLACEMENTS.factory(journal) end,
			}) do
				with_prepared(function(writer, journal, _, content, source)
					local admission = writer.preparation_admission(TARGET, source, content)
					eq(admission(), true)
					change(source, writer, journal)
					eq(admission(), false, "a changed receipt admits nothing, case " .. index)
				end)
			end
		end)

		it("writer refusals publish a preparation only in its own epoch", function()
			with_prepared(function(writer, _, adapter, content, source, calls)
				eq(pack(writer.publish_if_unchanged(TARGET, content, adapter, source)), { count = 1, true })
				eq(calls[#calls][2], AFTER)
			end)
			local epoch = { count = 2, false, "configuration preparation epoch refused" }
			with_prepared(function(writer, journal, adapter, content, source, calls)
				local before = #calls
				eq(pack(writer.publish_if_unchanged("/virtual/other.toml", content, adapter, source)), epoch)
				eq(pack(writer.publish_if_unchanged(TARGET, "other", adapter, source)), epoch)
				journal.closed.prepare = false
				eq(pack(writer.publish_if_unchanged(TARGET, content, adapter, source)), epoch)
				eq(#calls, before, "a refused epoch reaches no adapter")
			end)
			-- The epoch and the page are both asked again at the final step.
			for index, admission in ipairs({
				function(journal) journal.closed.prepare = false; return true end,
				function() return false end,
			}) do
				with_prepared(function(writer, journal, adapter, content, source)
					eq(pack(writer.publish_if_unchanged(TARGET, content, adapter, source, nil, function() return admission(journal) end)),
						{ count = 2, false, "admission lost" }, "final step " .. index)
				end)
			end
			-- A destination released since keeps its receipt, detached from the caller.
			with_prepared(function(writer, journal, adapter, content, source, calls)
				journal.released.publish = true
				eq(pack(writer.publish_if_unchanged(TARGET, content, adapter, source)), { count = 1, true })
				eq(calls[#calls][3], source)
				helpers.assert_true(not rawequal(calls[#calls][3], source), "a later caller edit cannot retarget the publication")
			end)
		end)
	end)

	describe("toml writer refusals: preparation memory", function()
		it("writer refusals forget a preparation its caller dropped", function()
			local journal = Fixture.open_journal()
			Fixture.with_writer({ journal = journal }, function(writer)
				local held = setmetatable({}, { __mode = "v" })
				local function prepare()
					local _, _, _, source = writer.prepare_batch(TARGET, { ROW }, { read_with_status = answer(BEFORE, "ok") })
					held[1] = source
				end
				prepare()
				collectgarbage("collect"); collectgarbage("collect")
				helpers.assert_nil(held[1], "a session of saves must not keep every file image")
			end)
		end)
	end)

	describe("toml writer refusals: registered removals", function()
		local REFUSED = { count = 2, false, "configuration removal schema admission refused" }
		local function guarded(_, _, _, admission) return admission() == true, "admission lost" end

		local function remove(methods, options)
			options = options or {}
			local journal = options.journal or Fixture.open_journal()
			local adapter, calls = Fixture.recording_adapter("old", methods)
			local result
			Fixture.with_writer({ journal = journal }, function(writer)
				if options.before then options.before(adapter, journal) end
				result = pack(writer.remove_if_unchanged(TARGET, options.adapter or adapter, SOURCE))
			end)
			return result, Fixture.call_names(calls), journal, calls
		end

		it("writer refusals remove a registered file only through an admitted step", function()
			local result, names, journal = remove({ remove_if_unchanged = true, remove_if_unchanged_admitted = guarded })
			eq(result, { count = 1, true }); eq(names, "remove_if_unchanged_admitted")
			eq({ journal.calls[1].path, journal.calls[1].status, journal.calls[1].content, journal.calls[1].candidate, journal.calls[1].operation },
				{ TARGET, "ok", "old", nil, "remove" })
			result, names = remove({ remove_if_unchanged = true, delete = true })
			eq(result, { count = 2, false, "final removal admission unavailable" }); eq(names, "")
			journal = Fixture.open_journal(); journal.refuse.remove = true
			result, names = remove({ remove_if_unchanged_admitted = guarded }, { journal = journal })
			eq(result, REFUSED); eq(names, "")
			for index, verdict in ipairs({ false, 1 }) do
				journal = Fixture.open_journal(); journal.closed.remove = verdict
				eq((remove({ remove_if_unchanged_admitted = guarded }, { journal = journal })), { count = 2, false, "admission lost" }, "verdict " .. index)
				result, names = remove({ delete = true }, { journal = journal })
				eq(result, REFUSED, "the fallback asks too, verdict " .. index); eq(names, "read_with_status")
			end
		end)

		it("writer refusals drop a removal whose adapter was replaced", function()
			local owned
			local function replacing(change)
				return function(_, _, _, admission)
					change(owned)
					return admission() == true, "admission lost"
				end
			end
			local function native(adapter) owned = adapter; package.loaded[FILE_SYSTEM] = adapter end
			local function other(adapter) owned = adapter end
			for index, change in ipairs({
				function(adapter) adapter.read_with_status = answer("old", "ok") end,
				function(adapter) adapter.remove_if_unchanged_admitted = answer(true) end,
				function() package.loaded[FILE_SYSTEM] = {} end,
			}) do
				eq((remove({ remove_if_unchanged_admitted = replacing(change) }, { before = native })), { count = 2, false, "admission lost" }, "change " .. index)
			end
			eq((remove({ remove_if_unchanged_admitted = replacing(function() package.loaded[FILE_SYSTEM] = {} end) }, { before = other })),
				{ count = 1, true }, "another adapter does not depend on the native one")
			eq((remove({ remove_if_unchanged_admitted = replacing(function() end) }, { before = native })), { count = 1, true })
		end)

		it("writer refusals fall back only to methods the adapter owns", function()
			for index, case in ipairs({
				{ { remove_exact = true, delete = true }, { count = 1, true }, "read_with_status remove_exact" },
				{ { delete = true }, { count = 1, true }, "read_with_status delete" },
				{ {}, { count = 2, false, "explicit file adapter has no removal method" }, "read_with_status" },
			}) do
				local inherited = 0
				local result, names = remove(case[1], { before = function(adapter)
					setmetatable(adapter, { __index = function(_, name)
						if name == "remove_exact" or name == "delete" then return function() inherited = inherited + 1; return true end end
					end })
				end })
				eq(result, case[2], "case " .. index); eq(names, case[3], "case " .. index)
				eq(inherited, 0, "an inherited removal is not the adapter's own")
			end
		end)
	end)
end

function M.register(helpers)
	register_registries(helpers)
	register_case_twins(helpers)
	register_journal(helpers)
end

return M
