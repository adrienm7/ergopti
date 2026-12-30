--- tests/unit/dictionary/test_word_owner_contract.lua

--- The words learned the last time, good or damaged, on every computer.
local helpers = require("tests.helpers")
require("tests.lua.dictionary.word_owner_contract")(helpers)

local Downloads = require("dictionary.engine.word_downloads")

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

local function read(path)
	local handle = assert(io.open(path, "rb"), "missing " .. path)
	local text = handle:read("*a")
	handle:close()
	return text
end

helpers.describe("a damaged file put aside on a Mac", function()
	helpers.it("keeps every damaged version under its own name", function()
		local path = os.tmpname()
		local asides = { path .. ".corrupt", path .. ".corrupt.1" }
		for index, aside in ipairs(asides) do
			write(path, "damaged " .. index)
			helpers.assert_eq({ Downloads.put_aside(path) }, { aside })
			helpers.assert_eq(io.open(path, "rb"), nil, "the file moved")
		end
		for index, aside in ipairs(asides) do
			helpers.assert_eq(read(aside), "damaged " .. index)
			assert(os.remove(aside))
		end
	end)

	helpers.it("says why a file stays", function()
		local path = os.tmpname()
		assert(os.remove(path))
		local aside, failure = Downloads.put_aside(path)
		helpers.assert_eq(aside, nil)
		helpers.assert_eq(type(failure), "string")
	end)
end)
