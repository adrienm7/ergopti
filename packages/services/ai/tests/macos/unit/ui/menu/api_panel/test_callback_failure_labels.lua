--- tests/unit/ai/ui/menu/api_panel/test_callback_failure_labels.lua

--- ==============================================================================
--- MODULE: API Panel Callback Failure Reports
--- DESCRIPTION:
--- A menu redraw or a notice that raises is reported under a name that says
--- which operation of the panel it belonged to, for every operation and each of
--- its outcomes.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_lib = require("tests.support.ai.ui.api_panel_world")

local E = world_lib.entry
local row, add_row = world_lib.row, world_lib.add_row
local ORDER = { "openai", "jev", "acct", "dash", "openai_compat" }
local KEY = { "https://api.openai.test/v1", "k", "m-new" }

--- The names under which raising redraws and notices were reported.
--- @param scenario function Drives one operation.
--- @param options table|nil World options.
--- @return table names In order.
local function reported(scenario, options)
	local names = {}
	options = options or { entries = { E("a", "openai", "m-a"), E("b", "openai", "m-b") }, active = "a" }
	options.order = ORDER
	world_lib.run(options, function(w)
		w.ctx.update_menu = function() error("redraw", 0) end
		package.loaded["core.ui.engine.notifications"].notify = function() error("notice", 0) end
		scenario(w)
		for _, line in ipairs(w.logs) do
			local name = line.level == "error" and line.text:match("^pcall '(.-)' failed")
			if name then names[#names + 1] = name end
		end
	end)
	return names
end

--- Removes the active entry through its row.
local function remove(w)
	w.alert_choice = "first"
	row(world_lib.build(w), "🗑️ menu.llm.api_remove_entry").action()
end

--- Adds an OpenAI entry and returns the availability check.
local function staged(w)
	w.answers = KEY
	add_row(world_lib.build(w), "OpenAI").action()
	return w.checks[#w.checks]
end

--- Adds a decisions entry, which is probed before it is kept.
local function system1(w)
	w.answers = { "https://jev.test/v1", "k", "jm" }
	add_row(world_lib.build(w), "Jev").action()
end

--- A world that knows one local server, with a remote entry in use.
local function local_server()
	return { servers = { lmstudio = { id = "lmstudio", label = "LM Studio",
		base_url = "http://127.0.0.1:1234/v1", auth = "optional" } },
		server_entry_ids = { lmstudio = "local-lmstudio" }, entries = { E("cloud", "openai", "c") }, active = "cloud" }
end

local OPERATIONS = {
	{ "model change", { "update_menu(set_model)" }, function(w) w.panel.set_entry_model(w.ctx, "a", "new") end },
	{ "model change refused", { "notify(api persistence failure)", "update_menu(set_model rollback)" }, function(w) w.persist_mode = "fail"; w.panel.set_entry_model(w.ctx, "a", "new") end },
	{ "key change", { "update_menu(set_token)" }, function(w) w.panel.set_entry_token(w.ctx, "a", "new") end },
	{ "key change refused", { "notify(api persistence failure)", "update_menu(set_token rollback)" }, function(w) w.persist_mode = "fail"; w.panel.set_entry_token(w.ctx, "a", "new") end },
	{ "no model", { "update_menu(clear_active)" }, function(w) w.panel.clear_active_entry(w.ctx) end },
	{ "no model refused", { "notify(api persistence failure)", "update_menu(clear_active rollback)" }, function(w) w.persist_mode = "fail"; w.panel.clear_active_entry(w.ctx) end },
	{ "selection", { "update_menu(set_active)" }, function(w) row(world_lib.build(w), "openai/m-b").action() end },
	{ "selection refused", { "notify(api persistence failure)", "update_menu(set_active rollback)" }, function(w) w.persist_mode = "fail"; row(world_lib.build(w), "openai/m-b").action() end },
	{ "removal", { "update_menu(delete committed)" }, remove },
	{ "removal refused", { "notify(api persistence failure)", "update_menu(delete rollback)" }, function(w) w.persist_mode = "fail"; remove(w) end },
	{ "addition", { "update_menu(add committed)", "notify(api_validated)" }, function(w) staged(w).ok() end },
	{ "addition unsaved", { "notify(api persistence failure)", "update_menu(add persistence rollback)" }, function(w) w.persist_mode = "fail"; staged(w).ok() end },
	{ "addition refused", { "notify(api_unreachable)", "update_menu(validation rollback)" }, function(w) staged(w).fail(401) end },
	{ "test answered", { "notify(api_test_ok)" }, function(w)
		row(world_lib.build(w), "menu.llm.api_test_entry").action()
		w.tests[1].ok("hi", 1)
	end },
	{ "test failed", { "notify(api_test_fail)" }, function(w)
		row(world_lib.build(w), "menu.llm.api_test_entry").action()
		w.tests[1].fail("x", nil)
	end },
	{ "test raised", { "notify(api_test_fail)" }, function(w)
		w.test_raises = true
		row(world_lib.build(w), "menu.llm.api_test_entry").action()
	end },
	{ "test without a spec", { "notify(api_test_no_spec)" }, function(w)
		w.spec = nil
		row(world_lib.build(w), "menu.llm.api_test_entry").action()
	end },
	{ "reset refused", { "notify(api configuration reset refusal)" }, function(w) w.reset_result = false; w.panel.clear_active_entry(w.ctx) end },
	{ "no reset port", { "notify(api configuration unavailable)" }, function(w) w.ctx.keymap = {}; w.panel.clear_active_entry(w.ctx) end },
	{ "account value refused", { "notify(api account field refusal)" }, function(w)
		w.answers = { "res", "eu/evil" }
		add_row(world_lib.build(w), "Account").action()
	end },
	{ "keyless remote", { "notify(api authentication refusal)" }, function(w)
		w.answers = { "https://api.openai.test/v1", "", "m" }
		add_row(world_lib.build(w), "OpenAI").action()
	end },
	{ "address value refused", { "notify(api account field refusal)" }, function(w)
		w.answers = { "ws.evil.test", "k", "m" }
		add_row(world_lib.build(w), "Dash").action()
	end },
	{ "model missing", { "notify(api model refusal)" }, function(w)
		w.answers = { "http://x.test/v1", "k", "" }
		add_row(world_lib.build(w), "Compatible").action()
	end },
	{ "System 1 addition", { "update_menu(add system1 committed)", "notify(api_test_ok)" }, function(w) system1(w); w.tests[1].ok("hi", 1) end },
	{ "System 1 unsaved", { "notify(api persistence failure)", "update_menu(add system1 persistence rollback)" }, function(w) w.persist_mode = "fail"; system1(w); w.tests[1].ok("hi", 1) end },
	{ "System 1 refused", { "notify(api_test_fail)", "update_menu(add system1 rollback)" }, function(w) system1(w); w.tests[1].fail("x", nil) end },
	{ "System 1 probe raised", { "notify(api_test_fail)", "update_menu(add system1 raised)" }, function(w) w.test_raises = true; system1(w) end },
	{ "local server", { "update_menu(local server)" }, function(w) w.panel.apply_local_server(w.ctx, "lmstudio", { model = "m" }) end, local_server },
	{ "local server refused", { "notify(api persistence failure)", "update_menu(local server rollback)" }, function(w)
		w.persist_mode = "fail"
		w.panel.apply_local_server(w.ctx, "lmstudio", { model = "m" })
	end, local_server },
	{ "local server listener", { "update_menu(local server)", "apply_local_server(on_done)" }, function(w)
		w.panel.apply_local_server(w.ctx, "lmstudio", { model = "m" }, function() error("listener", 0) end)
	end, local_server },
}

helpers.describe("API panel callback failure reports", function()
	for _, case in ipairs(OPERATIONS) do
		helpers.it("names the reports of " .. case[1], function()
			helpers.assert_eq(reported(case[3], case[4] and case[4]()), case[2])
		end)
	end
end)
