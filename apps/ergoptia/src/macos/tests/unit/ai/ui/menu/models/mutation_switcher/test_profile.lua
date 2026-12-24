--- tests/unit/ai/ui/menu/models/mutation_switcher/test_profile.lua

--- ==============================================================================
--- MODULE: Model Switcher Profile Transaction
--- DESCRIPTION:
--- Pins the profile transaction: the order of its boundaries, the compensation of
--- every refusal, the debt it retains for the next action, and the intent lease
--- a parent transaction receives.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")

local GATE = "profile_gate(<recovery capability>)"
local SET_NEW = 'set_active_profile("advanced")'
local SET_OLD = 'set_active_profile("engine_old")'
local SAVE_NEW, SAVE_OLD = "save[old/1/old-mlx/old-ollama/advanced]", "save[old/1/old-mlx/old-ollama/stored_old]"
local MENU_NEW, MENU_OLD = "menu[old/1/old-mlx/old-ollama/advanced]", "menu[old/1/old-mlx/old-ollama/stored_old]"
local RETRY = "WARN Retrying retained profile-switch rollback before a new action."

--- Builds a switcher whose stored profile is an alias of the engine's.
--- @param options table|nil Fixture options.
--- @return table fx
local function ready(options)
	options = options or {}
	options.state = { llm_active_profile = "stored_old" }
	local fx = Fixture.ready(options)
	fx.runtime_profile = "engine_old"
	return fx
end

--- Names the log line of a failed transition.
local function failed_at(boundary)
	return "ERROR Profile-switch transition failed at '" .. boundary .. "'; restoring the previous profile."
end

--- Names the log line of an unsettled rollback.
local function unsettled_at(boundaries)
	return "ERROR Profile-switch rollback remains unsettled at: " .. boundaries .. "."
end

--- Names the log line of a boundary that raised.
local function raised(label, name) return "ERROR Callback '" .. label .. "' raised: " .. name .. " down" end

--- Selects the advanced profile and reads the three results.
--- @param fx table Fixture instance.
--- @param opts table|nil Transaction controls.
--- @return table results
local function select_advanced(fx, opts) return table.pack(fx.switcher.set_llm_profile("advanced", opts)) end

--- Asserts one refused transition and the ownership status it returns.
local function expect_refusal(results, recovery_pending, persistence_touched, menu_touched)
	helpers.assert_eq(results[1], false)
	helpers.assert_nil(results[2])
	helpers.assert_eq(results[3], {
		recovery_pending = recovery_pending,
		persistence_touched = persistence_touched,
		menu_touched = menu_touched,
	})
end





-- ============================
-- ============================
-- ======= 1/ Admission =======
-- ============================
-- ============================

helpers.describe("switcher profile transaction: admission", function()
	helpers.it("publishes the profile in runtime, preferences and menu, in that order", function()
		local fx = ready()
		local results = select_advanced(fx)
		helpers.assert_eq(results[1], true)
		helpers.assert_nil(results[2])
		helpers.assert_nil(results[3])
		fx.expect_calls({ GATE, SET_NEW, SAVE_NEW, MENU_NEW })
		fx.expect_logs({
			"INFO Profile successfully switched to advanced.",
			"DEBUG Profile power check: selected=2 vs model=1.",
		})
		helpers.assert_eq(fx.switcher.scope_idle(), true)
	end)

	helpers.it("leaves preferences and menu to a parent transaction", function()
		local fx = ready()
		helpers.assert_eq(select_advanced(fx, { persist = false })[1], true)
		fx.expect_calls({ GATE, SET_NEW, MENU_NEW })
		helpers.assert_eq(select_advanced(fx, { update_menu = false })[1], true)
		fx.expect_calls({ GATE, SET_NEW, SAVE_NEW })
	end)

	helpers.it("accepts options that are not a table", function()
		local fx = ready()
		helpers.assert_eq(select_advanced(fx, 42)[1], true)
	end)

	helpers.it("refuses an id that is not text before any boundary", function()
		local fx = ready()
		helpers.assert_eq(fx.switcher.set_llm_profile(nil), false)
		fx.expect_calls({})
	end)

	helpers.it("refuses while the profile registry is unsettled", function()
		local fx = ready()
		fx.script("profile_gate", { false })
		helpers.assert_eq(select_advanced(fx)[1], false)
		fx.expect_calls({ GATE })
		fx.expect_logs({ "ERROR Profile switch refused while a profile registry rollback remains unsettled." })
	end)

	helpers.it("skips the registry only for the exact Delete compensation", function()
		local fx = ready()
		fx.script("profile_gate", { false })
		helpers.assert_eq(select_advanced(fx, { skip_delete_recovery = "yes" })[1], false)
		fx.clear()
		fx.script("profile_gate", { false })
		helpers.assert_eq(select_advanced(fx, { skip_delete_recovery = true })[1], true)
		fx.expect_calls({ SET_NEW, SAVE_NEW, MENU_NEW })
	end)

	helpers.it("runs without a registry gate when none is given", function()
		local fx = ready({ ctx = function(ctx) ctx.profile_mutation_gate = "none" end })
		helpers.assert_eq(select_advanced(fx)[1], true)
		fx.expect_calls({ SET_NEW, SAVE_NEW, MENU_NEW })
	end)
end)

