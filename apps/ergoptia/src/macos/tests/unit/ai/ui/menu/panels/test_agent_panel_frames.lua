--- tests/unit/ai/ui/menu/panels/test_agent_panel_frames.lua

--- ==============================================================================
--- MODULE: AI Agent Menu Refused Frames And Fences
--- DESCRIPTION:
--- A frame the manifest refuses refuses the whole menu rather than drawing it
--- short, and a later choice of the same System revokes what an earlier one asked.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.ui.agent_panel_fixture")

local with_panel, base_state, row_starting = fixture.with_panel, fixture.base_state, fixture.row_starting

--- Refuses one declared frame or array while the scenario runs.
--- @param port string "template_rows", "get_array" or "native_child_rows".
--- @param name string|nil Frame name, nil for every call.
--- @param answer any What the refused call returns.
--- @param body function Receives the build function.
--- @param state table|nil Menu state.
local function refusing(port, name, answer, body, state)
	with_panel(state or base_state(), function(build, world)
		local Manifest = require("menu.engine.manifest_menu")
		local real = Manifest[port]
		Manifest[port] = function(key, ...)
			if name == nil or key == name then return answer end
			return real(key, ...)
		end
		local ok, err = pcall(body, build, world)
		Manifest[port] = real
		if not ok then error(err, 0) end
	end)
end

local function local_both()
	local state = base_state()
	state.llm_agent_system1, state.llm_agent_system2 = "local|a1", "local|a2"
	return state
end

