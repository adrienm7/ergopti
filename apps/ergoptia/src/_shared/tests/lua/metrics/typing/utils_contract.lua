--- _shared/tests/lua/metrics/typing/utils_contract.lua

--- ==============================================================================
--- MODULE: Metrics Utilities Contract
--- DESCRIPTION:
--- The character classes at the edges of their ranges, and the removal of the
--- last character whatever the runtime offers: its own UTF-8 library, none, or
--- only part of one.
--- ==============================================================================

local M = {}

local MODULE = "metrics.engine.utils"

-- Set by register().
local helpers

--- Loads the module again with another global `utf8`, then puts both back.
local function with_utf8(library, body)
	local saved, loaded = utf8, package.loaded[MODULE]
	utf8, package.loaded[MODULE] = library, nil
	local ok, failure = pcall(function() body(require(MODULE)) end)
	utf8, package.loaded[MODULE] = saved, loaded
	if not ok then error(failure, 0) end
end

local CLASSES = {
	space = { " ", "\t", "\n", "\194\160", "\226\128\175" },
	digit = { "0", "9" },
	letter = { "A", "Z", "a", "z", "À", "Ö", "Ø", "א" },
	punct = { "/", ":", "@", "{", "[", "]", "`" },
	other = { "×", "÷", "ا", "€", "[BS]", "" },
}

local function class_cases()
	helpers.it("(metrics-utils) classes the first and last character of every range", function()
		local Utils = require(MODULE)
		for class, characters in pairs(CLASSES) do
			for _, character in ipairs(characters) do
				helpers.assert_eq(Utils.char_class(character), class, "[" .. character .. "]")
			end
		end
	end)
end

local function pop_cases()
	helpers.it("(metrics-utils) removes one whole character without a UTF-8 library, or with half of one", function()
		local half = { offset = function() return 1 end }
		local other_half = { len = function() return 1 end }
		for name, library in pairs({ none = false, ["only offset"] = half, ["only len"] = other_half }) do
			with_utf8(library or nil, function(Utils)
				helpers.assert_eq(Utils.pop_utf8("aé€"), "aé", name)
				helpers.assert_eq(Utils.pop_utf8("é"), "", name)
			end)
		end
	end)

	helpers.it("(metrics-utils) uses the runtime's own UTF-8 library when it has one", function()
		local asked = {}
		with_utf8({ len = function() end, offset = function(s, n) asked[#asked + 1] = { s, n } return 2 end }, function(Utils)
			helpers.assert_eq(Utils.pop_utf8("abc"), "a")
		end)
		helpers.assert_eq(asked, { { "abc", -1 } })
	end)

	helpers.it("(metrics-utils) drops the last byte of a word that is not UTF-8", function()
		with_utf8(nil, function(Utils)
			helpers.assert_eq(Utils.pop_utf8("abc\128"), "abc")
			helpers.assert_eq(Utils.pop_utf8("é\255"), "é")
		end)
		helpers.assert_eq(require(MODULE).pop_utf8(nil), "")
	end)
end

local function source_cases()
	helpers.it("(metrics-utils) puts every named source but the three known ones in the other bucket", function()
		local is_other = require(MODULE).is_other_synthetic_source
		helpers.assert_eq(is_other("macro"), true)
		for _, label in ipairs({ "hotstring", "llm", "none" }) do helpers.assert_eq(is_other(label), false, label) end
		helpers.assert_eq(is_other(1), false, "an array index is no label")
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	helpers.describe("metrics utilities (metrics-utils)", function()
		class_cases()
		pop_cases()
		source_cases()
	end)
end

return M
