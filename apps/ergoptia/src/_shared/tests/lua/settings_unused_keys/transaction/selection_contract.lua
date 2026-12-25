--- _shared/tests/lua/settings_unused_keys/transaction/selection_contract.lua

--- ==============================================================================
--- MODULE: Unused Keys Transaction: Selections
--- DESCRIPTION:
--- Whole-root selections and saved model rows: what is removed once and what a
--- changed preview refuses.
--- ==============================================================================

local Fixture = require("tests.lua.settings_unused_keys.transaction.fixture")
local Outdated = require("settings.engine.migration.outdated")
local PATH = Fixture.PATH
local LOST = Fixture.LOST
local SOURCE = Fixture.SOURCE
local CLEANED = Fixture.CLEANED
local SILENT = Fixture.SILENT
local load_engine = Fixture.load_engine
local new_disk = Fixture.new_disk
local remove = Fixture.remove
local key_x = Fixture.key_x
local refused = Fixture.refused

local helpers

local ROOTS = "gone.a = 1\n[a]\nx = 1\n"

--- A preview of ROOTS whose readers can change their mind.
local function preview(engine, disk, readers)
	local scan = engine.find({ path = PATH, whole_unread_roots = true, read = disk.seams.read,
		collect = function(document, mark) mark("a"); if readers.also then readers.also(document, mark) end end })
	disk.calls = {}
	return scan.keys
