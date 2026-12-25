--- _shared/tests/lua/core_text/toml_writer/journal_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Journal Contract
--- DESCRIPTION:
--- How the shared writer obeys the configuration journal: which constructor may
--- issue it, and when a registered read or publication is refused.
---
--- FEATURES & RATIONALE:
--- 1. The journal double is issued under the migration engine's source name (see
---    the fixture) and can withdraw one admission at any step, which the genuine
---    engine only does after a rare replacement.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local pack, answer, raiser, TARGET = Fixture.pack, Fixture.answer, Fixture.raiser, Fixture.TARGET
local REPLACEMENTS, admitted_write = Fixture.REPLACEMENTS, Fixture.admitted_write
local WRITER = "core.text.engine.toml_codec.writer"
local FILE_SYSTEM = "core.fs.adapters.file_system"





-- ===============================
-- ===============================
-- ======= 1/ Construction =======
-- ===============================
-- ===============================

local function construct(helpers, change)
	local journal = Fixture.open_journal()
	change(journal)
	local message
	Fixture.with_writer({ journal = journal, construct = function() message = tostring(helpers.assert_throws(function() require(WRITER) end)) end },
		function() end)
	return message
end

local function canonical_constructor(helpers)
	local eq = helpers.assert_eq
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
		helpers.assert_contains(construct(helpers, case[1]), case[2], "constructor " .. index)
	end
	local journal = Fixture.open_journal()
	Fixture.with_writer({ journal = journal }, function(writer)
		helpers.assert_true(rawequal(journal.origin, writer), "the journal is issued to this writer")
		local origin, reader, publisher, preparation = journal.ports()
		helpers.assert_true(rawequal(origin, writer))
		eq({ reader, publisher, preparation }, { writer.read_classified, writer.publish_if_unchanged, writer.preparation_admission })
	end)
end

local function missing_services(helpers)
	local eq = helpers.assert_eq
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
end





-- ===================================
-- ===================================
-- ======= 2/ Registered Reads =======
-- ===================================
-- ===================================

local function registered_reads(helpers)
	local eq = helpers.assert_eq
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
end





-- ==========================================
-- ==========================================
-- ======= 3/ Registered Publications =======
-- ==========================================
-- ==========================================

local SOURCE = { status = "ok", content = "old" }

local function admitted_adapter(source)
	return Fixture.recording_adapter(source, { write_if_unchanged_admitted = admitted_write })
end

local PUBLICATION_REFUSED = { count = 2, false, "configuration schema admission refused" }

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

local function admitted_publication(helpers)
	local eq = helpers.assert_eq
	local result, calls, journal = publish({})
	eq(result, { count = 1, true })
	eq(calls[2][3], SOURCE); helpers.assert_true(not rawequal(calls[2][3], SOURCE), "the source is detached from its caller")
	eq({ journal.calls[1].path, journal.calls[1].status, journal.calls[1].content, journal.calls[1].candidate, journal.calls[1].operation },
		{ TARGET, "ok", "old", "new", "publish" })

	journal = Fixture.open_journal(); journal.refuse.publish = true
	result, calls = publish({ journal = journal })
	eq(result, PUBLICATION_REFUSED); eq(calls, {}, "a refused publication is not even read")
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
end

local function shared_disk_path(helpers)
	local eq = helpers.assert_eq
	for _, mode in ipairs({ "native", "stdio" }) do
		local disk = Fixture.virtual_disk({ [TARGET] = "old" }, mode)
		Fixture.with_writer({ disk = disk, journal = Fixture.open_journal() }, function(writer)
			eq(pack(writer.publish_if_unchanged(TARGET, "new", nil, SOURCE)), { count = 1, true })
			eq(disk.files, { [TARGET] = "new" })
			eq(pack(writer.remove_if_unchanged(TARGET, nil, { status = "ok", content = "new" })), { count = 1, true })
			eq(disk.files, {})
		end)
	end
end

local function data_files(helpers)
	local eq = helpers.assert_eq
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
end

local function replaced_owner(helpers)
	local eq = helpers.assert_eq
	for name, replace in pairs(REPLACEMENTS) do
		local journal = Fixture.open_journal()
		journal.on_capture = function() replace(journal) end
		local result, calls = publish({ journal = journal })
		eq(result, PUBLICATION_REFUSED, name .. " replaced during the capture"); eq(calls, {})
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
end

local function unconditional_write(helpers)
	local eq = helpers.assert_eq
	local function write(source, methods, change)
		local journal = Fixture.open_journal()
		if change then change(journal) end
		methods.write_if_unchanged_admitted = admitted_write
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
end

function M.register(helpers)
	local it = helpers.it
	helpers.describe("toml writer refusals: journal construction", function()
		it("writer refusals accept only the canonical admission constructor", function() canonical_constructor(helpers) end)
		it("writer refusals keep working without a driver logger or translations", function() missing_services(helpers) end)
	end)
	helpers.describe("toml writer refusals: registered reads", function()
		it("writer refusals admit a registered read before and after it", function() registered_reads(helpers) end)
	end)
	helpers.describe("toml writer refusals: registered publications", function()
		it("writer refusals admit a registered publication up to its last step", function() admitted_publication(helpers) end)
		it("writer refusals admit a registered file on the shared disk path", function() shared_disk_path(helpers) end)
		it("writer refusals leave data files outside the journal", function() data_files(helpers) end)
		it("writer refusals drop an admission whose owner was replaced", function() replaced_owner(helpers) end)
		it("writer refusals read a registered file before an unconditional write", function() unconditional_write(helpers) end)
	end)
end

return M
