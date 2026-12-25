--- tests/unit/core/fs/adapters/test_storage_lost_receipts.lua

--- ==============================================================================
--- MODULE: Storage Lost Receipts
--- DESCRIPTION:
--- A native write may act and then fail, a cleanup may call the store again, and
--- two owners may each have something to settle. The store may only forget what
--- it was told or what it read; it never blocks a setting for a write that owes
--- nothing, and never frees one that still does.
--- ==============================================================================

local Fixture = require("tests.support.core.fs.storage_adapter_fixture")
local helpers, with_store, with_debt = Fixture.helpers, Fixture.storage_cohort_fixture, Fixture.ordinary_debt_fixture
local Shell = require("core.process.adapters.shell_runner")

--- Runs a body with one field of a table replaced.
--- @param holder table
--- @param field string
--- @param double any
--- @param body function
--- @return any What the body returned.
local function with_field(holder, field, double, body)
	local original = holder[field]
	holder[field] = double
	local ok, result = pcall(body)
	holder[field] = original
	if not ok then error(result, 0) end
	return result
end

--- Runs a body with one owner per name, each holding the setting of that name.
--- @param source string|nil Initial store.
--- @param names table
--- @param body function Receives held: storage, path, write, read, and per name capture, receipt, publish,
---   restore and pending.
local function with_owners(source, names, body)
	with_store(source, function(storage, files, path, backup, write, read)
		local held = { storage = storage, path = path, write = write, read = read, publish = {}, restore = {}, pending = {}, capture = {}, receipt = {} }
		held.port = { delete = files.delete, write_if_unchanged = function(target, ...)
			if target == path and held.answer then return held.answer(files.write_if_unchanged, target, ...) end
			return files.write_if_unchanged(target, ...)
		end }
		for _, name in ipairs(names) do
			local owner, receipt, count = {}, nil, 0
			helpers.assert_eq(storage.acquire_owned(owner, { name }), true)
			held.capture[name] = function() receipt = storage.capture_owned(owner) end
			held.receipt[name] = function() return receipt end
			held.capture[name]()
			held.publish[name] = function(value, port)
				count = count + 1
				return storage.publish_owned(owner, receipt, { [name] = { present = true, value = value } }, backup .. name .. count, port or held.port)
			end
			held.restore[name] = function(earlier) return storage.restore_owned(owner, earlier or receipt) end
			held.pending[name] = function() return storage.pending_owned(owner, receipt) end
		end
		body(held)
	end)
end

