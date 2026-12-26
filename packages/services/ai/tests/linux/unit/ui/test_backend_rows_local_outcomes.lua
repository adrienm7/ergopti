--- tests/unit/ai/ui/test_backend_rows_local_outcomes.lua

--- ==============================================================================
--- MODULE: AI Backend Rows Outcomes
--- DESCRIPTION:
--- Drives ai/ui/menu/backend_rows.lua (the API group of the model selector page
--- and the tray's model button) with a fake provider client, entry store,
--- dialogs and engine, and checks the rows, what each action writes and in which
--- order it gives up.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.backend_rows_world")
local entry = World.entry
local with_world = World.with_world
local logged = World.logged
local SAVE_FAILED = World.SAVE_FAILED

local HEADING = "menu.llm.api_dialog_title — "

local function with_local(body)
	with_world(function(w)
		local seen = {}
		package.loaded["ai.ui.menu.local_server_rows"] = { page_rows = function(llm, dialogs, changed, context)
			seen.args = { llm, dialogs, changed, context }
			return { { name = "local/m" } }, { { id = "rescan" } }
		end }
		body(w, seen)
	end)
end

helpers.describe("backend rows: adding an entry (5/6)", function()
	helpers.it("passes an unsettled publication to the ticket", function()
		with_world(function(w)
			w.answers = { "k", "m" }
			w.settled = false
			w.add("cloud")
			helpers.assert_eq(w.finishes, { { true, true, false } })
		end)
	end)

	helpers.it("reports a ticket that could not be finished", function()
		for _, failure in ipairs({ "unacknowledged", "raising" }) do
			with_world(function(w)
				w.answers = { "k", "m" }
				if failure == "raising" then w.finish_raises = true else w.finish_ack = 1 end
				helpers.assert_eq(w.add("cloud"), false)
				helpers.assert_eq(w.errors, { { SAVE_FAILED, HEADING .. "Cloud" } })
				helpers.assert_eq(w.changes + #w.tests, 0)
			end)
		end
	end)

	helpers.it("does not announce an entry that is no longer the current one", function()
		for _, case in ipairs({ "stale", "raises", "source", "active" }) do
			with_world(function(w)
				w.answers = { "k", "m" }
				local finish = w.llm.finish_api_selection
				w.llm.finish_api_selection = function(...)
					local ack = finish(...)
					if case == "stale" then w.stale_selection = true
					elseif case == "raises" then w.current_raises = true
					elseif case == "source" then w.source_ok = false
					else w.active = nil end
					return ack
				end
				helpers.assert_eq(w.add("cloud"), false, case)
				helpers.assert_eq(w.changes + #w.tests, 0, case)
			end)
		end
	end)

	helpers.it("sends no test when the refresh made the entry stale", function()
		with_world(function(w)
			w.answers = { "k", "m" }
			w.on_changed = function() w.active = nil end
			helpers.assert_eq(w.add("cloud"), false)
			helpers.assert_eq(#w.tests, 0)
		end)
	end)

	helpers.it("reports failure when the test dispatch made the entry stale", function()
		with_world(function(w)
			w.answers = { "k", "m" }
			w.on_dispatch = function() w.active = nil end
			helpers.assert_eq(w.add("cloud"), false)
		end)
	end)

	helpers.it("keeps a saved entry whose refresh or test raised", function()
		with_world(function(w)
			w.answers = { "k", "m" }
			w.on_changed = function() error("menu") end
			w.on_dispatch = function() error("socket") end
			helpers.assert_eq(w.add("cloud"), true)
			helpers.assert_true(logged(w, "could not refresh") ~= nil)
			helpers.assert_true(logged(w, "raised after the entry was saved") ~= nil)
		end)
	end)
end)

helpers.describe("backend rows: adding an entry (6/6)", function()
	helpers.it("saves without a refresh callback", function()
		with_world(function(w)
			w.answers = { "k", "m" }
			local api = w.module.api_page(w.llm, w.dialogs, nil)
			helpers.assert_eq(api.providers[1].run(), true)
			helpers.assert_eq(logged(w, "could not refresh"), nil)
		end)
	end)
end)

helpers.describe("backend rows: the local servers of the page", function()
	helpers.it("appends the servers' rows and tools under a page-scoped context", function()
		with_local(function(w, seen)
			w.llm.can_configure_local_servers = function() return true end
			local is_paused = function() return false end
			local page_current = function() return true end
			w.page_current = page_current
			w.entries = { entry("a", "cloud") }
			local api = w.page(nil, { is_paused = is_paused })
			helpers.assert_eq(api.rows[#api.rows].name, "local/m")
			helpers.assert_eq(api.tools, { { id = "rescan" } })
			helpers.assert_true(seen.args[1] == w.llm)
			helpers.assert_true(seen.args[2] == w.dialogs)
			helpers.assert_true(seen.args[4].is_paused == is_paused)
			helpers.assert_true(seen.args[4].page_current == page_current)
			seen.args[3]()
			helpers.assert_eq(w.changes, 1)
		end)
	end)

	helpers.it("lists no server without a pause reader or a scope check", function()
		for _, case in ipairs({ "no context", "no reader", "no scope" }) do
			with_local(function(w, seen)
				if case ~= "no scope" then w.llm.can_configure_local_servers = function() return true end end
				local context
				if case == "no reader" then context = {}
				elseif case == "no scope" then context = { is_paused = function() return false end } end
				local api = w.page(nil, context)
				helpers.assert_nil(seen.args, case)
				helpers.assert_eq(api.tools, {}, case)
			end)
		end
	end)
end)

helpers.describe("backend rows: rows of incomplete entries", function()
	helpers.it("tells two entries of an unknown provider apart by order", function()
		with_world(function(w)
			w.entries = { entry("a", "zz", "m"), entry("b", "zz", "m") }
			w.page()
			helpers.assert_true(w.row("zz/m") ~= nil)
			helpers.assert_true(w.row("zz/m (2)") ~= nil)
		end)
	end)

	helpers.it("invents no model for a provider without a default", function()
		with_world(function(w)
			w.entries = { entry("a", "zz") }
			w.page()
			helpers.assert_eq(#w.api_page.rows, 1, "only the typed-id row")
			helpers.assert_eq(w.api_page.rows[1].runtime_name, "")
		end)
	end)

	helpers.it("still offers the provider's default beside another stored model", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud", "mine") }
			w.page()
			helpers.assert_true(w.row("cloud/c-def") ~= nil)
		end)
	end)

	helpers.it("labels the active entry's own actions", function()
		with_world(function(w)
			local cloud = entry("a", "cloud")
			w.entries, w.active = { cloud }, cloud
			w.page()
			local actions = w.row("cloud/c-def").actions
			helpers.assert_eq({ actions[1].text, actions[2].text },
				{ "menu.llm.api_test_entry", "menu.llm.api_remove_entry" })
		end)
	end)

	helpers.it("labels the own actions of an entry that is no chat model", function()
		with_world(function(w)
			w.entries = { entry("a", "jev") }
			w.page()
			local actions = w.row("jev/jev-1").actions
			helpers.assert_eq({ actions[1].text, actions[2].text },
				{ "menu.llm.api_test_entry", "menu.llm.api_remove_entry" })
		end)
	end)

	helpers.it("asks nothing for a removal from a retired page", function()
		for _, kind in ipairs({ "active", "missing" }) do
			with_world(function(w)
				local cloud, open = entry("a", "cloud"), true
				w.entries, w.active = { cloud }, cloud
				w.missing.a = kind == "missing"
				w.page_current = function() return open end
				w.page()
				open = false
				helpers.assert_eq(w.act("cloud/c-def", "remove"), false, kind)
				helpers.assert_eq(#w.confirms, 0, kind)
				if kind == "missing" then
					helpers.assert_eq(w.act("cloud/c-def", "set_key"), false)
					helpers.assert_eq(#w.prompts, 0)
				end
			end)
		end
	end)

	helpers.it("asks no key for an entry removed since the page was drawn", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.missing.a = true
			w.page()
			w.entries = {}
			helpers.assert_eq(w.act("cloud/c-def", "set_key"), false)
			helpers.assert_eq(#w.prompts, 0)
		end)
	end)
end)

helpers.describe("backend rows: single account field and quiet verdicts", function()
	helpers.it("fills an address with a single account field", function()
		with_world(function(w)
			local provider = w.remote.provider("account")
			local held = provider.base_url
			provider.base_url = "https://{region}.test/v1"
			w.answers = { "eu", "k", "m" }
			local ok, err = pcall(function()
				helpers.assert_eq(w.add("account"), true)
				helpers.assert_eq(w.adds[1].fields.base_url, "https://eu.test/v1")
			end)
			provider.base_url = held
			helpers.assert_true(ok, tostring(err))
		end)
	end)

	helpers.it("does not call a chat entry one that serves System 1 only", function()
		with_world(function(w)
			w.answers = { "k", "m" }
			helpers.assert_eq(w.add("cloud"), true)
			helpers.assert_nil(logged(w, "System 1 only"))
		end)
	end)

	helpers.it("logs a failure without detail as an empty one, and nothing for a stale answer", function()
		with_world(function(w)
			local cloud = entry("a", "cloud")
			w.entries, w.active = { cloud }, cloud
			w.page()
			w.act("cloud/c-def", "test")
			w.tests[1].done(false, nil, 1)
			helpers.assert_eq(logged(w, "failed: "), "warn: API test of 'cloud/c-def' failed: .")
			w.act("cloud/c-def", "test")
			local before = #w.logs
			w.active = nil
			w.tests[2].done(true, "late", 1)
			helpers.assert_eq(#w.logs, before)
		end)
	end)

	helpers.it("shows no verdict once the entry changed while the failure was being explained", function()
		with_world(function(w)
			local cloud = entry("a", "cloud")
			w.entries, w.active = { cloud }, cloud
			w.page()
			w.act("cloud/c-def", "test")
			local Failure = require("core.network.engine.failure")
			local held = Failure.report
			Failure.report = function() w.active = nil end
			local ok, err = pcall(w.tests[1].done, false, "no route", 1)
			Failure.report = held
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(#w.errors + #w.infos, 0)
		end)
	end)

	helpers.it("leaves a placeholder without a value empty", function()
		with_world(function(w)
			local i18n = require("core.i18n.engine.i18n")
			local get = i18n.get
			i18n.get = function(key)
				if key == "menu.llm.api_test_ok_body" then return "{1}[{4}]" end
				return get(key)
			end
			local cloud = entry("a", "cloud")
			w.entries, w.active = { cloud }, cloud
			w.page()
			w.act("cloud/c-def", "test")
			w.tests[1].done(true, "r", 1)
			helpers.assert_eq(w.infos[1][2], "cloud/c-def[]")
		end)
	end)
end)
