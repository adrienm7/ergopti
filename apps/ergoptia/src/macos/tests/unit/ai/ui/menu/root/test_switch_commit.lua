--- tests/unit/ai/ui/menu/root/test_switch_commit.lua

--- ==============================================================================
--- MODULE: AI Switch Commit
--- DESCRIPTION:
--- The AI switch settles the prediction gate, stores the preference, then arms or
--- disarms what the AI runs. A refusal gives the previous position back, and a
--- switch that cannot run says why.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

--- Raises a plain message, without a source position.
local function raising(message)
	return function() error(message, 0) end
end

-- The effects of a switch, in the order the driver sees them
local EFFECTS = { "locks.apply_preference", "save_prefs", "trigger.arm_shortcuts", "trigger.disarm_shortcuts",
	"startup.arm", "startup.disarm", "update_menu", "notify" }

--- Runs a case over a remote API menu without a model: switching it on needs no
--- probe, no runtime and no model check.
--- @param enabled boolean The stored position.
--- @param callback function Receives the world, built once.
--- @param options table|nil Further with_root options.
local function with_api(enabled, callback, options)
	options = options or {}
	options.state = { llm_enabled = enabled, llm_backend = "api", llm_model = "" }
	with_root(options, function(world)
		world.build()
		world.forget()
		callback(world)
	end)
end





-- ===============================
-- ===============================
-- ======= 1/ Switching On =======
-- ===============================
-- ===============================

helpers.describe("AI switch on", function()
	helpers.it("settles, stores, arms, then tells the user", function()
		with_api(false, function(world)
			world.answers["save_prefs"] = function()
				helpers.assert_eq(world.state.llm_enabled, true, "the stored preference is the new one")
				return true
			end
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.order(EFFECTS), { "locks.apply_preference", "save_prefs", "trigger.arm_shortcuts",
				"startup.arm", "update_menu", "notify" })
			helpers.assert_eq(world.last("locks.apply_preference"), { true, n = 1 })
			helpers.assert_eq(world.last("notify"), { "notify.llm_enabled", "notify.llm_suggestions", n = 2 })
			helpers.assert_eq(world.logged("info"),
				{ "Toggling LLM: false -> true", "AI runtime armed at the switch-on." })
			helpers.assert_true(world.has_log("debug", "Prediction preference true settlement -> true"))
			helpers.assert_eq(world.logged("error"), {})
			helpers.assert_eq(world.has_log("debug", "Invalidated LLM health status."), false)
			helpers.assert_eq(world.idle(), true, "the activation is over")
			helpers.assert_eq(world.count("probe.request"), 0)
			helpers.assert_eq(world.count("install.select"), 0)
			helpers.assert_eq(world.count("models.check_requirements"), 0)
		end)
	end)

	helpers.it("logs a refresh and a notice that raise without losing the switch", function()
		with_api(false, function(world)
			world.answers["update_menu"], world.answers["notify"] = raising("no tray"), raising("no center")
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.logged("error"), { "pcall 'update_menu' failed: no tray",
				"pcall 'notifications.notify' failed: no center" })
		end)
	end)
end)

helpers.describe("AI switch on: refused gate", function()
	helpers.it("gives the position back when the prediction gate refuses", function()
		for _, case in ipairs({ { "maybe", {} },
			{ raising("no gate"), { "pcall 'prediction preference settlement' failed: no gate" } } }) do
			with_api(false, function(world)
				world.answers["locks.apply_preference"] = function(enabled)
					if enabled == false then return true end
					if type(case[1]) == "function" then return case[1]() end
					return case[1]
				end
				helpers.assert_eq(world.toggle(), false)
				helpers.assert_eq(world.state.llm_enabled, false)
				helpers.assert_eq({ world.calls("locks.apply_preference")[1][1],
					world.calls("locks.apply_preference")[2][1] }, { true, false })
				helpers.assert_eq(world.order(EFFECTS), { "locks.apply_preference", "locks.apply_preference" })
				helpers.assert_eq(world.logged("error"), case[2])
				helpers.assert_true(world.has_log("debug", "Prediction preference true settlement -> false"))
				helpers.assert_eq(world.idle(), true, "the activation is over")
			end)
		end
	end)

	helpers.it("says when the gate cannot be given back", function()
		with_api(false, function(world)
			world.answers["locks.apply_preference"] = "maybe"
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.logged("error"),
				{ "Prediction preference rollback after runtime settlement refusal did not commit." })
			world.forget()
			world.answers["locks.apply_preference"] = raising("no gate")
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.logged("error"), { "pcall 'prediction preference settlement' failed: no gate",
				"pcall 'prediction preference rollback after runtime settlement refusal' failed: no gate",
				"Prediction preference rollback after runtime settlement refusal did not commit." })
		end)
	end)
