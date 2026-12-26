--- tests/unit/core/fs/adapters/test_storage_owned_debt.lua

--- ==============================================================================
--- MODULE: Storage Owned Debt
--- DESCRIPTION:
--- While a held setting's file still owes a native cleanup, nobody may write the
--- store: not from inside that cleanup, not because another owner settled its
--- own work. And a return already made stays made, whatever is written next.
--- ==============================================================================

local Fixture = require("tests.support.core.fs.storage_adapter_fixture")
local helpers, with_store = Fixture.helpers, Fixture.storage_cohort_fixture
local Logger = require("core.logger.engine.shim")
local Reader = require("core.fs.engine.regular_file_reader")

local CHANGE = { a = { present = true, value = 2 } }

--- Runs a body with one owner of "a", its receipt, and a store whose write may owe a cleanup.
--- @param source string|nil Initial store.
--- @param body function Receives one table; `cleanup`, when set, is owed by each write of the store.
local function with_owner(source, body)
	with_store(source, function(storage, files, path, backup, write, read)
		local held = { storage = storage, path = path, write = write, read = read }
		local owner = {}
		helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true)
		local receipt = storage.capture_owned(owner)
		local port = { delete = files.delete, write_if_unchanged = function(target, ...)
			if target ~= path then return files.write_if_unchanged(target, ...) end
			local written, detail, native_cleanup = false, "refused", nil
			if not held.skipped then written, detail, native_cleanup = files.write_if_unchanged(target, ...) end
			held.writes = (held.writes or 0) + 1
			if not held.cleanup then return written, detail, native_cleanup end
			return false, "cleanup owed", held.cleanup
		end }
		held.publish = function() return storage.publish_owned(owner, receipt, CHANGE, backup, port) end
		held.restore = function() return storage.restore_owned(owner, receipt) end
		held.pending = function() return storage.pending_owned(owner, receipt) end
		body(held)
	end)
end

