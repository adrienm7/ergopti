--- _shared/tests/lua/core_text/toml_writer/sources_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Sources Contract
--- DESCRIPTION:
--- How the shared writer classifies a file it reads, from the disk or through the
--- platform adapter.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local raiser, TARGET = Fixture.raiser, Fixture.TARGET





-- ===============================
-- ===============================
-- ======= 1/ Source Reads =======
-- ===============================
-- ===============================

local function read_outcomes(helpers)
	local eq = helpers.assert_eq
	local cases = {
		{ files = { [TARGET] = "bytes" }, result = { "bytes", "ok" } },
		{ files = { [TARGET] = "" }, result = { "", "ok" } },
		{ files = {}, result = { nil, "absent" } },
		{ fault = "source_open", with = function() return nil, "not permitted", 1 end, result = { nil, "error", "source open failed: not permitted" } },
		{ fault = "source_open", with = function() return nil, "denied", 3 end, result = { nil, "error", "source open failed: denied" } },
		{ fault = "source_open", with = raiser("open broke"), result = { nil, "error", "source open raised: open broke" } },
		{ fault = "source_read", with = function() return nil, "I/O error" end, result = { nil, "error", "source read failed: I/O error" } },
		{ fault = "source_read", with = raiser("read broke"), result = { nil, "error", "source read failed: read broke" } },
		{ fault = "source_close", with = function() return nil, "lost" end, result = { nil, "error", "source close failed: lost" } },
		{ fault = "source_close", with = function() return 1, "unproven" end, result = { nil, "error", "source close failed: unproven" } },
		{ fault = "source_close", with = raiser("close broke"), result = { nil, "error", "source close failed: close broke" } },
		{ fault = "source_close", with = raiser(true), result = { nil, "error", "source close failed: true" } },
	}
	for index, case in ipairs(cases) do
		local disk = Fixture.virtual_disk(case.files or { [TARGET] = "bytes" }, "stdio")
		if case.fault then disk.faults[case.fault] = case.with end
		Fixture.with_writer({ disk = disk }, function(writer)
			local content, status, detail = writer.read_classified(TARGET)
			eq({ content, status, detail }, case.result, "read case " .. index)
		end)
	end
end

local function adapter_reads(helpers)
	local eq = helpers.assert_eq
	local on_error = function() end
	for index, case in ipairs({
		{ function() return "bytes", "ok", "ignored" end, { "bytes", "ok" } },
		{ function() return nil, "ok" end, { nil, "error", "classified read failed" } },
		{ function() return "bytes", "absent", "gone" end, { nil, "absent", "gone" } },
		{ function() return "bytes", "error", "locked" end, { nil, "error", "locked" } },
		{ function() return "bytes" end, { nil, "error", "classified read failed" } },
		{ raiser("adapter broke"), { nil, "error", "adapter broke" } },
	}) do
		local adapter, calls = Fixture.recording_adapter(nil, { read_with_status = case[1] })
		Fixture.with_writer({}, function(writer)
			local content, status, detail = writer.read_classified(TARGET, adapter, on_error)
			eq({ content, status, detail }, case[2], "adapter read case " .. index)
		end)
		eq(calls, { { name = "read_with_status", count = 2, TARGET, on_error } })
	end
	-- An adapter with no classified reader leaves the read to the shared path.
	local disk = Fixture.virtual_disk({ [TARGET] = "native" }, "stdio")
	Fixture.with_writer({ disk = disk }, function(writer)
		eq({ writer.read_classified(TARGET, {}) }, { "native", "ok" })
	end)
end

function M.register(helpers)
	local it = helpers.it
	helpers.describe("toml writer publication: source reads", function()
		it("writer publication classifies every read outcome", function() read_outcomes(helpers) end)
		it("writer publication reads through the adapter that classifies", function() adapter_reads(helpers) end)
	end)
end

return M