end
local function expect(detail, prepare, calls)
	local engine, lines = load_engine("recording")
	local disk, readers = new_disk(ROOTS), {}
	local keys = preview(engine, disk, readers)
	helpers.assert_eq(#keys, 1)
	local changes = prepare(keys, disk, readers)
	helpers.assert_eq(remove(engine, disk, keys, changes).status, "write_failed", detail)
	helpers.assert_contains(lines[#lines], "(write_failed: " .. detail .. ")")
	helpers.assert_eq(disk.files[PATH], ROOTS)
	helpers.assert_eq(#disk.calls, calls, detail)
end

--- The previewed root and its checks.
local function root_removal_cases()
	helpers.it("removes the previewed root once, and never again from its restored source", function()
		local engine, lines = load_engine("recording")
		local disk = new_disk(ROOTS)
		local keys = preview(engine, disk, {})
		helpers.assert_eq(remove(engine, disk, keys).status, "removed")
		helpers.assert_eq(disk.files[PATH], "[a]\nx = 1\n")
		disk.files = { [PATH] = ROOTS }
		helpers.assert_eq(remove(engine, disk, keys).status, "write_failed")
		helpers.assert_eq(lines[#lines], refused("write_failed", LOST))
		helpers.assert_eq(disk.files, { [PATH] = ROOTS }, "the refusal comes before the backup")
	end)

	helpers.it("refuses before the backup a preview of another file or of a root now read", function()
		local other = "/virtual/unused_keys_mutation/other.toml"
		local engine = load_engine("recording")
		local disk = new_disk(ROOTS)
		local keys = preview(engine, disk, {})
		disk.files[other] = ROOTS
		helpers.assert_eq(remove(engine, disk, keys, { path = other }).status, "write_failed")
		helpers.assert_eq(disk.calls, { "read " .. other })
		expect(LOST, function(_, _, readers) readers.also = function(_, mark) mark("gone", "a") end end, 1)
		expect(LOST, function(_, _, readers) readers.also = function() error("reader down") end end, 1)
	end)

	helpers.it("checks the root again after the backup and right before publishing", function()
		for passing, calls in pairs({ [1] = 3, [2] = 3 }) do
			expect(LOST, function(_, _, readers)
				local checks = 0
				readers.also = function(_, mark)
					checks = checks + 1
					if checks > passing then mark("gone") end
				end
			end, calls)
		end
		expect(LOST, function(_, _, readers)
			local checks = 0
			readers.also = function(_, mark)
				checks = checks + 1
				if checks == 2 then mark("gone") end
			end
		end, 3)
		local engine = load_engine("recording")
		local disk, readers, documents = new_disk(ROOTS), {}, 0
		local keys = preview(engine, disk, readers)
		readers.also = function(document)
			documents = documents + 1
			helpers.assert_eq(document, { gone = { a = 1 }, a = { x = 1 } })
		end
		helpers.assert_eq(remove(engine, disk, keys).status, "removed")
		helpers.assert_eq(documents, 3)
	end)

	helpers.it("keeps the readers' reports of that check inside it", function()
		local engine = load_engine("recording")
		local disk, readers = new_disk(ROOTS), {}
		local keys = preview(engine, disk, readers)
		readers.also = function() Outdated.report({ "a", "x" }, "retired", SILENT) end
		helpers.assert_eq(remove(engine, disk, keys).status, "removed")
	end)
end

--- The list identity of a selection.
local function root_list_cases()
	helpers.it("refuses a selection list replaced during the backup", function()
		expect("the native root selection changed", function(keys, disk)
			disk.after_backup = function() keys[2] = key_x() end
		end, 3)
		expect("the native root selection changed", function(keys, disk)
			disk.after_backup = function() setmetatable(keys, {}) end
		end, 3)
		expect("the captured native root row changed", function(keys, disk)
			disk.after_backup = function() keys[1] = key_x() end
		end, 3)
	end)

	helpers.it("does not hold ordinary keys to the list identity", function()
		local engine = load_engine("recording")
		local disk, keys = new_disk(SOURCE), { key_x() }
		disk.after_backup = function() keys[1] = nil end
		helpers.assert_eq(remove(engine, disk, keys).content, CLEANED, "the captured selection is what is removed")
	end)
end

--- Whole-root selections.
local function root_cases()
	helpers.describe("unused keys transaction: whole-root selection", function()
		root_removal_cases()
		root_list_cases()
	end)
end

--- The saved model rows.
local function saved_model_cases()
	helpers.describe("unused keys transaction: saved model rows", function()
		local BAD, GOOD = '{ backend = 5, name = "x" }', '{ backend = "b", name = "y" }'
		local MODELS = "[llm.models]\nstale = 1\nuser_models = [" .. BAD .. "," .. GOOD .. "]\n"

		local function preview(engine, disk)
			local keys = engine.find({ path = PATH, read = disk.seams.read, collect = function()
				Outdated.report("llm.models.user_models.1", "retired", SILENT)
			end }).keys
			helpers.assert_eq({ #keys, keys[1].kind, keys[2].key }, { 2, "saved_model_record", "stale" })
			disk.calls = {}
			return keys
		end

		helpers.it("cuts the invalid row, alone or with ordinary keys", function()
			for removed, expected in pairs({ "[llm.models]\nstale = 1\nuser_models = [" .. GOOD .. "]\n",
				"[llm.models]\nuser_models = [" .. GOOD .. "]\n" }) do
				local engine = load_engine("recording")
				local disk = new_disk(MODELS)
				local keys = preview(engine, disk)
				keys[removed + 1] = nil
				local result = remove(engine, disk, keys)
				helpers.assert_eq({ result.status, result.removed, disk.files[PATH] }, { "removed", removed, expected })
				disk.files = { [PATH] = MODELS }
				helpers.assert_eq(remove(engine, disk, keys).status, "write_failed", "a consumed row is not removed twice")
				helpers.assert_eq(disk.files, { [PATH] = MODELS })
			end
		end)

		helpers.it("refuses a changed row or a list replaced during the backup", function()
			for _, case in ipairs({
				{ "saved model cleanup row changed", 1, function(keys) keys[1].value = "{}" end },
				{ "the native saved model selection changed", 3, nil, function(keys) keys[2] = nil end },
				{ "the native saved model selection changed", 3, nil, function(keys) setmetatable(keys, {}) end },
				{ "the captured native saved model row changed", 3, nil, function(keys) keys[1] = key_x() end },
			}) do
				local engine, lines = load_engine("recording")
				local disk = new_disk(MODELS)
				local keys = preview(engine, disk)
				if case[3] then case[3](keys) end
				if case[4] then disk.after_backup = function() case[4](keys) end end
				local result = remove(engine, disk, keys)
				helpers.assert_eq({ result.status, result.removed, #disk.calls }, { "write_failed", 0, case[2] }, case[1])
				helpers.assert_contains(lines[#lines], ": " .. case[1] .. "); the file")
				helpers.assert_eq(disk.files[PATH], MODELS)
			end
		end)

		helpers.it("answers why the source-only removal was refused", function()
			local engine = load_engine("recording")
			local disk = new_disk(MODELS)
			local keys = preview(engine, disk)
			local content, detail = engine.remove_from_source(MODELS .. "# later\n", keys)
			helpers.assert_nil(content)
			helpers.assert_contains(detail, "saved model cleanup capability is unowned, stale or withdrawn")
			content, detail = engine.remove_from_source(MODELS .. "# later\n",
				{ keys[1], { section = "solo", key = "", value = "", kind = "section", path = { "solo" } } })
			helpers.assert_nil(content)
			helpers.assert_contains(detail, "saved model cleanup capability is unowned, stale or withdrawn")
			content, detail = engine.remove_from_source(MODELS,
				{ keys[1], { section = "solo", key = "", value = "", kind = "section", path = { "solo" } } })
			helpers.assert_eq({ content, detail }, { nil, "a whole-root request needs its private native preview" })
			local RecordList = require("core.text.engine.toml_codec.record_list")
			local original = RecordList.cleanup
			RecordList.cleanup = function() error("another update collides", 0) end
			local ok, refused_content, reason = pcall(engine.remove_from_source, MODELS, keys)
			RecordList.cleanup = original
			helpers.assert_eq({ ok, refused_content, reason }, { true, nil, "another update collides" })
		end)
	end)
end

--- Registers the vectors in a driver suite.
--- @param driver table Driver test API.
return function(driver)
	helpers = driver
	root_cases()
	saved_model_cases()
end
