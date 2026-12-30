--- _shared/tests/lua/core_text/toml_writer/staging_contract.lua

--- ==============================================================================
--- MODULE: TOML Writer Staging Contract
--- DESCRIPTION:
--- The bytes the shared writer leaves on disk when it publishes without a
--- platform adapter, the stage that must not stay behind, and the exact refusal.
---
--- FEATURES & RATIONALE:
--- 1. The virtual disk records every native step in order and injects one fault
---    at a time, once per staging owner.
--- 2. Real files cover the lane's own staging owner.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.core_text.toml_writer.fixture")
local pack, raiser, answer, TARGET = Fixture.pack, Fixture.raiser, Fixture.answer, Fixture.TARGET
-- Lua 5.4 moved unpack into table; LuaJIT keeps the global.
local unpack_values = table.unpack or unpack
local STAGE_OWNER = "core.lifecycle.engine.stage_owner"
local OLD = { status = "ok", content = "old" }





-- =============================
-- =============================
-- ======= 1/ Real Files =======
-- =============================
-- =============================

--- Runs body on a real path, then removes the file and its possible stages.
local function with_file(helpers, bytes, body)
	local path = os.tmpname()
	local has_stage_owner, StageOwner = pcall(require, STAGE_OWNER)
	local stages = { path .. ".tmp", has_stage_owner and StageOwner.stage_path(path) or nil }
	local function read(target)
		local file = io.open(target, "rb")
		if not file then return nil end
		local content = file:read("*a")
		file:close()
		return content
	end
	os.remove(path)
	if bytes then
		local file = assert(io.open(path, "wb"))
		file:write(bytes); file:close()
	end
	local called, detail = xpcall(function()
		body(path, read)
		for _, stage in ipairs(stages) do helpers.assert_nil(read(stage), "no stage stays beside the file") end
	end, debug.traceback)
	os.remove(path)
	for _, stage in ipairs(stages) do os.remove(stage) end
	if not called then error(detail, 0) end
end

local function exact_bytes(helpers)
	local eq = helpers.assert_eq
	Fixture.with_writer({}, function(writer)
		with_file(helpers, nil, function(path, read)
			local first, second = "a = \"\0\r\n\195\169\"\n", "b = 2\n"
			eq(pack(writer.publish_if_unchanged(path, first, nil, { status = "absent" })), { count = 1, true },
				"an absent file is created")
			eq(read(path), first, "every byte reaches the disk")
			eq(pack(writer.publish_if_unchanged(path, second, nil, { status = "ok", content = first })),
				{ count = 1, true }, "the bytes the caller read are replaced")
			eq(read(path), second)
		end)
	end)
end

local function changed_file(helpers)
	local eq = helpers.assert_eq
	Fixture.with_writer({}, function(writer)
		with_file(helpers, "newer\n", function(path, read)
			eq({ writer.publish_if_unchanged(path, "mine\n", nil, { status = "ok", content = "older\n" }) },
				{ false, "source changed before publication: ok" })
			eq({ writer.publish_if_unchanged(path, "mine\n", nil, { status = "absent" }) },
				{ false, "source changed before publication: ok" }, "a file created since is kept")
			eq(read(path), "newer\n")
		end)
	end)
end

local function exact_removal(helpers)
	local eq = helpers.assert_eq
	Fixture.with_writer({}, function(writer)
		with_file(helpers, "edited\n", function(path, read)
			eq({ writer.remove_if_unchanged(path, nil, { status = "ok", content = "published\n" }) },
				{ false, "source changed before removal: ok" })
			eq(read(path), "edited\n")
			eq(pack(writer.remove_if_unchanged(path, nil, { status = "ok", content = "edited\n" })), { count = 1, true })
			helpers.assert_nil(read(path), "the file is gone")
		end)
	end)
end





-- ==========================
-- ==========================
-- ======= 2/ Staging =======
-- ==========================
-- ==========================

