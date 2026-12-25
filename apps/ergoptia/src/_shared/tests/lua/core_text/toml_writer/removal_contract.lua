--- _shared/tests/lua/core_text/toml_writer/removal_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Removal Contract
--- DESCRIPTION:
--- When the shared writer removes a file, through which adapter method, and how an
--- owed publication cleanup is settled.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local pack, raiser, answer, TARGET = Fixture.pack, Fixture.raiser, Fixture.answer, Fixture.TARGET
local SOURCE = { status = "ok", content = "old" }





-- ======================================
-- ======================================
-- ======= 1/ Conditional Removal =======
-- ======================================
-- ======================================

local function remove(adapter, policy, options)
	local result
	Fixture.with_writer(options or {}, function(writer)
		result = pack(writer.remove_if_unchanged(TARGET, adapter, SOURCE, policy))
	end)
	return result
end

local function invalid_removal(helpers)
	local eq = helpers.assert_eq
	local refusal = "remove_if_unchanged needs a path and the exact bytes it must still hold"
	local adapter, calls = Fixture.recording_adapter("old", { delete = true })
	Fixture.with_writer({}, function(writer)
		for index, case in ipairs({ { nil, SOURCE }, { "", SOURCE }, { 7, SOURCE }, { TARGET, nil }, { TARGET, "old" },
			{ TARGET, { status = "absent", content = "old" } }, { TARGET, { status = "ok" } } }) do
			eq(pack(writer.remove_if_unchanged(case[1], adapter, case[2])), { count = 2, false, refusal }, "case " .. index)
		end
	end)
	eq(calls, {})
end

local function own_transaction(helpers)
	local eq = helpers.assert_eq
	local on_error = function() end
	local adapter, calls = Fixture.recording_adapter("old", { remove_if_unchanged = true, remove_exact = true, delete = true })
	eq(remove(adapter, { on_error = on_error }), { count = 1, true })
	eq(calls, { { name = "remove_if_unchanged", count = 4, TARGET, SOURCE, on_error } })
	helpers.assert_true(not rawequal(calls[1][2], SOURCE), "a later caller edit cannot retarget the removal")
	local cleanup, retry = function() end, function() end
	local function receipt(path, status, content) return { path = path, expected = { status = status, content = content } } end
	local good = receipt(TARGET, "ok", "old")
	for index, case in ipairs({
		{ answer(false, "locked"), { count = 2, false, "locked" } },
		{ answer(false), { count = 2, false, "conditional removal refused" } },
		{ answer("yes", "unproven"), { count = 2, false, "unproven" } },
		{ raiser("remover broke"), { count = 2, false, "remover broke" } },
		{ raiser(true), { count = 2, false, "true" } },
		{ answer(true, "ignored", cleanup), { count = 1, true } },
		{ answer(false, "locked", cleanup), { count = 3, false, "locked", cleanup } },
		{ answer(false, "locked", good, retry), { count = 3, false, "locked", retry } },
		{ answer(false, "locked", good), { count = 2, false, "locked" } },
		{ answer(false, "locked", "text", retry), { count = 2, false, "locked" } },
		{ answer(false, "locked", receipt("/other", "ok", "old"), retry), { count = 2, false, "locked" } },
		{ answer(false, "locked", receipt(TARGET, "absent", "old"), retry), { count = 2, false, "locked" } },
		{ answer(false, "locked", receipt(TARGET, "ok", "new"), retry), { count = 2, false, "locked" } },
		{ answer(false, "locked", { path = TARGET }, retry), { count = 2, false, "locked" } },
	}) do
		adapter, calls = Fixture.recording_adapter("old", { remove_if_unchanged = case[1], delete = true })
		eq(remove(adapter), case[2], "case " .. index)
		eq(Fixture.call_names(calls), "remove_if_unchanged", "a refusal never falls back, case " .. index)
	end
end

local function required_receipt(helpers)
	local eq = helpers.assert_eq
	local policy, receipt = { require_conditional = true }, { "rich" }
	for index, case in ipairs({
		{ answer(true, "kept", receipt), { count = 3, true, "kept", receipt } },
		{ answer(1, "unproven", receipt), { count = 3, false, "unproven", receipt } },
		{ answer(false), { count = 3, false } },
		{ raiser("remover broke"), { count = 2, false, "remover broke" } },
	}) do
		eq(remove((Fixture.recording_adapter("old", { remove_if_unchanged = case[1] })), policy), case[2], "case " .. index)
	end
	local adapter, calls = Fixture.recording_adapter("old", { delete = true })
	local unavailable = { count = 2, false, "conditional removal capability is unavailable" }
	eq(remove(adapter, policy), unavailable); eq(calls, {})
	local disk = Fixture.virtual_disk({ [TARGET] = "old" }, "stdio")
	eq(remove(nil, policy, { disk = disk }), unavailable); eq(disk.files, { [TARGET] = "old" })
	eq(remove(adapter, { require_conditional = 1 }), { count = 1, true }, "only a literal request demands the transaction")
	-- Without the literal request the ordinary receipt rules apply.
	eq(remove((Fixture.recording_adapter("old", { remove_if_unchanged = answer(true, "kept", receipt) })), {}), { count = 1, true })
