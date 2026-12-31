--- tests/unit/hotstrings/engine/engine/test_shared_last_letters.lua

--- ==============================================================================
--- MODULE: Last Letters And Erased Marks In The Shared Rules
--- DESCRIPTION:
--- What the shared matcher, the typography and the masks answer at their edges:
--- a longer hotstring is given up for its last wrong letter, a letter closes no
--- quotation that was erased, and a private value is hidden whatever word it is.
--- ==============================================================================

local helpers = require("tests.helpers")
local Longer = require("hotstrings.engine.matcher.longer_match")
local Mask = require("hotstrings.engine.personal_info.mask")
local Typography = require("hotstrings.engine.dynamic.typography")
local Json = require("core.text.engine.json")

local NNBSP = "\226\128\175"
local POLICY = { mask_char = "*", reveal_head = 1, reveal_tail = 1, min_length_to_reveal = 4, preserve_separators = true }

helpers.describe("a longer hotstring that waits for its end character", function()
	helpers.it("is given up when its last letter is another one, no-break space included", function()
		local short = { trigger = "ab", tlen = 2, auto_expand = true, priority = 0 }
		local longer = { trigger = "abcd", tlen = 4, auto_expand = false, priority = 0 }
		local function expected(letters)
			letters[#letters + 1] = NNBSP
			return Longer.expected({}, function(visit) visit(short); visit(longer) end, short, letters, 5, true)
		end
		helpers.assert_eq(expected({ "a", "b", "c", "d" }), true)
		helpers.assert_eq(expected({ "a", "b", "c", "x" }), false)
	end)
end)

helpers.describe("a quotation whose opening mark was erased", function()
	helpers.it("is not closed by a quote after a word, far in a long text", function()
		local handle = assert(io.open(require("core.fs.engine.paths").shared("hotstrings/data/typography.json"), "rb"))
		local rules = Typography.compile(assert(Json.decode(handle:read("*a"))))
		handle:close()
		local engine = Typography.new(rules, { language = "fr", apostrophe = true, quotes = true, spaces = true,
			ellipsis = true, dashes = true })
		engine:typed('"', "", true, true)
		engine:erased("«")
		local long = ("mot "):rep(rules.data.context_chars) .. "mot"
		helpers.assert_nil(engine:typed('"', long, false, true))
	end)
end)

helpers.describe("a private value", function()
	helpers.it("is hidden whatever word it is, in the bubble and in the log", function()
		helpers.assert_eq(Mask.mask("mutated", POLICY), "m*****d")
		helpers.assert_eq(Mask.mask_field("mutated", "unknown", { policy = POLICY, fields = {} }), "m*****d")
		helpers.assert_eq(Mask.redact_for_log("mutated", POLICY), "*******")
	end)
end)
