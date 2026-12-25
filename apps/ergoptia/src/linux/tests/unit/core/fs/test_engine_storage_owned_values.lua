--- tests/unit/core/fs/test_engine_storage_owned_values.lua

--- ==============================================================================
--- MODULE: Storage Owned Values and Declaration Boundaries
--- DESCRIPTION:
--- Each refusal of the storage_owned value copy and of its adapter
--- declaration, and the comparison of captured identities.
--- ==============================================================================

local helpers = require("tests.helpers")
local json = require("core.text.engine.json")
local Owned = require("core.fs.engine.storage_owned")

-- The token a lossless decode gives for a JSON null.
local NULL = assert(json.decode_lossless("[null]")[1])
local SUBJECT = "tests.virtual.storage_owned_gates"

--- A refusal names its reason.
local function raises(call, reason)
	local ok, message = pcall(call)
	helpers.assert_eq(ok, false, "expected a refusal: " .. reason)
	helpers.assert_true(tostring(message):find(reason, 1, true) ~= nil,
		"expected '" .. reason .. "', got: " .. tostring(message))
end

--- A valid declaration with overrides applied.
local function declaration(overrides)
	local options = { name = SUBJECT, module = {}, logical_key = function() return true end,
		logger = { error = function() end }, log = "tests.gates" }
	for key, value in pairs(overrides or {}) do options[key] = value end
	return options
end

--- Loads a private Owned over a JSON codec whose numeric round trip misbehaves.
local function with_codec(decode, body)
	local codec = setmetatable({ decode_lossless = decode }, { __index = json })
	package.loaded["core.text.engine.json"] = codec
	package.loaded["core.fs.engine.storage_owned"] = nil
	local ok, failure = pcall(function() body(require("core.fs.engine.storage_owned")) end)
	package.loaded["core.text.engine.json"] = json
	package.loaded["core.fs.engine.storage_owned"] = Owned
	if not ok then error(failure, 0) end
end

helpers.describe("storage owned: detached value copy (engine-storage-owned)", function()
	helpers.it("returns scalars, nil and the JSON null token unchanged", function()
		helpers.assert_eq(Owned.copy("text"), "text")
		helpers.assert_eq(Owned.copy(false), false)
		helpers.assert_eq(Owned.copy(true), true)
		helpers.assert_nil(Owned.copy(nil))
		helpers.assert_true(rawequal(Owned.copy(NULL), NULL))
		helpers.assert_eq(Owned.copy(0), 0)
		helpers.assert_eq(Owned.copy(-2.5), -2.5)
		-- LuaJIT's JSON text gives negative zero back; Lua 5.4 decodes it as the
		-- integer 0, so the copy refuses it rather than dropping the sign.
		if _VERSION == "Lua 5.1" then
			helpers.assert_eq(1 / Owned.copy(-0.0), -math.huge, "negative zero keeps its sign")
		else
			raises(function() Owned.copy(-0.0) end, "numeric backup cannot round-trip")
		end
	end)

	helpers.it("names each refusal", function()
		raises(function() Owned.copy(0 / 0) end, "non-finite value")
		raises(function() Owned.copy(math.huge) end, "non-finite value")
		raises(function() Owned.copy(-math.huge) end, "non-finite value")
		raises(function() Owned.copy(print) end, "unsupported storage value")
		raises(function() Owned.copy(coroutine.create(function() end)) end, "unsupported storage value")
		raises(function() Owned.copy(setmetatable({}, {})) end, "unsupported storage value")
		local cyclic = {}; cyclic.self = cyclic
		raises(function() Owned.copy(cyclic) end, "cyclic storage value")
		for _, bad in ipairs({ { [0] = 1 }, { [-1] = 1 }, { [1.5] = 1 }, { [true] = 1 } }) do
			raises(function() Owned.copy(bad) end, "invalid value key")
		end
		raises(function() Owned.copy({ "a", key = 2 }) end, "mixed storage table")
		raises(function() Owned.copy({ [1] = 1, [3] = 3 }) end, "sparse storage array")
		raises(function() Owned.copy({ [2] = 2 }) end, "sparse storage array")
		raises(function() Owned.copy({ deep = { print } }) end, "unsupported storage value")
	end)

	helpers.it("admits a table shared by two branches, which is not a cycle", function()
		local shared = { 1 }
		local copy = Owned.copy({ a = shared, b = shared })
		helpers.assert_eq(copy, { a = { 1 }, b = { 1 } })
		helpers.assert_true(copy.a ~= shared and copy.b ~= shared)
	end)

	helpers.it("refuses a number its JSON text does not give back", function()
		for label, decode in pairs({
			["another number"] = function() return 41 end,
			["a text"] = function() return "42" end,
			["nothing"] = function() return nil end,
		}) do
			with_codec(decode, function(Isolated)
				raises(function() Isolated.copy(42) end, "numeric backup cannot round-trip")
				helpers.assert_eq(Isolated.copy("42"), "42", label)
			end)
		end
		with_codec(function() return 0 end, function(Isolated)
			raises(function() Isolated.copy(-0.0) end, "numeric backup cannot round-trip")
		end)
	end)
end)

