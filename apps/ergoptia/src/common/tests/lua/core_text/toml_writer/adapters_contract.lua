--- common/tests/lua/core_text/toml_writer/adapters_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Adapters Contract
--- DESCRIPTION:
--- The calls a platform adapter receives when the shared writer publishes through
--- it, and what its answers become for the caller of a publication or a batch.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local pack, raiser, answer, TARGET = Fixture.pack, Fixture.raiser, Fixture.answer, Fixture.TARGET
local ROW = { section = "menu", key = "size", value = 2 }
local BEFORE, AFTER = "[menu]\nsize = 1\n", "[menu]\nsize = 2\n"





-- ====================================
-- ====================================
-- ======= 1/ Platform Adapters =======
-- ====================================
-- ====================================

local function publish(adapter, expected, on_error, admission)
	local result
	Fixture.with_writer({}, function(writer)
		result = pack(writer.publish_if_unchanged(TARGET, "new", adapter, expected, on_error, admission))
	end)
	return result
end

local function incomplete_transaction(helpers)
	local eq = helpers.assert_eq
	local refusal = "publish_if_unchanged needs a path, a string payload and a source precondition"
	Fixture.with_writer({}, function(writer)
		local adapter, calls = Fixture.recording_adapter("old", { write = true })
		local source = { status = "ok", content = "old" }
		for index, case in ipairs({ { nil, "new", source }, { "", "new", source }, { 7, "new", source },
			{ TARGET, nil, source }, { TARGET, 7, source }, { TARGET, "new", nil }, { TARGET, "new", "old" } }) do
			eq(pack(writer.publish_if_unchanged(case[1], case[2], adapter, case[3])), { count = 2, false, refusal }, "case " .. index)
		end
		eq(calls, {}, "no adapter is reached")
		eq(pack(writer.publish_if_unchanged(TARGET, "new", adapter, source, nil, true)),
			{ count = 2, false, "publication admission must be a function" })
		eq(calls, {})
	end)
end

local function method_contracts(helpers)
	local eq = helpers.assert_eq
	local expected, on_error = { status = "ok", content = "old" }, function() end
	local admission = function() return true end
	for index, case in ipairs({
		{ methods = { write = true }, call = { name = "write", count = 2, TARGET, "new" } },
		{ methods = { write = true, write_if_unchanged = true },
			call = { name = "write_if_unchanged", count = 4, TARGET, "new", expected, on_error } },
		{ methods = { write = true, write_if_unchanged = true, write_if_unchanged_admitted = true }, admission = admission,
			call = { name = "write_if_unchanged_admitted", count = 5, TARGET, "new", expected, on_error, admission } },
	}) do
		local adapter, calls = Fixture.recording_adapter("old", case.methods)
		eq(publish(adapter, expected, on_error, case.admission), { count = 1, true }, "case " .. index)
		eq(calls, { { name = "read_with_status", count = 2, TARGET, on_error }, case.call }, "case " .. index)
		if index > 1 then helpers.assert_true(rawequal(calls[2][3], expected), "the caller's own source crosses") end
	end
end

local function missing_method(helpers)
	local eq = helpers.assert_eq
	local expected = { status = "ok", content = "old" }
	local adapter, calls = Fixture.recording_adapter("old", {})
	eq(publish(adapter, expected), { count = 2, false, "explicit file adapter has no compatible publication method" })
	adapter, calls = Fixture.recording_adapter("old", { write = true, write_if_unchanged = true })
	eq(publish(adapter, expected, nil, function() return true end),
		{ count = 2, false, "explicit file adapter has no final publication admission" })
	eq(calls, {}, "an adapter that cannot ask the admission is not even read")
end

local function moved_source(helpers)
	local eq = helpers.assert_eq
	local ok = { status = "ok", content = "old" }
	for index, case in ipairs({
		{ function() return "newer", "ok" end, ok, "source changed before publication: ok" },
		{ function() return nil, "absent" end, ok, "source changed before publication: absent" },
		{ function() return nil, "error", "locked" end, ok, "source changed before publication: locked" },
		{ function() return "old", "ok" end, { status = "absent" }, "source changed before publication: ok" },
		{ function() return nil, "error", "locked" end, { status = "error" }, "source changed before publication: locked" },
		{ function() return nil, "error", "locked" end, { status = "error", content = "old" }, "source changed before publication: locked" },
	}) do
		local adapter, calls = Fixture.recording_adapter(nil, { read_with_status = case[1], write = true })
		eq(publish(adapter, case[2]), { count = 2, false, case[3] }, "case " .. index)
		eq(Fixture.call_names(calls), "read_with_status")
	end
	local adapter, calls = Fixture.recording_adapter(nil, { write = true })
	eq(publish(adapter, { status = "absent" }), { count = 1, true }, "an absent file stays creatable")
	eq(Fixture.call_names(calls), "read_with_status write")
end