end)

helpers.describe("AI switch on: refused preference", function()
	helpers.it("gives the position back when the preference is not stored", function()
		for _, case in ipairs({ { false, {} },
			{ raising("disk full"), { "pcall 'save_prefs during LLM preference commit' failed: disk full" } } }) do
			with_api(false, function(world)
				world.answers["save_prefs"] = case[1]
				helpers.assert_eq(world.toggle(), false)
				helpers.assert_eq(world.state.llm_enabled, false)
				helpers.assert_eq(world.order(EFFECTS),
					{ "locks.apply_preference", "save_prefs", "locks.apply_preference", "update_menu" })
				helpers.assert_eq(world.last("locks.apply_preference"), { false, n = 1 })
				local errors = { "LLM preference persistence was refused; previous state restored." }
				if case[2][1] then table.insert(errors, 1, case[2][1]) end
				helpers.assert_eq(world.logged("error"), errors)
			end)
		end
	end)

	helpers.it("claims no restoration when neither the file nor the gate commits", function()
		with_api(false, function(world)
			world.answers["save_prefs"] = false
			world.answers["locks.apply_preference"] = function(enabled) return enabled end
			world.answers["update_menu"] = raising("no tray")
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.state.llm_enabled, false)
			helpers.assert_eq(world.logged("error"),
				{ "Prediction preference rollback after persistence refusal did not commit.",
					"pcall 'update_menu after LLM preference rollback' failed: no tray" })
		end)
	end)

	helpers.it("refuses a menu without a prediction gate", function()
		with_api(false, function(world)
			world.locks.apply_preference = nil
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.state.llm_enabled, false)
			helpers.assert_eq(world.count("save_prefs"), 0)
			helpers.assert_eq(world.logged("warn"), { "Prediction preference settlement is unavailable." })
		end)
		with_api(true, function(world)
			world.locks.apply_preference = nil
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.count("notify"), 0)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Switching Off =======
-- ================================
-- ================================

