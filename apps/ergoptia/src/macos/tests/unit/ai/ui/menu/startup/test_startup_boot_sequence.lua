--- tests/unit/ai/ui/menu/startup/test_startup_boot_sequence.lua

--- ==============================================================================
--- MODULE: Startup Boot Sequence
--- DESCRIPTION:
--- Boots the real ai/ui/menu/startup_controller.lua over scripted ports and
--- asserts the exact order of its work: pause ownership, profile shortcuts, the
--- MLX prediction lock, the three timers, and what each refused step undoes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local START = "info ═══════════════ Starting menu_llm ═══════════════"
local DONE = "info ═══════════════ Startup completed for menu_llm ═══════════════"
local with_startup = Fixture.with_startup





-- ===============================
-- ===============================
-- ======= 1/ Construction =======
-- ===============================
-- ===============================

helpers.describe("startup controller: construction", function()
	helpers.it("creates its requirement owner, then registers one pause owner", function()
		with_startup(function(f)
			f.build()
			helpers.assert_eq(f.take_calls(), { "create_owner startup", "register llm_startup" })
			helpers.assert_eq(f.take_lines(), {})
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("needs neither owner without script control", function()
		for _, deps in ipairs({ {}, false }) do
			with_startup(function(f)
				f.ctx.deps = deps or nil
				f.build()
				helpers.assert_eq(f.take_calls(), {})
				helpers.assert_eq(f.check(), true)
				helpers.assert_eq(f.live(), { 0.5, 1, 3 })
				f.fire(1)
				f.forget()
				helpers.assert_eq(f.arguments.mlx_check[2](), true)
				helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", "timer.cancel 3", "lock.release" },
					"no owner, so no requirement task to join")
				helpers.assert_eq(f.idle(), true)
			end)
		end
	end)

	local refused = "error LLM startup refused because its pause owner is not registered."
	local no_owner = "error LLM startup has no exact requirement-task owner."
	for name, case in pairs({
		["no owner factory"] = {
			change = function(f) f.models.create_requirement_owner = nil end,
			lines = { "error Startup requirement-owner factory is unavailable.", no_owner },
		},
		["an owner that is no table"] = {
			change = function(f) f.answers.create_owner = "startup" end,
			lines = { "error Startup requirement-owner creation was refused.", no_owner },
		},
		["a raising owner factory"] = {
			change = function(f) f.answers.create_owner = Fixture.raises("sealed") end,
			lines = {
				"error Callback 'Startup requirement-owner creation' raised: sealed.",
				"error Startup requirement-owner creation was refused.",
				no_owner,
			},
		},
		["no registration port"] = {
			change = function(f) f.script_control.register_pause_owner = nil end,
			lines = { "error Script-control pause-owner registration API is unavailable for LLM startup." },
		},
		["a refused registration"] = {
			change = function(f) f.answers.register = false end,
			lines = { "error LLM-startup pause-owner registration was refused." },
		},
		["a registration that is not literally true"] = {
			change = function(f) f.answers.register = "ok" end,
			lines = { "error LLM-startup pause-owner registration was refused." },
		},
		["a raising registration"] = {
			change = function(f) f.answers.register = Fixture.raises("full") end,
			lines = {
				"error Callback 'LLM-startup pause-owner registration' raised: full.",
				"error LLM-startup pause-owner registration was refused.",
			},
		},
	}) do
		helpers.it("refuses to boot after " .. name, function()
			with_startup(function(f)
				case.change(f)
				f.build()
				helpers.assert_eq(f.take_lines(), case.lines)
				f.take_calls()
				helpers.assert_eq(f.check(), false)
				helpers.assert_eq(f.take_calls(), {})
				helpers.assert_eq(f.take_lines(), { refused })
				helpers.assert_eq(f.idle(), true)
			end)
		end)
	end

	helpers.it("builds its own lock registry over the keymap when none is given", function()
		with_startup(function(f)
			local enabled = true
			f.ctx.prediction_locks = nil
			f.ctx.keymap.get_llm_enabled = function() return enabled end
			f.ctx.keymap.set_llm_enabled = function(value)
				enabled = value
				return true
			end
			f.build()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(enabled, false, "predictions wait for the server")
			f.fire(1)
			f.arguments.mlx_check[2]()
			helpers.assert_eq(enabled, true, "the verified server gives them back")
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Boot Order =======
-- =============================
-- =============================

helpers.describe("startup controller: the boot order", function()
	helpers.it("restores the shortcuts, locks the predictions, then arms both checks", function()
		with_startup(function(f)
			f.engine.BUILTIN_PROFILES = { { id = "basic" }, "junk", { id = 3 } }
			f.state.llm_user_profiles = { false, { name = "x" } }
			f.state.llm_profile_shortcuts = { basic = { mods = { "cmd", "alt" }, key = "b" } }
			f.answers.hotkeys = function() return { basic = "hk-basic" } end
			f.build()
			f.forget()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.take_calls(), {
				"timer.after 0.5", "silence true", "apply basic b", "hotkeys", "activate hk-basic",
				"silence false", "lock.acquire", "backend_name MLX 🚀", "timer.after 1", "timer.after 3",
			})
			helpers.assert_eq(f.arguments.apply[2], { "cmd", "alt" })
			helpers.assert_eq(f.arguments.apply[4], { silent = true })
			helpers.assert_eq(f.take_lines(), {
				START,
				"debug Built-in profiles loaded: 1.",
				"debug User profiles loaded: 0.",
				"info Profile shortcuts loaded: 1 entries.",
				"debug Profile 'basic': mods=cmd+alt, key=b.",
				"debug Binding shortcut for profile 'basic' on startup.",
				"debug Activating bound hotkeys…",
				"info LLM enabled at startup, model: model-a.",
				"debug MLX mode: locking predictions during initialization.",
				"debug Checking model requirements: model-a.",
				DONE,
			})
			helpers.assert_eq(f.tags, { startup_ctrl = true })
			helpers.assert_eq(f.idle(), false)
		end)
	end)

	helpers.it("binds a shortcut of a user profile", function()
		with_startup(function(f)
			f.engine.BUILTIN_PROFILES = nil
			f.state.llm_user_profiles = { { id = "mine" }, { id = "other" } }
			f.state.llm_profile_shortcuts = { mine = { key = 5 } }
			f.build()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.arguments.apply, { "mine", nil, 5, { silent = true }, n = 4 })
			local lines = f.take_lines("debug")
			helpers.assert_eq(lines[1], "debug Built-in profiles loaded: 0.")
			helpers.assert_eq(lines[2], "debug User profiles loaded: 2.")
			helpers.assert_eq(lines[3], "debug Profile 'mine': mods=nil, key=nil.")
		end)
	end)

	helpers.it("removes the shortcut of an unknown profile or an unusable entry", function()
		for _, case in ipairs({
			{ entry = { mods = "cmd", key = "g" }, id = "ghost", text = "mods=nil, key=g" },
			{ entry = "cmd+b", id = "basic", text = "mods=nil, key=nil" },
		}) do
			with_startup(function(f)
				f.engine.BUILTIN_PROFILES = { { id = "basic" } }
				f.state.llm_profile_shortcuts = { [case.id] = case.entry }
				f.build()
				helpers.assert_eq(f.check(), true)
				helpers.assert_eq(f.arguments.apply, { case.id, nil, nil, { silent = true }, n = 4 })
				local lines = f.take_lines()
				helpers.assert_eq(lines[5], "debug Profile '" .. case.id .. "': " .. case.text .. ".")
				helpers.assert_eq(lines[6], "warn Removing invalid shortcut for profile '" .. case.id .. "'.")
			end)
		end
	end)

	helpers.it("skips a hotkey slot that holds no hotkey", function()
		with_startup(function(f)
			f.answers.hotkeys = function() return { "hk-1", false, "hk-3" } end
			f.build()
			f.check()
			local activated = {}
			for _, call in ipairs(f.take_calls()) do
				if call:match("^activate") then activated[#activated + 1] = call end
			end
			helpers.assert_eq(activated, { "activate hk-1", "activate hk-3" })
		end)
	end)

	helpers.it("still starts the model when the shortcut restoration raises", function()
		with_startup(function(f)
			f.answers.hotkeys = Fixture.raises("menu rebuild in flight")
			f.build()
			f.forget()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.take_calls(), {
				"timer.after 0.5", "silence true", "hotkeys", "silence false",
				"lock.acquire", "backend_name MLX 🚀", "timer.after 1", "timer.after 3",
			})
			helpers.assert_eq(f.take_lines("error"), {
				"error LLM shortcut/profile restoration failed at startup — continuing to model startup so the "
				.. "server still launches: menu rebuild in flight",
			})
		end)
	end)

	helpers.it("names the backend to the keymap and locks only MLX", function()
		for _, case in ipairs({
			{ backend = "ollama", calls = { "backend_name Ollama 🦙", "timer.after 1", "timer.after 3" } },
			{ backend = "api", calls = { "backend_name ", "timer.after 1", "timer.after 3" } },
		}) do
			with_startup(function(f)
				f.state.llm_backend = case.backend
				f.build()
				f.forget()
				helpers.assert_eq(f.check(), true)
				local calls = f.take_calls()
				helpers.assert_eq({ table.unpack(calls, 5) }, case.calls, case.backend)
				helpers.assert_eq(f.take_lines("debug")[4], "debug Checking model requirements: model-a.")
			end)
		end
	end)

	helpers.it("boots without a keymap that shows the backend", function()
		for _, change in ipairs({
			function(f) f.ctx.keymap = nil end,
			function(f) f.ctx.keymap = {} end,
			function(f) f.answers.backend_name = Fixture.raises("no bar") end,
		}) do
			with_startup(function(f)
				change(f)
				f.build()
				helpers.assert_eq(f.check(), true)
				helpers.assert_eq(f.live(), { 0.5, 1, 3 })
				helpers.assert_eq(f.take_lines("error"), {})
			end)
		end
	end)

	helpers.it("runs nothing more than the shortcuts without a configured model", function()
		for _, case in ipairs({ { model = nil, shown = "nil" }, { model = "", shown = "" } }) do
			with_startup(function(f)
				f.state.llm_model = case.model
				f.build()
				f.forget()
				helpers.assert_eq(f.check(), true)
				helpers.assert_eq(f.take_calls(),
					{ "timer.after 0.5", "silence true", "hotkeys", "silence false" })
				local lines = f.take_lines()
				helpers.assert_eq({ table.unpack(lines, 6) }, {
					"info LLM enabled at startup, model: " .. case.shown .. ".",
					"warn No model configured at startup.",
				})
			end)
		end
	end)

	helpers.it("stops after the shortcuts when the AI was switched off meanwhile", function()
		with_startup(function(f)
			f.answers.hotkeys = function()
				f.state.llm_enabled = false
				return {}
			end
			f.build()
			f.forget()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.live(), { 0.5 })
			local lines = f.take_lines()
			helpers.assert_eq(lines[#lines], "debug LLM disabled at startup.")
		end)
	end)

	helpers.it("runs nothing at all with the AI off", function()
		for _, enabled in ipairs({ false, "yes" }) do
			with_startup(function(f)
				f.state.llm_enabled = enabled
				f.build()
				f.forget()
				helpers.assert_eq(f.check(), true)
				helpers.assert_eq(f.take_calls(), {})
				helpers.assert_eq(f.take_lines(), {
					START,
					"info Restored AI menu state activated with the AI off: its hotkeys and probes wait for the switch-on.",
				})
				helpers.assert_eq(f.idle(), true)
			end)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Refused Boot Step =======
-- ====================================
-- ====================================

helpers.describe("startup controller: a refused boot step", function()
	helpers.it("releases the prediction lock it could not take cleanly", function()
		for _, answer in ipairs({ false, "locked", Fixture.silent }) do
			with_startup(function(f)
				f.answers["lock.acquire"] = answer
				f.build()
				f.forget()
				helpers.assert_eq(f.check(), false)
				helpers.assert_eq(f.take_calls(), {
					"timer.after 0.5", "silence true", "hotkeys", "silence false",
					"lock.acquire", "timer.cancel 0.5", "pause_requirements", "lock.release",
				})
				helpers.assert_eq(f.take_lines("error"), { "error MLX startup prediction lock could not be acquired." })
				helpers.assert_true(rawequal(f.arguments["lock.acquire"][1], f.arguments["lock.release"][1]),
					"the released lease is the acquired one")
				helpers.assert_true(rawequal(f.arguments.pause_requirements[1], f.requirement_owner))
				helpers.assert_eq(f.idle(), true)
			end)
		end
	end)

	helpers.it("keeps booting without the reattachment timer", function()
		with_startup(function(f)
			f.answers["timer.after"] = function(handle)
				if handle.delay ~= 0.5 then return handle, true end
				handle.timer = nil
				return handle, false
			end
			f.build()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.live(), { 1, 3 })
			local errors = f.take_lines("error")
			helpers.assert_eq(errors[#errors], "error Download reattachment timer could not be armed.")
		end)
	end)

	for _, delay in ipairs({ 1, 3 }) do
		helpers.it("undoes the boot when the timer of " .. delay .. " s is refused", function()
			with_startup(function(f)
				f.answers["timer.after"] = function(handle)
					if handle.delay ~= delay then return handle, true end
					handle.timer = nil
					return nil, false
				end
				f.build()
				f.forget()
				helpers.assert_eq(f.check(), false)
				helpers.assert_eq(f.live(), {}, "no timer of the undone boot survives")
				local released = 0
				for _, call in ipairs(f.take_calls()) do
					if call == "lock.release" then released = released + 1 end
				end
				helpers.assert_eq(released, 1)
				helpers.assert_eq(f.take_lines("error"), {
					"error Startup timer '" .. (delay == 1 and "primary" or "backup") .. "' could not be armed: nil.",
					"error LLM startup requirements cycle could not be armed.",
				})
				helpers.assert_eq(f.idle(), true)
				f.answers["timer.after"] = nil
				helpers.assert_eq(f.check(), true, "a later boot starts afresh")
			end)
		end)
	end

	helpers.it("refuses a new boot until the undone one is settled", function()
		with_startup(function(f)
			f.answers["lock.acquire"] = false
			f.answers["lock.release"] = false
			f.build()
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(f.idle(), false)
			local errors = f.take_lines("error")
			helpers.assert_eq(errors[2],
				"error Startup-cycle settlement remains unsettled after 'prediction lock acquisition'.")
			f.take_calls()
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(f.take_calls(), { "pause_requirements", "lock.release" })
			helpers.assert_eq(f.take_lines(),
				{ "error LLM startup refused while prior abort cleanup remains unsettled." })
			f.answers["lock.acquire"], f.answers["lock.release"] = nil, nil
			helpers.assert_eq(f.check(), true)
		end)
	end)

	helpers.it("refuses a boot entered from inside a boot", function()
		with_startup(function(f)
			local nested
			f.answers.hotkeys = function()
				nested = f.check()
				return {}
			end
			f.build()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(f.take_lines("error"), { "error Concurrent LLM startup entry was refused." })
			helpers.assert_eq(f.live(), { 0.5, 1, 3 }, "the outer boot is untouched")
			f.answers.hotkeys = nil
			helpers.assert_eq(f.check(), true, "the guard opens once the boot returned")
		end)
	end)

	helpers.it("undoes a boot that raises and gives the menu back", function()
		with_startup(function(f)
			f.answers.silence = function(value) if value then error("menu gone", 0) end end
			f.build()
			f.forget()
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(f.take_calls(), {
				"timer.after 0.5", "silence true", "silence false", "timer.cancel 0.5", "pause_requirements",
			})
			helpers.assert_eq(f.take_lines("error"), { "error LLM startup transaction raised: menu gone." })
			helpers.assert_eq(f.idle(), true)
			f.answers.silence = nil
			helpers.assert_eq(f.check(), true)
		end)
	end)

	helpers.it("reports the cleanup a raising boot could not finish", function()
		with_startup(function(f)
			f.answers.silence = Fixture.raises("menu gone")
			f.answers.pause_requirements = false
			f.answers.observe = function() return nil, false end
			f.build()
			f.forget()
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(f.take_lines("error"), {
				"error LLM startup transaction raised: menu gone.",
				"error Callback 'LLM startup silence exception rollback' raised: menu gone.",
				"error Startup requirement settlement observation was refused.",
				"error Startup-cycle settlement remains unsettled after 'startup transaction exception'.",
				"error LLM startup exception cleanup remains unsettled: false.",
			})
			helpers.assert_eq(f.idle(), false)
		end)
	end)

	helpers.it("reports a cleanup that raises itself", function()
		with_startup(function(f)
			f.answers["lock.acquire"] = Fixture.raises("lock lost")
			f.answers["lock.release"] = Fixture.raises("lease lost")
			f.build()
			f.forget()
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(f.take_lines("error"), {
				"error LLM startup transaction raised: lock lost.",
				"error LLM startup exception cleanup remains unsettled: lease lost.",
			})
		end)
	end)
end)
