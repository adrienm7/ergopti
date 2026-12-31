--- tests/unit/ai/ui/menu/api_panel/test_add_flow.lua

--- ==============================================================================
--- MODULE: API Panel Add Flow
--- DESCRIPTION:
--- The prompts of the Add action, what each refusal says, the entry it stages,
--- and every verdict of its availability check, save and offered probe.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_lib = require("tests.support.ai.ui.api_panel_world")

local E = world_lib.entry
local row, logged, add_row = world_lib.row, world_lib.logged, world_lib.add_row

local ADD = { order = { "openai", "anth", "openai_compat", "acct", "dash", "jev" } }

--- Runs the Add action of one provider with scripted prompt answers.
local function add(w, label, answers)
	w.answers = answers
	w.clock = w.clock or 1700000000
	local rows = world_lib.build(w)
	local real = os.time
	os.time = function() return w.clock end
	local ok, result = pcall(add_row(rows, label).action)
	os.time = real
	if not ok then error(result, 0) end
	return result
end

local function run(options, scenario)
	local merged = {}
	for k, v in pairs(ADD) do merged[k] = v end
	for k, v in pairs(options) do merged[k] = v end
	world_lib.run(merged, scenario)
end

--- Runs a successful add of an OpenAI entry and returns the check receipts.
local function staged(w, answers)
	helpers.assert_eq(add(w, "OpenAI", answers or { "https://api.openai.test/v1", "k", "m-new" }), true)
	return w.checks[#w.checks]
end

local function titles(w)
	local out = {}
	for _, n in ipairs(w.notices) do out[#out + 1] = n.title end
	return out
end

helpers.describe("API add prompts", function()
	helpers.it("asks the address, the secret key and the model with their defaults and hints", function()
		run({}, function(w)
			add(w, "OpenAI", { "https://api.openai.test/v1", "k", "gpt-d" })
			helpers.assert_eq(#w.dialogs, 3)
			helpers.assert_eq(w.dialogs[1], { title = "API OpenAI — URL", hint = "menu.llm.api_prompt_url",
				default = "https://api.openai.test/v1", ok = "button.ok", cancel = "button.cancel", secret = false })
			helpers.assert_eq(w.dialogs[2], { title = "API OpenAI — Token", hint = "menu.llm.api_prompt_token",
				default = "", ok = "button.ok", cancel = "button.cancel", secret = true })
			helpers.assert_eq(w.dialogs[3], { title = "API OpenAI — Model", hint = "menu.llm.api_prompt_model",
				default = "gpt-d", ok = "button.ok", cancel = "button.cancel", secret = false })
		end)
	end)

	helpers.it("trims the address and model, keeps the key byte for byte, and stores defaults as empty", function()
		run({ entries = { E("old") }, active = "old" }, function(w)
			staged(w, { "  https://api.openai.test/v1  ", " key ", "  " })
			local new = w.entries[2]
			helpers.assert_eq(new.token, " key ")
			helpers.assert_eq(new.base_url, "")
			helpers.assert_eq(new.model, "gpt-d")
			helpers.assert_eq(new.provider, "openai")
			helpers.assert_eq(new.id, "openai-1700000000-1")
			helpers.assert_eq(w.entries[1].id, "old")
			helpers.assert_eq(w.active, new.id)
			helpers.assert_eq(w.ctx.state.llm_model, "gpt-d")
			helpers.assert_eq(w.events, { "reset", "set_entries", "set_active:openai-1700000000-1", "check" })
			helpers.assert_eq(#w.persists, 0, "nothing is saved before the check answers")
		end)
	end)

	helpers.it("keeps a custom address and accepts a prompt that answers (text, button)", function()
		run({}, function(w)
			staged(w, { { swapped = "https://proxy.test/v1" }, { swapped = "k" }, { swapped = "m-new" } })
			helpers.assert_eq(w.entries[1].base_url, "https://proxy.test/v1")
			helpers.assert_eq(w.entries[1].model, "m-new")
			helpers.assert_eq(w.entries[1].token, "k")
		end)
	end)

	helpers.it("stops at the first canceled or failing prompt, staging nothing", function()
		for index = 1, 3 do
			for _, stop in ipairs({ "cancel", "raise" }) do
				run({}, function(w)
					local answers = { "https://api.openai.test/v1", "k", "m" }
					answers[index] = stop == "raise" and { raise = true } or false
					helpers.assert_eq(add(w, "OpenAI", answers), false)
					helpers.assert_eq(#w.dialogs, index)
					helpers.assert_eq(w.entries, {})
					helpers.assert_eq(w.resets, 0)
				end)
			end
		end
	end)

	helpers.it("rechecks the pause and the backend around every prompt", function()
		for _, revoke in ipairs({ "pause_reader", "paused", "backend" }) do
			run({}, function(w)
				w.on_prompt = function(index)
					if index ~= 1 then return end
					if revoke == "paused" then w.paused = true
					elseif revoke == "pause_reader" then w.ctx.is_paused = nil
					else w.ctx.state.llm_backend = "ollama" end
				end
				helpers.assert_eq(add(w, "OpenAI", { "https://api.openai.test/v1", "k", "m" }), false)
				helpers.assert_eq(#w.dialogs, 1)
			end)
		end
		run({}, function(w)
			w.answers = {}
			local rows = world_lib.build(w)
			w.paused = true
			helpers.assert_eq(add_row(rows, "OpenAI").action(), false)
			helpers.assert_eq(#w.dialogs, 0)
		end)
	end)
end)

helpers.describe("API add prompts (2)", function()
	helpers.it("refuses a keyless entry on a remote address with a notice", function()
		run({}, function(w)
			helpers.assert_eq(add(w, "OpenAI", { "https://api.openai.test/v1", "", "m" }), false)
			helpers.assert_eq(#w.dialogs, 2)
			helpers.assert_eq(w.notices, { { title = "common.error_title", body = "healthcheck.status.failed", level = "error" } })
			helpers.assert_true(logged(w, "error"):find("requires a key", 1, true) ~= nil)
		end)
	end)

	helpers.it("accepts an explicit keyless loopback address", function()
		run({}, function(w)
			staged(w, { "http://127.0.0.1:9/v1", "", "m" })
			helpers.assert_eq(w.entries[1].token, "")
		end)
	end)

	helpers.it("requires a model when the catalogue has none", function()
		run({}, function(w)
			helpers.assert_eq(add(w, "Compatible", { "http://x.test/v1", "k", "" }), false)
			helpers.assert_eq(w.notices, { { title = "common.error_title", body = "menu.llm.api_prompt_model", level = "error" } })
			helpers.assert_true(logged(w, "error"):find("requires a model for provider 'openai_compat'", 1, true) ~= nil)
			helpers.assert_eq(w.entries, {})
		end)
		run({}, function(w)
			helpers.assert_eq(add(w, "Compatible", { "http://x.test/v1", "k", "mm" }), true)
			helpers.assert_eq(w.entries[1].model, "mm")
			helpers.assert_eq(w.entries[1].base_url, "http://x.test/v1")
		end)
	end)

	helpers.it("fills a per-account address from one value per placeholder", function()
		run({}, function(w)
			helpers.assert_eq(add(w, "Account", { "res", "eu", "k", "m" }), true)
			helpers.assert_eq(w.dialogs[1].title, "API Account — menu.llm.api_prompt_field.resource")
			helpers.assert_eq(w.dialogs[1].hint, "menu.llm.api_prompt_field.resource")
			helpers.assert_eq(w.dialogs[1].default, "")
			helpers.assert_eq(w.dialogs[2].title, "API Account — menu.llm.api_prompt_field.region")
			helpers.assert_eq(w.entries[1].base_url, "https://res.host.test/eu/v1")
			helpers.assert_true(logged(w, "info"):find("provider 'acct' (2 account field(s))", 1, true) ~= nil)
		end)
	end)

	helpers.it("refuses an account value that cannot fill the address", function()
		run({}, function(w)
			helpers.assert_eq(add(w, "Account", { "res", "eu/evil", "k", "m" }), false)
			helpers.assert_eq(#w.dialogs, 2)
			helpers.assert_eq(w.notices, { { title = "common.error_title",
				body = "menu.llm.api_prompt_field_invalid", level = "error" } })
			helpers.assert_true(logged(w, "error"):find("'region' value cannot fill it", 1, true) ~= nil)
		end)
		run({}, function(w)
			helpers.assert_eq(add(w, "Account", { false }), false)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)
end)

helpers.describe("API add prompts (3)", function()
	helpers.it("uses the optional address field, keeping the catalogue's when empty", function()
		run({}, function(w)
			add(w, "Dash", { "ws.maas.test", "k", "m" })
			helpers.assert_eq(w.dialogs[1].title, "API Dash — menu.llm.api_prompt_field.workspace_domain")
			helpers.assert_eq(w.dialogs[1].default, "")
			helpers.assert_eq(w.entries[1].base_url, "https://ws.maas.test/v1")
		end)
		run({}, function(w)
			add(w, "Dash", { "", "k", "m" })
			helpers.assert_eq(w.entries[1].base_url, "")
		end)
		run({}, function(w)
			helpers.assert_eq(add(w, "Dash", { "ws.evil.test", "k", "m" }), false)
			helpers.assert_eq(w.notices, { { title = "common.error_title",
				body = "menu.llm.api_prompt_field_invalid.workspace_domain", level = "error" } })
			helpers.assert_true(logged(w, "error"):find("'workspace_domain' value cannot fill it", 1, true) ~= nil)
		end)
		run({}, function(w)
			helpers.assert_eq(add(w, "Dash", { false }), false)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)

	helpers.it("aborts when the identity reset is refused or the runtime paused during it", function()
		run({}, function(w)
			w.reset_result = false
			helpers.assert_eq(add(w, "OpenAI", { "https://api.openai.test/v1", "k", "m" }), false)
			helpers.assert_eq(#w.checks, 0)
			helpers.assert_eq(w.entries, {})
		end)
		run({}, function(w)
			w.ctx.keymap.reset_predictions_for_configuration = function() w.paused = true; return true end
			helpers.assert_eq(add(w, "OpenAI", { "https://api.openai.test/v1", "k", "m" }), false)
			helpers.assert_eq(#w.checks, 0)
		end)
	end)

	helpers.it("appends an unused id after entries from an earlier run", function()
		run({ entries = { E("openai-1700000000-1") } }, function(w)
			staged(w)
			helpers.assert_eq(w.entries[2].id, "openai-1700000000-2")
		end)
	end)
end)

local PRIOR = { entries = { E("old", "openai", "old-m") }, active = "old" }

local function prior() return { entries = { PRIOR.entries[1] }, active = "old" } end

local function assert_rolled_back(w)
	helpers.assert_eq(#w.entries, 1)
	helpers.assert_eq(w.entries[1].id, "old")
	helpers.assert_eq(w.active, "old")
	helpers.assert_eq(w.ctx.state.llm_model, "old-model")
end

helpers.describe("API add verdicts", function()
	helpers.it("saves, warms up, redraws, announces and offers the probe once the check passes", function()
		run(prior(), function(w)
			local check = staged(w)
			helpers.assert_eq(check.model, "m-new")
			w.alert_choice = "first"
			check.ok()
			helpers.assert_eq(w.persists[1].options, nil)
			helpers.assert_eq(w.warmups, { "api_add_entry" })
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.notices[1], { title = "menu.llm.api_validated_title",
				body = "openai/m-new is validated", level = "success" })
			helpers.assert_eq(w.alerts[1], { title = "menu.llm.api_dialog_title", message = "menu.llm.api_test_entry",
				first = "button.ok", second = "button.cancel", style = "informational" })
			helpers.assert_eq(w.tests[1].entry.model, "m-new")
			helpers.assert_true(rawequal(w.tests[1].spec, w.spec))
			w.tests[1].ok(string.rep("x", 121), 42)
			helpers.assert_eq(w.notices[2], { title = "menu.llm.api_test_ok_title",
				body = "openai/m-new|42|" .. string.rep("x", 120) .. "...", level = "success" })
			w.tests[1].ok(string.rep("y", 120), 7)
			helpers.assert_eq(w.notices[3].body, "openai/m-new|7|" .. string.rep("y", 120))
			w.tests[1].fail("x", { status = 500, message = "  oops  " })
			helpers.assert_eq(w.notices[4], { title = "menu.llm.api_unreachable_title",
				body = "openai/m-new is unreachable\n[500] oops", level = "error" })
		end)
	end)

	helpers.it("skips the probe when declined and refuses one without a shared spec", function()
		run(prior(), function(w)
			staged(w).ok()
			helpers.assert_eq(#w.tests, 0)
		end)
		run(prior(), function(w)
			w.spec = nil
			w.alert_choice = "first"
			staged(w).ok()
			helpers.assert_eq(#w.tests, 0)
			helpers.assert_true(logged(w, "error"):find("spec unavailable", 1, true) ~= nil)
		end)
	end)

	helpers.it("says that an offered probe could not start, once, and keeps the save", function()
		run(prior(), function(w)
			local check = staged(w)
			w.alert_choice, w.test_raises = "first", true
			check.ok()
			helpers.assert_eq(#w.entries, 2)
			helpers.assert_eq(titles(w), { "menu.llm.api_validated_title", "menu.llm.api_unreachable_title" })
			helpers.assert_eq(w.notices[2].body, "openai/m-new is unreachable")
			helpers.assert_true(logged(w, "error"):find("API test dispatch failed", 1, true) ~= nil)
		end)
	end)

	helpers.it("keeps a durable save whose cleanup failed without announcing validation", function()
		run(prior(), function(w)
			local check = staged(w)
			w.persist_mode = "debt"
			check.ok()
			helpers.assert_eq(#w.entries, 2)
			helpers.assert_eq(w.warmups, { "api_add_entry" })
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(titles(w), {})
			helpers.assert_eq(#w.alerts, 1)
			helpers.assert_true(logged(w, "error"):find("cleanup debt: cleanup", 1, true) ~= nil)
		end)
	end)

	helpers.it("rolls back a refused save", function()
		run(prior(), function(w)
			local check = staged(w)
			w.persist_mode = "fail"
			check.ok()
			assert_rolled_back(w)
			helpers.assert_eq(w.warmups, {})
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.notices, { { title = "common.error_title", body = "dialog.bulk_toggle.save_failed",
				level = "error" } })
		end)
	end)
end)

helpers.describe("API add verdicts (2)", function()
	helpers.it("names a refused key on 401 and 403 and an unreachable endpoint otherwise", function()
		for _, case in ipairs({ { 401, "api_key_refused_", "openai/m-new refused the key" },
			{ 403, "api_key_refused_", "openai/m-new refused the key" },
			{ 500, "api_unreachable_", "openai/m-new is unreachable" },
			{ nil, "api_unreachable_", "openai/m-new is unreachable" } }) do
			run(prior(), function(w)
				staged(w).fail(true, case[1])
				assert_rolled_back(w)
				helpers.assert_eq(w.notices, { { title = "menu.llm." .. case[2] .. "title", body = case[3], level = "warning" } })
				helpers.assert_eq(w.updates, 1)
				helpers.assert_eq(logged(w, "error"), "")
			end)
		end
	end)

	helpers.it("reports a canceled check as a failed save", function()
		run(prior(), function(w)
			staged(w).cancel("superseded")
			assert_rolled_back(w)
			helpers.assert_eq(w.notices[1].body, "dialog.bulk_toggle.save_failed")
			helpers.assert_true(logged(w, "error"):find("(cancelled): superseded", 1, true) ~= nil)
		end)
	end)

	helpers.it("rolls back when the check refuses or raises", function()
		run(prior(), function(w)
			w.check_result = false
			helpers.assert_eq(add(w, "OpenAI", { "https://api.openai.test/v1", "k", "m-new" }), false)
			assert_rolled_back(w)
			helpers.assert_true(logged(w, "error"):find("(refused)", 1, true) ~= nil)
		end)
		run(prior(), function(w)
			w.check_raises = true
			helpers.assert_eq(add(w, "OpenAI", { "https://api.openai.test/v1", "k", "m-new" }), false)
			assert_rolled_back(w)
			helpers.assert_true(logged(w, "error"):find("(raised)", 1, true) ~= nil)
		end)
	end)

	helpers.it("ignores late answers once the change is settled", function()
		run(prior(), function(w)
			local check = staged(w)
			check.fail(true, 500)
			check.ok()
			check.cancel("late")
			check.fail(true, 401)
			helpers.assert_eq(#w.persists, 0)
			helpers.assert_eq(#w.notices, 1)
		end)
		run(prior(), function(w)
			local check = staged(w)
			w.persist_mode = "hold"
			check.ok()
			w.persists[1].done(true, nil, true)
			w.persists[1].done(false, "late", false)
			helpers.assert_eq(#w.entries, 2)
			helpers.assert_eq(w.warmups, { "api_add_entry" })
			helpers.assert_eq(w.updates, 1)
		end)
	end)

	helpers.it("grays the menu while the check is pending and releases it after", function()
		run(prior(), function(w)
			local check = staged(w)
			local during = world_lib.build(w)
			helpers.assert_eq(row(during, "openai/old-m").disabled, true)
			local rows_held = world_lib.build(w)
			helpers.assert_nil(add_row(rows_held, "OpenAI").action)
			check.fail(true, 500)
			helpers.assert_eq(row(world_lib.build(w), "openai/old-m").disabled, nil)
		end)
	end)
end)

helpers.describe("API add verdicts (3)", function()
	helpers.it("refuses a retained Add while another change is in flight", function()
		run(prior(), function(w)
			local rows = world_lib.build(w)
			local action = add_row(rows, "OpenAI").action
			staged(w)
			local before = #w.dialogs
			helpers.assert_eq(action(), false)
			helpers.assert_eq(#w.dialogs, before)
		end)
	end)

	helpers.it("warns without a status for a message without a status and nothing for a blank one", function()
		run(prior(), function(w)
			w.alert_choice = "first"
			staged(w).ok()
			local n = #w.notices
			w.tests[1].fail("x", { message = "plain" })
			w.tests[1].fail("x", { status = 500, message = "   " })
			w.tests[1].fail("x", nil)
			w.tests[1].fail("x", { network_report = { kind = "offline", message_key = "net.off", cause = "dns" } })
			w.tests[1].fail("x", { network_report = { kind = "offline" } })
			w.tests[1].fail("x", { network_report = { kind = "proxy", message_key = "net.proxy" } })
			local base = "openai/m-new is unreachable"
			helpers.assert_eq(w.notices[n + 1].body, base .. "\nplain")
			helpers.assert_eq(w.notices[n + 2].body, base)
			helpers.assert_eq(w.notices[n + 3].body, base)
			helpers.assert_eq(w.notices[n + 4], { title = "menu.llm.api_unreachable_title",
				body = base .. "\nnet.off", level = "info" })
			helpers.assert_eq(w.notices[n + 5].level, "error")
			helpers.assert_eq(w.notices[n + 6], { title = "menu.llm.api_unreachable_title", body = base, level = "error" })
			helpers.assert_true(logged(w, "info"):find("found no network (cause dns)", 1, true) ~= nil)
		end)
	end)

	helpers.it("keeps announcing nothing but a log when a notice raises", function()
		run(prior(), function(w)
			package.loaded["core.ui.engine.notifications"].notify = function() error("notice boom") end
			w.alert_choice = "first"
			staged(w).ok()
			helpers.assert_eq(#w.tests, 1, "the offer still follows")
			helpers.assert_true(logged(w, "error"):find("notify(api_validated)", 1, true) ~= nil)
		end)
	end)
end)
