--- tests/unit/core/fs/adapters/test_storage_reentry.lua

--- ==============================================================================
--- MODULE: Storage Reentry
--- DESCRIPTION:
--- Reading and writing the settings file runs callbacks of other modules, and
--- one of them may call the store again. The call made from inside must be
--- refused, never served from a half-read file, and the one under way must end
--- as it would have. The modules the store works with are fixed the same way.
--- ==============================================================================

local Fixture = require("tests.support.core.fs.storage_adapter_fixture")
local helpers, with_store = Fixture.helpers, Fixture.storage_cohort_fixture
local Reader = require("core.fs.engine.regular_file_reader")
local json = require("core.text.engine.json")

--- Runs a body while the nth opening of a path first runs a callback.
--- @param path string
--- @param nth number
--- @param callback function
--- @param body function
--- @return any ... What the body answered.
local function during_read(path, nth, callback, body)
	local original, reads = Reader.open, 0
	Reader.open = function(target, ...)
		if target == path then
			reads = reads + 1
			if reads == nth then callback() end
		end
		return original(target, ...)
	end
	local result = { pcall(body) }
	Reader.open = original
	if not result[1] then error(result[2], 0) end
	helpers.assert_true(reads >= nth, "the case reached the read it names")
	return unpack(result, 2, table.maxn(result))
end

helpers.describe("storage reentry: while a dialog's setting is read", function()
	helpers.it("nothing else is read or written", function()
		with_store('{"a":"old","b":1}', function(storage, _, path, _, _, read)
			local during
			local value, receipt = during_read(path, 1, function()
				during = { storage.get("b", "d"), storage.has("b"), storage.read_exact("b"), storage.keys(), storage.set("b", 2),
					storage.set_many({ b = 2 }), storage.delete("b"), storage.clear(), storage.capture_string_edit("b") == nil }
			end, function() return storage.capture_string_edit("a") end)
			helpers.assert_eq(during, { "d", false, false, {}, false, false, false, false, true })
			helpers.assert_eq({ value, read(path), storage.get("b") }, { "old", '{"a":"old","b":1}', 1 })
			helpers.assert_eq(storage.commit_string_edit(receipt, "new"), true)
		end)
	end)

	helpers.it("an earlier answer is not written either", function()
		with_store('{"a":"old"}', function(storage, _, path, _, _, read)
			local _, first = storage.capture_string_edit("a")
			local committed
			during_read(path, 1, function() committed = storage.commit_string_edit(first, "new") end,
				function() return storage.capture_string_edit("a") end)
			helpers.assert_eq({ committed, read(path) }, { false, '{"a":"old"}' })
		end)
	end)

	helpers.it("a read that raises gives no receipt and frees the store", function()
		with_store('{"a":"old"}', function(storage)
			local original = Reader.open
			Reader.open = function() error("raised") end
			local ok, captured = pcall(function() return { storage.capture_string_edit("a") } end)
			Reader.open = original
			helpers.assert_eq({ ok, captured }, { true, {} })
			helpers.assert_eq({ storage.set("a", "new"), storage.get("a") }, { true, "new" })
		end)
	end)
end)

helpers.describe("storage reentry: an error the reader does not answer for", function()
	helpers.it("gives no receipt and leaves the settings writable", function()
		-- Every ordinary read failure is an answer, so the error is injected: the
		-- reader module itself is unusable while the dialog's setting is read.
		local NAME = "core.fs.engine.regular_file_reader"
		with_store('{"a":"old"}', function(storage, _, path, _, _, read)
			local original = package.loaded[NAME]
			package.loaded[NAME] = true
			local ok, captured = pcall(function() return { storage.capture_string_edit("a") } end)
			package.loaded[NAME] = original
			helpers.assert_eq({ storage.set("a", "new"), read(path) }, { true, '{"a":"new"}' })
			helpers.assert_eq({ ok, captured }, { true, {} })
		end)
	end)
end)

helpers.describe("storage reentry: while the store is loaded", function()
	helpers.it("the call from inside sees an unavailable store, the one under way its values", function()
		with_store('{"a":1}', function(storage, _, path, _, _, read)
			local during
			local value = during_read(path, 1, function()
				during = { storage.get("a", "d"), storage.has("a"), storage.read_exact("a"), storage.set("a", 2), storage.acquire_owned({}, { "a" }),
					storage.capture_string_edit("a") == nil }
			end, function() return storage.get("a") end)
			helpers.assert_eq({ value, during, read(path) }, { 1, { "d", false, false, false, false, true }, '{"a":1}' })
			helpers.assert_eq(storage.set("a", 3), true)
		end)
	end)
end)

