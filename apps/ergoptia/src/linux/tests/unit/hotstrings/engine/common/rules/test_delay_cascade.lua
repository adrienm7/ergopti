--- tests/unit/hotstrings/engine/common/rules/test_delay_cascade.lua

--- Which delay, colour, preview and priority a hotstring section gets: every
--- rung of the shared cascade, and delays stored as offsets of the base.
local helpers = require("tests.helpers")
local Resolver = require("hotstrings.engine.delay_resolver")

local RUNGS = { "user_section", "user_category", "meta_section", "meta_category" }

--- Inputs where every rung from `first` on answers its own rank for `field`.
local function from_rung(field, first)
	local inputs = {}
	for rank = first, #RUNGS do inputs[RUNGS[rank]] = { [field] = rank } end
	return inputs
end

helpers.describe("common delay cascade: precedence", function()
	helpers.it("keeps the strongest rung for delay, colour, preview and priority", function()
		for _, field in ipairs({ "delay", "color", "show_tooltip", "priority" }) do
			for first = 1, #RUNGS do
				helpers.assert_eq(Resolver.resolve(from_rung(field, first))[field], first, field .. " " .. first)
			end
		end
	end)

	helpers.it("places the declared delay under the user and above the file", function()
		local inputs = from_rung("delay", 3)
		inputs.declared_delay, inputs.default_delay = 9, 8
		helpers.assert_eq(Resolver.resolve(inputs).delay, 9)
		inputs.user_category = { delay = 2 }
		helpers.assert_eq(Resolver.resolve(inputs).delay, 2)
		helpers.assert_eq(Resolver.resolve({ default_delay = 8 }).delay, 8)
	end)

	helpers.it("falls back to the category colour, then the shared one, and the default priority", function()
		local out = Resolver.resolve({ category_color = "#111111", default_color = "#222222", default_priority = 7 })
		helpers.assert_eq(out.color, "#111111")
		helpers.assert_eq(out.priority, 7)
		helpers.assert_eq(Resolver.resolve({ default_color = "#222222" }).color, "#222222")
	end)

	helpers.it("shows a preview unless a rung says false", function()
		helpers.assert_eq(Resolver.resolve().show_tooltip, true)
		helpers.assert_eq(Resolver.resolve({ meta_category = { show_tooltip = false } }).show_tooltip, false)
		helpers.assert_eq(Resolver.first_set(nil, false, true), false)
		helpers.assert_eq(Resolver.first_set(nil, nil, 3), 3)
		helpers.assert_nil(Resolver.first_set())
	end)

	helpers.it("reports a user change only for the user's own rungs", function()
		for _, rung in ipairs({ "user_section", "user_category" }) do
			for _, field in ipairs({ "delay", "color", "show_tooltip", "priority" }) do
				helpers.assert_eq(Resolver.resolve({ [rung] = { [field] = false } }).has_override, true, rung .. field)
			end
		end
		local shipped = { delay = 1, color = "#000000", show_tooltip = false, priority = 2 }
		helpers.assert_eq(Resolver.resolve({ meta_section = shipped, meta_category = shipped }).has_override, false)
	end)

	helpers.it("resolves the glyph and names a refused one", function()
		local out = Resolver.resolve({ glyph_meta = { glyph = "two words" }, category_glyph = "✓",
			category_glyph_name_key = "a.name", default_glyph = "•", default_glyph_name_key = "a.other",
			glyph_max_codepoints = 2 })
		helpers.assert_eq(out.glyph, "✓")
		helpers.assert_eq(out.glyph_name_key, "a.name")
		helpers.assert_eq(out.glyph_rejected, { glyph = "two words" })
		local plain = Resolver.resolve({ default_glyph = "•", default_glyph_name_key = "a.other",
			glyph_max_codepoints = 2 })
		helpers.assert_eq({ plain.glyph, plain.glyph_name_key }, { "•", "a.other" })
		helpers.assert_nil(plain.glyph_rejected)
	end)
end)

