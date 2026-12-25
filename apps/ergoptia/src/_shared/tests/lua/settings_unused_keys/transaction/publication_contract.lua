--- _shared/tests/lua/settings_unused_keys/transaction/publication_contract.lua

--- ==============================================================================
--- MODULE: Unused Keys Transaction: Publication
--- DESCRIPTION:
--- The exact order of native requests of one removal, its log lines and every
--- refusal.
--- ==============================================================================

local Fixture = require("tests.lua.settings_unused_keys.transaction.fixture")
local Writer = require("core.text.engine.toml_codec.writer")
local PATH = Fixture.PATH
local BACKUP = Fixture.BACKUP
local SOURCE = Fixture.SOURCE
local CLEANED = Fixture.CLEANED
local STARTED = Fixture.STARTED
local load_engine = Fixture.load_engine
local new_disk = Fixture.new_disk
local remove = Fixture.remove
local key_x = Fixture.key_x
local refused = Fixture.refused
local raised_here = Fixture.raised_here

local helpers

--- The logger a driver may lack.
local function logger_cases()
	helpers.describe("unused keys transaction: logger", function()
		helpers.it("logs through the shim where the driver has no usable logger", function()
			for _, own in ipairs({ "missing", "unusable" }) do
				local engine, lines = load_engine(own == "unusable" and "text" or nil)
				remove(engine, new_disk(nil), { key_x() })
				helpers.assert_eq(#lines, 2, own)
				helpers.assert_eq(lines[1], STARTED)
			end
		end)
	end)
end

--- The order of a publication.
local function publication_cases()
	helpers.describe("unused keys transaction: publication", function()
		helpers.it("reads, backs up, reads the copy back, then publishes", function()
			local engine, lines = load_engine("recording")
			local disk = new_disk(SOURCE)
			helpers.assert_eq(remove(engine, disk, { key_x() }),
				{ status = "removed", backup = BACKUP, removed = 1, previous = SOURCE, content = CLEANED })
			helpers.assert_eq(disk.calls, { "read " .. PATH, "backup " .. BACKUP, "read " .. BACKUP, "publish " .. PATH })
			helpers.assert_eq(disk.files, { [PATH] = CLEANED, [BACKUP] = SOURCE })
			helpers.assert_eq(lines, { STARTED, "success config_unused_keys: Removed 1 unused key(s) from '" .. PATH
				.. "'; backup at '" .. BACKUP .. "'." })
		end)

		helpers.it("publishes nothing when every listed key is already gone", function()
			local engine = load_engine("recording")
			local disk = new_disk(CLEANED)
			helpers.assert_eq(remove(engine, disk, { key_x() }),
				{ status = "removed", backup = BACKUP, removed = 0, previous = CLEANED, content = CLEANED })
			helpers.assert_eq(#disk.calls, 3)
		end)

		helpers.it("goes through the shared writer by default, stamped with the local time", function()
			local engine = load_engine("recording")
			local original_read, original_publish = Writer.read_classified, Writer.publish_if_unchanged
			local files, calls, adapter = { [PATH] = SOURCE }, {}, { name = "adapter" }
			Writer.read_classified = function(path, file_adapter)
				calls[#calls + 1] = { "read", path, file_adapter }
				return files[path], "ok"
			end
			Writer.publish_if_unchanged = function(path, content, file_adapter, expected)
				calls[#calls + 1] = { "publish", path, content, file_adapter, expected }
				files[path] = content
				return true
			end
			local before = os.date(engine.STAMP_FORMAT)
			local ok, result = pcall(engine.remove, { path = PATH, keys = { key_x() }, file_adapter = adapter })
			local after = os.date(engine.STAMP_FORMAT)
			Writer.read_classified, Writer.publish_if_unchanged = original_read, original_publish
			assert(ok, result)
			helpers.assert_eq(result.status, "removed")
			local stamp = result.backup:match("^/virtual/unused_keys_mutation/config%.backup%-(%d%d%d%d%d%d%d%d%-%d%d%d%d%d%d)%.toml$")
			helpers.assert_true(stamp ~= nil and stamp >= before and stamp <= after, result.backup)
			helpers.assert_eq(calls, {
				{ "read", PATH, adapter },
				{ "publish", result.backup, SOURCE, adapter, { status = "absent" } },
				{ "read", result.backup, adapter },
				{ "publish", PATH, CLEANED, adapter, { status = "ok", content = SOURCE } },
			})
		end)

		helpers.it("raises at a caller that names no file or no key", function()
			local engine = load_engine("recording")
			for _, options in ipairs({ false, "path", {}, { path = "", keys = { key_x() } }, { path = 5, keys = { key_x() } } }) do
				helpers.assert_eq(raised_here(helpers, "publication_contract", function() local result = engine.remove(options); return result end),
					"config_unused_keys.remove needs a path")
			end
			for _, keys in ipairs({ false, "keys", {} }) do
				helpers.assert_eq(raised_here(helpers, "publication_contract", function()
					local result = engine.remove({ path = PATH, keys = keys }); return result
				end), "config_unused_keys.remove needs at least one key to remove")
			end
		end)
	end)
end

--- Every refused removal.
local function refusal_cases()
	helpers.describe("unused keys transaction: refusals", function()
		--- Expects one refusal, its log and the untouched configuration.
		local function expect(status, detail, changes, source, calls)
			local engine, lines = load_engine("recording")
			local disk = new_disk(source or SOURCE)
			helpers.assert_eq(remove(engine, disk, { key_x() }, changes), { status = status, backup = BACKUP, removed = 0 })
			helpers.assert_eq(lines, { STARTED, refused(status, detail) })
			helpers.assert_eq(disk.files[PATH], source or SOURCE)
			helpers.assert_eq(#disk.calls, calls)
		end

		helpers.it("names why the configuration could not be read", function()
			expect("unreadable", "denied", { read = function() return nil, "error", "denied" end }, nil, 0)
			expect("unreadable", "error", { read = function() return nil, "error" end }, nil, 0)
			expect("unreadable", "error", { read = function() return SOURCE, "error" end }, nil, 0)
			expect("unreadable", "ok", { read = function() return nil, "ok" end }, nil, 0)
			expect("unreadable", "reader down", { read = function() error("reader down", 0) end }, nil, 0)
		end)

		helpers.it("names why the backup was not made", function()
			local exact = "the backup '" .. BACKUP .. "' does not hold the exact bytes"
			expect("backup_failed", "disk full", { create_backup = function() return false, "disk full" end }, nil, 1)
			expect("backup_failed", "yes", { create_backup = function() return "yes" end }, nil, 1)
			expect("backup_failed", "native failure", { create_backup = function() error("native failure", 0) end }, nil, 1)
			for _, copy in ipairs({ { SOURCE .. "#", "ok" }, { SOURCE, "error" }, { nil, "absent" }, "raise" }) do
				local reads = 0
				expect("backup_failed", exact, { read = function()
					reads = reads + 1
					if reads == 1 then return SOURCE, "ok" end
					if copy == "raise" then error("reader down") end
					return copy[1], copy[2]
				end }, nil, 1)
			end
		end)

		helpers.it("names why the cleaned file was not published", function()
			expect("write_failed", "disk full", { publish = function() return false, "disk full" end }, nil, 3)
			expect("write_failed", "yes", { publish = function() return "yes" end }, nil, 3)
			expect("write_failed", "native failure", { publish = function() error("native failure", 0) end }, nil, 3)
			expect("write_failed", "the cleaned content would not parse", nil, SOURCE .. "y = 3\n", 3)
		end)

		helpers.it("defers to a file changed since its preview", function()
			local engine, lines = load_engine("recording")
			local disk = new_disk(SOURCE)
			helpers.assert_eq(remove(engine, disk, { key_x() }, { expected_source = SOURCE .. "#" }),
				{ status = "changed", backup = BACKUP, removed = 0 })
			helpers.assert_eq(disk.calls, { "read " .. PATH })
			helpers.assert_eq(lines, { STARTED, "warn config_unused_keys: Cleanup deferred: '" .. PATH
				.. "' changed after the preview was opened." })
			helpers.assert_eq(remove(engine, disk, { key_x() }, { expected_source = SOURCE }).status, "removed")
		end)
	end)
end

--- Registers the vectors in a driver suite.
--- @param driver table Driver test API.
return function(driver)
	helpers = driver
	logger_cases()
	publication_cases()
	refusal_cases()
end
