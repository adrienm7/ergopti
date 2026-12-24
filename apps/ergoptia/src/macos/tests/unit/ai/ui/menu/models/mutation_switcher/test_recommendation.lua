--- tests/unit/ai/ui/menu/models/mutation_switcher/test_recommendation.lua

--- ==============================================================================
--- MODULE: Model Switcher Recommended Profile
--- DESCRIPTION:
--- Pins the recommended-profile follow-up: which profile a model gets, when the
--- user is asked, what the dialog says, and what each answer commits.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")

local GATE = "profile_gate(<recovery capability>)"
local CHANGE_TITLE = "t(menu.llm.model_change_title)"
local BUTTONS = '"t(button.confirm)", "t(button.cancel)", "informational")'
local BASIC = "t(llm.profile.basic.label)"
local ADVANCED = "t(llm.profile.advanced.label)"
local BATCH = "t(llm.profile.batch_advanced.label)x1"

--- Builds the expected dialog call.
--- @param title string Dialog title.
--- @param message string Dialog body.
--- @return string call
local function dialog(title, message)
	return 'block_alert("' .. title .. '", "' .. message .. '", ' .. BUTTONS
end

--- Builds the expected body of a profile-change dialog.
local function change_body(model, power, current, recommended)
	return "t(menu.llm.profile_change_msg) " .. table.concat({ model, power, current, recommended }, "|")
end





-- =======================================
-- =======================================
-- ======= 1/ Refused Entry Points =======
-- =======================================
-- =======================================

helpers.describe("switcher recommended profile: refusals", function()
	for _, outcome in ipairs({ false, Fixture.NIL, "yes" }) do
		helpers.it("stops when the profile registry answers " .. tostring(outcome == Fixture.NIL and "nil" or outcome),
			function()
				local fx = Fixture.ready()
				fx.script("profile_gate", { outcome })
				helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile(""), false)
				fx.expect_calls({ GATE })
				fx.expect_logs({
					"ERROR Recommended profile follow-up refused while a profile registry rollback remains unsettled.",
				})
			end)
	end

	helpers.it("stops when the profile registry raises", function()
		local fx = Fixture.ready()
		fx.script("profile_gate", { Fixture.THROW })
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m"), false)
		fx.expect_logs({
			"ERROR Callback 'Profile mutation recovery gate' raised: profile_gate down",
			"ERROR Recommended profile follow-up refused while a profile registry rollback remains unsettled.",
		})
	end)

	for _, model in ipairs({ "", 42 }) do
		helpers.it("tells the user when the active model is " .. (model == "" and "empty" or "not a name"), function()
			local fx = Fixture.ready()
			helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile(model, { force_dialog = true }), false)
			fx.expect_calls({
				GATE,
				'notify("t(menu.profiles.recommended_unavailable_title)", '
					.. '"t(menu.profiles.recommended_unavailable_body)", "warning")',
			})
			fx.expect_logs({ "WARN Cannot recommend a profile because no model is active." })
		end)
	end

	helpers.it("still refuses when that notification raises", function()
		local fx = Fixture.ready()
		fx.script("notify", { Fixture.THROW })
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile(nil), false)
		fx.expect_logs({
			"WARN Cannot recommend a profile because no model is active.",
			"ERROR Callback 'Recommended-profile unavailable notification' raised: notify down",
		})
	end)

	helpers.it("settles a retained rollback before it recommends", function()
		local fx = Fixture.ready()
		fx.script("set_active_profile", { false, false, false })
		helpers.assert_eq(fx.switcher.set_llm_profile("advanced"), false)
		fx.clear()
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m"), false)
		fx.expect_calls({ GATE, 'set_active_profile("basic")' })
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m"), true)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Automatic Profile =======
-- ====================================
-- ====================================

helpers.describe("switcher recommended profile: without a question", function()
	helpers.it("leaves the chosen profile alone when the automatic profile is off", function()
		local fx = Fixture.ready()
		fx.infos.m = { params = 2 }
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = "yes" }), true)
		fx.expect_calls({ GATE })
		fx.expect_logs({
			"DEBUG Recommended profile: advanced (currently: basic).",
			"DEBUG Automatic profile is off; the profile stays basic.",
		})
	end)

	local recommendations = {
		{ "raw", { params = 40, type = "completion" } },
		{ "advanced", { params = 2 } },
		{ "advanced", { params = 3.9 } },
		{ "batch_advanced", { params = 4 } },
	}
	for _, case in ipairs(recommendations) do
		local recommended, info = case[1], case[2]
		helpers.it("commits " .. recommended .. " for " .. tostring(info.params) .. " billion parameters", function()
			local fx = Fixture.ready({ state = { llm_auto_profile_for_model = true, llm_model_power = 3 } })
			fx.infos.m = info
			helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m"), true)
			fx.expect_calls({
				GATE,
				GATE,
				'set_active_profile("' .. recommended .. '")',
				"save[old/3/old-mlx/old-ollama/" .. recommended .. "]",
				"menu[old/3/old-mlx/old-ollama/" .. recommended .. "]",
			})
			helpers.assert_eq(fx.logs[1], "DEBUG Recommended profile: " .. recommended .. " (currently: basic).")
			helpers.assert_eq(fx.logs[2], "INFO Automatic profile: switching basic → " .. recommended .. ".")
		end)
	end

	helpers.it("reports a profile the transaction refused", function()
		local fx = Fixture.ready({ state = { llm_auto_profile_for_model = true } })
		fx.infos.m = { params = 2 }
		fx.script("save", { false })
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m"), false)
		fx.expect_identity("old/1/old-mlx/old-ollama/basic")
	end)
