--- tests/unit/core/fs/adapters/test_storage_unsettled_write.lua

--- ==============================================================================
--- MODULE: Storage Unsettled Write
--- DESCRIPTION:
--- A write may reach the disk while its answer is lost: the file cannot be read
--- back, or a cleanup is still owed. The store then answers false, remembers
--- what it asked, and settles it at the next call. Asking the same again is
--- acknowledged without a second write; asking anything else is refused once.
--- ==============================================================================

local Fixture = require("tests.support.core.fs.storage_adapter_fixture")
local helpers, with_store, with_debt = Fixture.helpers, Fixture.storage_cohort_fixture, Fixture.ordinary_debt_fixture
local Reader = require("core.fs.engine.regular_file_reader")
local WRITER = "core.text.engine.toml_codec.writer"
local FILES = "core.fs.adapters.file_system"

--- Runs a write whose file cannot be read back once it is renamed.
--- @param write function
--- @return any What the write answered.
--- @return number renames
local function without_readback(write)
	local rename, open, renames = os.rename, Reader.open, 0
	os.rename = function(...) renames = renames + 1; return rename(...) end
	Reader.open = function(...)
		if renames > 0 then return nil, "EIO", 5 end
		return open(...)
	end
	local ok, answer = pcall(write)
	os.rename, Reader.open = rename, open
	if not ok then error(answer, 0) end
	return answer, renames
end

--- Counts the renames of a body.
--- @param body function
--- @return any What the body answered.
--- @return number renames
local function counted(body)
	local rename, renames = os.rename, 0
	os.rename = function(...) renames = renames + 1; return rename(...) end
	local ok, answer = pcall(body)
	os.rename = rename
	if not ok then error(answer, 0) end
	return answer, renames
end

helpers.describe("storage unsettled write: asked again", function()
	local SET = function(storage) return storage.set_many({ a = { 2, { x = false } } }, { "b" }) end
	local CLEAR = function(storage) return storage.clear() end
	-- { first write, next call, its answer, the file after it }
	local CASES = {
		["the same"] = { SET, SET, true, '{"a":[2,{"x":false}],"c":3}' },
		["another value"] = { SET, function(storage) return storage.set_many({ a = { 2, { x = true } } }, { "b" }) end, false },
		["another kind of removal"] = { SET, function(storage) return storage.set_many({ a = { 2, { x = false } }, b = 2 }) end, false },
		["a removal instead"] = { SET, function(storage) return storage.set_many({}, { "a", "b" }) end, false },
		["one key fewer"] = { SET, function(storage) return storage.set("a", { 2, { x = false } }) end, false },
		["one key more"] = { SET, function(storage) return storage.set_many({ a = { 2, { x = false } }, d = 1 }, { "b" }) end, false },
		["a value it cannot write"] = { SET, function(storage) return storage.set("a", function() end) end, false },
		["a clear"] = { SET, CLEAR, false },
		["the same clear"] = { CLEAR, CLEAR, true, "{}" },
		["the clear key by key"] = { CLEAR, function(storage) return storage.set_many({}, { "a", "b", "c" }) end, false, "{}" },
		["a write after the clear"] = { CLEAR, function(storage) return storage.set("a", 1) end, false, "{}" },
	}
	for name, case in pairs(CASES) do
		helpers.it("is answered without a second write: " .. name, function()
			with_store('{"a":1,"b":2,"c":3}', function(storage, _, path, _, _, read)
				helpers.assert_eq({ without_readback(function() return case[1](storage) end) }, { false, 1 })
				helpers.assert_eq(storage.get("c"), 3, "the values in memory wait for the file")
				helpers.assert_eq({ counted(function() return case[2](storage) end) }, { case[3], 0 })
				local text = case[4] or '{"a":[2,{"x":false}],"c":3}'
				helpers.assert_eq(read(path), text)
				helpers.assert_eq(storage.has("b"), false, "the file is what the store now answers")
				helpers.assert_eq({ counted(function() return storage.set("later", true) end) }, { true, 1 })
			end)
		end)
	end
end)

