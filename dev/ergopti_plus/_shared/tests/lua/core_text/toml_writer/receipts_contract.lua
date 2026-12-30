--- _shared/tests/lua/core_text/toml_writer/receipts_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Receipts Contract
--- DESCRIPTION:
--- What a prepared batch and a registered removal still prove when they reach the
--- disk: their own destination, candidate and epoch.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local pack, answer, TARGET = Fixture.pack, Fixture.answer, Fixture.TARGET
local REPLACEMENTS, admitted_write = Fixture.REPLACEMENTS, Fixture.admitted_write
local FILE_SYSTEM = "core.fs.adapters.file_system"
local BEFORE, AFTER = "[menu]\nsize = 1\n", "[menu]\nsize = 2\n"
local ROW = { section = "menu", key = "size", value = 2 }
local SOURCE = { status = "ok", content = "old" }





-- ===================================
-- ===================================
-- ======= 1/ Prepared Batches =======
-- ===================================
-- ===================================

local function admitted_adapter(source)
	return Fixture.recording_adapter(source, { write_if_unchanged_admitted = admitted_write })
end

--- Prepares one registered batch and hands its receipt to body.
local function with_prepared(helpers, body)
	local eq = helpers.assert_eq
	local journal = Fixture.open_journal()
	Fixture.with_writer({ journal = journal }, function(writer)
		local adapter, calls = admitted_adapter(BEFORE)
		local prepared, _, content, source = writer.prepare_batch(TARGET, { ROW }, adapter)
		eq({ prepared, content, source }, { true, AFTER, { status = "ok", content = BEFORE } })
		body(writer, journal, adapter, content, source, calls)
	end)
end

local function authentic_preparation(helpers)
	local eq = helpers.assert_eq
	with_prepared(helpers, function(writer, journal, _, content, source)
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
		with_prepared(helpers, function(writer, journal, _, content, source)
			local admission = writer.preparation_admission(TARGET, source, content)
			eq(admission(), true)
			change(source, writer, journal)
			eq(admission(), false, "a changed receipt admits nothing, case " .. index)
		end)
	end
end

local function preparation_epoch(helpers)
	local eq = helpers.assert_eq
	with_prepared(helpers, function(writer, _, adapter, content, source, calls)
		eq(pack(writer.publish_if_unchanged(TARGET, content, adapter, source)), { count = 1, true })
		eq(calls[#calls][2], AFTER)
	end)
	local epoch = { count = 2, false, "configuration preparation epoch refused" }
	with_prepared(helpers, function(writer, journal, adapter, content, source, calls)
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
		with_prepared(helpers, function(writer, journal, adapter, content, source)
			eq(pack(writer.publish_if_unchanged(TARGET, content, adapter, source, nil, function() return admission(journal) end)),
				{ count = 2, false, "admission lost" }, "final step " .. index)
		end)
	end
	-- A destination released since keeps its receipt, detached from the caller.
	with_prepared(helpers, function(writer, journal, adapter, content, source, calls)
		journal.released.publish = true
		eq(pack(writer.publish_if_unchanged(TARGET, content, adapter, source)), { count = 1, true })
		eq(calls[#calls][3], source)
		helpers.assert_true(not rawequal(calls[#calls][3], source), "a later caller edit cannot retarget the publication")
	end)
end

local function preparation_memory(helpers)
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
end





-- ======================================
-- ======================================
-- ======= 2/ Registered Removals =======
-- ======================================
-- ======================================

local REMOVAL_REFUSED = { count = 2, false, "configuration removal schema admission refused" }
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

local function admitted_removal(helpers)
	local eq = helpers.assert_eq
	local result, names, journal = remove({ remove_if_unchanged = true, remove_if_unchanged_admitted = guarded })
	eq(result, { count = 1, true }); eq(names, "remove_if_unchanged_admitted")
	eq({ journal.calls[1].path, journal.calls[1].status, journal.calls[1].content, journal.calls[1].candidate, journal.calls[1].operation },
		{ TARGET, "ok", "old", nil, "remove" })
	result, names = remove({ remove_if_unchanged = true, delete = true })
	eq(result, { count = 2, false, "final removal admission unavailable" }); eq(names, "")
	journal = Fixture.open_journal(); journal.refuse.remove = true
	result, names = remove({ remove_if_unchanged_admitted = guarded }, { journal = journal })
	eq(result, REMOVAL_REFUSED); eq(names, "")
	for index, verdict in ipairs({ false, 1 }) do
		journal = Fixture.open_journal(); journal.closed.remove = verdict
		eq((remove({ remove_if_unchanged_admitted = guarded }, { journal = journal })), { count = 2, false, "admission lost" }, "verdict " .. index)
		result, names = remove({ delete = true }, { journal = journal })
		eq(result, REMOVAL_REFUSED, "the fallback asks too, verdict " .. index); eq(names, "read_with_status")
	end
end

local function replaced_adapter(helpers)
	local eq = helpers.assert_eq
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
end

local function owned_methods(helpers)
	local eq = helpers.assert_eq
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
end

function M.register(helpers)
	local it = helpers.it
	helpers.describe("toml writer refusals: prepared batches", function()
		it("writer refusals know an authentic preparation from a copy", function() authentic_preparation(helpers) end)
		it("writer refusals publish a preparation only in its own epoch", function() preparation_epoch(helpers) end)
		it("writer refusals forget a preparation its caller dropped", function() preparation_memory(helpers) end)
	end)
	helpers.describe("toml writer refusals: registered removals", function()
		it("writer refusals remove a registered file only through an admitted step", function() admitted_removal(helpers) end)
		it("writer refusals drop a removal whose adapter was replaced", function() replaced_adapter(helpers) end)
		it("writer refusals fall back only to methods the adapter owns", function() owned_methods(helpers) end)
	end)
end

return M