helpers.describe("storage lost receipts: an ordinary write", function()
	helpers.it("that acted, then failed, then was overtaken stays unsettled", function()
		with_store('{"a":1}', function(storage, _, path, _, write, read)
			local rename = os.rename
			local written = with_field(os, "rename", function(...)
				rename(...)
				write(path, '{"a":"theirs"}')
				error("raised")
			end, function() return storage.set("a", 2) end)
			helpers.assert_eq({ written, storage.acquire_owned({}, { "a" }), storage.set("a", 3) }, { false, false, false })
			write(path, '{"a":1}')
			helpers.assert_eq({ storage.set("a", 3), read(path) }, { true, '{"a":3}' }, "the source is back: nothing was written")
		end)
	end)

	helpers.it("that never started is over, even when another writer wrote the same", function()
		with_store('{"a":1}', function(storage, _, path, _, write, read)
			local written = with_field(Shell, "run", function() write(path, '{"a":2}'); return false end, function()
				write(helpers.stage_path(path), "theirs")
				return storage.set("a", 2)
			end)
			assert(os.remove(helpers.stage_path(path)))
			helpers.assert_eq({ written, storage.get("a") }, { false, 2 })
			helpers.assert_eq({ storage.set("a", 3), read(path) }, { true, '{"a":3}' }, "the store is not blocked by it")
		end)
	end)

	helpers.it("that wrote nothing leaves an open dialog its answer", function()
		with_store('{"a":"old"}', function(storage, _, path, _, _, read)
			local _, receipt = storage.capture_string_edit("a")
			helpers.assert_eq(with_field(os, "rename", function() return nil, "EACCES" end, function() return storage.set("a", "x") end), false)
			helpers.assert_eq({ storage.commit_string_edit(receipt, "new"), read(path) }, { true, '{"a":"new"}' })
		end)
	end)

	helpers.it("that removed nothing still takes an open dialog's answer away", function()
		with_store('{"a":1}', function(storage)
			local _, receipt = storage.capture_string_edit("none")
			helpers.assert_eq({ storage.delete("none"), storage.commit_string_edit(receipt, "new"), storage.has("none") }, { true, false, false })
		end)
	end)

	helpers.it("refuses what its own cleanup asks of the store", function()
		with_debt("settle", function(storage, _, _, _, _, _, state)
			helpers.assert_eq(storage.acquire_owned({}, { "a" }), true)
			local inside = {}
			state.observe = function()
				inside[#inside + 1] = { storage.set("x", 5), storage.acquire_owned({}, { "x" }), storage.capture_string_edit("x") == nil }
			end
			state.mode = "refuse"
			helpers.assert_eq(storage.set("x", 1), false)
			state.mode = "settle"
			helpers.assert_eq(storage.set("x", 1), true)
			helpers.assert_eq(inside, { { false, false, true }, { false, false, true } })
			helpers.assert_eq({ storage.get("x"), state.writes }, { 1, 1 })
		end)
	end)
end)

helpers.describe("storage lost receipts: an ordinary write under a publication", function()
	helpers.it("is not settled while the publication writes the store", function()
		with_debt("refuse", function(storage, files, path, backup, _, read, state)
			local owner, inside = {}, {}
			helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true)
			local receipt = storage.capture_owned(owner)
			state.native_effect, state.effect = false, false
			local port = { delete = files.delete, write_if_unchanged = function(target, ...)
				if target ~= path then
					inside.set = storage.set("free", 1)
					return files.write_if_unchanged(target, ...)
				end
				state.mode, state.native_effect = "settle", true
				inside.acquired = storage.acquire_owned({}, { "z" })
				state.mode = "normal"
				return files.write_if_unchanged(target, ...)
			end }
			local published = storage.publish_owned(owner, receipt, { a = { present = true, value = 2 } }, backup, port)
			helpers.assert_eq({ inside, published }, { { set = false, acquired = false }, true })
			helpers.assert_eq(read(path):match('^{"a":(%d),'), "2")
		end)
	end)
end)

helpers.describe("storage lost receipts: a held setting", function()
	helpers.it("whose return is refused outright leaves the other settings free", function()
		with_owners('{"a":1}', { "a" }, function(held)
			helpers.assert_eq(held.publish.a(2), true)
			held.answer = function() return false, "no space" end
			helpers.assert_eq({ held.restore.a(), held.pending.a() }, { false, true })
			held.answer = nil
			helpers.assert_eq({ held.storage.set("free", 1), held.read(held.path) }, { true, '{"a":2,"free":1}' })
		end)
	end)

	helpers.it("refuses what its return asks of the store", function()
		with_owners('{"a":1}', { "a" }, function(held)
			helpers.assert_eq(held.publish.a(2), true)
			local inside
			held.answer = function(native, ...) inside = held.storage.set("free", 1); return native(...) end
			helpers.assert_eq({ held.restore.a(), inside, held.read(held.path) }, { true, false, '{"a":1}' })
		end)
	end)

	helpers.it("still owes its cleanup after another owner's setting returned", function()
		with_owners('{"a":1,"b":1}', { "a", "b" }, function(held)
			helpers.assert_eq(held.publish.b(2), true)
			held.answer = function(native, ...)
				native(...)
				return false, "cleanup owed", function() return false, "refused" end
			end
			helpers.assert_eq(held.publish.a(2), false)
			held.answer = nil
			helpers.assert_eq({ held.restore.b(), held.read(held.path) }, { true, '{"a":2,"b":1}' })
			helpers.assert_eq({ held.storage.set("free", 1), held.pending.a() }, { false, true })
		end)
	end)

	helpers.it("written again with its own value makes the receipts taken before stale", function()
		with_owners('{"a":1}', { "a" }, function(held)
			local first = held.receipt.a()
			helpers.assert_eq(held.publish.a(1), true)
			held.capture.a()
			helpers.assert_eq({ held.restore.a(first), held.read(held.path) }, { true, '{"a":1}' })
			helpers.assert_eq(held.publish.a(2), false, "the value was put back since it was read")
			held.capture.a()
			helpers.assert_eq({ held.publish.a(2), held.read(held.path) }, { true, '{"a":2}' })
		end)
	end)
end)