end)

helpers.describe("switcher recommended profile: stored aliases", function()
	-- Stored aliases of earlier versions, and the profile each one stands for.
	local aliases = {
		{ Fixture.NIL, "basic", 1 },
		{ "parallel", "basic", 1 },
		{ "parallel_simple", "basic", 1 },
		{ "parallel_advanced", "advanced", 2 },
		{ "batch", "batch_advanced", 4 },
		{ "batch_simple", "batch_advanced", 4 },
		{ "base_completion", "raw", 1, "completion" },
	}
	for _, case in ipairs(aliases) do
		local stored, current = case[1], case[2]
		helpers.it("reads the stored profile " .. (stored == Fixture.NIL and "nil" or stored) .. " as " .. current,
			function()
				local fx = Fixture.ready({
					state = { llm_auto_profile_for_model = true, llm_active_profile = stored },
				})
				fx.infos.m = { params = case[3], type = case[4] }
				helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m"), true)
				fx.expect_calls({ GATE }, "a profile that already fits is not committed again")
				fx.expect_logs({
					"DEBUG Recommended profile: " .. current .. " (currently: " .. current .. ").",
				})
			end)
	end

	helpers.it("recommends from the preset names before the manager type", function()
		local fx = Fixture.ready({ state = { llm_auto_profile_for_model = true } })
		fx.presets = { { families = { { models = { { name = "m-it" } } } } } }
		fx.infos.m = { params = 40, type = "chat" }
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m"), true)
		helpers.assert_eq(fx.state.llm_active_profile, "raw")
	end)

	helpers.it("keeps basic for a model the manager does not know", function()
		local fx = Fixture.ready({ state = { llm_auto_profile_for_model = true } })
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("unknown"), true)
		fx.expect_calls({ GATE })
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Explicit Question =======
-- ====================================
-- ====================================

helpers.describe("switcher recommended profile: explicit request", function()
	helpers.it("commits the recommendation the user accepts", function()
		local fx = Fixture.ready()
		fx.infos.m = { params = 2 }
		fx.presets = { { families = { { models = { { name = "Shown" } } } } } }
		fx.infos["actual:Shown"] = { params = 2 }
		helpers.assert_eq(
			fx.switcher.apply_recommended_prompt_profile("actual:Shown", { force_dialog = true }), true)
		fx.expect_calls({
			GATE,
			dialog(CHANGE_TITLE, change_body("Shown", "t(menu.llm.power_dense) 2", BASIC, ADVANCED)),
			GATE,
			'set_active_profile("advanced")',
			"save[old/1/old-mlx/old-ollama/advanced]",
			"menu[old/1/old-mlx/old-ollama/advanced]",
		})
		fx.expect_logs({
			"DEBUG Recommended profile: advanced (currently: basic).",
			"DEBUG Displaying profile suggestion dialog…",
			"DEBUG Dialog response: ok=true, choice=t(button.confirm).",
			"INFO Profile changed to advanced (accepted).",
			"INFO Profile successfully switched to advanced.",
			"DEBUG Profile power check: selected=2 vs model=1.",
		})
	end)

	helpers.it("keeps the profile the user prefers", function()
		local fx = Fixture.ready()
		fx.infos.m = { params = 2 }
		fx.script("block_alert", { "t(button.cancel)" })
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m",
			{ force_dialog = true, dialog_title = "Custom" }), true)
		fx.expect_calls({
			GATE,
			dialog("Custom", change_body("m", "t(menu.llm.power_dense) 2", BASIC, ADVANCED)),
		})
		fx.expect_logs({
			"DEBUG Recommended profile: advanced (currently: basic).",
			"DEBUG Displaying profile suggestion dialog…",
			"DEBUG Dialog response: ok=true, choice=t(button.cancel).",
			"INFO Profile kept at basic (refused).",
		})
	end)

	helpers.it("ignores a title that is not text", function()
		local fx = Fixture.ready()
		fx.infos.m = { params = 2 }
		fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true, dialog_title = 42 })
		helpers.assert_eq(fx.calls[2],
			dialog(CHANGE_TITLE, change_body("m", "t(menu.llm.power_dense) 2", BASIC, ADVANCED)))
	end)

	helpers.it("refuses an answer that is neither button", function()
		local fx = Fixture.ready()
		fx.infos.m = { params = 2 }
		fx.script("block_alert", { "closed" })
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true }), false)
		helpers.assert_eq(#fx.calls, 2, "an unexpected answer must not commit a profile")
		helpers.assert_eq(fx.logs[#fx.logs], "ERROR Recommended-profile dialog returned an unexpected choice: closed.")
	end)

	helpers.it("refuses when the dialog raises", function()
		local fx = Fixture.ready()
		fx.infos.m = { params = 2 }
		fx.script("block_alert", { Fixture.THROW })
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true }), false)
		helpers.assert_eq(#fx.calls, 2)
		helpers.assert_eq(#fx.logs, 4, "a raised dialog has no answer to report")
		helpers.assert_eq(fx.logs[3], "ERROR Callback 'Recommended-profile dialog' raised: block_alert down")
		helpers.assert_eq(fx.logs[4], "DEBUG Dialog response: ok=false, choice=block_alert down.")
	end)
end)