end

local function compare_then_remove(helpers)
	local eq = helpers.assert_eq
	for index, case in ipairs({
		{ { delete = true }, { count = 1, true }, "read_with_status delete" },
		{ { delete = true, remove_exact = true }, { count = 1, true }, "read_with_status remove_exact" },
		{ {}, { count = 2, false, "explicit file adapter has no removal method" }, "read_with_status" },
		{ { delete = answer(nil, "held") }, { count = 2, false, "held" }, "read_with_status delete" },
		{ { delete = answer(false) }, { count = 2, false, "removal failed" }, "read_with_status delete" },
		{ { delete = answer("yes") }, { count = 2, false, "yes" }, "read_with_status delete" },
		{ { delete = raiser("delete broke") }, { count = 2, false, "delete broke" }, "read_with_status delete" },
		{ { delete = raiser(true) }, { count = 2, false, "true" }, "read_with_status delete" },
		{ { delete = true, read_with_status = answer("newer", "ok") }, { count = 2, false, "source changed before removal: ok" }, "read_with_status" },
		{ { delete = true, read_with_status = answer(nil, "absent") }, { count = 2, false, "source changed before removal: absent" }, "read_with_status" },
		{ { delete = true, read_with_status = answer("old", "error", "locked") }, { count = 2, false, "source changed before removal: locked" }, "read_with_status" },
	}) do
		local on_error = function() end
		local adapter, calls = Fixture.recording_adapter("old", case[1])
		eq(remove(adapter, { on_error = on_error }), case[2], "case " .. index)
		eq(Fixture.call_names(calls), case[3], "case " .. index)
		eq(calls[1], { name = "read_with_status", count = 2, TARGET, on_error })
		if calls[2] then eq(calls[2], { name = calls[2].name, count = 1, TARGET }) end
	end
	-- An ordinary adapter may inherit its methods.
	local inherited, seen = Fixture.recording_adapter("old", { delete = true })
	eq(remove(setmetatable({}, { __index = inherited })), { count = 1, true })
	eq(Fixture.call_names(seen), "read_with_status delete")
	local disk = Fixture.virtual_disk({ [TARGET] = "old" }, "stdio")
	eq(remove(nil, nil, { disk = disk }), { count = 1, true })
	eq(disk.trace, { "read " .. TARGET, "remove " .. TARGET }); eq(disk.files, {})
end





-- ===============================
-- ===============================
-- ======= 2/ Owed Cleanup =======
-- ===============================
-- ===============================

local function cleanup_settlement(helpers)
	local eq = helpers.assert_eq
	Fixture.with_writer({}, function(writer)
		eq(pack(writer.retry_publication_cleanup({ publication_effect = false })), { count = 3, true, nil, false },
			"nothing owed answers the recorded effect")
		for index, case in ipairs({
			{ answer(false, "still held", true), "still held" },
			{ answer("yes", "unproven", true), "unproven" },
			{ answer(false, nil, true), "publication cleanup remains pending" },
			{ answer(true, "no effect given"), "no effect given" },
			{ answer(true), "publication cleanup remains pending" },
			{ answer("yes"), "publication cleanup remains pending" },
			{ raiser(nil), "publication cleanup remains pending" },
			{ answer(true, "effect not Boolean", 1), "effect not Boolean" },
			{ raiser("cleanup broke"), "cleanup broke" },
			{ raiser(true), "true" },
		}) do
			local record = { publication_cleanup = case[1], publication_effect = "earlier" }
			eq(pack(writer.retry_publication_cleanup(record)), { count = 2, false, case[2] }, "case " .. index)
			eq(record, { publication_cleanup = case[1], publication_effect = "earlier" }, "the debt is kept, case " .. index)
		end
		for _, effect in ipairs({ true, false }) do
			local record = { publication_cleanup = answer(true, "ignored", effect), publication_effect = "earlier" }
			eq(pack(writer.retry_publication_cleanup(record)), { count = 3, true, nil, effect })
			eq(record, { publication_effect = effect }, "a settled debt is forgotten")
		end
	end)
end

function M.register(helpers)
	local it = helpers.it
	helpers.describe("toml writer publication: conditional removal", function()
		it("writer publication removal needs a path and exact bytes", function() invalid_removal(helpers) end)
		it("writer publication removal prefers the adapter's own transaction", function() own_transaction(helpers) end)
		it("writer publication removal keeps the rich receipt an owner requires", function() required_receipt(helpers) end)
		it("writer publication removal falls back to compare then remove", function() compare_then_remove(helpers) end)
	end)
	helpers.describe("toml writer publication: owed cleanup", function()
		it("writer publication cleanup settles only on a literal receipt", function() cleanup_settlement(helpers) end)
	end)
end

return M
