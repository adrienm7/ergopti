--- tests/unit/core/fs/adapters/test_storage_values.lua

--- ==============================================================================
--- MODULE: Storage Values
--- DESCRIPTION:
--- What the settings store answers to its callers: the value kept, its default,
--- its absence, and one publication per change. A caller must never hold a
--- table of the store, an unavailable store must not read as an empty one, and
--- a removal of nothing must not rewrite the file.
--- ==============================================================================

local Fixture = require("tests.support.core.fs.storage_adapter_fixture")
local helpers, with_store = Fixture.helpers, Fixture.storage_cohort_fixture
local uv = require("luv")
local json = require("core.text.engine.json")

--- Counts the renames that publish a store while a body runs.
--- @param body function
--- @return number publications
local function publications(body)
	local original, count = os.rename, 0
	os.rename = function(...) count = count + 1; return original(...) end
	local ok, err = pcall(body)
	os.rename = original
	if not ok then error(err, 0) end
	return count
end

helpers.describe("storage values: reading", function()
	helpers.it("tells a kept value, false included, from an absent one", function()
		with_store('{"yes":true,"no":false,"zero":0,"text":"","null":null,"7":"number key"}', function(storage)
			helpers.assert_eq({ storage.get("yes", "d"), storage.get("no", "d"), storage.get("zero", "d"), storage.get("text", "d") },
				{ true, false, 0, "" })
			helpers.assert_eq({ storage.get("none", "d"), storage.get("none", false) }, { "d", false })
			helpers.assert_nil(storage.get("none"))
			helpers.assert_eq(storage.get(7), "number key")
			helpers.assert_eq({ storage.has("no"), storage.has("none"), storage.has(7) }, { true, false, true })
			helpers.assert_eq({ storage.read_exact("no") }, { true, false })
			helpers.assert_eq({ storage.read_exact("none") }, { true, nil })
			helpers.assert_eq({ storage.read_exact(7) }, { true, "number key" })
			helpers.assert_nil(storage.recovery_status())
			local keys = storage.keys()
			table.sort(keys)
			helpers.assert_eq(keys, { "7", "no", "text", "yes", "zero" })
		end)
	end)

	helpers.it("hands out copies, never its own tables", function()
		with_store('{"list":[1,[2]],"map":{"a":{"b":1}}}', function(storage)
			for _, read in ipairs({ storage.get, function(key) return select(2, storage.read_exact(key)) end }) do
				local map, list = read("map"), read("list")
				helpers.assert_eq({ map, list }, { { a = { b = 1 } }, { 1, { 2 } } })
				map.a.b, list[1] = "changed", "changed"
				helpers.assert_eq({ read("map"), read("list") }, { { a = { b = 1 } }, { 1, { 2 } } })
			end
		end)
	end)

	helpers.it("answers the default, and an unread store, when a kept value cannot be copied", function()
		with_store('{"map":{"a":1},"text":"kept"}', function(storage)
			helpers.assert_eq(storage.get("map"), { a = 1 })
			local original = json.encode
			json.encode = function() error("refused") end
			local ok, value, ready, exact = pcall(function() return storage.get("map", "d"), storage.read_exact("map") end)
			json.encode = original
			helpers.assert_eq({ ok, value, ready }, { true, "d", false })
			helpers.assert_nil(exact)
		end)
	end)

	helpers.it("names the file in the default configuration folder", function()
		with_store(nil, function(storage, _, path) helpers.assert_eq(storage.path(), path) end)
	end)

	helpers.it("reads the file once, at the first question", function()
		with_store('{"a":1}', function(storage, _, path, _, write)
			write(path, '{"a":2}')
			helpers.assert_eq(storage.get("a"), 2)
			write(path, '{"a":3}')
			helpers.assert_eq({ storage.get("a"), storage.has("a"), storage.keys() }, { 2, true, { "a" } })
		end)
	end)
end)