helpers.describe("switcher recommended profile: committed answer", function()
	helpers.it("reports an accepted profile the transaction refused", function()
		local fx = Fixture.ready()
		fx.infos.m = { params = 2 }
		fx.script("save", { false })
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true }), false)
	end)

	helpers.it("switches a completion model without a question", function()
		local fx = Fixture.ready()
		fx.infos.m = { params = 4, type = "completion" }
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true }), true)
		fx.expect_calls({
			GATE,
			GATE,
			'set_active_profile("raw")',
			"save[old/1/old-mlx/old-ollama/raw]",
			"menu[old/1/old-mlx/old-ollama/raw]",
		})
		helpers.assert_eq(fx.logs[2], "INFO Completion model: silently switching profile basic → raw.")
	end)

	helpers.it("lets the preset names decide that a model is a completion model", function()
		local fx = Fixture.ready()
		fx.presets = { { families = { { models = { { name = "m-it" } } } } } }
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true }), true)
		helpers.assert_eq(fx.state.llm_active_profile, "raw")
		helpers.assert_eq(#fx.calls, 5, "no dialog may open for a completion model")
	end)
end)

helpers.describe("switcher recommended profile: described power", function()
	-- A model whose profile already fits: the dialog confirms it.
	local powers = {
		{ "a dense model", { params = 4 }, "t(menu.llm.power_dense) 4" },
		{ "a mixture", { params_total = 40, params_active = 5 }, "t(menu.llm.power_moe) 5/40" },
	}
	for _, case in ipairs(powers) do
		helpers.it("describes " .. case[1] .. " whose profile already fits", function()
			local fx = Fixture.ready({ state = { llm_active_profile = "batch_advanced" } })
			fx.infos.m = case[2]
			fx.script("block_alert", { "t(button.cancel)" })
			helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true }), true)
			fx.expect_calls({
				GATE,
				dialog("t(menu.llm.profile_recommended_title)",
					"t(menu.llm.profile_already_ok_msg) m|" .. case[3] .. "|" .. BATCH .. "|" .. BATCH),
			})
		end)
	end

	local unmeasured = {
		{ "an unknown size", nil, "t(menu.llm.power_unknown)" },
		{ "an info that is not a table", "unknown", "t(menu.llm.power_unknown)" },
		{ "a declared mixture without counts", { is_moe = true }, "t(menu.llm.power_unknown)" },
		{ "a declared mixture without a total", { is_moe = true, params_active = 1 }, "t(menu.llm.power_dense) 1" },
		{ "a size below one", { params = 0.5 }, "t(menu.llm.power_dense) 0.5" },
		{ "a mixture below one", { params_total = 0.6, params_active = 0.5 }, "t(menu.llm.power_moe) 0.5/0.6" },
		{ "a mixture without an active count", { params_total = 1, params_active = 0 }, "t(menu.llm.power_dense) 1" },
	}
	for _, case in ipairs(unmeasured) do
		helpers.it("describes " .. case[1], function()
			local fx = Fixture.ready()
			fx.infos.m = case[2]
			fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true })
			helpers.assert_eq(fx.calls[2], dialog("t(menu.llm.profile_recommended_title)",
				"t(menu.llm.profile_already_ok_msg) m|" .. case[3] .. "|" .. BASIC .. "|" .. BASIC))
		end)
	end

	helpers.it("describes a completion model whose profile already fits", function()
		local fx = Fixture.ready({ state = { llm_active_profile = "raw" } })
		fx.infos.m = { params = 4, type = "completion" }
		fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true, dialog_title = "Custom" })
		helpers.assert_eq(fx.calls[2], dialog("Custom", "t(menu.llm.profile_already_ok_msg) m"
			.. "|t(menu.llm.power_completion)|t(llm.profile.raw.label)|t(llm.profile.raw.label)"))
	end)
