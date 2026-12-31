--- tests/unit/ai/ui/menu/api_panel/test_active_actions.lua

--- ==============================================================================
--- MODULE: API Panel Test, Remove And System 1 Actions
--- DESCRIPTION:
--- The Test and Remove rows of the active entry, those of System 1-only
--- entries, and the add flow of a decisions provider.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_lib = require("tests.support.ai.ui.api_panel_world")

local E = world_lib.entry
local row, logged, add_row = world_lib.row, world_lib.logged, world_lib.add_row
local TEST, REMOVE = "menu.llm.api_test_entry", "🗑️ menu.llm.api_remove_entry"

local function two()
	return { entries = { E("a", "openai", "m-a"), E("b", "anth", "m-b") }, active = "a" }
end

helpers.describe("API active entry Test", function()
	helpers.it("probes a copy of the active entry with the shared spec and shows the verdict", function()
		world_lib.run(two(), function(w)
			local rows = world_lib.build(w)
			local test = row(rows, TEST)
			helpers.assert_eq(test.label, TEST)
			helpers.assert_eq(test.disabled, nil)
			helpers.assert_eq(test.action(), true)
			local sent = w.tests[1]
			helpers.assert_eq(sent.entry, { id = "a", provider = "openai", model = "m-a", token = "key-a", base_url = "" })
			helpers.assert_true(not rawequal(sent.entry, w.entries[1]))
			helpers.assert_true(rawequal(sent.spec, w.spec))
			helpers.assert_true(logged(w, "info"):find("API test dispatched for 'openai/m-a' (model m-a)", 1, true) ~= nil)
			sent.ok("hi", 5)
			helpers.assert_eq(w.notices[1], { title = "menu.llm.api_test_ok_title", body = "openai/m-a|5|hi",
				level = "success" })
			sent.fail("x", { status = 0, message = "m" })
			helpers.assert_eq(w.notices[2].body, "openai/m-a is unreachable\nm")
		end)
	end)

	helpers.it("discards verdicts of an entry no longer active or gone", function()
		world_lib.run(two(), function(w)
			row(world_lib.build(w), TEST).action()
			w.active = "b"
			w.tests[1].ok("hi", 5)
			w.tests[1].fail("x", nil)
			helpers.assert_eq(#w.notices, 0)
			w.active = "a"
			w.entries = { w.entries[2] }
			w.tests[1].ok("hi", 5)
			helpers.assert_eq(#w.notices, 0)
		end)
	end)

	helpers.it("refuses without the shared spec, saying why", function()
		world_lib.run(two(), function(w)
			w.spec = nil
			helpers.assert_eq(row(world_lib.build(w), TEST).action(), false)
			helpers.assert_eq(#w.tests, 0)
			helpers.assert_eq(w.notices, { { title = TEST, body = "menu.llm.api_providers_unavailable", level = "error" } })
		end)
		world_lib.run(two(), function(w)
			package.loaded["ai.engine"].api_remote.get_test_request_spec = nil
			helpers.assert_eq(row(world_lib.build(w), TEST).action(), false)
			helpers.assert_eq(#w.notices, 1)
		end)
	end)

	helpers.it("waits for resume through the real pause reader", function()
		for _, fault in ipairs({ "none", "paused", "raises", "untyped" }) do
			world_lib.run(two(), function(w)
				local action = row(world_lib.build(w), TEST).action
				if fault == "none" then w.ctx.runtime_is_paused = nil
				elseif fault == "paused" then w.ctx.runtime_is_paused = function() return true end
				elseif fault == "raises" then w.ctx.runtime_is_paused = function() error("x") end
				else w.ctx.runtime_is_paused = function() return nil end end
				helpers.assert_eq(action(), false)
				helpers.assert_eq(#w.tests, 0)
			end)
		end
	end)

	helpers.it("reports a probe that is not sent or raises", function()
		for _, fault in ipairs({ "refused", "raised" }) do
			world_lib.run(two(), function(w)
				if fault == "refused" then w.test_dispatched = false else w.test_raises = true end
				helpers.assert_eq(row(world_lib.build(w), TEST).action(), false)
				helpers.assert_true(logged(w, "error"):find("API test dispatch failed", 1, true) ~= nil)
				-- A refused probe answers its own failure callback; a raised one never does.
				helpers.assert_eq(w.notices, fault == "raised" and { { title = "menu.llm.api_unreachable_title",
					body = "openai/m-a" .. " is unreachable", level = "error" } } or {})
			end)
		end
	end)
end)

helpers.describe("API active entry Test (2)", function()
	helpers.it("grays Test and Remove without an active entry or while busy or unpaused-unknown", function()
		world_lib.run({ entries = { E("a") } }, function(w)
			local rows = world_lib.build(w)
			helpers.assert_eq(row(rows, TEST).disabled, true)
			helpers.assert_nil(row(rows, TEST).action)
			helpers.assert_eq(row(rows, REMOVE).label, REMOVE)
			helpers.assert_eq(row(rows, REMOVE).disabled, true)
		end)
		world_lib.run(two(), function(w)
			w.paused = true
			local rows = world_lib.build(w)
			helpers.assert_eq(row(rows, TEST).disabled, true)
			helpers.assert_nil(row(rows, REMOVE).action)
		end)
		world_lib.run(two(), function(w)
			w.persist_mode = "hold"
			w.panel.clear_active_entry(w.ctx)
			w.active = "a"
			local rows = world_lib.build(w)
			helpers.assert_eq(row(rows, TEST).disabled, true)
			helpers.assert_eq(row(rows, REMOVE).disabled, true)
		end)
	end)

	helpers.it("lists Test then Remove after the separated entry and Add rows", function()
		world_lib.run(two(), function(w)
			local rows = world_lib.build(w)
			local order = {}
			for _, r in ipairs(rows) do order[#order + 1] = r.separator and "-" or r.label end
			helpers.assert_eq(order, { "openai/m-a", "anth/m-b", "➕ menu.llm.api_add_entry", "-", "-", TEST,
				REMOVE .. " (openai/m-a)" })
		end)
	end)
end)

local function remove(w) return row(world_lib.build(w), REMOVE).action() end

helpers.describe("API active entry Remove", function()
	helpers.it("asks to confirm, removes, activates the next entry and deletes its key", function()
		world_lib.run(two(), function(w)
			w.alert_choice = "first"
			helpers.assert_eq(remove(w), true)
			helpers.assert_eq(w.alerts[1], { title = "Remove openai/m-a?", message = "menu.llm.api_remove_confirm_body",
				first = "button.delete", second = "button.cancel", style = "critical" })
			helpers.assert_eq(#w.entries, 1)
			helpers.assert_eq(w.active, "b")
			helpers.assert_eq(w.ctx.state.llm_model, "m-b")
			helpers.assert_eq(w.persists[1].options, { delete_entry_ids = { "a" } })
			helpers.assert_eq(w.warmups, { "api_delete_entry" })
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(logged(w, "error"), "")
		end)
	end)

	helpers.it("empties the model and skips the warmup when nothing remains", function()
		world_lib.run({ entries = { E("a") }, active = "a" }, function(w)
			w.alert_choice = "first"
			remove(w)
			helpers.assert_eq(w.active, "")
			helpers.assert_eq(w.ctx.state.llm_model, "")
			helpers.assert_eq(w.warmups, {})
			helpers.assert_eq(w.updates, 1)
		end)
	end)

	helpers.it("does nothing when canceled", function()
		world_lib.run(two(), function(w)
			helpers.assert_nil(remove(w))
			helpers.assert_eq(#w.entries, 2)
			helpers.assert_eq(w.resets, 0)
		end)
	end)

	helpers.it("rechecks the active entry after the confirmation", function()
		for _, change in ipairs({ "active", "paused" }) do
			world_lib.run(two(), function(w)
				local action = row(world_lib.build(w), REMOVE).action
				package.loaded["core.ui.engine.dialog_util"].block_alert = function(_, _, first)
					if change == "active" then w.active = "b" else w.paused = true end
					return first
				end
				helpers.assert_eq(action(), false)
				helpers.assert_eq(#w.entries, 2)
				helpers.assert_eq(#w.persists, 0)
			end)
		end
	end)

	helpers.it("removes nothing when the identity cannot be reset", function()
		world_lib.run(two(), function(w)
			w.alert_choice = "first"
			w.reset_result = false
			helpers.assert_eq(remove(w), false)
			helpers.assert_eq(#w.entries, 2)
		end)
	end)

	helpers.it("keeps a durable removal whose cleanup failed", function()
		world_lib.run(two(), function(w)
			w.alert_choice, w.persist_mode = "first", "debt"
			remove(w)
			helpers.assert_eq(#w.entries, 1)
			helpers.assert_eq(w.warmups, { "api_delete_entry" })
			helpers.assert_true(logged(w, "error"):find("Keychain cleanup remains pending: cleanup", 1, true) ~= nil)
			helpers.assert_eq(w.updates, 1)
		end)
	end)
end)

helpers.describe("API active entry Remove (2)", function()
	helpers.it("restores entries, selection and model on a refused removal", function()
		world_lib.run(two(), function(w)
			w.alert_choice, w.persist_mode = "first", "fail"
			remove(w)
			helpers.assert_eq(#w.entries, 2)
			helpers.assert_eq(w.active, "a")
			helpers.assert_eq(w.ctx.state.llm_model, "old-model")
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.notices[1].level, "error")
		end)
	end)

	helpers.it("refuses while a change is in flight, without asking", function()
		world_lib.run(two(), function(w)
			w.alert_choice = "first"
			w.persist_mode = "hold"
			local action = row(world_lib.build(w), REMOVE).action
			w.panel.clear_active_entry(w.ctx)
			helpers.assert_eq(action(), false)
			helpers.assert_eq(#w.alerts, 0)
		end)
	end)

	helpers.it("ignores a late answer of a settled removal", function()
		world_lib.run(two(), function(w)
			w.alert_choice, w.persist_mode = "first", "hold"
			remove(w)
			w.persists[1].done(true, nil, true)
			w.persists[1].done(false, "late", false)
			helpers.assert_eq(#w.entries, 1)
			helpers.assert_eq(w.updates, 1)
		end)
	end)
end)

local function jevs()
	return { entries = { E("a", "openai", "m-a"), E("j", "jev", "jm") }, active = "a" }
end

local J = "jev/jm"

local function remove(w) return row(world_lib.build(w), REMOVE .. " (" .. J).action() end

helpers.describe("API System 1-only entry rows", function()
	helpers.it("appends its own Test and Remove after a separator, never a picker row", function()
		world_lib.run(jevs(), function(w)
			local rows = world_lib.build(w)
			helpers.assert_nil(row(rows, J))
			helpers.assert_eq(rows[#rows - 2].separator, true)
			helpers.assert_eq(rows[#rows - 1].label, TEST .. " (" .. J .. ")")
			helpers.assert_eq(rows[#rows].label, REMOVE .. " (" .. J .. ")")
			helpers.assert_nil(rows[#rows].disabled)
		end)
		world_lib.run(two(), function(w)
			local rows = world_lib.build(w)
			helpers.assert_eq(rows[#rows].label, REMOVE .. " (openai/m-a)")
		end)
	end)

	helpers.it("grays them while paused", function()
		world_lib.run(jevs(), function(w)
			w.ctx.paused = true
			local rows = world_lib.build(w)
			local test = row(rows, TEST .. " (")
			helpers.assert_eq(test.disabled, true)
			helpers.assert_nil(test.action)
			helpers.assert_nil(row(rows, REMOVE .. " (" .. J).action)
		end)
	end)

	helpers.it("probes the entry itself and announces both verdicts", function()
		world_lib.run(jevs(), function(w)
			helpers.assert_eq(row(world_lib.build(w), TEST .. " (").action(), true)
			helpers.assert_true(rawequal(w.tests[1].entry, w.entries[2]))
			helpers.assert_nil(w.tests[1].spec)
			helpers.assert_true(logged(w, "info"):find("API test dispatched for '" .. J .. "' (model jm)", 1, true) ~= nil)
			w.tests[1].ok("yes", 3)
			w.tests[1].fail("x", { message = "no" })
			helpers.assert_eq(w.notices[1], { title = "menu.llm.api_test_ok_title", body = J .. "|3|yes", level = "success" })
			helpers.assert_eq(w.notices[2], { title = "menu.llm.api_unreachable_title",
				body = J .. " is unreachable\nno", level = "error" })
		end)
	end)

	helpers.it("reports a probe that is not sent or raises", function()
		for _, fault in ipairs({ "refused", "raised" }) do
			world_lib.run(jevs(), function(w)
				if fault == "refused" then w.test_dispatched = false else w.test_raises = true end
				helpers.assert_eq(row(world_lib.build(w), TEST .. " (").action(), false)
				helpers.assert_true(logged(w, "error"):find("API test dispatch failed", 1, true) ~= nil)
				-- A refused probe answers its own failure callback; a raised one never does.
				helpers.assert_eq(w.notices, fault == "raised" and { { title = "menu.llm.api_unreachable_title",
					body = J .. " is unreachable", level = "error" } } or {})
			end)
		end
	end)

	helpers.it("confirms and removes it, keeping the backend and warming it again", function()
		world_lib.run(jevs(), function(w)
			w.alert_choice = "first"
			helpers.assert_eq(remove(w), true)
			helpers.assert_eq(w.alerts[1], { title = "Remove " .. J .. "?", message = "menu.llm.api_remove_confirm_body",
				first = "button.delete", second = "button.cancel", style = "critical" })
			helpers.assert_eq(#w.entries, 1)
			helpers.assert_eq(w.entries[1].id, "a")
			helpers.assert_eq(w.persists[1].options, { delete_entry_ids = { "j" } })
			helpers.assert_eq(w.warmups, { "api_delete_system1_entry" })
			helpers.assert_eq(w.updates, 1)
		end)
		world_lib.run({ entries = { E("j", "jev", "jm") } }, function(w)
			w.alert_choice = "first"
			remove(w)
			helpers.assert_eq(w.warmups, {})
		end)
	end)
end)

helpers.describe("API System 1-only entry rows (2)", function()
	helpers.it("does nothing when canceled, unreset or busy", function()
		world_lib.run(jevs(), function(w)
			helpers.assert_nil(remove(w))
			helpers.assert_eq(#w.entries, 2)
		end)
		world_lib.run(jevs(), function(w)
			w.alert_choice, w.reset_result = "first", false
			helpers.assert_eq(remove(w), false)
			helpers.assert_eq(#w.entries, 2)
		end)
		world_lib.run(jevs(), function(w)
			w.alert_choice, w.persist_mode = "first", "hold"
			local action = row(world_lib.build(w), REMOVE .. " (" .. J).action
			w.panel.clear_active_entry(w.ctx)
			helpers.assert_eq(action(), false)
			helpers.assert_eq(#w.alerts, 0)
		end)
	end)

	helpers.it("restores it on a refused removal and keeps a durable one with a debt", function()
		world_lib.run(jevs(), function(w)
			w.alert_choice, w.persist_mode = "first", "fail"
			remove(w)
			helpers.assert_eq(#w.entries, 2)
			helpers.assert_eq(w.notices[1].body, "dialog.bulk_toggle.save_failed")
			helpers.assert_eq(w.warmups, { "api_delete_system1_entry" })
			helpers.assert_eq(w.updates, 1)
		end)
		world_lib.run(jevs(), function(w)
			w.alert_choice, w.persist_mode = "first", "debt"
			remove(w)
			helpers.assert_eq(#w.entries, 1)
			helpers.assert_eq(#w.notices, 0)
			helpers.assert_true(logged(w, "error"):find("cleanup remains pending: cleanup", 1, true) ~= nil)
		end)
	end)

	helpers.it("ignores a late answer of a settled removal", function()
		world_lib.run(jevs(), function(w)
			w.alert_choice, w.persist_mode = "first", "hold"
			remove(w)
			w.persists[1].done(true, nil, true)
			w.persists[1].done(false, "late", false)
			helpers.assert_eq(#w.entries, 1)
			helpers.assert_eq(w.updates, 1)
		end)
	end)
end)

local function add(w)
	w.answers = { "https://jev.test/v1", "k", "jm" }
	local rows = world_lib.build(w)
	return add_row(rows, "Jev").action()
end

local function prior() return { order = { "openai", "jev" }, entries = { E("a", "openai", "m-a") }, active = "a" } end

helpers.describe("API add of a System 1-only provider", function()
	helpers.it("probes first, then saves, warms the kept backend and announces", function()
		world_lib.run(prior(), function(w)
			helpers.assert_eq(add(w), true)
			helpers.assert_eq(w.events, { "reset", "set_entries" })
			helpers.assert_eq(#w.persists, 0)
			local probe = w.tests[1]
			helpers.assert_nil(probe.spec)
			helpers.assert_true(logged(w, "info"):find("new System 1 entry 'jev/jm' (model jm)", 1, true) ~= nil)
			probe.ok("yes", 9)
			helpers.assert_eq(w.persists[1].options, nil)
			helpers.assert_eq(w.warmups, { "api_add_entry" })
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.notices, { { title = "menu.llm.api_test_ok_title", body = "jev/jm|9|yes", level = "success" } })
			helpers.assert_eq(w.active, "a")
		end)
	end)

	helpers.it("warms nothing without a prior active entry, on success or refusal", function()
		for _, verdict in ipairs({ "ok", "fail" }) do
			world_lib.run({ order = { "jev" } }, function(w)
				add(w)
				if verdict == "ok" then w.tests[1].ok("y", 1) else w.tests[1].fail("x", nil) end
				helpers.assert_eq(w.warmups, {})
			end)
		end
	end)

	helpers.it("rolls back a refused probe and warms the backend again", function()
		world_lib.run(prior(), function(w)
			add(w)
			w.tests[1].fail("x", { status = 401, message = "bad" })
			helpers.assert_eq(#w.entries, 1)
			helpers.assert_eq(w.warmups, { "api_add_entry_rollback" })
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.notices[1].body, "jev/jm is unreachable\n[401] bad")
			helpers.assert_eq(row(world_lib.build(w), "openai/m-a").disabled, nil)
		end)
	end)

	helpers.it("rolls back a refused save and reports a debt of a durable one", function()
		world_lib.run(prior(), function(w)
			w.persist_mode = "fail"
			add(w)
			w.tests[1].ok("y", 1)
			helpers.assert_eq(#w.entries, 1)
			helpers.assert_eq(w.warmups, { "api_add_entry_rollback" })
			helpers.assert_eq(w.updates, 1)
			helpers.assert_eq(w.notices, { { title = "common.error_title", body = "dialog.bulk_toggle.save_failed",
				level = "error" } })
			helpers.assert_true(logged(w, "error"):find("System 1 API entry creation", 1, true) ~= nil)
		end)
		world_lib.run(prior(), function(w)
			w.persist_mode = "debt"
			add(w)
			w.tests[1].ok("y", 1)
			helpers.assert_eq(#w.entries, 2)
			helpers.assert_eq(w.warmups, { "api_add_entry" })
			helpers.assert_true(logged(w, "error"):find("committed with cleanup debt: cleanup", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("API add of a System 1-only provider (2)", function()
	helpers.it("returns false and restores when the probe is refused or raises", function()
		world_lib.run(prior(), function(w)
			w.test_dispatched = false
			helpers.assert_eq(add(w), false)
		end)
		world_lib.run(prior(), function(w)
			w.test_raises = true
			helpers.assert_eq(add(w), false)
			helpers.assert_eq(#w.entries, 1)
			helpers.assert_eq(w.warmups, { "api_add_entry_rollback" })
			helpers.assert_eq(w.updates, 1)
			helpers.assert_true(logged(w, "error"):find("probe raised", 1, true) ~= nil)
			helpers.assert_eq(#w.notices, 1, "the user is told")
			helpers.assert_eq(w.notices[1].title, "menu.llm.api_unreachable_title")
			helpers.assert_eq(w.notices[1].level, "error")
			helpers.assert_eq(row(world_lib.build(w), "openai/m-a").disabled, nil)
		end)
	end)

	helpers.it("stages nothing when the reset or the admission refuses", function()
		world_lib.run(prior(), function(w)
			w.reset_result = false
			helpers.assert_eq(add(w), false)
			helpers.assert_eq(#w.tests, 0)
			helpers.assert_eq(#w.entries, 1)
		end)
		world_lib.run(prior(), function(w)
			w.ctx.keymap.reset_predictions_for_configuration = function() w.paused = true; return true end
			helpers.assert_eq(add(w), false)
			helpers.assert_eq(#w.tests, 0)
			helpers.assert_eq(#w.entries, 1)
		end)
	end)

	helpers.it("ignores late answers once settled", function()
		world_lib.run(prior(), function(w)
			add(w)
			w.tests[1].fail("x", nil)
			w.tests[1].ok("y", 1)
			w.tests[1].fail("x", nil)
			helpers.assert_eq(#w.persists, 0)
			helpers.assert_eq(#w.notices, 1)
		end)
		world_lib.run(prior(), function(w)
			w.persist_mode = "hold"
			add(w)
			w.tests[1].ok("y", 1)
			w.persists[1].done(true, nil, true)
			w.persists[1].done(false, "late", false)
			helpers.assert_eq(#w.entries, 2)
			helpers.assert_eq(w.updates, 1)
		end)
	end)

	helpers.it("grays every row while the probe is pending", function()
		world_lib.run(prior(), function(w)
			add(w)
			helpers.assert_eq(row(world_lib.build(w), "openai/m-a").disabled, true)
		end)
	end)
end)