helpers.describe("storage values: writing", function()
	helpers.it("publishes each change once and reads it back in a new process", function()
		with_store('{"keep":[1,2]}', function(storage, _, path, _, _, read)
			local count = publications(function()
				helpers.assert_eq(storage.set("a", { b = "é" }), true)
				helpers.assert_eq(storage.set(7, false), true)
				helpers.assert_eq(storage.set_many({ x = 1, [8] = "y" }, { "a" }), true)
				helpers.assert_eq(storage.delete(8), true)
			end)
			helpers.assert_eq(count, 4)
			helpers.assert_eq(json.decode(read(path)), { keep = { 1, 2 }, ["7"] = false, x = 1 })
			local again = helpers.fresh_module("core.fs.adapters.storage")
			helpers.assert_eq({ again.get("7"), again.get("x"), again.get("a"), again.get("keep") }, { false, 1, nil, { 1, 2 } })
			helpers.assert_eq({ storage.get("7"), storage.get("x"), storage.has("a"), storage.has("8") }, { false, 1, false, false })
		end)
	end)

	helpers.it("removes a key written as nothing", function()
		with_store('{"a":1,"b":2}', function(storage, _, path, _, _, read)
			helpers.assert_eq(storage.set("a", nil), true)
			helpers.assert_eq(read(path), '{"b":2}')
			helpers.assert_eq(storage.has("a"), false)
		end)
	end)

	helpers.it("answers a removal of nothing without writing the file", function()
		with_store('{"a":1}', function(storage, _, path, _, write, read)
			local count = publications(function()
				helpers.assert_eq({ storage.delete("none"), storage.set("none", nil), storage.set_many({}, { "none", "other" }) }, { true, true, true })
				helpers.assert_eq({ storage.set_many({}), storage.set_many({}, {}) }, { true, true })
			end)
			helpers.assert_eq(count, 0)
			-- The answer still comes from the file as it is now.
			write(path, '{"a":2,"b":3}')
			helpers.assert_eq(storage.delete("none"), true)
			helpers.assert_eq({ storage.get("a"), storage.get("b") }, { 2, 3 })
			helpers.assert_eq(publications(function() helpers.assert_eq(storage.set_many({}, { "none", "b" }), true) end), 1)
			helpers.assert_eq(read(path), '{"a":2}')
		end)
	end)
end)

helpers.describe("storage values: clearing, refusing and creating", function()
	helpers.it("clears every key of the present file, once", function()
		with_store('{"a":1,"b":2}', function(storage, _, path, _, write, read)
			helpers.assert_eq(storage.get("a"), 1)
			write(path, '{"a":1,"later":2}')
			helpers.assert_eq(publications(function() helpers.assert_eq(storage.clear(), true) end), 1)
			helpers.assert_eq({ read(path), storage.keys() }, { "{}", {} })
			helpers.assert_eq(publications(function() helpers.assert_eq(storage.clear(), true) end), 0)
		end)
	end)

	helpers.it("refuses a value or a batch it could not read back, and changes nothing", function()
		with_store('{"a":1}', function(storage, _, path, _, _, read)
			local cyclic = {}
			cyclic.self = cyclic
			local count = publications(function()
				for _, value in ipairs({ function() end, cyclic, 0 / 0, math.huge, { 1, a = 2 } }) do
					helpers.assert_eq(storage.set("a", value), false)
				end
				for _, call in ipairs({ { nil }, { "a" }, { {}, "a" }, { {}, 1 }, { {}, { b = 1 } }, { {}, { "" } }, { {}, { 1 } },
					{ {}, { "a", "a" } }, { { a = 2 }, { "a" } }, { {}, setmetatable({ "a" }, {}) } }) do
					helpers.assert_eq(storage.set_many(call[1], call[2]), false, helpers.inspect(call))
				end
			end)
			helpers.assert_eq({ count, read(path), storage.get("a") }, { 0, '{"a":1}', 1 })
		end)
	end)

	helpers.it("creates the first store and its folder, for the user alone", function()
		with_store(nil, function(storage, _, path, _, _, read)
			local dir = path:match("^(.*)/")
			assert(uv.fs_rmdir(dir))
			helpers.assert_eq(storage.set("a", 1), true)
			helpers.assert_eq(read(path), '{"a":1}')
			local bit = require("bit")
			helpers.assert_eq({ bit.band(uv.fs_stat(path).mode, 511), bit.band(uv.fs_stat(dir).mode, 511) }, { 384, 448 })
		end)
	end)
end)

helpers.describe("storage values: under an owner", function()
	helpers.it("still writes what the owner does not hold, and refuses what it holds", function()
		with_store('{"mine":1,"free":2}', function(storage, _, path, _, _, read)
			local owner = {}
			helpers.assert_eq(storage.get("mine"), 1)
			helpers.assert_eq(storage.acquire_owned(owner, { "mine", "7" }), true)
			helpers.assert_eq({ storage.set("mine", 9), storage.set(7, 9), storage.delete("mine"), storage.delete(7), storage.clear(),
				storage.set_many({ free = 9, mine = 9 }), storage.set_many({ free = 9 }, { "mine" }) },
				{ false, false, false, false, false, false, false })
			helpers.assert_eq(read(path), '{"mine":1,"free":2}')
			helpers.assert_eq({ storage.set("free", 3), storage.set("new", { 1 }) }, { true, true })
			helpers.assert_eq(read(path), '{"mine":1,"free":3,"new":[1]}')
			helpers.assert_eq({ storage.set("new", nil), storage.delete("free"), storage.delete("none") }, { true, true, true })
			helpers.assert_eq(read(path), '{"mine":1}')
			helpers.assert_eq(storage.set_many({ free = 4 }, { "none" }), true)
			helpers.assert_eq({ storage.get("free"), storage.get("mine"), storage.has("new") }, { 4, 1, false })
			helpers.assert_eq(storage.release_owned(owner), true)
			helpers.assert_eq({ storage.set("mine", 5), storage.get("mine") }, { true, 5 })
		end)
	end)
end)