helpers.describe("storage owned: captured identities (engine-storage-owned)", function()
	helpers.it("compares kind, array tag and every member in both directions", function()
		helpers.assert_true(Owned.equal(NULL, NULL))
		helpers.assert_eq(Owned.equal(NULL, nil), false)
		helpers.assert_eq(Owned.equal(nil, NULL), false)
		helpers.assert_eq(Owned.equal(NULL, {}), false, "null is not an empty table")
		helpers.assert_eq(Owned.equal({}, NULL), false, "an empty table is not null")
		helpers.assert_eq(Owned.equal(1, "1"), false)
		helpers.assert_eq(Owned.equal(1, 2), false)
		helpers.assert_true(Owned.equal("a", "a"))
		helpers.assert_eq(Owned.equal({}, 1), false)
		helpers.assert_eq(Owned.equal({}, json.array({})), false)
		helpers.assert_true(Owned.equal(json.array({ 1 }), json.array({ 1 })))
		helpers.assert_eq(Owned.equal({ a = 1 }, { a = 2 }), false)
		helpers.assert_eq(Owned.equal({ a = 1 }, {}), false)
		helpers.assert_eq(Owned.equal({}, { a = 1 }), false, "a member only the right side has")
		helpers.assert_eq(Owned.equal({ a = { b = 1 } }, { a = { b = 2 } }), false)
		helpers.assert_true(Owned.equal({ a = { b = 1 } }, { a = { b = 1 } }))
	end)

	helpers.it("compares cells by presence, then value when present", function()
		helpers.assert_eq(Owned.cell_equal({ present = true, value = 1 }, { present = false }), false)
		helpers.assert_eq(Owned.cell_equal({ present = true, value = 1 }, { present = true, value = 2 }), false)
		helpers.assert_true(Owned.cell_equal({ present = true, value = { 1 } }, { present = true, value = { 1 } }))
		helpers.assert_true(Owned.cell_equal({ present = false, value = 1 }, { present = false, value = 2 }))
	end)
end)

helpers.describe("storage owned: adapter declaration (engine-storage-owned)", function()
	helpers.it("names each refused option", function()
		raises(function() Owned.new(nil) end, "storage owned: options must be a plain table")
		raises(function() Owned.new(setmetatable(declaration(), {})) end, "storage owned: options must be a plain table")
		raises(function() Owned.new(declaration({ extra = 1 })) end, "storage owned: unknown option extra")
		raises(function() Owned.new(declaration({ name = 3 })) end, "name must be the adapter's package.loaded key")
		raises(function() Owned.new(declaration({ name = "" })) end, "name must be the adapter's package.loaded key")
		raises(function() Owned.new(declaration({ module = "m" })) end, "module must be the adapter table")
		raises(function() Owned.new(declaration({ logical_key = 1 })) end, "logical_key must be a function")
		raises(function() Owned.new(declaration({ logger = "log" })) end, "logger needs error()")
		raises(function() Owned.new(declaration({ logger = {} })) end, "logger needs error()")
		raises(function() Owned.new(declaration({ log = 5 })) end, "log must name the adapter")
		raises(function() Owned.new(declaration({ log = "" })) end, "log must name the adapter")
		for _, hook in ipairs({ "admit", "quiet", "live" }) do
			raises(function() Owned.new(declaration({ [hook] = true })) end,
				"storage owned: " .. hook .. " must be a function")
		end
	end)

	helpers.it("shares no state between two adapters", function()
		local first, second = Owned.new(declaration()), Owned.new(declaration())
		for _, field in ipairs({ "gates", "aliases", "generations", "receipts" }) do
			helpers.assert_type(first[field], "table", field)
			helpers.assert_true(first[field] ~= second[field], field)
		end
	end)
end)