helpers.describe("storage owned debt: inside the cleanup", function()
	helpers.it("no setting is written, whether the publication or the return owes it", function()
		for _, returning in ipairs({ false, true }) do
			with_owner('{"a":1}', function(held)
				if returning then helpers.assert_eq(held.publish(), true) end
				local inside, settle = {}, false
				held.cleanup = function()
					inside[#inside + 1] = held.storage.set("free", 1)
					if not settle then return false, "refused" end
					return true, nil, true
				end
				local call = returning and held.restore or held.publish
				helpers.assert_eq({ call(), held.pending() }, { false, true })
				helpers.assert_eq({ held.restore(), held.pending() }, { false, true })
				settle = true
				local last = held.cleanup
				held.cleanup = nil
				helpers.assert_eq(type(last), "function")
				helpers.assert_eq({ held.restore(), held.read(held.path) }, { true, '{"a":1}' })
				helpers.assert_true(#inside >= 2, "the cleanup was asked again until it settled")
				for index, written in ipairs(inside) do helpers.assert_eq(written, false, "attempt " .. index) end
				helpers.assert_eq(held.storage.set("free", 1), true)
			end)
		end
	end)

	helpers.it("survives another owner's settled work", function()
		with_owner('{"a":1,"b":1}', function(held)
			local other = {}
			helpers.assert_eq(held.storage.acquire_owned(other, { "b" }), true)
			local receipt = held.storage.capture_owned(other)
			held.cleanup = function() return false, "refused" end
			helpers.assert_eq(held.publish(), false)
			helpers.assert_eq(held.storage.restore_owned(other, receipt), true)
			helpers.assert_eq({ held.storage.set("free", 1), held.pending() }, { false, true })
		end)
	end)
end)

helpers.describe("storage owned debt: a return already made", function()
	helpers.it("stays made whatever is written after it", function()
		with_owner('{"a":1}', function(held)
			helpers.assert_eq({ held.publish(), held.restore() }, { true, true })
			held.write(held.path, '{"a":5,"free":1}')
			helpers.assert_eq({ held.restore(), held.pending(), held.read(held.path) }, { true, false, '{"a":5,"free":1}' })
		end)
	end)
end)

--- Publishes while the store cannot be read back after its write.
--- @param held table
local function publish_blind(held)
	local open = Reader.open
	Reader.open = function(target, ...)
		if target == held.path and held.writes == 1 then return nil, "EIO", 5 end
		return open(target, ...)
	end
	local ok, published = pcall(held.publish)
	Reader.open = open
	helpers.assert_eq({ ok, published, held.pending() }, { true, false, true })
end

helpers.describe("storage owned debt: a return after an unknown write", function()
	helpers.it("finds out from the file what there is to undo", function()
		for name, case in pairs({
			written = { nil, true, '{"a":1}', 2 },
			["back to the source"] = { '{"a":1}', true, '{"a":1}', 1 },
			["another writer's"] = { '{"a":7}', false, '{"a":7}', 1 },
		}) do
			with_owner('{"a":1}', function(held)
				publish_blind(held)
				if case[1] then held.write(held.path, case[1]) end
				helpers.assert_eq({ held.restore(), held.pending(), held.read(held.path), held.writes }, { case[2], not case[2], case[3], case[4] }, name)
				helpers.assert_eq(held.storage.get("a"), 1, name)
			end)
		end
	end)

	helpers.it("says nothing in the log when the file cannot be read, and stays owed", function()
		with_owner('{"a":1}', function(held)
			local errors, original, open = 0, Logger.error, Reader.open
			Logger.error = function() errors = errors + 1 end
			local ok, err = pcall(function()
				publish_blind(held)
				Reader.open = function() return nil, "EIO", 5 end
				helpers.assert_eq({ held.restore(), held.pending() }, { false, true })
			end)
			Reader.open, Logger.error = open, original
			helpers.assert_eq({ ok, err, errors }, { true, nil, 0 })
		end)
	end)

	helpers.it("stays made once the file is the source again, whatever is written next", function()
		with_owner('{"a":1}', function(held)
			publish_blind(held)
			held.write(held.path, '{"a":1}')
			helpers.assert_eq(held.restore(), true)
			held.write(held.path, '{"a":5}')
			helpers.assert_eq({ held.restore(), held.pending(), held.read(held.path) }, { true, false, '{"a":5}' })
		end)
	end)
end)

helpers.describe("storage owned debt: a return among other writers", function()
	helpers.it("keeps what others changed when its own cleanup is owed", function()
		with_owner('{"a":1}', function(held)
			helpers.assert_eq(held.publish(), true)
			held.write(held.path, '{"a":2,"free":1}')
			local settle = false
			held.cleanup = function() return settle, nil, true end
			helpers.assert_eq({ held.restore(), held.pending() }, { false, true })
			settle = true
			helpers.assert_eq({ held.restore(), held.pending(), held.read(held.path) }, { true, false, '{"a":1,"free":1}' })
		end)
	end)

	helpers.it("is not made by a store whose method changed under its read", function()
		with_owner('{"a":1}', function(held)
			publish_blind(held)
			held.write(held.path, '{"a":1}')
			local open, set = Reader.open, held.storage.set
			Reader.open = function(...) held.storage.set = function() return true end; return open(...) end
			local ok, restored = pcall(held.restore)
			Reader.open, held.storage.set = open, set
			helpers.assert_eq({ ok, restored, held.pending() }, { true, false, true })
			helpers.assert_eq({ held.restore(), held.pending() }, { true, false })
		end)
	end)

	helpers.it("writes nothing when the publication wrote nothing, whatever came since", function()
		with_owner('{"a":1}', function(held)
			held.skipped = true
			helpers.assert_eq({ held.publish(), held.pending(), held.writes }, { false, false, 1 })
			held.skipped = false
			held.write(held.path, '{"a":7}')
			helpers.assert_eq({ held.restore(), held.pending(), held.writes, held.read(held.path) }, { true, false, 1, '{"a":7}' })
		end)
	end)
end)

helpers.describe("storage owned debt: a store whose methods change under a read", function()
	--- Replaces a method of the store at its nth reading of the file, for one call.
	--- @param held table
	--- @param nth number
	--- @param call function
	--- @return any answer
	--- @return boolean reached
	local function swapped_at(held, nth, call)
		local open, set, reads = Reader.open, held.storage.set, 0
		Reader.open = function(target, ...)
			if target == held.path then
				reads = reads + 1
				if reads == nth then held.storage.set = function() return true end end
			end
			return open(target, ...)
		end
		local ok, answer = pcall(call)
		Reader.open, held.storage.set = open, set
		if not ok then error(answer, 0) end
		return answer, reads >= nth
	end

	helpers.it("neither publishes nor returns, at whichever read it changed", function()
		for _, returning in ipairs({ false, true }) do
			local reads, reached = 0, true
			while reached do
				reads = reads + 1
				with_owner('{"a":1}', function(held)
					if returning then helpers.assert_eq(held.publish(), true) end
					local answer
					answer, reached = swapped_at(held, reads, returning and held.restore or held.publish)
					helpers.assert_eq(answer, not reached, "read " .. reads)
					if reads == 1 then helpers.assert_eq(held.read(held.path), returning and '{"a":2}' or '{"a":1}') end
				end)
			end
			helpers.assert_true(reads > 3, "the store is read before, during and after its write")
		end
	end)
end)
