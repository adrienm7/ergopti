--- tests/unit/ai/ui/menu/panels/test_agent_panel_choices.lua

--- ==============================================================================
--- MODULE: AI Agent Menu Choices, Models And Listings
--- DESCRIPTION:
--- The backends a System may name, the local server rows, the model prompt's
--- refusals, the local listing that redraws the menu, and the refusals of the
--- whole build.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.ui.agent_panel_fixture")

local with_panel, base_state = fixture.with_panel, fixture.base_state
local row_starting, titles = fixture.row_starting, fixture.titles

--- Fakes the verdicts of the local servers, which the fixture loads fresh.
--- @param verdicts table Server id -> verdict; `order` is the detected list.
local function servers(order, verdicts)
	local LocalServers = require("ai.engine.local_servers.local_servers")
	LocalServers.detected = function() return order end
	LocalServers.result = function(id) return verdicts[id] end
end

local function up(...) return { status = "up", models = { ... } } end

local function system(build, icon) return row_starting(build().submenu, icon) end

local function model_row(build, icon) return row_starting(system(build, icon).menu, "Model") end

local function choose(build, icon, label) return row_starting(system(build, icon).menu, label).fn() end

helpers.describe("AI agent backends", function()
	helpers.it("lists only the answering local servers, between the local backend and the providers", function()
		with_panel(base_state(), function()
			local Panel = require("ai.ui.menu.panels.agent_panel")
			servers({ "lmstudio", "llamacpp", "jan" }, { lmstudio = up("a"), llamacpp = { status = "needs_key" },
				jan = up("b") })
			local Remote = require("ai.engine.api.remote")
			local choices = Panel.backends()
			helpers.assert_eq(choices[1], { id = "local", label = "Local (Ollama)" })
			helpers.assert_eq(choices[2], { id = "lmstudio", label = Remote.PROVIDERS.lmstudio.label .. " 🖥️" })
			helpers.assert_eq(choices[3].id, "jan")
			helpers.assert_eq(choices[4].id, Remote.PROVIDER_ORDER[1])
			helpers.assert_eq(choices[4].label, Remote.PROVIDERS[Remote.PROVIDER_ORDER[1]].label)
			local all = #choices
			local system2 = Panel.backends("system2")
			helpers.assert_true(#system2 < all, "decisions providers are left out of System 2")
			for _, choice in ipairs(system2) do helpers.assert_true(choice.id ~= "typesafe") end
		end)
	end)

	helpers.it("names a chosen local server that does not answer and keeps it ticked second", function()
		local state = base_state()
		state.llm_agent_system2 = "lmstudio|old"
		with_panel(state, function(build)
			servers({}, {})
			local Remote = require("ai.engine.api.remote")
			local label = Remote.PROVIDERS.lmstudio.label .. " 🖥️"
			local row = system(build, "🧠")
			helpers.assert_eq(row.title, "🧠 System 2 (thorough): " .. label)
			helpers.assert_eq(row.menu[1].title, "Off")
			helpers.assert_eq(row.menu[2].title, "Local (Ollama)")
			helpers.assert_eq(row.menu[3].title, label)
			helpers.assert_eq(row.menu[3].checked, true)
			helpers.assert_eq(titles(row.menu[3].menu), { "old" })
			helpers.assert_eq(row.menu[3].menu[1].checked, true)
		end)
	end)

	helpers.it("keeps an unknown chosen backend as its id", function()
		local state = base_state()
		state.llm_agent_system2 = "ghost"
		with_panel(state, function(build)
			helpers.assert_eq(system(build, "🧠").title, "🧠 System 2 (thorough): ghost")
		end)
	end)

	helpers.it("lists a server's models plus the chosen one, ticked, and stores server|model", function()
		local state = base_state()
		state.llm_agent_system2 = "lmstudio|gone"
		with_panel(state, function(build, world)
			servers({ "lmstudio" }, { lmstudio = up("m1", "m2") })
			local row = row_starting(system(build, "🧠").menu, "LM Studio")
			helpers.assert_eq(titles(row.menu), { "m1", "m2", "gone" })
			helpers.assert_eq(row.menu[3].checked, true)
			helpers.assert_eq(row.menu[1].checked, false)
			row.menu[2].fn()
			helpers.assert_eq(world.applied[1], { key = "llm_agent_system2", value = "lmstudio|m2",
				runtime_fn = "set_llm_agent_system2", publish_setting = false })
			local again = row_starting(system(build, "🧠").menu, "LM Studio")
			helpers.assert_eq(titles(again.menu), { "m1", "m2" })
			helpers.assert_eq(again.menu[2].checked, true)
		end)
	end)

	helpers.it("ticks no model of a server the System does not use and says when it serves none", function()
		with_panel(base_state(), function(build)
			servers({ "lmstudio", "jan" }, { lmstudio = up("m1"), jan = up() })
			local menu = system(build, "🧠").menu
			local lm = row_starting(menu, "LM Studio")
			helpers.assert_eq(lm.menu[1].checked, false)
			local jan = row_starting(menu, "Jan")
			helpers.assert_eq(#jan.menu, 1)
			helpers.assert_eq(jan.menu[1].title, "No model available")
			helpers.assert_eq(jan.checked, false)
		end)
	end)
end)

local function state_with(value)
	local state = base_state()
	state.llm_agent_system2 = value
	return state
end

helpers.describe("AI agent model prompt", function()
	helpers.it("asks with the backend name and current model, storing a trimmed one", function()
		with_panel(state_with("cerebras|old"), function(build, world)
			world.dialog_answer = { "OK", "  new-m  " }
			helpers.assert_eq(model_row(build, "🧠").fn(), true)
			helpers.assert_eq(world.dialogs[1], { title = "🤖 AI agent",
				message = "Model name for Cerebras (empty for the default model):", default = "old" })
			helpers.assert_eq(world.applied[1].value, "cerebras|new-m")
		end)
	end)

	helpers.it("refuses a cancel, an invalid name or a failing dialog", function()
		with_panel(state_with("cerebras"), function(build, world)
			world.dialog_answer = { "no", "x" }
			helpers.assert_eq(model_row(build, "🧠").fn(), false)
			world.dialog_answer = { "OK", "a|b" }
			helpers.assert_eq(model_row(build, "🧠").fn(), false)
			world.dialog_answer = { "OK", nil }
			helpers.assert_eq(model_row(build, "🧠").fn(), false)
			package.loaded["core.ui.engine.dialog_util"].text_prompt = function() error("dialog boom") end
			helpers.assert_eq(model_row(build, "🧠").fn(), false)
			helpers.assert_eq(#world.applied, 0)
			helpers.assert_eq(#world.verifications, 0)
		end)
	end)

	helpers.it("reports a refused write without verifying anything", function()
		with_panel(state_with("local"), function(build, world)
			world.refuse_write = true
			world.dialog_answer = { "OK", "phi" }
			helpers.assert_eq(model_row(build, "🧠").fn(), false)
			helpers.assert_eq(choose(build, "🧠", "Cerebras"), false)
			helpers.assert_eq(#world.verifications, 0)
		end)
	end)

	helpers.it("disables the model row and keeps the Off caption while the System is off", function()
		with_panel(base_state(), function(build)
			local row = model_row(build, "⚡")
			helpers.assert_eq(row.disabled, true)
			helpers.assert_eq(row.title, "Model… (Off)")
			helpers.assert_eq(system(build, "⚡").title, "⚡ System 1 (fast): Off")
		end)
	end)
end)

local function local_state()
	local state = base_state()
	state.llm_agent_system2 = "cerebras"
	return state
end

helpers.describe("AI agent local model verification", function()
	helpers.it("asks the server about a newly chosen local backend and offers the missing one", function()
		with_panel(local_state(), function(build, world)
			world.listed = { ["qwen2.5:7b"] = true }
			helpers.assert_eq(choose(build, "🧠", "Local"), true)
			helpers.assert_eq(world.verifications[1].model, "qwen2.5:7b")
			world.verifications[1].on_result(true)
			helpers.assert_eq(world.menu_updates, 0, "nothing a row shows changed")
			helpers.assert_eq(#world.alerts, 0)
			world.verifications[1].on_result(false)
			helpers.assert_eq(world.menu_updates, 1)
			helpers.assert_eq(#world.alerts, 1)
		end)
	end)

	helpers.it("logs an unknown verdict and refreshes on it", function()
		with_panel(local_state(), function(_, world)
			local warnings = {}
			local logger = helpers.make_logger_stub()
			logger.warn = function(_, fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded["ai.ui.menu.panels.agent_panel"] = nil
			local Panel = require("ai.ui.menu.panels.agent_panel")
			local state, updates = local_state(), 0
			local mgr = { apply_setting_transaction = function(o) state[o.key] = o.value; return true end }
			local function build()
				return Panel.build({ state = state, settings_mgr = mgr, update_menu = function() updates = updates + 1 end })
			end
			world.listed = { ["qwen2.5:7b"] = true }
			choose(build, "🧠", "Local")
			world.verifications[1].on_result(nil, "timeout")
			helpers.assert_eq(updates, 1)
			helpers.assert_eq(#world.alerts, 0)
			helpers.assert_eq(warnings, { "Whether local model 'qwen2.5:7b' is installed is unknown (timeout)." })
		end)
	end)

	helpers.it("verifies nothing for a remote choice and a typed local model", function()
		with_panel(local_state(), function(build, world)
			choose(build, "🧠", "Cerebras")
			helpers.assert_eq(#world.verifications, 0)
			choose(build, "🧠", "Local")
			world.dialog_answer = { "OK", "phi:3" }
			model_row(build, "🧠").fn()
			helpers.assert_eq(world.verifications[#world.verifications].model, "phi:3")
		end)
	end)
end)

local function local_state()
	local state = base_state()
	state.llm_agent_system1 = "local|a1"
	state.llm_agent_system2 = "local|a2"
	return state
end

helpers.describe("AI agent local listing", function()
	helpers.it("lists once per build of a local System and redraws only on a change", function()
		with_panel(local_state(), function(build, world)
			build()
			helpers.assert_eq(world.refreshes, 1)
			world.listed = { a1 = true }
			world.listing_done(false)
			helpers.assert_eq(world.menu_updates, 0, "a failed listing changes nothing")
			world.listing_done(true)
			helpers.assert_eq(world.menu_updates, 1)
			build()
			world.listing_done(true)
			helpers.assert_eq(world.menu_updates, 1, "the same listing shows the same rows")
			world.listed = { a1 = true, a2 = true }
			world.listing_done(true)
			helpers.assert_eq(world.menu_updates, 2, "the second System changed")
		end)
	end)

	helpers.it("asks no listing without a local System", function()
		with_panel(base_state(), function(build, world)
			build()
			helpers.assert_eq(world.refreshes, 0)
		end)
	end)

	helpers.it("survives a failing listing or redraw", function()
		with_panel(local_state(), function(build, world)
			package.loaded["ai.engine.api.ollama"].refresh_local_models = function() error("list boom") end
			helpers.assert_eq(build().label, "🤖 AI agent")
		end)
		with_panel(local_state(), function(_, world)
			local Panel = require("ai.ui.menu.panels.agent_panel")
			local state = local_state()
			local mgr = { apply_setting_transaction = function() return true end }
			helpers.assert_eq(Panel.build({ state = state, settings_mgr = mgr,
				update_menu = function() error("redraw boom") end }).label, "🤖 AI agent")
			world.listed = { a1 = true }
			world.listing_done(true)
		end)
		with_panel(local_state(), function(_, world)
			local Panel = require("ai.ui.menu.panels.agent_panel")
			Panel.build({ state = local_state(), settings_mgr = { apply_setting_transaction = function() return true end } })
			world.listed = { a1 = true }
			world.listing_done(true)
		end)
	end)

	helpers.it("shows installed, missing and unlisted local models", function()
		with_panel(local_state(), function(build, world)
			helpers.assert_eq(model_row(build, "⚡").title, "Model… (a1)")
			world.listed = { a1 = true }
			helpers.assert_eq(model_row(build, "⚡").title, "Model… (a1, installed)")
			helpers.assert_eq(model_row(build, "🧠").title, "Model… (a2, not installed)")
			helpers.assert_nil(row_starting(system(build, "⚡").menu, "⬇️ Download"))
			local download = row_starting(system(build, "🧠").menu, "⬇️ Download")
			helpers.assert_eq(download.title, "⬇️ Download a2")
			download.fn()
			helpers.assert_eq(world.installs, { "a2" })
		end)
	end)
end)

helpers.describe("AI agent excluded apps, mode and build", function()
	helpers.it("counts the excluded apps and stores the picker's new list", function()
		local state = base_state()
		state.llm_agent_disabled_apps = { "a", "b" }
		with_panel(state, function(build, world)
			local row = row_starting(build().submenu, "Apps excluded")
			helpers.assert_eq(row.title, "Apps excluded from the automatic mode (2)")
			local picker = world.pickers[1]
			helpers.assert_eq(picker.apps, state.llm_agent_disabled_apps)
			helpers.assert_eq(picker.placeholder, "Apps excluded from the automatic mode (2)")
			helpers.assert_eq(picker.on_change({ "c" }), true)
			helpers.assert_eq(world.applied[1], { key = "llm_agent_disabled_apps", value = { "c" },
				runtime_fn = "set_llm_agent_disabled_apps", publish_setting = false })
		end)
	end)

	helpers.it("treats a malformed exclusion list as empty", function()
		local state = base_state()
		state.llm_agent_disabled_apps = "x"
		with_panel(state, function(build, world)
			build()
			helpers.assert_eq(world.pickers[1].apps, {})
		end)
	end)

	helpers.it("accepts the automatic mode once System 1 is chosen", function()
		local state = base_state()
		state.llm_agent_system1 = "cerebras"
		with_panel(state, function(build, world)
			local mode = row_starting(build().submenu, "Mode")
			row_starting(mode.menu, "Automatic").fn()
			helpers.assert_eq(world.applied[1], { key = "llm_agent_mode", value = "auto",
				runtime_fn = "set_llm_agent_mode", publish_setting = false })
			helpers.assert_eq(#world.notices, 0)
		end)
	end)

	helpers.it("refreshes the Shortcuts when the menu opens", function()
		with_panel(base_state(), function(build, world)
			build()
			helpers.assert_eq(world.tool_lists, 1)
		end)
	end)

	helpers.it("requires a state and a settings manager", function()
		with_panel(base_state(), function()
			local Panel = require("ai.ui.menu.panels.agent_panel")
			local mgr = { apply_setting_transaction = function() return true end }
			for _, ctx in ipairs({ false, {}, { state = {} }, { state = {}, settings_mgr = {} },
				{ settings_mgr = mgr } }) do
				local ok, err = pcall(Panel.build, ctx or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find("a state and a settings manager are required", 1, true) ~= nil)
			end
		end)
	end)

	helpers.it("builds nothing when the manifest declares no agent menu", function()
		with_panel(base_state(), function(build)
			local Manifest = require("menu.engine.manifest_menu")
			local root = Manifest.get_root()
			local declared = root.agent_menu
			root.agent_menu = nil
			local ok, item = pcall(build)
			root.agent_menu = declared
			helpers.assert_true(ok, tostring(item))
			helpers.assert_nil(item)
		end)
	end)
end)

helpers.describe("AI agent excluded apps, mode and build (2)", function()
	helpers.it("hands the local server notices the agent's context", function()
		with_panel(base_state(), function(build)
			local received
			package.loaded["ai.ui.menu.panels.local_server_panel"] = {
				set_agent_context = function(ctx) received = ctx end }
			build()
			helpers.assert_eq(type(received.settings_mgr.apply_setting_transaction), "function")
			helpers.assert_eq(received.state.llm_agent_system2, "cerebras")
		end)
	end)
end)
