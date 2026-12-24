--- _shared/tests/lua/core_text/toml_writer/commits_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Commits Contract
--- DESCRIPTION:
--- How a whole-file write of the shared writer commits, creates or refuses its
--- document, and keeps the bytes a user wrote.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local pack, TARGET = Fixture.pack, Fixture.TARGET
local FAILURE = "Erreur lors de la publication : "
local DATA = { meta = { description = "d" } }
local PAYLOAD = '[_meta]\ndescription = "d"\nsections_order = []'
local SCHEMA_REFUSAL = "configuration schema admission refused"





-- ==========================
-- ==========================
-- ======= 1/ Commits =======
-- ==========================
-- ==========================

--- Runs one write and returns its values, the adapter calls and log levels.
local function write(adapter, calls, options, ...)
	local arguments, result, levels, text = pack(...), nil, nil, nil
	Fixture.with_writer(options or {}, function(writer, env)
		result = pack(writer.write(TARGET, DATA, adapter, arguments[1], arguments[2], arguments[3]))
		levels = env.take_levels(); text = env.last_text
	end)
	return result, calls and Fixture.call_names(calls), levels, text
end

local function invalid_path(helpers)
	local eq = helpers.assert_eq
	local adapter, calls = Fixture.recording_adapter(nil, { write = true })
	Fixture.with_writer({}, function(writer, env)
		for _, path in ipairs({ "", 7, false }) do
			eq(pack(writer.write(path, DATA, adapter)), { count = 2, false, "Invalid path provided." })
			eq(env.take_levels(), "error")
		end
	end)
	eq(calls, {})
end

local function disk_outcomes(helpers)
	local eq = helpers.assert_eq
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
end

local function caller_source(helpers)
	local eq = helpers.assert_eq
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
end

local function preserved_source(helpers)
	local eq = helpers.assert_eq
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
end





-- ============================
-- ============================
-- ======= 2/ Creations =======
-- ============================
-- ============================

local function exclusive_creation(helpers)
	local eq = helpers.assert_eq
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
end

local function registered_creation(helpers)
	local eq = helpers.assert_eq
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
end

local function replaced_journal(helpers)
	local eq = helpers.assert_eq
	local journal = Fixture.open_journal()
	local adapter, calls = Fixture.recording_adapter("current", {})
	Fixture.with_writer({ journal = journal }, function(writer)
		package.loaded["settings.engine.migration.migrate"] = {}
		eq(pack(writer.write(TARGET, DATA, adapter, true)), { count = 2, false, SCHEMA_REFUSAL })
	end)
	eq(calls, {}, "a replaced journal is refused before any read")
end

function M.register(helpers)
	local it = helpers.it
	helpers.describe("toml writer documents: commits", function()
		it("writer documents refuse an invalid path before any work", function() invalid_path(helpers) end)
		it("writer documents reach the disk and report their failure to the user", function() disk_outcomes(helpers) end)
		it("writer documents honour the source a caller read", function() caller_source(helpers) end)
		it("writer documents keep the user's own bytes when asked to", function() preserved_source(helpers) end)
	end)
	helpers.describe("toml writer documents: creations", function()
		it("writer documents create a file only when it is absent", function() exclusive_creation(helpers) end)
		it("writer documents create a registered configuration through its journal", function() registered_creation(helpers) end)
		it("writer documents refuse to create after the journal was replaced", function() replaced_journal(helpers) end)
	end)
end

return M
