--- tests/unit/ai/ui/menu/models/mutation_switcher/test_power.lua

--- ==============================================================================
--- MODULE: Model Switcher Power Level and Naming
--- DESCRIPTION:
--- Pins how the switcher reads a model's power level from its parameters and its
--- name, how it ranks and labels every profile, and how it resolves the display
--- name of a backend model.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")

--- Reads the power level of one model described by `info`.
--- @param info any Model info the manager returns.
--- @param name any Model name, "m" by default.
--- @return number power
local function power_of(info, name)
	local fx = Fixture.ready()
	if name == nil then name = "m" end
	fx.infos[name] = info
	return fx.switcher.get_model_power_level(name)
end

--- Reads the power level of a model from the preset names alone.
--- @param name string Model name.
--- @param preset_names table Names in the preset tree.
--- @param kind string|nil Manager type of the model.
--- @return number power
local function power_from_names(name, preset_names, kind)
	local fx = Fixture.ready()
	local models = {}
	for index, preset_name in ipairs(preset_names) do models[index] = { name = preset_name } end
	fx.presets = { { families = { { models = models } } } }
	fx.infos[name] = { params = 1, type = kind }
	return fx.switcher.get_model_power_level(name)
end





-- ===================================
-- ===================================
-- ======= 1/ Parameter Counts =======
-- ===================================
-- ===================================