local function refusals_and_receipts(helpers)
	local eq = helpers.assert_eq
	local expected, on_error = { status = "ok", content = "old" }, function() end
	local cleanup, opaque = function() end, { "opaque" }
	for index, case in ipairs({
		{ answer(false, "locked"), nil, { count = 2, false, "locked" } },
		{ answer(false), nil, { count = 2, false, "adapter write failed" } },
		{ answer(), nil, { count = 2, false, "adapter write failed" } },
		{ answer("yes"), nil, { count = 2, false, "yes" } },
		{ raiser("adapter broke"), nil, { count = 2, false, "adapter broke" } },
		{ raiser(true), nil, { count = 2, false, "true" } },
		{ answer(false, "locked", cleanup), nil, { count = 3, false, "locked", cleanup } },
		{ answer(false, "locked", opaque), nil, { count = 2, false, "locked" } },
		{ answer(false, "locked", opaque), on_error, { count = 3, false, "locked", opaque } },
		{ answer(true, nil, cleanup), on_error, { count = 1, true } },
		{ answer(true, nil, opaque), on_error, { count = 3, true, nil, opaque } },
		{ answer(true, nil, opaque), nil, { count = 1, true } },
	}) do
		local adapter = Fixture.recording_adapter("old", { write_if_unchanged = case[1] })
		eq(publish(adapter, expected, case[2]), case[3], "case " .. index)
	end
end





-- ==========================
-- ==========================
-- ======= 2/ Batches =======
-- ==========================
-- ==========================

local function batch_commit(helpers)
	local eq = helpers.assert_eq
	local receipt, on_error = { "opaque" }, function() end
	local function batch(methods, reporter, admission, expected)
		local adapter, calls = Fixture.recording_adapter(BEFORE, methods)
		local result, levels, text
		Fixture.with_writer({}, function(writer, env)
			result = pack(writer.batch_write(TARGET, { ROW }, adapter, expected, reporter, admission))
			levels = env.take_levels(); text = env.last_text
		end)
		return result, calls, levels, text
	end
	local result, calls, levels, text = batch({ write_if_unchanged = true })
	eq(result, { count = 3, true, nil, AFTER }); eq(levels, "info")
	helpers.assert_contains(text, "1 operation"); helpers.assert_contains(text, TARGET)
	eq(Fixture.call_names(calls), "read_with_status read_with_status write_if_unchanged")
	eq(calls[3][3], { status = "ok", content = BEFORE }, "the batch publishes over the bytes it read")

	local function committed() return true, nil, receipt end
	result, calls = batch({ write_if_unchanged = committed }, on_error)
	eq(result, { count = 5, true, nil, AFTER, receipt, AFTER })
	for _, call in ipairs(calls) do
		eq(call[call.name == "read_with_status" and 2 or 4], on_error, "the failure owner crosses every step")
	end

	local function refused() return false, "locked", receipt end
	result, _, levels, text = batch({ write_if_unchanged = refused })
	eq(result, { count = 2, false, "locked" }); eq(levels, "error")
	helpers.assert_contains(text, TARGET); helpers.assert_contains(text, "locked")
	local categories = {}
	result, _, levels = batch({ write_if_unchanged = refused }, function(category) categories[#categories + 1] = category end)
	eq(result, { count = 5, false, "locked", nil, receipt, AFTER })
	eq(categories, { "publication" }, "a private failure owner receives the category only"); eq(levels, "")

	local admission = function() return true end
	result, calls = batch({ write_if_unchanged_admitted = true }, nil, admission)
	eq(result, { count = 3, true, nil, AFTER }); eq(calls[3][5], admission)

	result, calls = batch({ write_if_unchanged = true }, nil, nil, { status = "ok", content = "older" })
	eq(result, { count = 2, false, "source changed before preparing the batch" }); eq(Fixture.call_names(calls), "read_with_status")
	result, calls = batch({ write_if_unchanged = true }, nil, "yes")
	eq(result, { count = 2, false, "publication admission must be a function" })
	eq(calls, {}, "an invalid admission is refused before the file is read")
end

local function driver_owner(helpers)
	local name = "core.fs.adapters.file_system"
	Fixture.with_writer({}, function(writer)
		local loaded, preload = package.loaded[name], package.preload[name]
		local mine, fresh = {}, {}
		package.preload[name] = function() return fresh end
		package.loaded[name] = mine
		local kept = writer.driver_owner()
		package.loaded[name] = nil
		local ok, required = pcall(writer.driver_owner)
		package.loaded[name], package.preload[name] = loaded, preload
		helpers.assert_eq({ rawequal(kept, mine), ok, rawequal(required, fresh) }, { true, true, true })
	end)
end

function M.register(helpers)
	local it = helpers.it
	helpers.describe("toml writer publication: platform adapters", function()
		it("writer publication refuses an incomplete exact transaction", function() incomplete_transaction(helpers) end)
		it("writer publication hands each adapter method exactly its own contract", function() method_contracts(helpers) end)
		it("writer publication refuses an adapter without the needed method", function() missing_method(helpers) end)
		it("writer publication stops when the adapter's source moved", function() moved_source(helpers) end)
		it("writer publication returns the adapter's exact refusal and receipt", function() refusals_and_receipts(helpers) end)
		it("writer publication gives the driver's own owner, loaded or not", function() driver_owner(helpers) end)
	end)
	helpers.describe("toml writer publication: batches", function()
		it("writer publication commits a batch and returns its bytes and receipts", function() batch_commit(helpers) end)
	end)
end

return M