helpers.describe("common delay cascade: offsets of the base delay", function()
	helpers.it("stores a delay as milliseconds above or below the base", function()
		helpers.assert_eq(Resolver.DELAY_DECIMALS, 3)
		helpers.assert_eq(Resolver.DELAY_STEP, 0.001)
		helpers.assert_eq(Resolver.offset_for(0.1, 0.5), -0.4)
		helpers.assert_eq(Resolver.offset_for(1.0006, 0), 1.001)
		helpers.assert_eq(Resolver.offset_for(1.0004, 0), 1)
		helpers.assert_throws(function() Resolver.offset_for(0, 1) end)
		helpers.assert_throws(function() Resolver.offset_for("1", 1) end)
		helpers.assert_throws(function() Resolver.offset_for(1, -0.5) end)
		helpers.assert_throws(function() Resolver.offset_for(1, nil) end)
	end)

	helpers.it("reads the effective delay of a stored rung", function()
		helpers.assert_nil(Resolver.effective_delay(nil, 1))
		helpers.assert_nil(Resolver.effective_delay({}, 1))
		helpers.assert_nil(Resolver.effective_delay({ delay_offset = "1", legacy_delay = "2" }, 1))
		helpers.assert_eq(Resolver.effective_delay({ delay_unlimited = true, delay_offset = 1 }, 1), 0)
		helpers.assert_eq(Resolver.effective_delay({ delay_unlimited = "yes", delay_offset = 0.5 }, 1), 1.5)
		helpers.assert_eq(Resolver.effective_delay({ delay_offset = -5 }, 1), 0.001, "never unlimited by subtraction")
		helpers.assert_eq(Resolver.effective_delay({ delay_offset = 0.5, legacy_delay = 4 }, 1), 1.5)
		helpers.assert_eq(Resolver.effective_delay({ legacy_delay = 4 }, 1), 4)
	end)

	helpers.it("hands the cascade the effective seconds without touching the stored rung", function()
		local rung = { delay_offset = 0.25, delay_unlimited = false, color = "#123456" }
		helpers.assert_eq(Resolver.with_effective_delay(rung, 1), { delay = 1.25, color = "#123456" })
		helpers.assert_eq(rung.delay_offset, 0.25)
		helpers.assert_eq(Resolver.with_effective_delay({ delay = 9 }, 1), {})
		helpers.assert_nil(Resolver.with_effective_delay(nil, 1))
		helpers.assert_eq(Resolver.with_effective_delay(false, 1), false)
	end)

	helpers.it("takes the old default-delay record out of the tree", function()
		local tree = { _global = { legacy_delay = 2 }, rolls = {} }
		helpers.assert_eq(Resolver.take_legacy_global(tree), 2)
		helpers.assert_eq(tree, { rolls = {} })
		helpers.assert_nil(Resolver.take_legacy_global(tree))
		local odd = { _global = 3 }
		helpers.assert_nil(Resolver.take_legacy_global(odd))
		helpers.assert_eq(odd._global, 3)
		local empty = { _global = { legacy_delay = "2" } }
		helpers.assert_nil(Resolver.take_legacy_global(empty))
		helpers.assert_nil(empty._global)
	end)

	helpers.it("converts absolute delays to offsets, a current form winning", function()
		local tree = {
			a = { legacy_delay = 3, sections = { z = { legacy_delay = 0 } } },
			b = { legacy_delay = 3, delay_offset = 1 },
			c = { legacy_delay = 3, delay_unlimited = true },
			d = 4, e = { sections = { s = 5 } },
		}
		helpers.assert_eq(Resolver.adopt_legacy_delays(tree, 1), true)
		helpers.assert_eq(tree.a, { delay_offset = 2, sections = { z = { delay_unlimited = true } } })
		helpers.assert_eq(tree.b, { delay_offset = 1 })
		helpers.assert_eq(tree.c, { delay_unlimited = true })
		helpers.assert_eq(Resolver.adopt_legacy_delays(tree, 1), false)
		helpers.assert_eq(Resolver.DELAY_LEAVES, { "delay_offset", "delay_unlimited", "delay" })
	end)
end)