helpers.describe("switcher power level: parameter counts", function()
	local cases = {
		{ "no info", nil, 1 },
		{ "an info that is not a table", "unknown", 1 },
		{ "just under the advanced threshold", { params = 1.9 }, 1 },
		{ "the advanced threshold", { params = 2 }, 2 },
		{ "just under the batch threshold", { params = 3.9 }, 2 },
		{ "the batch threshold", { params = 4 }, 3 },
		{ "a numeric string", { params = "4" }, 3 },
		{ "the total before the plain count", { params_total = 4, params = 1 }, 3 },
		{ "the active count of an inferred mixture", { params_total = 40, params_active = 2 }, 2 },
		{ "the total when the active count is zero", { params_total = 4, params_active = 0, is_moe = true }, 3 },
		{ "an active count below one", { params_total = 40, params_active = 0.5 }, 1 },
		{ "a total below one", { params_total = 0.9, params_active = 0.5, is_moe = true }, 1 },
		{ "the total when the active count is larger", { params_total = 1, params_active = 9 }, 1 },
		{ "the active count of a declared mixture", { params_total = 1, params_active = 9, is_moe = true }, 3 },
		{ "a mixture flag that is not true", { params_total = 1, params_active = 9, is_moe = "yes" }, 1 },
		{ "a completion model whatever its size", { params = 40, type = "completion" }, 0 },
		{ "a chat model", { params = 40, type = "chat" }, 3 },
	}
	for _, case in ipairs(cases) do
		helpers.it("reads " .. case[1], function()
			helpers.assert_eq(power_of(case[2]), case[3])
		end)
	end

	helpers.it("answers basic for a missing or empty name without asking the manager", function()
		helpers.assert_eq(power_of({ params = 40 }, ""), 1)
		helpers.assert_eq(power_of({ params = 40 }, 42), 1)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Name Pairs =======
-- =============================
-- =============================

helpers.describe("switcher power level: preset name pairs", function()
	local cases = {
		{ "a name whose -it twin exists is a completion model", "Foo", { "foo", "FOO-it" }, nil, 0 },
		{ "a name whose _it twin exists is a completion model", "foo", { "foo_it" }, nil, 0 },
		{ "a -base name whose plain twin exists is a completion model", "Foo-Base", { "foo" }, nil, 0 },
		{ "a _base name whose plain twin exists is a completion model", "foo_base", { "foo" }, nil, 0 },
		{ "a -it name with its plain twin is a chat model", "foo-it", { "foo", "foo-it-it" }, nil, 1 },
		{ "a _it name with its plain twin is a chat model", "foo_it", { "foo", "foo_it-it" }, nil, 1 },
		{ "a -it name without its plain twin proves nothing", "foo-it", { "bar" }, "completion", 0 },
		{ "a -it name without its plain twin stays open to its own twin", "foo-it", { "foo-it-it" }, nil, 0 },
		{ "a -base name without its plain twin proves nothing", "foo-base", { "bar" }, nil, 1 },
		{ "a lone name proves nothing", "foo", { "foo" }, nil, 1 },
		{ "an unrelated suffix proves nothing", "foo-itx", { "foo" }, nil, 1 },
		{ "a suffix inside the name proves nothing", "foo-basement", { "foo", "fooment" }, nil, 1 },
		{ "an -it inside the name proves nothing", "foo-it-x", { "foo-x", "foo-it-x-it" }, nil, 0 },
		{ "a name with a -base twin is not a completion model", "foo", { "foo", "foo-base" }, nil, 1 },
		{ "an empty preset name is ignored", "-base", { "" }, nil, 1 },
	}
	for _, case in ipairs(cases) do
		helpers.it(case[1], function()
			helpers.assert_eq(power_from_names(case[2], case[3], case[4]), case[5])
		end)
	end

	helpers.it("reads every provider, family and model of an incomplete tree", function()
		local fx = Fixture.ready()
		fx.presets = {
			{},
			{ families = { {}, { models = { false, { name = 42 }, {}, { name = "first-it" } } } } },
			{ families = { { models = { { name = "second-it" } } } } },
		}
		helpers.assert_eq(fx.switcher.get_model_power_level("first"), 0)
		helpers.assert_eq(fx.switcher.get_model_power_level("second"), 0)
		helpers.assert_eq(fx.switcher.get_model_power_level("third"), 1)
	end)

	helpers.it("accepts a manager without a preset tree", function()
		local fx = Fixture.ready()
		fx.script("get_presets", { Fixture.NIL })
		helpers.assert_eq(fx.switcher.get_model_power_level("m"), 1)
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Profile Ranking =======
-- ==================================
-- ==================================

helpers.describe("switcher profile power warning", function()
	-- Selected power of each profile id, then the label the warning shows.
	local BATCH = "t(llm.profile.batch_advanced.label)x3"
	local profiles = {
		{ "raw", 0, "t(llm.profile.raw.label)" },
		{ "base_completion", 0, "t(llm.profile.raw.label)" },
		{ "basic", 1, "t(llm.profile.basic.label)" },
		{ "advanced", 2, "t(llm.profile.advanced.label)" },
		{ "batch_advanced", 3, BATCH },
		{ "rewrite", 2, "rewrite" },
		{ "tone_familiar", 2, "tone_familiar" },
		{ "tone_very_formal", 2, "tone_very_formal" },
		{ "batch", 2, BATCH },
		{ "batch_simple", 2, "t(llm.profile.basic.label)" },
		{ "my_batch_x", 1, "my_batch_x" },
		{ "parallel", 1, "t(llm.profile.basic.label)" },
		{ "parallel_simple", 1, "t(llm.profile.basic.label)" },
		{ "parallel_advanced", 1, "t(llm.profile.advanced.label)" },
		{ "custom", 1, "custom" },
	}
	for _, profile in ipairs(profiles) do
		helpers.it("ranks and names " .. profile[1], function()
			-- A model power far below every profile makes each selection warn.
			local fx = Fixture.ready({ state = { llm_model_power = -9, llm_num_predictions = "3" } })
			fx.infos.old = { params = 2 }
			helpers.assert_eq(fx.switcher.set_llm_profile(profile[1], { update_menu = false, persist = false }), true)
			fx.expect_logs({
				"INFO Profile successfully switched to " .. profile[1] .. ".",
				"DEBUG Profile power check: selected=" .. profile[2] .. " vs model=-9.",
			})
			fx.expect_calls({
				'profile_gate(<recovery capability>)',
				'set_active_profile("' .. profile[1] .. '")',
				'notify("t(menu.llm.profile_power_warning) t(llm.profile.advanced.label)|' .. profile[3]
					.. '", nil, "warning")',
			})
		end)
	end
end)

helpers.describe("switcher profile power warning: threshold", function()
	--- Tells whether selecting a profile warns for one model power.
	local function warns(profile_id, model_power)
		local fx = Fixture.ready({ state = { llm_model_power = model_power } })
		helpers.assert_eq(fx.switcher.set_llm_profile(profile_id), true)
		return fx.calls[#fx.calls]:match("^notify") ~= nil
	end

	helpers.it("tolerates one level of mismatch and warns from two", function()
		helpers.assert_eq(warns("advanced", 1), false)
		helpers.assert_eq(warns("batch_advanced", 1), true)
		helpers.assert_eq(warns("batch_advanced", 2), false)
		helpers.assert_eq(warns("batch_advanced", "2"), false)
	end)

	helpers.it("reads an unknown model power as basic", function()
		helpers.assert_eq(warns("batch_advanced", Fixture.NIL), true)
		helpers.assert_eq(warns("advanced", Fixture.NIL), false)
	end)

	helpers.it("counts the default predictions when the preference is unreadable", function()
		local fx = Fixture.ready({ state = { llm_num_predictions = Fixture.NIL } })
		fx.infos.old = { params = 4 }
		fx.switcher.set_llm_profile("batch_advanced")
		helpers.assert_eq(fx.calls[#fx.calls],
			'notify("t(menu.llm.profile_power_warning) t(llm.profile.batch_advanced.label)x4'
			.. '|t(llm.profile.batch_advanced.label)x4", nil, "warning")')
	end)

	helpers.it("recommends basic when no model is active", function()
		for _, model in ipairs({ "", 42 }) do
			local fx = Fixture.ready({ state = { llm_model = model, llm_model_power = -9 } })
			fx.infos[model] = { params = 4 }
			fx.switcher.set_llm_profile("advanced")
			helpers.assert_eq(fx.calls[#fx.calls], 'notify("t(menu.llm.profile_power_warning) '
				.. 't(llm.profile.basic.label)|t(llm.profile.advanced.label)", nil, "warning")')
		end
	end)

	helpers.it("keeps the committed profile when the warning cannot be shown", function()
		local fx = Fixture.ready({ state = { llm_model_power = -9 } })
		fx.script("notify", { Fixture.THROW })
		helpers.assert_eq(fx.switcher.set_llm_profile("advanced"), true)
		helpers.assert_eq(fx.logs[#fx.logs],
			"ERROR Callback 'Profile power warning notification' raised: notify down")
		fx.clear()
		fx.script("i18n", { Fixture.THROW })
		helpers.assert_eq(fx.switcher.set_llm_profile("advanced"), true)
		helpers.assert_eq(fx.logs[#fx.logs],
			"ERROR Callback 'Profile power mismatch check' raised: i18n down")
	end)
end)





-- ================================
-- ================================
-- ======= 4/ Display Names =======
-- ================================
-- ================================

helpers.describe("switcher display model name", function()
	local TREE = {
		{},
		{ families = { {}, { models = { { name = 42 }, { name = "One", repo = "org/one" }, { repo = "org/two" } } } } },
		{ families = { { models = { { name = "Three" } } } } },
	}

	helpers.it("resolves backend names through every provider of the tree", function()
		local fx = Fixture.ready()
		fx.presets = TREE
		helpers.assert_eq(fx.switcher.get_display_model_name("actual:One"), "One")
		helpers.assert_eq(fx.switcher.get_display_model_name("actual:org/two"), "org/two")
		helpers.assert_eq(fx.switcher.get_display_model_name("actual:Three"), "Three")
		helpers.assert_eq(fx.switcher.get_display_model_name("actual:absent"), "actual:absent")
		helpers.assert_eq(fx.switcher.get_display_model_name("actual:42"), "actual:42", "a name that is not text is skipped")
	end)

	helpers.it("keeps a name that is already a display name over a later backend match", function()
		local fx = Fixture.ready()
		fx.presets = { { families = { { models = { { name = "One" }, { name = "Two" } } } } } }
		fx.script("get_actual_model_name", { "One" })
		helpers.assert_eq(fx.switcher.get_display_model_name("One"), "One")
		helpers.assert_eq(fx.scripts.get_actual_model_name.next, 1,
			"an exact display name needs no backend lookup")
	end)

	helpers.it("prefers the tree it is given over the manager's", function()
		local fx = Fixture.ready()
		fx.presets = TREE
		local given = { { families = { { models = { { name = "Other" } } } } } }
		helpers.assert_eq(fx.switcher.get_display_model_name("actual:Other", given), "Other")
		helpers.assert_eq(fx.switcher.get_display_model_name("actual:One", given), "actual:One")
		helpers.assert_eq(fx.switcher.get_display_model_name("actual:One", "no tree"), "One")
	end)

	helpers.it("returns the input when there is no name or no tree", function()
		local fx = Fixture.ready()
		fx.script("get_actual_model_name", { "", 42 })
		fx.presets = { { families = { { models = { { name = "One" } } } } } }
		helpers.assert_eq(fx.switcher.get_display_model_name(""), "")
		fx.script("get_actual_model_name", { 42 })
		helpers.assert_eq(fx.switcher.get_display_model_name(42), 42)
		helpers.assert_eq(fx.switcher.get_display_model_name(nil), nil)
		fx.script("get_presets", { Fixture.NIL })
		helpers.assert_eq(fx.switcher.get_display_model_name("actual:One"), "actual:One")
	end)
end)