helpers.describe("storage unsettled write: settled later", function()
	helpers.it("stays unsettled while the file cannot be read", function()
		with_store('{"a":1}', function(storage, _, path, _, _, read)
			without_readback(function() return storage.set("a", 2) end)
			local open = Reader.open
			Reader.open = function() return nil, "EIO", 5 end
			local ok, answers = pcall(function() return { storage.set("a", 2), storage.delete("a"), storage.acquire_owned({}, { "z" }) } end)
			Reader.open = open
			helpers.assert_eq({ ok, answers }, { true, { false, false, false } })
			helpers.assert_eq(storage.set("a", 2), true)
			helpers.assert_eq(read(path), '{"a":2}')
		end)
	end)

	helpers.it("lets an owner in once it settled, and only then", function()
		with_store('{"a":1}', function(storage)
			without_readback(function() return storage.set("a", 2) end)
			helpers.assert_eq({ storage.capture_string_edit("a") }, {})
			local owner = {}
			helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true)
			helpers.assert_eq({ select(2, storage.capture_owned(owner)) }, { { a = { present = true, value = 2 } } })
		end)
	end)

	helpers.it("refuses an open dialog's answer, whatever the write becomes", function()
		with_store('{"a":1,"name":"old"}', function(storage, _, path, _, _, read)
			local _, receipt = storage.capture_string_edit("name")
			without_readback(function() return storage.set("a", 2) end)
			helpers.assert_eq(storage.commit_string_edit(receipt, "new"), false)
			helpers.assert_eq(read(path), '{"a":2,"name":"old"}')
		end)
	end)

	helpers.it("under an owner compares every key asked", function()
		for name, case in pairs({
			same = { { x = 1 }, { "free" }, true }, ["another value"] = { { x = 2 }, { "free" }, false }, fewer = { { x = 1 }, nil, false },
			more = { { x = 1, y = 1 }, { "free" }, false }, ["set, not removed"] = { { x = 1, free = 1 }, nil, false },
		}) do
			with_debt("refuse", function(storage, _, _, _, _, _, state)
				local owner = {}
				helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true)
				helpers.assert_eq(storage.set_many({ x = 1 }, { "free" }), false)
				helpers.assert_eq({ storage.has("x"), storage.release_owned(owner), storage.acquire_owned(owner, { "a" }) }, { false, true, false })
				state.mode = "settle"
				helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true, "the acquisition settles it")
				helpers.assert_eq({ storage.get("x"), state.writes }, { 1, 1 })
				state.mode = "refuse"
				helpers.assert_eq(storage.set_many({ x = 5 }, { "free" }), false)
				state.mode = "settle"
				local asked = { x = case[1].x == 1 and 5 or 6, y = case[1].y, free = case[1].free }
				helpers.assert_eq({ storage.set_many(asked, case[2]), state.writes }, { case[3], 2 }, name)
				helpers.assert_eq(storage.get("x"), 5)
			end)
		end
	end)
end)