helpers.describe("AI switch off", function()
	helpers.it("settles, stores, forgets the health, disarms, then tells the user", function()
		with_api(true, function(world)
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.state.llm_enabled, false)
			helpers.assert_eq(world.order(EFFECTS), { "locks.apply_preference", "save_prefs",
				"trigger.disarm_shortcuts", "startup.disarm", "update_menu", "notify" })
			helpers.assert_eq(world.last("notify"), { "notify.llm_disabled", "notify.llm_suggestions", n = 2 })
			helpers.assert_eq(world.logged("info"),
				{ "Toggling LLM: true -> false", "AI runtime disarmed at the switch-off." })
			helpers.assert_true(world.has_log("debug", "Invalidated LLM health status."))
			helpers.assert_eq(world.count("probe.cancel"), 1)
		end)
	end)

	helpers.it("works while the driver is paused", function()
		with_api(true, function(world)
			world.paused = true
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.state.llm_enabled, false)
		end)
	end)

	helpers.it("changes nothing while a probe cannot be cancelled", function()
		with_api(true, function(world)
			world.answers["probe.cancel"] = "later"
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.order(EFFECTS), {})
		end)
	end)

	helpers.it("tells nothing when the preference is not stored", function()
		with_api(true, function(world)
			world.answers["save_prefs"] = "queued"
			helpers.assert_eq(world.toggle(), false)
			helpers.assert_eq(world.state.llm_enabled, true)
			helpers.assert_eq(world.count("notify"), 0)
			helpers.assert_eq(world.count("trigger.disarm_shortcuts"), 0)
			helpers.assert_eq(world.has_log("debug", "Invalidated LLM health status."), false)
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 3/ AI Runtime =======
-- =============================
-- =============================

helpers.describe("AI switch runtime", function()
	helpers.it("keeps the switch committed when a hotkey or the startup refuses", function()
		for _, name in ipairs({ "trigger.arm_shortcuts", "startup.arm" }) do
			local label = name == "startup.arm" and "AI startup runtime" or "AI profile shortcuts"
			for _, case in ipairs({ { "partly", nil },
				{ raising("taken"), "pcall '" .. label .. " armed at the switch-on' failed: taken" } }) do
				with_api(false, function(world)
					world.answers[name] = case[1]
					helpers.assert_eq(world.toggle(), true)
					helpers.assert_eq(world.state.llm_enabled, true)
					local errors = { "AI runtime only partly armed at the switch-on." }
					if case[2] then table.insert(errors, 1, case[2]) end
					helpers.assert_eq(world.logged("error"), errors)
					helpers.assert_eq(world.logged("info"), { "Toggling LLM: false -> true" })
				end)
			end
		end
	end)

	helpers.it("names a menu without a startup owner", function()
		with_api(true, function(world)
			helpers.assert_eq(world.toggle(), true)
			helpers.assert_eq(world.logged("error"), {
				"AI startup runtime cannot be disarmed at the switch-off: no startup owner.",
				"AI runtime only partly disarmed at the switch-off." })
		end, { answers = { ["startup.new"] = function()
			return function() end, function() return true end, nil
		end } })
	end)
end)





-- ===================================
-- ===================================
-- ======= 4/ Refused Switches =======
-- ===================================
-- ===================================

--- Asserts that the drawn switch is greyed and that a retained click does nothing.
--- @param world table
--- @param reason string The logged reason.
local function assert_switch_refused(world, reason)
	helpers.assert_eq(world.toggle(), false)
	helpers.assert_eq(world.row("menu.llm.enable").disabled, true)
	helpers.assert_eq(world.logged("warn"), { "IA switch refused: " .. reason .. "." })
	helpers.assert_eq(world.order(EFFECTS), {})
end

helpers.describe("AI switch refusals", function()
	helpers.it("waits for the resume to turn the AI on", function()
		with_api(false, function(world)
			world.paused = true
			assert_switch_refused(world, "the script is paused")
		end)
	end)

	helpers.it("names a protected configuration, also on a retained click", function()
		with_api(false, function(world)
			world.build()
			local retained = world.hand_off.context.commands.llm_toggle
			world.answers["migrate.read_only_reason"] = "refused"
			assert_switch_refused(world, "the configuration is protected from writes")
			world.forget()
			helpers.assert_eq(retained(), false)
			helpers.assert_eq(world.order(EFFECTS), {})
			helpers.assert_eq(world.logged("warn"),
				{ "IA switch refused: the configuration is protected from writes." })
			helpers.assert_eq(world.count("probe.cancel"), 0)
		end)
	end)

	helpers.it("needs its requirement owner, its join and its pause owner", function()
		local cases = {
			{ answers = { ["models.create_requirement_owner"] = false } },
			{ prepare = function(world) world.models.pause_requirements = nil end },
			{ answers = { ["control.register_pause_owner"] = false } },
		}
		for _, options in ipairs(cases) do
			with_api(false, function(world)
				assert_switch_refused(world, "the activation owner is not ready")
			end, options)
		end
	end)

	helpers.it("greys a drawn switch whose file became protected", function()
		with_api(false, function(world)
			world.build()
			local ready = world.hand_off.context.state_getters.llm_toggle_ready
			helpers.assert_eq(ready(), true)
			world.answers["migrate.read_only_reason"] = "refused"
			helpers.assert_eq(ready(), false)
			world.build()
			world.answers["migrate.read_only_reason"] = nil
			helpers.assert_eq(world.hand_off.context.state_getters.llm_toggle_ready(), false)
			helpers.assert_eq(world.hand_off.category, "LLM")
		end)
	end)

	helpers.it("ticks the switch only for an AI that is on", function()
		with_api(false, function(world)
			world.build()
			local enabled = world.hand_off.context.state_getters.llm_enabled
			helpers.assert_eq(enabled(), false)
			world.state.llm_enabled = true
			helpers.assert_eq(enabled(), true)
			world.state.llm_enabled = "on"
			helpers.assert_eq(enabled(), false)
		end)
	end)

	helpers.it("keeps the AI title when the renderer cannot be loaded", function()
		with_api(true, function(world)
			package.loaded["menu.engine.manifest_menu"] = nil
			package.preload["menu.engine.manifest_menu"] = raising("no manifest")
			world.build()
			package.preload["menu.engine.manifest_menu"] = nil
			helpers.assert_eq(world.item.submenu, {})
			package.loaded["menu.engine.manifest_menu"] = {}
			helpers.assert_eq(world.build().submenu, {})
			helpers.assert_eq(#world.logged("error"), 2)
			helpers.assert_eq({ world.logged("error")[1] },
				{ "Manifest renderer unavailable — the IA submenu has no settings row." })
		end)
	end)
end)