helpers.describe("storage lost receipts: the first store", function()
	helpers.it("needs its folder, asked for once, and only without a store", function()
		for source, expected in pairs({ [false] = 1, ['{"a":1}'] = 0 }) do
			with_owners(source or nil, { "a" }, function(held)
				local asked, run = 0, Shell.run
				local written = with_field(Shell, "run", function(command)
					if command:find("mkdir", 1, true) then asked = asked + 1 end
					return run(command)
				end, function() return held.publish.a(2) end)
				helpers.assert_eq({ written, asked }, { true, expected })
			end)
		end
	end)

	helpers.it("is not written when making its folder failed, or let something else in", function()
		for name, during in pairs({
			refused = function() return false end,
			["another store"] = function(held, run, command) held.write(held.path, '{"free":1}'); return run(command) end,
			["another writer"] = function(held, run, command) held.port.write_if_unchanged = function() return true end; return run(command) end,
			["another remover"] = function(held, run, command) held.port.delete = function() return true end; return run(command) end,
		}) do
			with_owners(nil, { "a" }, function(held)
				local run, inside = Shell.run, nil
				local written = with_field(Shell, "run", function(command)
					if not command:find("mkdir", 1, true) then return run(command) end
					inside = held.storage.set("free", 2)
					return during(held, run, command)
				end, function() return held.publish.a(2) end)
				helpers.assert_eq({ written, inside, held.pending.a() }, { false, false, false }, name)
				helpers.assert_eq(held.read(held.path), name == "another store" and '{"free":1}' or nil, name)
			end)
		end
	end)
end)

helpers.describe("storage lost receipts: a file adapter replaced under a publication", function()
	helpers.it("is not trusted with the store", function()
		for _, method in ipairs({ "write_if_unchanged", "delete" }) do
			with_owners('{"a":1}', { "a" }, function(held)
				local port, original = held.port, held.port[method]
				held.answer = function(native, ...)
					port[method] = function() return true end
					return native(...)
				end
				helpers.assert_eq({ held.publish.a(2), held.pending.a(), held.restore.a() }, { false, true, false }, method)
				port[method], held.answer = original, nil
				helpers.assert_eq({ held.restore.a(), held.read(held.path) }, { true, '{"a":1}' }, method)
			end)
		end
	end)
end)

helpers.describe("storage lost receipts: what nobody holds any more", function()
	helpers.it("is freed: a dialog never answered, an owner never served", function()
		with_store('{"a":{"b":1}}', function(storage)
			local kept = setmetatable({}, { __mode = "k" })
			local function use()
				local owner = {}
				helpers.assert_eq(storage.acquire_owned(owner, { "a" }), true)
				helpers.assert_eq(type(storage.capture_owned(owner)), "table")
				helpers.assert_eq(storage.release_owned(owner), true)
				local _, receipt = storage.capture_string_edit("a")
				kept[owner], kept[receipt] = "owner", "receipt"
			end
			use()
			collectgarbage()
			collectgarbage()
			local left = {}
			for _, name in pairs(kept) do left[#left + 1] = name end
			helpers.assert_eq(left, {})
		end)
	end)
end)
