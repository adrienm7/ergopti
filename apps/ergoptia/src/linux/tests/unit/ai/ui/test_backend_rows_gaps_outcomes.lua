--- tests/unit/ai/ui/test_backend_rows_gaps_outcomes.lua

--- ==============================================================================
--- MODULE: AI Backend Rows Gap Outcomes
--- DESCRIPTION:
--- What ai/ui/menu/backend_rows.lua must not do on a successful path, the words
--- it asks a provider's capabilities with, and how it behaves when a page or a
--- selection is retired between two of its checks.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.backend_rows_world")
local entry = World.entry
local with_world = World.with_world
local logged = World.logged
local SAVE_FAILED = World.SAVE_FAILED

helpers.describe("backend rows: a successful add stays quiet", function()
	helpers.it("warns about neither the refresh nor the test", function()
		with_world(function(w)
			w.answers = { "k", "m" }
			helpers.assert_eq(w.add("cloud"), true)
			for _, text in ipairs({ "could not refresh", "raised after the entry", "could not be sent" }) do
				helpers.assert_nil(logged(w, text))
			end
		end)
	end)

	helpers.it("asks for chat ability by name, when adding and when listing", function()
		with_world(function(w)
			w.remote.serves = function(id, use) return use ~= "chat" or id ~= "jev" end
			w.entries = { entry("a", "jev") }
			helpers.assert_eq(w.page().rows[1].available, false)
			w.answers = { "k", "" }
			helpers.assert_eq(w.add("jev"), true)
			helpers.assert_eq(w.adds[1].select, false)
		end)
	end)

	helpers.it("begins no selection for an entry predictions never use", function()
		with_world(function(w)
			w.answers = { "k", "" }
			helpers.assert_eq(w.add("jev"), true)
			helpers.assert_nil(w.ticket)
		end)
	end)

	helpers.it("prefills no optional address", function()
		with_world(function(w)
			w.answers = { "", "k", "" }
			w.add("dedicated")
			helpers.assert_eq(w.prompts[1].initial, "")
		end)
	end)

	helpers.it("admits the publication only while the selection is current", function()
		with_world(function(w)
			w.answers = { "k", "m" }
			w.add("cloud")
			helpers.assert_eq(w.adds[1].admit(), true)
			w.stale_selection = true
			helpers.assert_eq(w.adds[1].admit(), false)
		end)
	end)
end)

helpers.describe("backend rows: words and titles", function()
	helpers.it("shows the key of a sentence the catalogue leaves empty", function()
		with_world(function(w)
			local i18n = require("core.i18n.engine.i18n")
			local get = i18n.get
			i18n.get = function(key)
				if key == "menu.llm.api_test_entry" then return "" end
				return get(key)
			end
			w.entries = { entry("a", "jev") }
			w.page()
			helpers.assert_eq(w.row("jev/jev-1").actions[1].text, "menu.llm.api_test_entry")
		end)
	end)

	helpers.it("names an unknown provider's entry after nothing but the provider", function()
		with_world(function(w)
			w.entries = { entry("a", "zz") }
			w.page()
			helpers.assert_eq(w.api_page.rows[1].name, "zz/")
		end)
	end)

	helpers.it("offers the typed-id row and titles its save failure", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			helpers.assert_eq(w.row("cloud").actions[1].text, "model_browser.api_other_model")
			w.store_ok = false
			w.answers = { "typed" }
			helpers.assert_eq(w.act("cloud", "other_model"), false)
			helpers.assert_eq(w.errors, { { SAVE_FAILED, "common.error_title" } })
		end)
	end)

	helpers.it("says nothing when the page is retired by the refused switch", function()
		with_world(function(w)
			local open = true
			w.page_current = function() return open end
			w.entries = { entry("a", "cloud") }
			w.page()
			w.backend_refused = true
			w.on_backend = function() open = false end
			helpers.assert_eq(w.row("cloud/c-def").run(), false)
			helpers.assert_eq(#w.errors, 0)
		end)
	end)
end)