helpers.describe("storage unsettled write: the modules it was made with", function()
	helpers.it("must still be the driver's when a write starts", function()
		for _, held in ipairs({ false, true }) do
			for _, name in ipairs({ WRITER, FILES }) do
				with_store('{"a":1,"free":1}', function(storage, _, path, _, _, read)
					helpers.assert_eq({ storage.set("free", 2), storage.delete("none") }, { true, true })
					if held then helpers.assert_eq(storage.acquire_owned({}, { "a" }), true) end
					local module, copy = package.loaded[name], {}
					for key, value in pairs(module) do copy[key] = value end
					local open, swapped = Reader.open, false
					-- The file module is read at each write: it is replaced once the write holds it.
					Reader.open = function(...)
						if name == WRITER then return open(...) end
						if swapped then package.loaded[name] = copy end
						swapped = true
						return open(...)
					end
					if name == WRITER then package.loaded[name] = copy end
					local ok, written = pcall(storage.set, "free", 3)
					Reader.open, package.loaded[name] = open, module
					helpers.assert_eq({ ok, written, read(path) }, { true, false, '{"a":1,"free":2}' }, name .. tostring(held))
				end)
			end
		end
	end)

	helpers.it("must still be them once the file is read back", function()
		with_store('{"a":1}', function(storage, _, path, _, _, read)
			without_readback(function() return storage.set("a", 2) end)
			local writer, open = require(WRITER), Reader.open
			local original = writer.publish_if_unchanged
			Reader.open = function(...) writer.publish_if_unchanged = function() return true end; return open(...) end
			local ok, answer = pcall(storage.set, "a", 2)
			Reader.open, writer.publish_if_unchanged = open, original
			helpers.assert_eq({ ok, answer, storage.set("a", 2), read(path) }, { true, false, true, '{"a":2}' })
		end)
	end)

	helpers.it("must still have the same methods", function()
		for _, method in ipairs({ "publish_if_unchanged", "retry_publication_cleanup" }) do
			with_store('{"a":1,"free":1}', function(storage, _, path, _, _, read)
				local writer = require(WRITER)
				local original, open, reads = writer[method], Reader.open, 0
				Reader.open = function(...)
					reads = reads + 1
					if reads == 2 then writer[method] = function() return true end end
					return open(...)
				end
				helpers.assert_eq(storage.get("a"), 1)
				reads = 0
				local ok, written = pcall(storage.set, "free", 2)
				Reader.open, writer[method] = open, original
				helpers.assert_eq({ ok, written, read(path) }, { true, false, '{"a":1,"free":1}' }, method)
			end)
		end
	end)
end)

helpers.describe("storage unsettled write: beside an owner's own unsettled write", function()
	--- Leaves both owed: an ordinary write made while the owner saves its backup,
	--- whose answer is lost, then the owner's write, whose cleanup is refused.
	--- @param during function|nil Called while the owner's write runs.
	--- @param body function Receives the store, the owner, its receipt and the path.
	local function with_both(during, body)
		with_store('{"a":1,"free":1}', function(storage, files, path, backup, _, read)
			local owner, owed, losing = {}, true, false
			helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true)
			local receipt = assert(storage.capture_owned(owner))
			local native, open = files.write_if_unchanged, Reader.open
			-- In place for the whole case: a write is only settled by the module it was made with.
			files.write_if_unchanged = function(...)
				if not losing then return native(...) end
				Reader.open = function() return nil, "EIO", 5 end
				return false, "answer lost"
			end
			local adapter = { delete = files.delete, write_if_unchanged = function(target, bytes, expected)
				if target == path then
					if during then during(storage) end
					return false, "cleanup owed", function() return not owed, nil, false end
				end
				losing = true
				local ok, written = pcall(storage.set, "free", 2)
				losing, Reader.open = false, open
				helpers.assert_eq({ ok, written }, { true, false })
				return native(target, bytes, expected)
			end }
			local okay, detail = xpcall(function()
				helpers.assert_eq(storage.publish_owned(owner, receipt, { a = { present = true, value = 2 } }, backup, adapter), false)
				helpers.assert_eq(read(path), '{"a":1,"free":1}', "neither write reached the file")
				owed = false
				body(storage, owner, receipt)
			end, debug.traceback)
			files.write_if_unchanged = native
			if not okay then error(detail, 0) end
		end)
	end

	helpers.it("lets the owner undo its write, then both keys be written", function()
		with_both(nil, function(storage, owner, receipt)
			helpers.assert_eq(storage.restore_owned(owner, receipt), true)
			helpers.assert_eq({ storage.release_owned(owner), storage.set("free", 3), storage.set("a", 4) }, { true, true, true })
		end)
	end)

	helpers.it("is not settled while the owner's write runs", function()
		local inside
		with_both(function(storage) inside = storage.acquire_owned({}, { "free" }) end, function(storage)
			helpers.assert_eq(inside, false)
			helpers.assert_eq(storage.acquire_owned({}, { "free" }), true, "it is once that write returned")
		end)
	end)
end)
