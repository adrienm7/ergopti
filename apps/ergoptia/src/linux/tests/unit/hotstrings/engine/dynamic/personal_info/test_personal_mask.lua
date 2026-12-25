--- tests/unit/hotstrings/engine/dynamic/personal_info/test_personal_mask.lua

--- ==============================================================================
--- MODULE: Personal Value Masking
--- DESCRIPTION:
--- What a preview bubble and a log line may show of a personal value, at every
--- threshold of the policy and for a broken policy.
--- ==============================================================================

local helpers = require("tests.helpers")
local Mask = require("hotstrings.engine.personal_info.mask")

local DOT, NBSP = "•", "\194\160"

local function policy(changes)
	local out = { mask_char = "*", reveal_head = 2, reveal_tail = 3, min_length_to_reveal = 8,
		preserve_separators = true }
	for key, value in pairs(changes or {}) do out[key] = value end
	return out
end

local function invalid(changes, drop)
	local checked = policy(changes)
	if drop then checked[drop] = nil end
	local ok, field = Mask.validate_policy(checked)
	helpers.assert_eq(ok, false)
	return field
end

helpers.describe("personal mask: the policy", function()
	helpers.it("accepts a whole policy, zero windows included", function()
		helpers.assert_eq(Mask.validate_policy(policy()), true)
		helpers.assert_eq(Mask.validate_policy(policy({ reveal_head = 0, reveal_tail = 0,
			min_length_to_reveal = 1, preserve_separators = false })), true)
		helpers.assert_eq(Mask.validate_policy(policy({ min_length_to_reveal = 6 })), true)
	end)

	helpers.it("names the field that makes a policy unsafe", function()
		for _, key in ipairs({ "mask_char", "reveal_head", "reveal_tail", "min_length_to_reveal",
			"preserve_separators" }) do
			helpers.assert_eq(invalid(nil, key), key)
		end
		helpers.assert_eq(invalid({ mask_char = "" }), "mask_char")
		helpers.assert_eq(invalid({ mask_char = 1 }), "mask_char")
		for _, key in ipairs({ "reveal_head", "reveal_tail", "min_length_to_reveal" }) do
			for _, value in ipairs({ -1, 1.5, "2" }) do helpers.assert_eq(invalid({ [key] = value }), key) end
		end
		helpers.assert_eq(invalid({ preserve_separators = "true" }), "preserve_separators")
		helpers.assert_eq(invalid({ min_length_to_reveal = 5 }), "reveal_window")
		helpers.assert_eq(invalid({ min_length_to_reveal = 4 }), "reveal_window")
		for _, value in ipairs({ "x", 1 }) do
			local ok, field = Mask.validate_policy(value)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(field, "policy")
		end
	end)
end)

helpers.describe("personal mask: the preview", function()
	helpers.it("shows the head and the tail from the minimum length on", function()
		helpers.assert_eq(Mask.mask("abcdefgh", policy()), "ab***fgh")
		helpers.assert_eq(Mask.mask("abcdefg", policy()), "*******")
		helpers.assert_eq(Mask.mask("abcdefghij", policy()), "ab*****hij")
		helpers.assert_eq(Mask.mask("abcdefgh", policy({ reveal_head = 0 })), "*****fgh")
		helpers.assert_eq(Mask.mask("abcdefgh", policy({ reveal_tail = 0 })), "ab******")
		helpers.assert_eq(Mask.mask("é€😀defgh", policy()), "é€***fgh")
	end)

	helpers.it("keeps separators and does not count them", function()
		helpers.assert_eq(Mask.mask("ab cd-ef" .. NBSP .. "gh", policy()), "ab **-*f" .. NBSP .. "gh")
		helpers.assert_eq(Mask.mask("ab - cd", policy()), "** - **")
		helpers.assert_eq(Mask.mask("ab cdefg", policy({ preserve_separators = false })), "ab***efg")
		helpers.assert_eq(Mask.mask("ab cdefg", policy()), "** *****")
	end)

	helpers.it("hides everything when the policy is broken", function()
		helpers.assert_eq(Mask.mask("abé d", nil), string.rep(DOT, 5))
		helpers.assert_eq(Mask.mask("abcdefgh", policy({ reveal_head = -1 })), string.rep(DOT, 8))
	end)

	helpers.it("returns what is no text unchanged", function()
		helpers.assert_eq(Mask.mask("", policy()), "")
		helpers.assert_eq(Mask.mask(12345678, policy()), 12345678)
		helpers.assert_nil(Mask.mask(nil, policy()))
	end)
end)

helpers.describe("personal mask: per field and in the log", function()
	local declaration = { policy = policy(), fields = { city = { masked = false }, iban = { masked = true },
		bic = {} } }

	helpers.it("masks every field not declared public", function()
		helpers.assert_eq(Mask.is_field_masked("city", declaration), false)
		for _, field in ipairs({ "iban", "bic", "unknown" }) do
			helpers.assert_eq(Mask.is_field_masked(field, declaration), true, field)
		end
		helpers.assert_eq(Mask.is_field_masked(nil, declaration), true)
		helpers.assert_eq(Mask.is_field_masked(1, { fields = { { masked = false } } }), true)
	end)

	helpers.it("masks the value of a field that is not public", function()
		helpers.assert_eq(Mask.mask_field("abcdefgh", "city", declaration), "abcdefgh")
		for _, field in ipairs({ "iban", "bic", "unknown" }) do
			helpers.assert_eq(Mask.mask_field("abcdefgh", field, declaration), "ab***fgh", field)
		end
		helpers.assert_eq(Mask.mask_field("abcdefgh", nil, declaration), "ab***fgh")
		helpers.assert_eq(Mask.mask_field("abcdefgh", 1, { policy = policy(), fields = { { masked = false } } }),
			"ab***fgh")
		helpers.assert_eq(Mask.mask_field("abcdefgh", "city", { policy = policy(), fields = "x" }), "ab***fgh")
		helpers.assert_eq(Mask.mask_field("abcd", "city", nil), string.rep(DOT, 4))
		helpers.assert_eq(Mask.mask_field("", "city", nil), "")
		helpers.assert_eq(Mask.mask_field(5, "city", declaration), 5)
	end)

	helpers.it("keeps only the length of a value in a log", function()
		helpers.assert_eq(Mask.redact_for_log("aé c", policy()), "****")
		for _, broken in ipairs({ { mask_char = "" }, { mask_char = 3 }, "x" }) do
			helpers.assert_eq(Mask.redact_for_log("abc", broken), string.rep(DOT, 3))
		end
		helpers.assert_eq(Mask.redact_for_log("abc", nil), string.rep(DOT, 3))
		helpers.assert_eq(Mask.redact_for_log("", policy()), "")
		helpers.assert_eq(Mask.redact_for_log(42, policy()), 42)
	end)
end)

helpers.describe("personal mask: a half-built policy", function()
	helpers.it("names the missing key before a wrong value", function()
		helpers.assert_eq(invalid({ reveal_head = -1 }, "min_length_to_reveal"), "min_length_to_reveal")
		helpers.assert_eq(invalid({ mask_char = "" }, "reveal_head"), "reveal_head")
	end)
end)
