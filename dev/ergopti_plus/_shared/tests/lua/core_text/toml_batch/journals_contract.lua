--- _shared/tests/lua/core_text/toml_batch/journals_contract.lua

--- ==============================================================================
--- MODULE: TOML Batch Journals Contract
--- DESCRIPTION:
--- The admissions of a registered configuration during a preparation. A journal
--- refuses one step at a time, and a prepared candidate stays bound to the snapshot
--- and the admissions it was made with.
--- ==============================================================================

local M = {}

local MIGRATE = "settings.engine.migration.migrate"
local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local Rows = require("tests.lua.core_text.toml_batch.rows")
local set, prepare, check, refused = Rows.set, Rows.prepare, Rows.check, Rows.refused
local pack = Fixture.pack
local PATH = Fixture.TARGET
local SOURCE, CANDIDATE, ROWS = "[a]\nx = 1\n", "[a]\nx = 2\n", { set("a", "x", 2) }
local READER = "configuration preparation reader admission refused"
local PREPARED = "configuration candidate schema admission refused"

--- Prepares through a journal and hands the result to body while it is live.
local function with_journal(journal, body, source)
	local reads = 0
	local adapter = { read_with_status = function()
		reads = reads + 1
		if journal.on_read then journal.on_read() end
		return source or SOURCE, "ok"
	end }
	Fixture.with_writer({ journal = journal }, function(writer)
		if journal.before then journal.before() end
		body(pack(writer.prepare_batch(PATH, ROWS, adapter)), writer, adapter, function() return reads end)
	end)
end

local function replace_journal() package.loaded[MIGRATE] = {} end

local function register_steps(helpers)
	local it, eq = helpers.it, helpers.assert_eq

	it("batch refusals follow each admission of a registered configuration", function()
		for index, case in ipairs({
			{ function(journal) journal.refuse.read = true end, READER, 0 },
			{ function(journal) journal.before = replace_journal end, READER, 0 },
			{ function(journal) journal.closed.read = false end, "configuration preparation source admission refused", 1 },
			{ function(journal) journal.closed.read = 1 end, "configuration preparation source admission refused", 1 },
			{ function(journal) journal.on_read = replace_journal end, "configuration preparation source admission refused", 1 },
			{ function(journal) journal.refuse.prepare = true end, "configuration source schema admission refused", 1 },
			{ function(journal) journal.closed.prepare = false end, PREPARED, 1 },
			{ function(journal)
				journal.on_capture = function() if #journal.calls == 2 then journal.refuse.prepare = true end end
			end, PREPARED, 1 },
		}) do
			local journal = Fixture.open_journal()
			case[1](journal)
			with_journal(journal, function(result, _, _, reads)
				eq(result, refused(case[2]), "admission " .. index); eq(reads(), case[3], "admission " .. index)
			end)
		end
	end)
end

local function register_both(helpers)
	local it, eq = helpers.it, helpers.assert_eq

	it("batch refusals check the source and the candidate admissions separately", function()
		for closed = 1, 2 do
			local journal = Fixture.open_journal()
			local capture, captures = journal.capture, 0
			journal.capture = function(...)
				captures = captures + 1
				local own, admission, snapshot = captures, capture(...)
				return function() return own ~= closed and admission() end, snapshot
			end
			with_journal(journal, function(result) eq(result, refused(PREPARED), "capture " .. closed) end)
		end
		-- One capture may cover the file and the other none: what exists still decides.
		for only = 1, 2 do
			for _, open in ipairs({ true, false }) do
				local journal = Fixture.open_journal()
				local captures = 0
				journal.capture = function()
					captures = captures + 1
					if captures ~= only then return nil end
					return function() return open end
				end
				with_journal(journal, function(result)
					if open then eq({ result[1], result[3] }, { true, CANDIDATE }) else eq(result, refused(PREPARED)) end
				end)
			end
		end
	end)
end

local function register_plain_file(helpers)
	local it, eq = helpers.it, helpers.assert_eq

	it("batch refusals ask no admission for a file without a registered schema", function()
		Fixture.with_writer({}, function(writer)
			replace_journal()
			local result = prepare(writer, SOURCE, ROWS, { path = PATH })
			eq(result, { count = 4, true, nil, CANDIDATE, { status = "ok", content = SOURCE } })
			eq(writer.preparation_admission(PATH, result[4], CANDIDATE), nil, "a plain file carries no receipt")
		end)
	end)
end

local function register_snapshot(helpers)
	local it, eq = helpers.it, helpers.assert_eq

	it("batch refusals bind a prepared candidate to its own snapshot", function()
		local journal = Fixture.open_journal()
		with_journal(journal, function(result, writer, adapter)
			eq(result, { count = 4, true, nil, CANDIDATE, { status = "ok", content = SOURCE } })
			eq(journal.calls, {
				{ path = PATH, status = "ok", content = SOURCE, operation = "prepare", adapter = adapter },
				{ path = PATH, status = "ok", content = SOURCE, candidate = CANDIDATE, operation = "prepare", adapter = adapter },
			}, "the source is judged alone, then with its candidate")
			local snapshot = result[4]
			local admission = writer.preparation_admission(PATH, snapshot, CANDIDATE)
			helpers.assert_type(admission, "function"); eq(admission(), true)
			eq(writer.preparation_admission(PATH .. "2", snapshot, CANDIDATE), false, "another destination")
			eq(writer.preparation_admission(PATH, snapshot, SOURCE), false, "other bytes")
			eq(writer.preparation_admission(PATH, { status = "ok", content = SOURCE }, CANDIDATE), false, "a copied snapshot")
			snapshot.content = CANDIDATE; eq(admission(), false, "an edited snapshot")
			snapshot.content, snapshot.status = SOURCE, "absent"; eq(admission(), false, "an edited status")
			snapshot.status = "ok"; eq(admission(), true)
			journal.closed.prepare = false; eq(admission(), false, "an admission withdrawn after the preparation")
		end)
		for closed = 1, 2 do
			local answers = { true, true }
			local captures = 0
			journal = Fixture.open_journal()
			journal.capture = function()
				captures = captures + 1
				local own = captures
				return function() return answers[own] end
			end
			with_journal(journal, function(result, writer)
				local admission = writer.preparation_admission(PATH, result[4], CANDIDATE)
				answers[closed] = false
				eq(admission(), false, "either admission can be withdrawn")
			end)
		end
	end)
end

--- Registers the contract.
--- @param helpers table Driver test API.
function M.register(helpers)
	helpers.describe("toml batch journals: the admissions of a registered configuration", function()
		register_steps(helpers)
		register_both(helpers)
		register_plain_file(helpers)
		register_snapshot(helpers)
	end)
end

return M