helpers.describe("storage reentry: a codec replaced while the file is read", function()
	helpers.it("is never handed the settings", function()
		for _, name in ipairs({ "decode_root_object_source", "splice_root_object_source" }) do
			for _, call in ipairs({ function(storage) return storage.capture_string_edit("a") == nil end,
				function(storage) return storage.set("a", 2) == false end }) do
				with_store('{"a":1}', function(storage, _, path, _, _, read)
					helpers.assert_eq(storage.get("a"), 1)
					local original, handed = json[name], 0
					local ok, refused = pcall(during_read, path, 1, function()
						json[name] = function(...) handed = handed + 1; return original(...) end
					end, function() return call(storage) end)
					json[name] = original
					helpers.assert_eq({ ok, refused, handed, read(path) }, { true, true, 0, '{"a":1}' }, name)
				end)
			end
		end
	end)
end)

helpers.describe("storage reentry: the return to the source", function()
	helpers.it("keeps the one inverse it first took", function()
		local NAME = "settings.engine.migration.file_inverse"
		with_store('{"a":1}', function(storage, files, path, backup, _, read)
			local owner = {}
			helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true)
			local receipt = storage.capture_owned(owner)
			helpers.assert_eq(storage.publish_owned(owner, receipt, { a = { present = true, value = 2 } }, backup, files), true)
			local original, replaced = package.loaded[NAME], 0
			package.loaded[NAME] = { settle_publication = function() replaced = replaced + 1; return true end,
				restore = function() replaced = replaced + 1; return true end }
			local ok, restored = pcall(storage.restore_owned, owner, receipt)
			package.loaded[NAME] = original
			helpers.assert_eq({ ok, restored, replaced, read(path) }, { true, true, 0, '{"a":1}' })
		end)
	end)
end)

local CHANGE = { a = { a = { present = true, value = 2 } }, b = { b = { present = true, value = 2 } } }

--- Runs a body with two owners, of "a" and of "b", and their receipts.
--- @param body function Receives storage, a publish(name, backup, port), the paths and read.
local function with_owners(body)
	with_store('{"a":1,"b":1}', function(storage, files, path, backup, write, read)
		local owners, receipts = { a = {}, b = {} }, {}
		for name, owner in pairs(owners) do
			helpers.assert_eq(storage.acquire_owned(owner, { name }), true)
			receipts[name] = storage.capture_owned(owner)
		end
		body({ storage = storage, files = files, path = path, backup = backup, write = write, read = read,
			publish = function(name, target, port)
				return storage.publish_owned(owners[name], receipts[name], CHANGE[name], target, port or files)
			end,
			restore = function(name) return storage.restore_owned(owners[name], receipts[name]) end,
			pending = function(name) return storage.pending_owned(owners[name], receipts[name]) end })
	end)
end

--- A file adapter that runs a callback once, around the write of one path.
--- @param files table
--- @param target string
--- @param before function|nil
--- @param after function|nil
--- @return table port
local function around(files, target, before, after)
	return { delete = files.delete, write_if_unchanged = function(path, ...)
		if path == target and before then before() end
		local written, detail, cleanup = files.write_if_unchanged(path, ...)
		if path == target and after then after() end
		return written, detail, cleanup
	end }
end

helpers.describe("storage reentry: two owners at once", function()
	helpers.it("the second cannot take the backup name the first is writing", function()
		with_owners(function(held)
			local inner
			local port = around(held.files, held.backup, function() inner = held.publish("b", held.backup) end)
			helpers.assert_eq({ held.publish("a", held.backup, port), inner }, { true, false })
			helpers.assert_eq(held.read(held.path), '{"a":2,"b":1}')
		end)
	end)

	helpers.it("the second cannot write the store while the first reads it back", function()
		with_owners(function(held)
			local open, written, inner = Reader.open, false, nil
			Reader.open = function(target, ...)
				if target == held.path and written then
					written = false
					inner = held.publish("b", held.backup .. "2")
				end
				return open(target, ...)
			end
			-- The writer checks its own bytes first: the store's readback is the next opening after that.
			local port = around(held.files, held.path, nil, function() written = true end)
			local ok, outer = pcall(held.publish, "a", held.backup, port)
			Reader.open = open
			helpers.assert_eq({ ok, outer, inner, held.read(held.path) }, { true, true, false, '{"a":2,"b":1}' })
		end)
	end)

	helpers.it("a return is not done while the file is not the source again", function()
		with_owners(function(held)
			helpers.assert_eq(held.publish("a", held.backup), true)
			local open, reads = Reader.open, 0
			Reader.open = function(target, ...)
				if target == held.path and held.read(held.path) == '{"a":1,"b":1}' then
					reads = reads + 1
					held.write(held.path, '{"a":1,"b":7}')
				end
				return open(target, ...)
			end
			local ok, restored = pcall(held.restore, "a")
			Reader.open = open
			helpers.assert_eq({ ok, restored, reads }, { true, false, 1 })
			helpers.assert_eq({ held.pending("a"), held.read(held.path) }, { true, '{"a":1,"b":7}' })
			held.write(held.path, '{"a":1,"b":1}')
			helpers.assert_eq({ held.restore("a"), held.pending("a") }, { true, false })
		end)
	end)
end)
