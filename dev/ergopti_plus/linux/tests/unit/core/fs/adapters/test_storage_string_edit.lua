--- tests/unit/core/fs/adapters/test_storage_string_edit.lua

--- ==============================================================================
--- MODULE: Storage String Edit
--- DESCRIPTION:
--- A dialog reads a setting, stays open while anything may change it, then
--- writes the answer. The answer is kept only when the setting is still what the
--- dialog showed, once, and only when its number could be written back exactly.
--- ==============================================================================

local Fixture = require("tests.support.core.fs.storage_adapter_fixture")
local helpers, with_store = Fixture.helpers, Fixture.storage_cohort_fixture
local json = require("core.text.engine.json")

helpers.describe("storage string edit", function()
	helpers.it("replaces what the dialog showed, once", function()
		with_store('{"name":"old","other":{"x":0.1}}', function(storage, _, path, _, _, read)
			local value, receipt = storage.capture_string_edit("name")
			helpers.assert_eq(value, "old")
			helpers.assert_eq({ storage.commit_string_edit(receipt, "new"), storage.commit_string_edit(receipt, "again") }, { true, false })
			helpers.assert_eq({ read(path), storage.get("name") }, { '{"name":"new","other":{"x":0.1}}', "new" })
		end)
	end)

	helpers.it("shows the file as it is now, and hands out a copy", function()
		with_store('{"a":{"b":1}}', function(storage, _, path, _, write)
			helpers.assert_eq(storage.get("a"), { b = 1 })
			write(path, '{"a":{"b":2}}')
			local value, receipt = storage.capture_string_edit("a")
			helpers.assert_eq(value, { b = 2 })
			value.b = 3
			helpers.assert_eq(storage.commit_string_edit(receipt, "text"), true)
		end)
	end)

	helpers.it("sets a setting that was absent, unless it appeared meanwhile", function()
		with_store(nil, function(storage, _, path, _, write, read)
			local value, receipt = storage.capture_string_edit("name")
			helpers.assert_nil(value)
			helpers.assert_eq(storage.commit_string_edit(receipt, "new"), true)
			helpers.assert_eq(read(path), '{"name":"new"}')
			local _, later = storage.capture_string_edit("other")
			write(path, '{"name":"new","other":null}')
			helpers.assert_eq(storage.commit_string_edit(later, "x"), false)
		end)
	end)
end)

helpers.describe("storage string edit: a setting that changed meanwhile", function()
	helpers.it("refuses the answer once the setting changed, in the file or through the store", function()
		for name, change in pairs({
			file = function(_, path, write) write(path, '{"name":"theirs","free":1}') end,
			removed = function(_, path, write) write(path, '{"free":1}') end,
			store = function(storage) helpers.assert_eq(storage.set("name", "theirs"), true) end,
			["store, back to the same value"] = function(storage)
				helpers.assert_eq({ storage.set("name", "x"), storage.set("name", "old") }, { true, true })
			end,
			malformed = function(_, path, write) write(path, "broken") end,
		}) do
			with_store('{"name":"old","free":1}', function(storage, _, path, _, write, read)
				local _, receipt = storage.capture_string_edit("name")
				change(storage, path, write)
				local before = read(path)
				helpers.assert_eq(storage.commit_string_edit(receipt, "new"), false, name)
				helpers.assert_eq(read(path), before, name)
				helpers.assert_eq(storage.commit_string_edit(receipt, "new"), false, "a spent answer")
			end)
		end
	end)

	helpers.it("keeps the answer when only another setting changed", function()
		with_store('{"name":"old","free":1}', function(storage, _, path, _, _, read)
			local _, receipt = storage.capture_string_edit("name")
			helpers.assert_eq(storage.set("free", 2), true)
			helpers.assert_eq(storage.commit_string_edit(receipt, "new"), true)
			helpers.assert_eq(read(path), '{"name":"new","free":2}')
		end)
	end)

	helpers.it("reads the settings already there when the dialog opens first", function()
		with_store('{"name":"old","free":1}', function(storage, _, path, _, write)
			storage.capture_string_edit("name")
			write(path, "broken")
			helpers.assert_eq({ storage.get("free"), storage.recovery_status() }, { 1 })
		end)
	end)

	helpers.it("does not refresh the settings already read", function()
		with_store('{"name":"old","free":1}', function(storage, _, path, _, write)
			helpers.assert_eq(storage.get("free"), 1)
			write(path, '{"name":"old","free":2}')
			storage.capture_string_edit("name")
			helpers.assert_eq(storage.get("free"), 1)
		end)
	end)
end)