end)

helpers.describe("switcher recommended profile: confirmed profile", function()
	helpers.it("commits the fitting profile again when the user confirms it", function()
		local fx = Fixture.ready({ state = { llm_active_profile = "parallel_simple" } })
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m",
			{ force_dialog = true, dialog_title = 42 }), true)
		fx.expect_calls({
			GATE,
			dialog("t(menu.llm.profile_recommended_title)",
				"t(menu.llm.profile_already_ok_msg) m|t(menu.llm.power_unknown)|" .. BASIC .. "|" .. BASIC),
			GATE,
			'set_active_profile("basic")',
			"save[old/1/old-mlx/old-ollama/basic]",
			"menu[old/1/old-mlx/old-ollama/basic]",
		})
	end)

	helpers.it("asks for a chat model the preset names prove, and ignores unreadable options", function()
		local fx = Fixture.ready()
		fx.presets = { { families = { { models = { { name = "m" } } } } } }
		fx.infos["m-it"] = { params = 2 }
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m-it", { force_dialog = true }), true)
		helpers.assert_eq(fx.calls[2],
			dialog(CHANGE_TITLE, change_body("m-it", "t(menu.llm.power_dense) 2", BASIC, ADVANCED)))
		fx.clear()
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m-it", 42), true)
		fx.expect_calls({ GATE })
	end)

	helpers.it("records an accepted recommendation as an explicit choice unless told not to", function()
		for _, case in ipairs({ { nil, "advanced" }, { "yes", "advanced" }, { false, "batch_advanced" } }) do
			local fx = Fixture.ready({ state = { llm_auto_profile_for_model = true } })
			fx.infos.m = { params = 2 }
			fx.infos.next = { params = 4 }
			fx.switcher.switch_model("next")
			fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true, record_intent = case[1] })
			helpers.assert_eq(fx.probes[1].ok(), true)
			helpers.assert_eq(fx.state.llm_active_profile, case[2],
				"a pending model replaces only a profile nobody chose")
		end
	end)

	helpers.it("refuses when the confirmation dialog raises", function()
		local fx = Fixture.ready()
		fx.script("block_alert", { Fixture.THROW })
		helpers.assert_eq(fx.switcher.apply_recommended_prompt_profile("m", { force_dialog = true }), false)
		helpers.assert_eq(#fx.calls, 2)
	end)
end)