helpers.describe("AI agent menu refused frames", function()
	helpers.it("builds nothing when a frame of the menu is refused or short", function()
		for _, case in ipairs({
			{ "get_array", "agent_excluded_apps_frame", {} },
			{ "get_array", "agent_download_frame", { { i18n = "" } } },
			{ "get_array", "agent_system1_frame", { { i18n = 7 } } },
			{ "get_array", "agent_system2_frame", { "text" } },
			{ "get_array", "agent_panel_frame", { { i18n = "a" }, { i18n = "b" } } },
			{ "template_rows", "agent_excluded_apps_frame", { {}, {} } },
			{ "template_rows", "agent_excluded_apps_frame", { { items = 1 } } },
			{ "template_rows", "agent_system1_frame", { {} } },
			{ "template_rows", "agent_system2_frame", { { items = {} }, { items = {} } } },
			{ "template_rows", "agent_panel_frame", { { items = "x" } } },
			{ "native_child_rows", nil, nil },
		}) do
			refusing(case[1], case[2], case[3], function(build)
				helpers.assert_eq(build(), nil, case[1] .. " " .. tostring(case[2]))
			end)
		end
	end)

	helpers.it("builds nothing when the download row is refused for a missing model", function()
		for _, answer in ipairs({ {}, { { label = "x" } }, { { action = function() end }, {} } }) do
			refusing("template_rows", "agent_download_frame", answer, function(build, world)
				world.listed = {}
				helpers.assert_eq(build(), nil)
			end, local_both())
		end
	end)

	helpers.it("draws an empty System whose Off row or model rows are refused", function()
		for _, frame in ipairs({ "agent_system_model_controls" }) do
			refusing("template_rows", frame, nil, function(build)
				local row = row_starting(build().submenu, "🧠")
				helpers.assert_true(row == nil or row.menu == nil or #row.menu == 0)
			end)
		end
	end)

	helpers.it("ticks Off for an empty or unreadable setting only", function()
		for value, ticked in pairs({ [""] = true, ["a|b|"] = true, ["cerebras"] = false }) do
			local state = base_state()
			state.llm_agent_system2 = value
			with_panel(state, function(build)
				local row = row_starting(row_starting(build().submenu, "🧠").menu, "Off")
				helpers.assert_eq(row.checked == true, ticked, value)
			end)
		end
	end)

	helpers.it("names no model and keeps the row off while a System is off", function()
		with_panel(base_state(), function(build, world)
			local row = row_starting(row_starting(build().submenu, "⚡").menu, "Model")
			helpers.assert_eq(row.disabled, true)
			helpers.assert_eq(row.title, "Model… (" .. world.i18n.get("menu.agent.off") .. ")")
		end)
	end)

	helpers.it("lets a later choice of one System revoke only that System's question", function()
		for _, case in ipairs({ { "⚡", 0 }, { "🧠", 1 } }) do
			with_panel(base_state(), function(build, world)
				local function choose(icon, label)
					return row_starting(row_starting(build().submenu, icon).menu, label).fn()
				end
				choose("🧠", "Local")
				choose(case[1], "Cerebras")
				choose("🧠", "Local")
				world.verifications[1].on_result(false)
				helpers.assert_eq(#world.alerts, 0, "the first question is over")
				world.verifications[#world.verifications].on_result(false)
				helpers.assert_eq(#world.alerts, 1)
			end)
		end
	end)
end)

helpers.describe("AI agent menu refused frames, part 2", function()
	helpers.it("keeps a question of System 2 when only System 1 is chosen again", function()
		with_panel(base_state(), function(build, world)
			local function choose(icon, label)
				return row_starting(row_starting(build().submenu, icon).menu, label).fn()
			end
			choose("🧠", "Local")
			choose("⚡", "Cerebras")
			world.verifications[1].on_result(false)
			helpers.assert_eq(#world.alerts, 1)
		end)
	end)
end)

helpers.describe("AI agent menu fences, part 3", function()
	local function choose(build, icon, label)
		return row_starting(row_starting(build().submenu, icon).menu, label).fn()
	end

	helpers.it("revokes a System 1 question on a later System 1 choice", function()
		with_panel(base_state(), function(build, world)
			choose(build, "⚡", "Local")
			choose(build, "⚡", "Cerebras")
			choose(build, "⚡", "Local")
			world.verifications[1].on_result(false)
			helpers.assert_eq(#world.alerts, 0)
		end)
	end)

	helpers.it("asks the server nothing once the status read chose again", function()
		with_panel(base_state(), function(build, world)
			local Ollama = package.loaded["ai.engine.api.ollama"]
			local reading = false
			Ollama.local_model_installed = function()
				if reading then return nil end
				reading = true
				choose(build, "🧠", "Cerebras")
				reading = false
				return nil
			end
			local row = row_starting(row_starting(build().submenu, "🧠").menu, "Local")
			row.fn()
			helpers.assert_eq(#world.verifications, 0)
		end)
	end)

	helpers.it("ticks Off for a System never stored", function()
		local state = base_state()
		state.llm_agent_system2 = nil
		with_panel(state, function(build)
			local row = row_starting(row_starting(build().submenu, "🧠").menu, "Off")
			helpers.assert_eq(row.checked, true)
		end)
	end)

	helpers.it("lists a chosen server that answers exactly once", function()
		local state = base_state()
		state.llm_agent_system2 = "lmstudio|m1"
		with_panel(state, function(build)
			local Servers = require("ai.engine.local_servers.local_servers")
			Servers.detected = function() return { "lmstudio" } end
			Servers.result = function() return { status = "up", models = { "m1" } } end
			local count = 0
			for _, row in ipairs(row_starting(build().submenu, "🧠").menu) do
				if tostring(row.title):sub(1, 9) == "LM Studio" then count = count + 1 end
			end
			helpers.assert_eq(count, 1)
		end)
	end)

	helpers.it("keeps the menu when a System's Off row is refused", function()
		refusing("template_rows", "agent_system_controls", nil, function(build)
			local item = build()
			helpers.assert_true(item ~= nil and item.submenu ~= nil)
		end)
	end)

	helpers.it("builds nothing when a System's rows raise", function()
		with_panel(base_state(), function(build)
			require("ai.engine.api.remote").is_local_server = function() error("boom", 0) end
			helpers.assert_eq(build(), nil)
		end)
	end)

	helpers.it("hands out the submenu alone, without the frame's own items", function()
		with_panel(base_state(), function(build)
			local item = build()
			helpers.assert_eq(item.items, nil)
			helpers.assert_true(type(item.submenu) == "table")
		end)
	end)
end)

helpers.describe("AI agent menu refused frames, part 2", function()
	helpers.it("builds nothing from a doubled frame or one without its rows", function()
		local act = function() end
		for _, name in ipairs({ "agent_system1_frame", "agent_system2_frame", "agent_excluded_apps_frame",
			"agent_panel_frame" }) do
			for _, answer in ipairs({ { { items = {}, label = "" }, { items = {} } }, { { items = 1, label = "" } } }) do
				refusing("template_rows", name, answer, function(build)
					helpers.assert_eq(build(), nil, name)
				end)
			end
		end
		for _, answer in ipairs({ { { action = act, label = "" }, { action = act } }, { { action = 1, label = "" } } }) do
			refusing("template_rows", "agent_download_frame", answer, function(build, world)
				world.listed = {}
				helpers.assert_eq(build(), nil)
			end, local_both())
		end
	end)

	helpers.it("keeps the menu, with an empty System, when the Off row is refused", function()
		refusing("check_row", "agent_system_controls", nil, function(build)
			local item = build()
			helpers.assert_true(item ~= nil and item.submenu ~= nil)
		end)
	end)
end)