helpers.describe("switcher profile transaction: nested actions", function()
	helpers.it("refuses a selection made inside its own boundaries", function()
		local fx = ready()
		local nested, settled = {}, {}
		local function reenter()
			nested[#nested + 1] = fx.switcher.set_llm_profile("raw")
			settled[#settled + 1] = fx.switcher.settle_recovery_debts()
			return true
		end
		for _, boundary in ipairs({ "profile_gate", "get_active_profile", "set_active_profile", "save", "menu" }) do
			fx.script(boundary, { function(default, ...)
				reenter()
				return default(...)
			end })
		end
		helpers.assert_eq(select_advanced(fx)[1], true)
		helpers.assert_eq(nested, { false, false, false, false, false })
		helpers.assert_eq(settled, { false, false, false, false, false })
		fx.expect_calls({ GATE, SET_NEW, SAVE_NEW, MENU_NEW })
		helpers.assert_eq(fx.logs[1], "WARN Profile switch refused inside an active model boundary.")
		helpers.assert_eq(fx.logs[2], "WARN Recovery settlement refused inside an active model boundary.")
		helpers.assert_eq(select_advanced(fx)[1], true, "the boundaries are closed again afterwards")
	end)

	helpers.it("lets the registry settle the retained rollback through its capability", function()
		local fx = ready()
		fx.script("save", { false, false })
		select_advanced(fx)
		local settled
		fx.script("profile_gate", { function()
			settled = fx.switcher.settle_recovery_debts(fx.capability)
			return true
		end })
		fx.clear()
		helpers.assert_eq(select_advanced(fx)[1], true)
		helpers.assert_eq(settled, true)
		fx.expect_calls({ GATE, SET_OLD, SAVE_OLD, SET_NEW, SAVE_NEW, MENU_NEW })
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Snapshot =======
-- ===========================
-- ===========================

helpers.describe("switcher profile transaction: snapshot", function()
	helpers.it("refuses when the engine cannot name its profile", function()
		local fx = ready()
		fx.engine.get_active_profile = nil
		helpers.assert_eq(select_advanced(fx)[1], false)
		fx.expect_calls({ GATE })
		fx.expect_logs({ "ERROR Cannot snapshot the active runtime profile for rollback." })
	end)

	local UNRESOLVED = "ERROR Cannot resolve the active runtime profile for rollback."
	for _, answer in ipairs({ Fixture.NIL, "engine_old", { id = 42 }, {} }) do
		helpers.it("refuses an unreadable profile of type " .. type(answer == Fixture.NIL and nil or answer)
			.. " " .. tostring(type(answer) == "table" and answer.id), function()
			local fx = ready()
			fx.script("get_active_profile", { answer })
			helpers.assert_eq(select_advanced(fx)[1], false)
			fx.expect_calls({ GATE })
			fx.expect_logs({ UNRESOLVED })
		end)
	end

	helpers.it("refuses when the engine raises", function()
		local fx = ready()
		fx.script("get_active_profile", { Fixture.THROW })
		helpers.assert_eq(select_advanced(fx)[1], false)
		fx.expect_calls({ GATE })
		fx.expect_logs({ raised("Previous runtime profile resolution", "get_active_profile"), UNRESOLVED })
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Compensation =======
-- ===============================
-- ===============================

helpers.describe("switcher profile transaction: compensation", function()
	for _, answer in ipairs({ false, Fixture.NIL, "yes" }) do
		local label = answer == Fixture.NIL and "nil" or tostring(answer)
		helpers.it("restores the engine when its setter answers " .. label, function()
			local fx = ready()
			fx.script("set_active_profile", { answer })
			expect_refusal(select_advanced(fx), false, false, false)
			fx.expect_calls({ GATE, SET_NEW, SET_OLD })
			fx.expect_logs({ failed_at("runtime sync") })
			helpers.assert_eq(fx.switcher.scope_idle(), true)
		end)

		helpers.it("restores the engine and the preferences when the save answers " .. label, function()
			local fx = ready()
			fx.script("save", { answer })
			expect_refusal(select_advanced(fx), false, true, false)
			fx.expect_calls({ GATE, SET_NEW, SAVE_NEW, SET_OLD, SAVE_OLD })
			fx.expect_logs({ failed_at("preference save") })
			helpers.assert_eq(fx.switcher.scope_idle(), true)
		end)

		helpers.it("restores every boundary when the menu answers " .. label, function()
			local fx = ready()
			fx.script("menu", { answer })
			expect_refusal(select_advanced(fx), false, true, true)
			fx.expect_calls({ GATE, SET_NEW, SAVE_NEW, MENU_NEW, SET_OLD, SAVE_OLD, MENU_OLD })
			fx.expect_logs({ failed_at("menu refresh") })
			helpers.assert_eq(fx.switcher.scope_idle(), true)
		end)
	end
end)

helpers.describe("switcher profile transaction: retained debt", function()
	helpers.it("retains a refused engine rollback and retries only it", function()
		local fx = ready()
		fx.script("set_active_profile", { false, false })
		expect_refusal(select_advanced(fx), true, false, false)
		fx.expect_logs({ failed_at("runtime sync"), unsettled_at("runtime rollback") })
		helpers.assert_eq(fx.switcher.scope_idle(), false)
		fx.clear()
		helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
		fx.expect_calls({ SET_OLD })
		fx.expect_logs({ RETRY })
		helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
		fx.expect_calls({}, "a settled rollback is not replayed")
	end)

	helpers.it("retains a refused preference rollback with the engine it protects", function()
		local fx = ready()
		-- The preference writer puts the rejected candidate back while it refuses.
		fx.script("save", { false, function()
			fx.state.llm_active_profile = "advanced"
			return false
		end })
		expect_refusal(select_advanced(fx), true, true, false)
		fx.expect_calls({ GATE, SET_NEW, SAVE_NEW, SET_OLD, SAVE_OLD, SET_OLD })
		fx.expect_logs({ failed_at("preference save"), unsettled_at("preference rollback") })
		fx.expect_identity("old/1/old-mlx/old-ollama/stored_old")
		helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
		fx.expect_calls({ SET_OLD, SAVE_OLD })
	end)

	helpers.it("retains a refused menu rollback and reasserts the profile", function()
		local fx = ready()
		fx.script("menu", { false, function()
			fx.state.llm_active_profile = "advanced"
			return false
		end })
		expect_refusal(select_advanced(fx), true, true, true)
		fx.expect_calls({ GATE, SET_NEW, SAVE_NEW, MENU_NEW, SET_OLD, SAVE_OLD, MENU_OLD, SET_OLD })
		fx.expect_logs({ failed_at("menu refresh"), unsettled_at("menu rollback") })
		fx.expect_identity("old/1/old-mlx/old-ollama/stored_old")
		helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
		fx.expect_calls({ MENU_OLD }, "the engine already settled")
	end)

	helpers.it("retains the engine with a preference rollback refused before the menu", function()
		local fx = ready()
		fx.script("save", { Fixture.OK, false })
		fx.script("menu", { false, false })
		expect_refusal(select_advanced(fx), true, true, true)
		fx.expect_calls({
			GATE, SET_NEW, SAVE_NEW, MENU_NEW, SET_OLD, SAVE_OLD, SET_OLD, MENU_OLD, SET_OLD,
		})
		fx.expect_logs({ failed_at("menu refresh"), unsettled_at("preference rollback, menu rollback") })
		helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
		fx.expect_calls({ SET_OLD, SAVE_OLD, MENU_OLD })
	end)

	helpers.it("keeps a refused engine rollback although the preferences settled", function()
		local fx = ready()
		fx.script("save", { false })
		fx.script("set_active_profile", { Fixture.OK, false })
		expect_refusal(select_advanced(fx), true, true, false)
		fx.expect_calls({ GATE, SET_NEW, SAVE_NEW, SET_OLD, SAVE_OLD })
		fx.expect_logs({ failed_at("preference save"), unsettled_at("runtime rollback") })
		helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
		fx.expect_calls({ SET_OLD })
	end)
end)

helpers.describe("switcher profile transaction: repeated refusals", function()
	helpers.it("keeps an engine refusal that a later reassertion repaired", function()
		local fx = ready()
		fx.script("set_active_profile", { Fixture.OK, false })
		fx.script("menu", { false, false })
		expect_refusal(select_advanced(fx), true, true, true)
		fx.expect_calls({ GATE, SET_NEW, SAVE_NEW, MENU_NEW, SET_OLD, SAVE_OLD, MENU_OLD, SET_OLD })
		fx.expect_logs({ failed_at("menu refresh"), unsettled_at("runtime rollback, menu rollback") })
		helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
		fx.expect_calls({ SET_OLD, MENU_OLD })
	end)

	helpers.it("keeps a reassertion the engine refused after the menu", function()
		local fx = ready()
		fx.script("set_active_profile", { Fixture.OK, Fixture.OK, false })
		fx.script("menu", { false, false })
		select_advanced(fx)
		fx.expect_logs({ failed_at("menu refresh"), unsettled_at("menu rollback, runtime rollback") })
		fx.clear()
		helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
		fx.expect_calls({ SET_OLD, MENU_OLD })
	end)

	helpers.it("refuses a new selection until the retained rollback settles", function()
		local fx = ready()
		fx.script("save", { false, false, false })
		select_advanced(fx)
		fx.clear()
		local results = select_advanced(fx)
		helpers.assert_eq(results.n, 1, "a selection that never started has no transition status")
		helpers.assert_eq(results[1], false)
		fx.expect_calls({ GATE, SET_OLD, SAVE_OLD, SET_OLD })
		fx.expect_logs({ RETRY, unsettled_at("preference rollback") })
		helpers.assert_eq(select_advanced(fx)[1], true)
		fx.expect_calls({ GATE, SET_OLD, SAVE_OLD, SET_NEW, SAVE_NEW, MENU_NEW })
	end)
end)

helpers.describe("switcher profile transaction: reported refusals", function()
	helpers.it("names every boundary that raises", function()
		local fx = ready()
		fx.script("set_active_profile", { Fixture.THROW, Fixture.THROW })
		expect_refusal(select_advanced(fx), true, false, false)
		fx.expect_logs({
			raised("Profile-switch runtime sync", "set_active_profile"), failed_at("runtime sync"),
			raised("Profile-switch runtime rollback", "set_active_profile"), unsettled_at("runtime rollback"),
		})

		fx = ready()
		fx.script("save", { Fixture.THROW, Fixture.THROW })
		fx.script("set_active_profile", { Fixture.OK, Fixture.OK, Fixture.THROW })
		expect_refusal(select_advanced(fx), true, true, false)
		fx.expect_logs({
			raised("Profile-switch preference save", "save"), failed_at("preference save"),
			raised("Profile-switch preference rollback", "save"),
			raised("Profile-switch post-preference runtime reassertion", "set_active_profile"),
			unsettled_at("preference rollback, runtime rollback"),
		})

		fx = ready()
		fx.script("menu", { Fixture.THROW, Fixture.THROW })
		fx.script("set_active_profile", { Fixture.OK, Fixture.OK, Fixture.THROW })
		expect_refusal(select_advanced(fx), true, true, true)
		fx.expect_logs({
			raised("Profile-switch menu refresh", "menu"), failed_at("menu refresh"),
			raised("Profile-switch menu rollback", "menu"),
			raised("Profile-switch post-menu runtime reassertion", "set_active_profile"),
			unsettled_at("menu rollback, runtime rollback"),
		})
	end)

	helpers.it("refuses boundaries the driver did not provide", function()
		local fx = ready({ ctx = function(ctx) ctx.save_prefs = nil end })
		expect_refusal(select_advanced(fx), true, true, false)
		fx.expect_logs({
			"ERROR Model-switch boundary 'Profile-switch preference save' is unavailable.",
			failed_at("preference save"),
			"ERROR Model-switch boundary 'Profile-switch preference rollback' is unavailable.",
			unsettled_at("preference rollback"),
		})

		fx = ready({ ctx = function(ctx) ctx.update_menu = nil end })
		expect_refusal(select_advanced(fx), true, true, true)
		fx.expect_logs({
			"ERROR Model commit boundary 'Profile-switch menu refresh' is unavailable.",
			failed_at("menu refresh"),
			"ERROR Model commit boundary 'Profile-switch menu rollback' is unavailable.",
			unsettled_at("menu rollback"),
		})
	end)

	helpers.it("closes a boundary whose guard itself raises", function()
		local fx = ready()
		fx.guard_raises = "Profile-switch preference save"
		expect_refusal(select_advanced(fx), false, true, false)
		fx.expect_calls({ GATE, SET_NEW, SET_OLD, SAVE_OLD })
		fx.expect_logs({
			"ERROR Model-switch boundary 'Profile-switch preference save' escaped its guard: guard down",
			failed_at("preference save"),
		})
		fx.guard_raises = nil
		helpers.assert_eq(select_advanced(fx)[1], true, "the boundary must not stay open")
	end)
end)





-- ===============================
-- ===============================
-- ======= 4/ Intent Lease =======
-- ===============================
-- ===============================

helpers.describe("switcher profile transaction: intent", function()
	--- Selects a profile while a model waits, then lets the model commit.
	--- @param opts table|nil Transaction controls of the selection.
	--- @param settle function|nil Receives the intent lease.
	--- @return boolean followed True when the model still chose its own profile.
	local function model_profile_follows(opts, settle)
		local fx = Fixture.ready({ state = { llm_auto_profile_for_model = true } })
		fx.infos.new = { params = 4 }
		helpers.assert_eq(fx.switcher.switch_model("new"), true)
		local results = select_advanced(fx, opts)
		helpers.assert_eq(results[1], true)
		if settle then settle(results[2], fx) else helpers.assert_nil(results[2]) end
		helpers.assert_eq(fx.probes[1].ok(), true)
		return fx.state.llm_active_profile == "batch_advanced"
	end

	helpers.it("protects an explicit selection from the model's recommendation", function()
		helpers.assert_eq(model_profile_follows(), false)
		helpers.assert_eq(model_profile_follows({ record_intent = "yes", defer_intent = "yes" }), false)
	end)

	helpers.it("does not protect a selection that records no intent", function()
		helpers.assert_eq(model_profile_follows({ record_intent = false }), true)
	end)

	helpers.it("waits for the parent to commit or cancel a deferred intent", function()
		helpers.assert_eq(model_profile_follows({ defer_intent = true }, function() end), true)
		helpers.assert_eq(model_profile_follows({ defer_intent = true }, function(lease, fx)
			fx.clear()
			helpers.assert_eq(lease.commit(), true)
			fx.expect_logs({ "DEBUG Deferred profile intent committed by its parent transaction." })
			helpers.assert_eq(lease.commit(), false)
			helpers.assert_eq(lease.cancel(), false)
			fx.expect_logs({})
		end), false)
		helpers.assert_eq(model_profile_follows({ defer_intent = true }, function(lease, fx)
			fx.clear()
			helpers.assert_eq(lease.cancel(), true)
			fx.expect_logs({ "DEBUG Deferred profile intent cancelled by its parent transaction." })
			helpers.assert_eq(lease.cancel(), false)
			helpers.assert_eq(lease.commit(), false)
			fx.expect_logs({})
		end), true)
	end)
end)
