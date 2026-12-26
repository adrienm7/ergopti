--- tests/unit/ai/ui/menu/root/test_creation_wiring.lua

--- ==============================================================================
--- MODULE: AI Menu Creation Wiring
--- DESCRIPTION:
--- What a created menu hands to its owners and to the driver: the exact ports of
--- each collaborator, the gates of a model switch, the manual profile choice,
--- the busy state a settings scope reads and the entry points other features use.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

--- Raises a plain message, without a source position.
local function raising(message)
	return function() error(message, 0) end
end

--- Asserts that a context carries exactly these values, by identity.
--- @param context table
--- @param expected table
local function assert_carries(context, expected)
	for key, value in pairs(expected) do
		helpers.assert_true(rawequal(context[key], value), "wrong port: " .. key)
	end
end





-- =====================================
-- =====================================
-- ======= 1/ Collaborator Ports =======
-- =====================================
-- =====================================

helpers.describe("AI menu creation: collaborator ports", function()
	helpers.it("shares one state, one keymap and one writer between the owners", function()
		with_root({}, function(world)
			local common = { state = world.state, keymap = world.keymap }
			local writers = { state = world.state, keymap = world.keymap, save_prefs = world.deps.save_prefs,
				update_menu = world.deps.update_menu }
			helpers.assert_true(world.last("models.new")[1] == world.deps)
			helpers.assert_true(world.last("settings.new")[1] == world.deps)
			assert_carries(world.last("locks.new")[1], common)
			assert_carries(world.last("trigger.new")[1], writers)
			assert_carries(world.last("switcher.new")[1], writers)
			assert_carries(world.last("switcher.new")[1], { models_mgr = world.models,
				script_control = world.script_control, prediction_locks = world.locks })
			assert_carries(world.last("startup.new")[1], writers)
			assert_carries(world.last("startup.new")[1], {
				models_mgr = world.models, deps = world.deps, prediction_locks = world.locks,
				guarded_check_requirements = world.switcher.guarded_check_requirements,
				apply_llm_profile_shortcut = world.trigger.apply_llm_profile_shortcut,
				activate_hotkey = world.trigger.activate_hotkey,
				disarm_shortcuts = world.trigger.disarm_shortcuts,
				mlx_deps_checker = world.mlx_deps_checker,
				runtime_installed = package.loaded["ai.ui.menu.runtime_install_offer"].is_installed,
			})
		end)
	end)

	helpers.it("keeps one profile hotkey table and one startup silence", function()
		with_root({}, function(world)
			local trigger, startup = world.last("trigger.new")[1], world.last("startup.new")[1]
			helpers.assert_eq(trigger.get_profile_hks(), {})
			trigger.set_profile_hk("basic", "handle")
			helpers.assert_eq(trigger.get_profile_hks(), { basic = "handle" })
			helpers.assert_true(startup.get_profile_hks() == trigger.get_profile_hks())
			helpers.assert_eq(startup.get_startup_silence(), false)
			startup.set_startup_silence("quiet")
			helpers.assert_eq(startup.get_startup_silence(), "quiet")
		end)
	end)

	helpers.it("keeps the driver's task table, or starts an empty one", function()
		with_root({ create = false }, function(world)
			world.create()
			helpers.assert_eq(world.deps.active_tasks, {})
			local tasks = { download = true }
			world.deps.active_tasks = tasks
			world.create()
			helpers.assert_true(world.deps.active_tasks == tasks)
		end)
	end)
end)