--- Publishes "new" over "old" with one fault and returns what is observable.
local function publish(mode, fault, extra)
	extra = extra or {}
	local disk = Fixture.virtual_disk({ [TARGET] = "old" }, mode)
	for name, value in pairs(fault or {}) do disk.faults[name] = value end
	local result
	Fixture.with_writer({ disk = disk, windows = extra.windows }, function(writer)
		result = pack(writer.publish_if_unchanged(TARGET, "new", nil, extra.expected or OLD, nil, extra.admission))
	end)
	return result, disk
end

--- The steps one staging owner records when it opens, drops and renames its stage.
local function staging_steps(mode)
	local stage = Fixture.virtual_disk({}, mode).stage
	return "open " .. stage .. (mode == "native" and " wx" or " w"),
		(mode == "native" and "discard " or "remove ") .. stage,
		"rename " .. stage .. " " .. TARGET
end

local function ordered_steps(helpers, mode)
	local eq = helpers.assert_eq
	local opened, _, renamed = staging_steps(mode)
	local result, disk = publish(mode)
	eq(result, { count = 1, true })
	eq(disk.files, { [TARGET] = "new" }, "only the published file stays")
	local expected = { opened, "write", "close", "read " .. TARGET }
	if mode == "native" then expected[#expected + 1] = "image" end
	expected[#expected + 1] = renamed
	eq(disk.trace, expected)
end

local function staging_faults(helpers, mode)
	local eq = helpers.assert_eq
	local opened, dropped, renamed = staging_steps(mode)
	local open_only, written = { opened }, { opened, "write", "close", dropped }
	local checked = { opened, "write", "close", "read " .. TARGET, dropped }
	local before_rename = { opened, "write", "close", "read " .. TARGET }
	if mode == "native" then before_rename[#before_rename + 1] = "image" end
	local at_rename = { unpack_values(before_rename) }
	at_rename[#at_rename + 1] = renamed; at_rename[#at_rename + 1] = dropped
	local cases = {
		{ "open", answer(nil, "read-only disk", 30), "cannot open staging file: read-only disk", open_only },
		{ "open", raiser("open broke"), "cannot open staging file: open broke", open_only },
		{ "write", answer(nil, "disk full"), "write failed: disk full", written },
		{ "write", answer(false, "disk full"), "write failed: disk full", written },
		{ "write", raiser("write broke"), "write failed: write broke", written },
		{ "close", answer(nil, "flush lost"), "close failed: flush lost", written },
		{ "close", answer(false, "flush lost"), "close failed: flush lost", written },
		{ "close", raiser("close broke"), "close failed: close broke", written },
		{ "source_open", answer(nil, "No such file", 2), "source changed before publication: absent", { opened, "write", "close", dropped } },
		{ "source_read", answer("edited"), "source changed before publication: ok", checked },
		{ "source_read", answer(nil, "I/O error"), "source changed before publication: source read failed: I/O error", checked },
		{ "rename", answer(nil, "busy"), "rename failed: busy", at_rename },
		{ "rename", answer(1, "unproven"), "rename failed: unproven", at_rename },
		{ "rename", raiser("rename broke"), "rename failed: rename broke", at_rename },
		-- An unreadable source proves nothing, even to a caller whose own read failed.
		{ "source_open", answer(nil, "Permission denied", 13), "source changed before publication: source open failed: Permission denied",
			{ opened, "write", "close", dropped }, { status = "error" } },
		{ "source_open", answer(nil, "Permission denied", 13), "source changed before publication: source open failed: Permission denied",
			{ opened, "write", "close", dropped }, { status = "absent" } },
		-- A raised value is never read as the step's own answer.
		{ "rename", raiser(true), "rename failed: true", at_rename },
	}
	for index, case in ipairs(cases) do
		local label = case[1] .. " fault, case " .. index
		local result, disk = publish(mode, { [case[1]] = case[2] }, { expected = case[5] })
		eq(result, { count = 2, false, case[3] }, label)
		eq(disk.trace, case[4], label .. ": steps")
		eq(disk.files, { [TARGET] = "old" }, label .. ": the live file stays and the stage goes")
	end
end

local function creation_over_absence(helpers, mode)
	local eq = helpers.assert_eq
	local disk = Fixture.virtual_disk({}, mode)
	Fixture.with_writer({ disk = disk }, function(writer)
		eq({ writer.publish_if_unchanged(TARGET, "new", nil, { status = "absent" }) }, { true })
		eq(disk.files, { [TARGET] = "new" })
	end)
	local result
	result, disk = publish(mode, nil, { expected = { status = "absent", content = "new" } })
	eq(result, { count = 2, false, "source changed before publication: ok" }, "a file created since is kept")
	eq(disk.files, { [TARGET] = "old" })
	-- An empty file and no file are different sources.
	disk = Fixture.virtual_disk({}, mode)
	Fixture.with_writer({ disk = disk }, function(writer)
		eq({ writer.publish_if_unchanged(TARGET, "", nil, { status = "ok", content = "" }) },
			{ false, "source changed before unchanged acknowledgement: absent" })
	end)
	eq(disk.files, {}, "a file deleted since is not reported as saved")
end

local function unchanged_acknowledgement(helpers, mode)
	local eq = helpers.assert_eq
	local same = { status = "ok", content = "new" }
	local cases = {
		{ files = { [TARGET] = "new" }, result = { count = 1, true } },
		{ files = { [TARGET] = "other" }, result = { count = 2, false, "source changed before unchanged acknowledgement: ok" } },
		{ files = {}, result = { count = 2, false, "source changed before unchanged acknowledgement: absent" } },
		{ files = { [TARGET] = "new" }, fault = raiser("reader broke"),
			result = { count = 2, false, "source changed before unchanged acknowledgement: source open raised: reader broke" } },
		{ files = { [TARGET] = "new" }, admission = function() return false end,
			result = { count = 2, false, "publication admission refused" } },
	}
	for index, case in ipairs(cases) do
		local disk = Fixture.virtual_disk(case.files, mode)
		disk.faults.source_open = case.fault
		Fixture.with_writer({ disk = disk }, function(writer)
			eq(pack(writer.publish_if_unchanged(TARGET, "new", nil, same, nil, case.admission)), case.result, "case " .. index)
		end)
		for _, entry in ipairs(disk.trace) do eq(entry, "read " .. TARGET, "nothing is staged, case " .. index) end
	end
	-- An absent precondition never counts as an unchanged file.
	local disk = Fixture.virtual_disk({}, mode)
	Fixture.with_writer({ disk = disk }, function(writer)
		eq({ writer.publish_if_unchanged(TARGET, "new", nil, { status = "absent", content = "new" }) }, { true })
	end)
	eq(disk.files, { [TARGET] = "new" }, "the absent file is created")
end

local function final_admission(helpers, mode)
	local eq = helpers.assert_eq
	local _, dropped = staging_steps(mode)
	for index, case in ipairs({
		{ function() return true end, true },
		{ function() return false end, false },
		{ function() return 1 end, false },
		{ function() error("page closed") end, false },
	}) do
		local seen
		local disk
		local result
		local admission = function()
			seen = #disk.trace
			return case[1]()
		end
		disk = Fixture.virtual_disk({ [TARGET] = "old" }, mode)
		Fixture.with_writer({ disk = disk }, function(writer)
			result = pack(writer.publish_if_unchanged(TARGET, "new", nil, OLD, nil, admission))
		end)
		eq(seen, 4, "the admission runs after the final source read, case " .. index)
		if case[2] then
			eq(result, { count = 1, true }); eq(disk.files, { [TARGET] = "new" })
		else
			eq(result, { count = 2, false, "publication admission refused" }, "case " .. index)
			eq(disk.files, { [TARGET] = "old" }); eq(disk.trace[5], dropped)
			eq(#disk.trace, 5, "a refused admission reaches no later step")
		end
	end
end

local function unproven_image(helpers)
	local eq = helpers.assert_eq
	for index, fault in ipairs({ function() return false end, function() return 1 end, raiser("image broke"), raiser(true) }) do
		local result, disk = publish("native", { image = fault })
		eq(result, { count = 2, false, "staging image verification refused" }, "case " .. index)
		eq(disk.trace[#disk.trace], "image", "a stage that may be another owner's is not removed")
		eq(disk.files, { [TARGET] = "old", [disk.stage] = "new" })
	end
end

local function windows_backup(helpers)
	local eq = helpers.assert_eq
	local backup = TARGET .. ".bak"
	local stage = TARGET .. ".tmp"
	local prefix = { "open " .. stage .. " w", "write", "close", "read " .. TARGET, "rename " .. stage .. " " .. TARGET }
	local function busy() return nil, "exists" end
	local cases = {
		{ rename = { busy }, ok = true, files = { [TARGET] = "new" },
			steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "remove " .. backup } },
		{ rename = { raiser("exists") }, ok = true, files = { [TARGET] = "new" },
			steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "remove " .. backup } },
		{ rename = { raiser(true) }, ok = true, files = { [TARGET] = "new" },
			steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "remove " .. backup } },
		{ rename = { busy, false, raiser(true) }, err = "rename failed: true", files = { [TARGET] = "old" },
			steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "rename " .. backup .. " " .. TARGET, "remove " .. stage } },
		{ rename = { busy, false, function() return nil, "still held" end }, err = "rename failed: still held", files = { [TARGET] = "old" },
			steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "rename " .. backup .. " " .. TARGET, "remove " .. stage } },
		{ rename = { busy, false, raiser("still broken") }, err = "rename failed: still broken", files = { [TARGET] = "old" },
			steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "rename " .. backup .. " " .. TARGET, "remove " .. stage } },
		{ rename = { busy, false, function() return 1, "unproven" end }, err = "rename failed: unproven", files = { [TARGET] = "old" },
			steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "rename " .. stage .. " " .. TARGET, "rename " .. backup .. " " .. TARGET, "remove " .. stage } },
		{ rename = { busy, function() return nil, "no backup" end }, err = "rename failed: exists", files = { [TARGET] = "old" },
			steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "remove " .. stage } },
		{ rename = { busy, raiser("no backup") }, err = "rename failed: exists", files = { [TARGET] = "old" },
			steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "remove " .. stage } },
		{ rename = { busy, raiser(true) }, err = "rename failed: exists", files = { [TARGET] = "old" },
			steps = { "remove " .. backup, "rename " .. TARGET .. " " .. backup, "remove " .. stage } },
		{ rename = {}, ok = true, files = { [TARGET] = "new" }, steps = {} },
		{ rename = { busy }, admission = function() return true end, err = "rename failed: exists",
			files = { [TARGET] = "old" }, steps = { "remove " .. stage } },
	}
	for index, case in ipairs(cases) do
		local result, disk = publish("stdio", { rename = case.rename }, { windows = true, admission = case.admission })
		eq(result, case.ok and { count = 1, true } or { count = 2, false, case.err }, "case " .. index)
		local steps = { unpack_values(prefix) }
		for _, entry in ipairs(case.steps) do steps[#steps + 1] = entry end
		eq(disk.trace, steps, "case " .. index)
		eq(disk.files, case.files, "case " .. index)
	end
end

function M.register(helpers)
	local it = helpers.it
	helpers.describe("toml writer publication: real files", function()
		it("writer publication creates and replaces exactly the given bytes", function() exact_bytes(helpers) end)
		it("writer publication leaves a file another writer changed", function() changed_file(helpers) end)
		it("writer publication removes a file only while it holds the published bytes", function() exact_removal(helpers) end)
	end)
	helpers.describe("toml writer publication: staging", function()
		for _, mode in ipairs({ "native", "stdio" }) do
			it("writer publication stages, rechecks the source, then renames (" .. mode .. ")", function() ordered_steps(helpers, mode) end)
			it("writer publication keeps the live file on every staging fault (" .. mode .. ")", function() staging_faults(helpers, mode) end)
			it("writer publication creates a file only while it is still absent (" .. mode .. ")", function() creation_over_absence(helpers, mode) end)
			it("writer publication acknowledges unchanged bytes without staging (" .. mode .. ")", function() unchanged_acknowledgement(helpers, mode) end)
			it("writer publication asks the caller's admission last and strictly (" .. mode .. ")", function() final_admission(helpers, mode) end)
		end
		it("writer publication never renames a stage whose image is unproven", function() unproven_image(helpers) end)
		it("writer publication replaces through a backup on Windows only", function() windows_backup(helpers) end)
	end)
end

return M
