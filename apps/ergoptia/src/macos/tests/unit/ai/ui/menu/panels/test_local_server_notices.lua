--- tests/unit/ai/ui/menu/panels/test_local_server_notices.lua

--- ==============================================================================
--- MODULE: Local Server Panel Prompts, Notices And Fixes
--- DESCRIPTION:
--- The address and key prompts, what a new search reports, the fixes a failed
--- request offers, and the replacement of a model a server no longer serves.
--- ==============================================================================

local helpers = require("tests.helpers")
local lib = require("tests.support.ai.ui.local_server_world")

local logged = lib.logged
local HEADER = "menu.llm.local_servers.header"

local function prompt(w) return w.panel.prompt_address(w.ctx, "lm") end

helpers.describe("Local server address prompt", function()
	helpers.it("asks with the current address and stores the normalized one", function()
		lib.run(function(w)
			w.targets.lm.base_url = "http://cur.test/v1"
			w.answers = { "  http://new.test/v1  " }
			helpers.assert_eq(prompt(w), true)
			helpers.assert_eq(w.dialogs[1], { message = HEADER,
				informative = "dialog.local_servers.address_prompt|LM|" .. lib.BASE, default = "http://cur.test/v1",
				ok = "button.ok", cancel = "button.cancel", secure = false })
			helpers.assert_eq(w.applies[1].fields, { base_url = "http://new.test/v1" })
			helpers.assert_eq(w.applies[1].admission(), true)
		end)
	end)

	helpers.it("takes an empty answer as the catalogue address", function()
		lib.run(function(w)
			w.answers = { "" }
			prompt(w)
			helpers.assert_eq(w.applies[1].fields, { base_url = lib.BASE })
		end)
	end)

	helpers.it("stops on cancel, a dialog error, a non-string answer or a changed view", function()
		for _, case in ipairs({ { false }, { { raise = true } }, { { value = 7 } } }) do
			lib.run(function(w)
				w.answers = case
				helpers.assert_eq(prompt(w), false)
				helpers.assert_eq(#w.applies, 0)
			end)
		end
		lib.run(function(w)
			w.answers = { { raise = true } }
			prompt(w)
			helpers.assert_true(logged(w, "error"):find("Local server dialog raised: ", 1, true) ~= nil)
		end)
		lib.run(function(w)
			w.answers = { "http://x.test" }
			w.on_prompt = function() w.generation = 2 end
			helpers.assert_eq(prompt(w), false)
			helpers.assert_eq(#w.applies, 0)
		end)
		lib.run(function(w)
			w.targets.lm = nil
			helpers.assert_eq(prompt(w), false)
			helpers.assert_eq(#w.dialogs, 0)
		end)
	end)

	helpers.it("announces an unusable address and offers to type it again", function()
		lib.run(function(w)
			w.rows()
			w.answers = { "bogus", "http://ok.test" }
			helpers.assert_eq(prompt(w), false)
			local notice = w.notices[1]
			helpers.assert_eq(notice.title, "LM")
			helpers.assert_eq(notice.body, "llm.local_servers.invalid_address|" .. lib.BASE)
			helpers.assert_eq(notice.kind, "error")
			helpers.assert_eq(notice.on_click(), true)
			helpers.assert_eq(w.applies[1].fields, { base_url = "http://ok.test" })
		end)
	end)

	helpers.it("gives no retry once the menu owner was replaced", function()
		lib.run(function(w)
			w.answers = { "bogus" }
			helpers.assert_eq(prompt(w), false)
			helpers.assert_eq(#w.notices, 0)
			helpers.assert_true(logged(w, "warn"):find("retry expired", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("Local server address prompt (2)", function()
	helpers.it("sweeps and reports once the address is committed", function()
		lib.run(function(w)
			w.answers = { "http://new.test" }
			prompt(w)
			w.applies[1].done(false)
			helpers.assert_eq(#w.scans, 0)
			w.applies[1].done(true)
			helpers.assert_eq(#w.scans, 1)
			w.scans[1](false)
			helpers.assert_eq(w.notices[1].body, "llm.local_servers.found_body|2")
		end)
	end)

	helpers.it("runs from the address row and the other-address list", function()
		lib.run(function(w)
			w.answers = { "http://a.test", "http://b.test" }
			w.item("menu.llm.local_servers.address").action()
			local other
			for _, r in ipairs(w.rows()) do if r.label == "menu.llm.local_servers.other_address" then other = r end end
			other.items[1].action()
			helpers.assert_eq(w.applies[1].fields.base_url, "http://a.test")
			helpers.assert_eq(w.applies[2].fields.base_url, "http://b.test")
		end)
	end)
end)

helpers.describe("Local server key prompt", function()
	helpers.it("asks a secret and stores it, then sweeps and reports", function()
		lib.run(function(w)
			w.answers = { "secret" }
			helpers.assert_eq(w.panel.prompt_key(w.ctx, "lm"), true)
			helpers.assert_eq(w.dialogs[1], { message = HEADER, informative = "dialog.local_servers.key_prompt|LM",
				default = "", ok = "button.ok", cancel = "button.cancel", secure = true })
			helpers.assert_eq(w.applies[1].fields, { token = "secret" })
			helpers.assert_eq(w.applies[1].admission(), true)
			w.applies[1].done(false)
			helpers.assert_eq(#w.scans, 0)
			w.applies[1].done(true)
			w.scans[1](false)
			helpers.assert_eq(w.notices[1].kind, "success")
		end)
	end)

	helpers.it("stops on cancel, a changed view or a missing target", function()
		lib.run(function(w)
			helpers.assert_eq(w.panel.prompt_key(w.ctx, "lm"), false)
			helpers.assert_eq(#w.applies, 0)
		end)
		lib.run(function(w)
			w.answers = { "k" }
			w.on_prompt = function() w.targets.lm.token = "changed" end
			helpers.assert_eq(w.panel.prompt_key(w.ctx, "lm"), false)
		end)
		lib.run(function(w)
			w.targets.lm = nil
			helpers.assert_eq(w.panel.prompt_key(w.ctx, "lm"), false)
			helpers.assert_eq(#w.dialogs, 0)
		end)
	end)

	helpers.it("runs from the key row of the menu", function()
		lib.run(function(w)
			w.answers = { "k9" }
			w.item("menu.llm.local_servers.api_key").action()
			helpers.assert_eq(w.applies[1].fields, { token = "k9" })
		end)
	end)
end)

helpers.describe("Local server search report", function()
	helpers.it("says found with the model count", function()
		lib.run(function(w)
			w.panel.report_sweep("lm")
			helpers.assert_eq(w.notices[1], { title = "LM", body = "llm.local_servers.found_body|2", kind = "success" })
		end)
	end)

	helpers.it("offers the key when the server wants one", function()
		lib.run(function(w)
			w.verdicts.lm.status = "needs_key"
			w.rows()
			w.panel.report_sweep("lm")
			local n = w.notices[1]
			helpers.assert_eq(n.title, "llm.local_servers.needs_key_title|LM")
			helpers.assert_eq(n.body, "llm.local_servers.needs_key_body|LM")
			helpers.assert_eq(n.kind, "warning")
			w.answers = { "kk" }
			n.on_click()
			helpers.assert_eq(w.applies[1].fields, { token = "kk" })
		end)
	end)

	helpers.it("says an unavailable probe failed", function()
		lib.run(function(w)
			w.verdicts.lm.status = "unavailable"
			w.panel.report_sweep("lm")
			helpers.assert_eq(w.notices[1], { title = "LM", body = "healthcheck.status.failed", kind = "error" })
		end)
	end)

	helpers.it("says a silent server is still down and searches again on click", function()
		for _, down in ipairs({ "down", "none" }) do
			lib.run(function(w)
				if down == "none" then w.verdicts.lm = nil else w.verdicts.lm.status = "down" end
				w.detected = {}
				w.rows()
				w.panel.report_sweep("lm")
				local n = w.notices[1]
				helpers.assert_eq(n.title, "llm.local_servers.not_running_title|LM")
				helpers.assert_eq(n.body, "llm.local_servers.still_down_body|127.0.0.1:1234")
				helpers.assert_eq(n.kind, "warning")
				helpers.assert_eq(n.on_click(), true)
				w.scans[1](false)
				helpers.assert_eq(#w.notices, 2, "the new search is reported again")
			end)
		end
	end)

	helpers.it("drops the report of a click whose view changed", function()
		lib.run(function(w)
			w.verdicts.lm.status = "down"
			w.rows()
			w.panel.report_sweep("lm")
			w.notices[1].on_click()
			w.generation = 2
			w.scans[1](false)
			helpers.assert_eq(#w.notices, 1)
		end)
	end)

	helpers.it("expires a click once the menu was rebuilt by another owner", function()
		lib.run(function(w)
			w.verdicts.lm.status = "down"
			w.rows()
			w.panel.report_sweep("lm")
			local first = w.ctx
			w.panel.rows({ state = first.state, is_paused = first.is_paused })
			helpers.assert_eq(w.notices[1].on_click(), false)
			helpers.assert_true(logged(w, "warn"):find("notification action expired", 1, true) ~= nil)
			helpers.assert_eq(#w.scans, 0)
		end)
	end)
end)

helpers.describe("Local server search report (2)", function()
	helpers.it("expires a click once the server's identity changed", function()
		lib.run(function(w)
			w.verdicts.lm.status = "needs_key"
			w.rows()
			w.panel.report_sweep("lm")
			w.targets.lm.base_url = "http://moved"
			helpers.assert_eq(w.notices[1].on_click(), false)
			helpers.assert_eq(#w.dialogs, 0)
		end)
	end)

	helpers.it("says nothing without a server or a target", function()
		lib.run(function(w)
			w.descriptors.lm = nil
			helpers.assert_eq(w.panel.report_sweep("lm"), false)
			w.descriptors.lm = { label = "LM" }
			w.targets.lm = nil
			helpers.assert_eq(w.panel.report_sweep("lm"), false)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)
end)

local function fail(w, kind, detail)
	w.rows()
	w.handler("lm", kind, detail or {})
	return w.notices[1]
end

helpers.describe("Local server failure fixes", function()
	helpers.it("offers to search when the server stopped answering", function()
		lib.run(function(w)
			local n = fail(w, "not_running")
			helpers.assert_eq(n.title, "llm.local_servers.not_running_title|LM")
			helpers.assert_eq(n.body, "llm.local_servers.not_running_body|127.0.0.1:1234")
			helpers.assert_eq(n.kind, "warning")
			helpers.assert_eq(n.on_click(), true)
			w.scans[1](false)
			helpers.assert_eq(w.notices[2].kind, "success")
		end)
		lib.run(function(w)
			local n = fail(w, "not_running")
			n.on_click()
			w.generation = 2
			w.scans[1](false)
			helpers.assert_eq(#w.notices, 1)
		end)
	end)

	helpers.it("offers the key when the server wants one", function()
		lib.run(function(w)
			local n = fail(w, "needs_key")
			helpers.assert_eq(n.title, "llm.local_servers.needs_key_title|LM")
			helpers.assert_eq(n.body, "llm.local_servers.needs_key_body|LM")
			helpers.assert_eq(n.kind, "warning")
			w.answers = { "kk" }
			n.on_click()
			helpers.assert_eq(w.applies[1].fields, { token = "kk" })
		end)
	end)

	helpers.it("names the missing model and offers to choose another", function()
		lib.run(function(w)
			local n = fail(w, "model_missing", { model = "gone" })
			helpers.assert_eq(n.title, "llm.local_servers.model_missing_title|LM|gone")
			helpers.assert_eq(n.body, "llm.local_servers.model_missing_body")
			helpers.assert_eq(n.kind, "warning")
		end)
		lib.run(function(w)
			local n = fail(w, "model_missing")
			helpers.assert_eq(n.title, "llm.local_servers.model_missing_title|LM|?")
		end)
		lib.run(function(w)
			helpers.assert_nil(fail(w, "other"))
		end)
	end)
end)

local function entry(model) return { id = "e1", provider = "lm", model = model } end

--- Raises the missing-model notice and clicks it, answering the model prompt.
local function repair(w, answer, detail, before_sweep)
	w.rows()
	w.handler("lm", "model_missing", detail or { model = "gone" })
	w.answers = { answer }
	helpers.assert_eq(w.notices[1].on_click(), true)
	if before_sweep then before_sweep(w) end
	w.scans[1](false)
end

helpers.describe("Local server missing model", function()
	helpers.it("searches, asks with the served models and replaces the entry's model", function()
		lib.run(function(w)
			w.entries.lm = entry("gone")
			repair(w, "m2")
			helpers.assert_eq(w.dialogs[1].message, "llm.local_servers.model_missing_title|LM|gone")
			helpers.assert_eq(w.dialogs[1].informative, "dialog.local_servers.model_prompt|LM|m1, m2")
			helpers.assert_eq(w.dialogs[1].default, "m1")
			helpers.assert_eq(w.applies[1].fields, { model = "m2" })
			helpers.assert_eq(w.applies[1].id, "lm")
			helpers.assert_eq(w.applies[1].ctx.paused, false)
		end)
	end)

	helpers.it("asks a question mark for an unknown model and replaces any entry model", function()
		lib.run(function(w)
			w.entries.lm = entry("whatever")
			w.verdicts.lm.models = {}
			repair(w, "typed", {})
			helpers.assert_eq(w.dialogs[1].message, "llm.local_servers.model_missing_title|LM|?")
			helpers.assert_eq(w.dialogs[1].default, "")
			helpers.assert_eq(w.applies[1].fields, { model = "typed" })
		end)
	end)

	helpers.it("leaves an entry that uses another model", function()
		lib.run(function(w)
			w.entries.lm = entry("fine")
			repair(w, "m2")
			helpers.assert_eq(#w.applies, 0)
		end)
		lib.run(function(w)
			repair(w, "m2")
			helpers.assert_eq(#w.applies, 0, "no entry, nothing to replace")
		end)
	end)

	helpers.it("replaces the missing model in both agent Systems", function()
		lib.run(function(w)
			w.panel.set_agent_context(w.agent_ctx({ llm_agent_system1 = "lm|gone", llm_agent_system2 = "lm|gone" }))
			repair(w, "m2")
			helpers.assert_eq(w.settings, {
				{ key = "llm_agent_system1", value = "lm|m2", runtime_fn = "set_llm_agent_system1", publish_setting = false },
				{ key = "llm_agent_system2", value = "lm|m2", runtime_fn = "set_llm_agent_system2", publish_setting = false },
			})
		end)
		lib.run(function(w)
			w.panel.set_agent_context(w.agent_ctx({ llm_agent_system1 = "lm|other", llm_agent_system2 = "x|gone" }))
			repair(w, "m2")
			helpers.assert_eq(w.settings, {})
		end)
		lib.run(function(w)
			w.panel.set_agent_context(w.agent_ctx({ llm_agent_system1 = "lm|gone" }))
			repair(w, "m2", {})
			helpers.assert_eq(w.settings, {}, "without a named model the Systems are left alone")
		end)
	end)

	helpers.it("expires once the agent menu was replaced", function()
		lib.run(function(w)
			w.panel.set_agent_context(w.agent_ctx({}))
			w.rows()
			w.handler("lm", "model_missing", { model = "gone" })
			w.panel.set_agent_context(w.agent_ctx({}))
			helpers.assert_eq(w.notices[1].on_click(), false)
			helpers.assert_eq(#w.scans, 0)
		end)
		lib.run(function(w)
			w.rows()
			w.handler("lm", "needs_key", {})
			w.panel.set_agent_context(w.agent_ctx({}))
			w.answers = { "k" }
			helpers.assert_eq(w.notices[1].on_click(), true, "a key fix does not depend on the agent menu")
		end)
	end)
end)

helpers.describe("Local server missing model (2)", function()
	helpers.it("keeps everything for a cancelled or empty answer", function()
		for _, answer in ipairs({ false, "   " }) do
			lib.run(function(w)
				w.entries.lm = entry("gone")
				repair(w, answer)
				helpers.assert_eq(#w.applies, 0)
			end)
		end
	end)

	helpers.it("asks nothing when the server stopped answering, and reports it", function()
		for _, status in ipairs({ "down", "none" }) do
			lib.run(function(w)
				w.entries.lm = entry("gone")
				repair(w, "m2", nil, function()
					if status == "none" then w.verdicts.lm = nil else w.verdicts.lm.status = "down" end
				end)
				helpers.assert_eq(#w.dialogs, 0)
				helpers.assert_eq(w.notices[2].title, "llm.local_servers.not_running_title|LM")
			end)
		end
	end)

	helpers.it("asks nothing when the view changed during the search", function()
		lib.run(function(w)
			repair(w, "m2", nil, function() w.generation = 2 end)
			helpers.assert_eq(#w.dialogs, 0)
			helpers.assert_eq(#w.notices, 1)
		end)
	end)

	helpers.it("drops the answer when the verdict or view changed during the prompt", function()
		local changes = {
			function(w) w.generation = 2 end,
			function(w) w.verdicts.lm = lib.verdict() end,
			function(w) w.targets.lm.token = "new" end,
		}
		for _, change in ipairs(changes) do
			lib.run(function(w)
				w.entries.lm = entry("gone")
				w.on_prompt = function() change(w) end
				repair(w, "m2")
				helpers.assert_eq(#w.dialogs, 1)
				helpers.assert_eq(#w.applies, 0)
			end)
		end
	end)

	helpers.it("runs directly through the last menu context", function()
		lib.run(function(w)
			w.entries.lm = entry("gone")
			w.rows()
			w.answers = { "m2" }
			helpers.assert_eq(w.panel.prompt_model("lm", "gone"), true)
			w.scans[1](false)
			helpers.assert_eq(w.applies[1].fields, { model = "m2" })
			w.targets.lm = nil
			helpers.assert_eq(w.panel.prompt_model("lm", "gone"), false)
		end)
		lib.run(function(w)
			helpers.assert_eq(w.panel.prompt_model("lm", "gone"), false, "no menu yet")
		end)
	end)

	helpers.it("waits for resume with the paused notice", function()
		lib.run(function(w)
			w.rows()
			w.paused = true
			helpers.assert_eq(w.panel.prompt_model("lm", "gone"), false)
			helpers.assert_eq(w.notices[1].body, "notify.paused_refused")
		end)
	end)
end)