helpers.describe("AI menu creation: replayed settings and entry points", function()
	helpers.it("gives the driver the entry points of its owners", function()
		with_root({}, function(world)
			local handler = world.handler
			assert_carries(handler, { check_startup = world.check_startup,
				set_llm_preference_runtime = world.locks.apply_preference,
				restore_preference_runtime = world.trigger.restore_shortcuts,
				scope_profiles = world.engine.get_all_profiles })
			helpers.assert_eq(handler.scope_runtime, { "scope-runtime" })
			helpers.assert_type(handler.build_item, "function")
			helpers.assert_eq(handler.build_agent_item(), "agent-item")
			assert_carries(world.last("agent.build")[1], { state = world.state, settings_mgr = world.settings,
				update_menu = world.deps.update_menu })
		end)
	end)

	helpers.it("replays the stored generation settings into the keymap", function()
		local stored = { llm_num_predictions = 4, llm_max_words = 30, llm_min_words = 5, llm_streaming = false,
			llm_streaming_multi = true }
		with_root({ state = stored }, function(world)
			for key, value in pairs(stored) do
				helpers.assert_eq(world.calls("keymap.set_" .. key), { { value, n = 1 } })
			end
		end)
	end)

	helpers.it("replays nothing that was never stored, and survives a missing or raising setter", function()
		local keys = { "llm_num_predictions", "llm_max_words", "llm_min_words", "llm_streaming", "llm_streaming_multi" }
		with_root({ prepare = function(world)
			for _, key in ipairs(keys) do world.state[key] = nil end
		end }, function(world)
			for _, key in ipairs(keys) do helpers.assert_eq(world.count("keymap.set_" .. key), 0) end
			for _, key in ipairs(keys) do world.state[key] = 1 end
			for _, key in ipairs(keys) do world.answers["keymap.set_" .. key] = raising("no engine") end
			helpers.assert_type(world.create().build_item, "function")
			for _, key in ipairs(keys) do world.keymap["set_" .. key] = nil end
			helpers.assert_type(world.create().build_item, "function")
			world.deps.keymap = nil
			helpers.assert_type(world.create().build_item, "function")
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("asks for one activation requirement owner when the driver can pause", function()
		with_root({}, function(world)
			helpers.assert_eq(world.calls("models.create_requirement_owner"), { { "llm_activation", n = 1 } })
			helpers.assert_eq(world.last("control.register_pause_owner")[1], "llm_activation")
			world.deps.script_control = nil
			world.create()
			helpers.assert_eq(world.count("models.create_requirement_owner"), 1)
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("names a refused activation requirement owner", function()
		for _, case in ipairs({ { false, nil }, { raising("no owner"),
			"pcall 'models_mgr.create_requirement_owner(llm_activation)' failed: no owner" } }) do
			with_root({ answers = { ["models.create_requirement_owner"] = case[1] } }, function(world)
				helpers.assert_eq(world.logged("error"),
					{ case[2] or "LLM activation requirement-owner creation was refused.",
						case[2] and "LLM activation requirement-owner creation was refused." or nil })
			end)
		end
		with_root({ prepare = function(world) world.models.create_requirement_owner = nil end }, function(world)
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Model Switch Gates =======
-- =====================================
-- =====================================

helpers.describe("AI menu creation: model switch gates", function()
	helpers.it("lets a profile change through once every recovery is settled", function()
		with_root({}, function(world)
			local gate = world.last("switcher.new")[1].profile_mutation_gate
			helpers.assert_eq(gate("capability"), true, "no recovery was ever registered")
			local seen = {}
			for _, kind in ipairs({ "delete", "candidate", "edit" }) do
				local key = "settle_profile_" .. kind .. "_recovery"
				for _, refusal in ipairs({ false, "pending", function() return "settled" end, function() return false end }) do
					world.deps[key] = refusal
					helpers.assert_eq(gate("capability"), false, key)
				end
				world.deps[key] = function(...)
					seen[#seen + 1] = { kind, ... }
					return true
				end
				helpers.assert_eq(gate("capability"), true, key)
			end
			helpers.assert_eq({ seen[#seen - 2], seen[#seen - 1], seen[#seen] },
				{ { "delete" }, { "candidate", "capability" }, { "edit" } })
		end)
	end)

	helpers.it("closes the runtime gate while the driver is paused or unreadable", function()
		with_root({}, function(world)
			local gate = world.last("switcher.new")[1].runtime_gate
			helpers.assert_eq(gate(), true)
			world.paused = true
			helpers.assert_eq(gate(), false)
			world.forget()
			world.answers["control.is_paused"] = raising("no control")
			helpers.assert_eq(gate(), false)
			helpers.assert_eq(world.logged("error"),
				{ "Cannot read pause state during model switch: no control <traceback>" })
			world.script_control.is_paused = nil
			helpers.assert_eq(gate(), true)
			world.deps.script_control = nil
			helpers.assert_eq(gate(), true)
		end)
	end)

	helpers.it("reads the pause epoch, and an impossible one when it is unreadable", function()
		with_root({}, function(world)
			local epoch = world.last("switcher.new")[1].pause_epoch
			world.epoch = 6
			helpers.assert_eq(epoch(), 6)
			world.answers["control.get_pause_epoch"] = "text"
			helpers.assert_eq(epoch(), -1)
			world.answers["control.get_pause_epoch"] = raising("8")
			helpers.assert_eq(epoch(), -1)
			world.script_control.get_pause_epoch = nil
			helpers.assert_eq(epoch(), 0)
			world.deps.script_control = nil
			helpers.assert_eq(epoch(), 0)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ Manual Profile =======
-- =================================
-- =================================

helpers.describe("AI menu creation: manual profile choice", function()
	helpers.it("hands the choice and its options to the switcher", function()
		with_root({ answers = { ["switcher.set_llm_profile"] = "chosen" } }, function(world)
			local opts = { silent = true }
			helpers.assert_eq(world.deps.set_llm_profile("rewrite", opts), "chosen")
			helpers.assert_eq(world.last("switcher.set_llm_profile"), { "rewrite", opts, n = 2 })
			helpers.assert_eq(world.count("keymap.set_live_prompt"), 0, "no override was live")
		end)
	end)

	helpers.it("retires a live override first", function()
		with_root({}, function(world)
			world.live_prompt = "override"
			helpers.assert_eq(world.deps.set_llm_profile("rewrite"), true)
			helpers.assert_eq(world.live_prompt, nil)
			helpers.assert_eq(world.order({ "keymap.set_live_prompt", "switcher.set_llm_profile" }),
				{ "keymap.set_live_prompt", "switcher.set_llm_profile" })
			helpers.assert_eq(world.last("keymap.set_live_prompt"), { nil, n = 1 })
		end)
	end)

	helpers.it("refuses a profile without a name", function()
		with_root({}, function(world)
			helpers.assert_eq(world.deps.set_llm_profile(nil), false)
			helpers.assert_eq(world.deps.set_llm_profile(""), false)
			helpers.assert_eq(world.count("keymap.get_live_prompt"), 0)
			helpers.assert_eq(world.count("switcher.set_llm_profile"), 0)
		end)
	end)

	helpers.it("refuses without the owner of the live override", function()
		for _, remove in ipairs({ function(world) world.keymap.get_live_prompt = nil end,
			function(world) world.keymap.set_live_prompt = nil end, function(world) world.deps.keymap = nil end }) do
			with_root({ prepare = remove }, function(world)
				helpers.assert_eq(world.deps.set_llm_profile("rewrite"), false)
				helpers.assert_eq(world.logged("error"),
					{ "Manual profile selection refused: its live override owner is unavailable." })
				helpers.assert_eq(world.count("switcher.set_llm_profile"), 0)
			end)
		end
	end)
end)

helpers.describe("AI menu creation: retained profile override", function()
	helpers.it("refuses while the live override stays or cannot be read", function()
		local message = "Manual profile selection refused: its temporary override did not retire."
		for _, answers in ipairs({
			{ ["keymap.set_live_prompt"] = true },
			{ ["keymap.set_live_prompt"] = raising("held") },
		}) do
			with_root({ answers = answers }, function(world)
				world.live_prompt = "override"
				helpers.assert_eq(world.deps.set_llm_profile("rewrite"), false)
				helpers.assert_eq(world.logged("error"), { message })
			end)
		end
		with_root({}, function(world)
			world.live_prompt = "override"
			world.answers["keymap.set_live_prompt"] = function() world.live_prompt = nil; return "maybe" end
			helpers.assert_eq(world.deps.set_llm_profile("rewrite"), false, "only true retires an override")
			world.live_prompt = "override"
			world.answers["keymap.set_live_prompt"] = function() world.live_prompt = nil; error("late", 0) end
			helpers.assert_eq(world.deps.set_llm_profile("rewrite"), false)
			world.live_prompt = "override"
			world.answers["keymap.set_live_prompt"] = function()
				world.answers["keymap.get_live_prompt"] = function() error(nil) end
				return true
			end
			helpers.assert_eq(world.deps.set_llm_profile("rewrite"), false)
			world.forget()
			world.answers["keymap.get_live_prompt"] = function() error(nil) end
			helpers.assert_eq(world.deps.set_llm_profile("rewrite"), false)
			helpers.assert_eq(world.logged("error"), {})
			helpers.assert_eq(world.count("switcher.set_llm_profile"), 0)
		end)
	end)

	helpers.it("recommends a prompt for the live model", function()
		with_root({ answers = { ["switcher.apply_recommended_prompt_profile"] = "applied" } }, function(world)
			world.state.llm_model = "later-model"
			local opts = {}
			helpers.assert_eq(world.deps.apply_recommended_prompt_profile(opts), "applied")
			helpers.assert_eq(world.last("switcher.apply_recommended_prompt_profile"), { "later-model", opts, n = 2 })
			helpers.assert_true(world.deps.settle_llm_switcher_recovery == world.switcher.settle_recovery_debts)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 4/ Scope Runtime =======
-- ================================
-- ================================

helpers.describe("AI menu creation: settings scope", function()
	helpers.it("gives the scope its native owners", function()
		with_root({}, function(world)
			local scope = world.last("scope.new")[1]
			assert_carries(scope, { state = world.state, core = world.engine, keymap = world.keymap,
				shortcuts = world.trigger, display_model = world.switcher.get_display_model_name,
				model_power = world.switcher.get_model_power_level,
				backend_label = package.loaded["ai.ui.menu.panels.backend_panel"].runtime_label,
				reset_health = world.menu.reset_llm_health_status })
			helpers.assert_eq(scope.idle(), true)
		end)
	end)

	helpers.it("is busy while any owner is", function()
		with_root({}, function(world)
			local idle = world.last("scope.new")[1].idle
			for _, name in ipairs({ "locks.scope_idle", "probe.scope_idle", "switcher.scope_idle", "backend.scope_idle",
				"settings.scope_idle", "profiles.scope_idle", "startup.scope_idle", "engine.configuration_idle",
				"ollama.startup_idle", "ollama.provisioning_idle" }) do
				for _, answer in ipairs({ false, "idle" }) do
					world.answers[name] = answer
					helpers.assert_eq(idle(), false, name)
				end
				world.answers[name] = nil
				helpers.assert_eq(idle(), true, name)
			end
			for _, name in ipairs({ "ollama.startup_idle", "ollama.provisioning_idle" }) do
				world.answers[name] = raising("unreadable")
				helpers.assert_eq(idle(), false, name)
				world.answers[name] = nil
			end
		end)
	end)

	helpers.it("ignores the Ollama owners on another backend", function()
		with_root({ state = { llm_backend = "mlx" }, answers = { ["ollama.startup_idle"] = false } }, function(world)
			helpers.assert_eq(world.last("scope.new")[1].idle(), true)
			world.state.llm_backend = "ollama"
			helpers.assert_eq(world.last("scope.new")[1].idle(), false)
		end)
	end)

	helpers.it("is busy when an owner cannot tell", function()
		with_root({}, function(world)
			world.switcher.scope_idle = nil
			helpers.assert_eq(world.last("scope.new")[1].idle(), false)
		end)
		with_root({ answers = { ["startup.new"] = function() return function() end, nil, nil end } }, function(world)
			helpers.assert_eq(world.last("scope.new")[1].idle(), false)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 5/ Shared Entry Points =======
-- ======================================
-- ======================================

helpers.describe("AI menu creation: entry points of other features", function()
	helpers.it("downloads a local model through this menu's manager", function()
		with_root({ answers = { ["models.pull_ollama_model"] = "pulling" } }, function(world)
			local install, seen = world.last("offer.set_installer")[1], {}
			local is_current = function() return true end
			local function on_done(...) seen[#seen + 1] = { ... } end
			helpers.assert_eq(install("gemma3:4b", on_done, is_current), "pulling")
			local request = world.last("models.pull_ollama_model")
			helpers.assert_eq(request[1], "gemma3:4b")
			helpers.assert_true(request[4].is_current == is_current)
			request[3]("disk full")
			helpers.assert_eq(seen, { { false, "disk full" } })
			helpers.assert_eq(world.count("update_menu"), 0)
			request[2]()
			helpers.assert_eq(seen[2], { true })
			helpers.assert_eq(world.count("update_menu"), 1)
			world.answers["update_menu"] = raising("tray gone")
			request[2]()
			helpers.assert_eq(world.logged("error"), { "pcall 'update_menu(local model pulled)' failed: tray gone" })
		end)
	end)

	helpers.it("a pulled model needs no menu refresh to be reported", function()
		with_root({ prepare = function(world) world.deps.update_menu = nil end }, function(world)
			local seen = {}
			world.last("offer.set_installer")[1]("gemma3:4b", function(done) seen[#seen + 1] = done end)
			world.last("models.pull_ollama_model")[2]()
			helpers.assert_eq(seen, { true })
			helpers.assert_eq(world.logged("error"), {})
		end)
	end)

	helpers.it("restarts the MLX model after a repair", function()
		with_root({ state = { llm_backend = "mlx", llm_enabled = true, llm_model_mlx = "stored-mlx" },
			answers = { ["switcher.switch_model"] = "switched" } }, function(world)
			local resume, state = world.last("repair.set_resume")[1], world.state
			state.llm_model = "live-mlx"
			helpers.assert_eq(resume(), "switched")
			state.llm_model, state.llm_model_mlx = "", "stored-mlx"
			helpers.assert_eq(resume(), "switched")
			state.llm_model, state.llm_model_mlx = nil, nil
			helpers.assert_eq(resume(), "switched")
			helpers.assert_eq({ world.calls("switcher.switch_model")[1][1], world.calls("switcher.switch_model")[2][1],
				world.calls("switcher.switch_model")[3][1] }, { "live-mlx", "stored-mlx", "default-mlx" })
			world.forget()
			world.engine.DEFAULT_STATE.llm_model_mlx = nil
			helpers.assert_eq(resume(), true)
			state.llm_model, state.llm_enabled = "live-mlx", false
			helpers.assert_eq(resume(), true)
			state.llm_enabled, state.llm_backend = true, "ollama"
			helpers.assert_eq(resume(), true)
			helpers.assert_eq(world.count("switcher.switch_model"), 0)
		end)
	end)

	helpers.it("opens the model page, building the menu only when the page is unbound", function()
		with_root({}, function(world)
			local call = world.last("window.set_opener")
			helpers.assert_eq(call[1], "model_browser")
			helpers.assert_eq(call[2](), "opened")
			helpers.assert_eq(world.order({ "page.bind", "page.open" }), { "page.bind", "page.open" })
			world.answers["page.is_bound"] = true
			helpers.assert_eq(call[2](), "opened")
			helpers.assert_eq(world.count("page.bind"), 1)
			helpers.assert_eq(world.count("page.open"), 2)
		end)
	end)

	helpers.it("stores the agent mode through the menu's transaction", function()
		with_root({}, function(world)
			helpers.assert_eq(world.last("runner.set_mode_persister")[1]("auto"), "settings.apply_setting_transaction")
			helpers.assert_eq(world.last("settings.apply_setting_transaction")[1], { key = "llm_agent_mode",
				value = "auto", runtime_fn = "set_llm_agent_mode", publish_setting = false })
		end)
	end)
end)