helpers.describe("storage string edit: what it accepts", function()
	helpers.it("accepts text alone, and only its own receipt", function()
		with_store('{"name":"old"}', function(storage, _, path, _, _, read)
			for _, answer in ipairs({ 12, false, {} }) do
				local _, receipt = storage.capture_string_edit("name")
				helpers.assert_eq(storage.commit_string_edit(receipt, answer), false)
				helpers.assert_eq(storage.commit_string_edit(receipt, "late"), false, "a refused answer spends the receipt")
			end
			for _, receipt in ipairs({ {}, "receipt", 1, false }) do helpers.assert_eq(storage.commit_string_edit(receipt, "x"), false) end
			for _, key in ipairs({ "", 1, false }) do
				helpers.assert_eq({ storage.capture_string_edit(key) }, {})
			end
			helpers.assert_eq(read(path), '{"name":"old"}')
			local _, empty = storage.capture_string_edit("name")
			helpers.assert_eq({ storage.commit_string_edit(empty, ""), storage.get("name") }, { true, "" })
		end)
	end)

	helpers.it("waits for an owner, and refuses once another store took its place", function()
		with_store('{"name":"old"}', function(storage, _, path, _, _, read)
			local owner = {}
			local _, receipt = storage.capture_string_edit("name")
			helpers.assert_eq(storage.acquire_owned(owner, { "other" }), true)
			helpers.assert_eq({ storage.capture_string_edit("name") }, {})
			helpers.assert_eq(storage.commit_string_edit(receipt, "new"), false)
			helpers.assert_eq(storage.release_owned(owner), true)
			local _, second = storage.capture_string_edit("name")
			package.loaded["core.fs.adapters.storage"] = { set = storage.set }
			local captured, committed = { storage.capture_string_edit("name") }, storage.commit_string_edit(second, "new")
			package.loaded["core.fs.adapters.storage"] = storage
			helpers.assert_eq({ captured, committed }, { {}, false })
			helpers.assert_eq(read(path), '{"name":"old"}')
		end)
	end)

	helpers.it("refuses once a method of the store was replaced", function()
		with_store('{"name":"old"}', function(storage)
			local _, receipt = storage.capture_string_edit("name")
			local original = storage.set
			storage.set = function() return true end
			local committed = storage.commit_string_edit(receipt, "new")
			storage.set = original
			helpers.assert_eq({ committed, storage.get("name") }, { false, "old" })
		end)
	end)
end)

helpers.describe("storage string edit: the numbers it may write back", function()
	--- Whether a setting written with this text is admitted.
	--- @param text string JSON text of the value.
	--- @return boolean
	local function admitted(text)
		local answer
		with_store('{"other":9007199254740993,"key":' .. text .. "}", function(storage)
			local _, receipt = storage.capture_string_edit("key")
			answer = receipt ~= nil
		end)
		return answer
	end

	helpers.it("are those a double keeps, however they are spelled", function()
		for _, text in ipairs({ "0", "-0", "0.0", "-0.00", "0e5", "1", "-1", "10", "-1200", "1.0", "1.50", "0.5", "0.35", "0.050", "1e3",
			"1E3", "1e+3", "1e-3", "12.5e1", "12.50E-2", "120e-2", "0.001", "1e-7", "1.5e300", "1e22", "123456789012345", "9007199254740992",
			"1000000000000000000000", "[1,2.5,{\"a\":-3e2}]", '"9007199254740993"', '"a\\"9007199254740993"', '"\\\\"', "true", "null" }) do
			helpers.assert_eq(admitted(text), true, text)
		end
	end)

	helpers.it("are never those it would round, at any depth", function()
		for _, text in ipairs({ "9007199254740993", "-9007199254740993", "0.1000000000000000055", "12345678901234567890", "1e400", "-1e400",
			"1e-400", "1.00000000000000001", "[1,9007199254740993]", '{"a":{"b":9007199254740993}}', '["\\\\",9007199254740993]',
			'["\\"",9007199254740993]', '["a",9007199254740993,"b"]' }) do
			helpers.assert_eq(admitted(text), false, text)
		end
	end)

	helpers.it("are checked in the setting itself, never in its neighbours", function()
		with_store('{"key":1,"big":9007199254740993}', function(storage, _, path, _, _, read)
			local _, receipt = storage.capture_string_edit("key")
			helpers.assert_eq(storage.commit_string_edit(receipt, "x"), true)
			helpers.assert_eq(read(path), '{"key":"x","big":9007199254740993}')
			helpers.assert_eq({ storage.capture_string_edit("big") }, {})
		end)
	end)

	helpers.it("are refused with a JSON codec that is no longer the driver's", function()
		for _, name in ipairs({ "decode", "decode_lossless", "encode", "quote", "is_array", "is_null", "decode_root_object_source",
			"splice_root_object_source" }) do
			with_store('{"name":"old"}', function(storage, _, path, _, _, read)
				local _, receipt = storage.capture_string_edit("name")
				local original = json[name]
				json[name] = function(...) return original(...) end
				local ok, captured, committed = pcall(function()
					return { storage.capture_string_edit("name") }, storage.commit_string_edit(receipt, "new")
				end)
				json[name] = original
				helpers.assert_eq({ ok, captured, committed }, { true, {}, false }, name)
				helpers.assert_eq(read(path), '{"name":"old"}')
			end)
		end
		with_store('{"name":"old"}', function(storage)
			local copy = {}
			for name, value in pairs(json) do copy[name] = value end
			package.loaded["core.text.engine.json"] = copy
			local ok, captured = pcall(function() return { storage.capture_string_edit("name") } end)
			package.loaded["core.text.engine.json"] = json
			helpers.assert_eq({ ok, captured }, { true, {} })
		end)
	end)
end)
