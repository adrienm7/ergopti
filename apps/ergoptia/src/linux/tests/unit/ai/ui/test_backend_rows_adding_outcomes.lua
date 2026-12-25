--- tests/unit/ai/ui/test_backend_rows_adding_outcomes.lua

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

local function tested(w)
	local cloud = entry("a", "cloud")
	w.entries, w.active = { cloud }, cloud
	w.page()
	w.act("cloud/c-def", "test")
	return w.tests[1].done
end

local HEADING = "menu.llm.api_dialog_title — "

local REFUSED = {
	["the backend changed during the dialogs"] = function(w)
		w.on_prompt = function() w.backend = "ollama" end
	end,
	["the backend switch is refused"] = function(w) w.backend, w.backend_refused = "ollama", true end,
	["the engine cannot begin a selection"] = function(w) w.llm.begin_api_selection = nil end,
	["the engine cannot check a selection"] = function(w) w.llm.api_selection_is_current = nil end,
	["the engine cannot finish a selection"] = function(w) w.llm.finish_api_selection = nil end,
	["beginning raises"] = function(w) w.begin_raises = true end,
	["no ticket is granted"] = function(w) w.no_ticket = true end,
}

helpers.describe("backend rows: the test verdict (1/2)", function()
	helpers.it("shows the reply, its delay and the entry's name", function()
		with_world(function(w)
			local done = tested(w)
			done(true, "hello", 41.9)
			helpers.assert_eq(w.infos, { { "menu.llm.api_test_ok_title", "cloud/c-def in 41 ms: hello" } })
			done(true, nil, nil)
			helpers.assert_eq(w.infos[2][2], "cloud/c-def in 0 ms: ")
			done(true, string.rep("a", 120), 1)
			helpers.assert_eq(w.infos[3][2], "cloud/c-def in 1 ms: " .. string.rep("a", 120))
			done(true, string.rep("a", 121), 1)
			helpers.assert_eq(w.infos[4][2], "cloud/c-def in 1 ms: " .. string.rep("a", 120) .. "...")
			helpers.assert_true(logged(w, "API test of 'cloud/c-def': answered.") ~= nil)
		end)
	end)

	helpers.it("tells a refused key from an unreachable server", function()
		local cases = {
			{ "HTTP 401: Wrong key", "refused cloud/c-def\nHTTP 401: Wrong key", "menu.llm.api_key_refused_title" },
			{ "HTTP 403", "refused cloud/c-def\nHTTP 403", "menu.llm.api_key_refused_title" },
			{ "HTTP 500: boom", "unreachable cloud/c-def\nHTTP 500: boom", "menu.llm.api_unreachable_title" },
			{ "timeout after HTTP 401", "unreachable cloud/c-def", "menu.llm.api_unreachable_title" },
		}
		for _, case in ipairs(cases) do
			with_world(function(w)
				tested(w)(false, case[1], 3)
				helpers.assert_eq(w.errors, { { case[2], case[3] } })
				helpers.assert_eq(#w.infos, 0)
				helpers.assert_true(logged(w, "API test of 'cloud/c-def' failed: " .. case[1]) ~= nil)
			end)
		end
	end)

	helpers.it("says a calm sentence when the computer is offline", function()
		with_world(function(w)
			local done = tested(w)
			local Failure = require("core.network.engine.failure")
			local held = Failure.report
			Failure.report = function() return { kind = "offline", cause = "dns", message_key = "net.offline" } end
			local ok, err = pcall(done, false, "no route", 0, {})
			Failure.report = held
			helpers.assert_true(ok, tostring(err))
			helpers.assert_eq(#w.errors, 0)
			helpers.assert_eq(w.infos, { { "menu.llm.api_unreachable_title", "unreachable cloud/c-def\nnet.offline" } })
		end)
	end)

	helpers.it("shows nothing once the entry or the page changed", function()
		for _, case in ipairs({ "entry", "page", "page_raises" }) do
			with_world(function(w)
				local open = true
				w.page_current = function()
					if open == "raise" then error("gone") end
					return open
				end
				local done = tested(w)
				if case == "entry" then w.active = nil
				elseif case == "page" then open = false
				else open = "raise" end
				done(true, "late", 1)
				done(false, "late", 1)
				helpers.assert_eq(#w.infos + #w.errors, 0, case)
			end)
		end
	end)
end)

helpers.describe("backend rows: the test verdict (2/2)", function()
	helpers.it("sends no test from a retired page and reports an unsent one", function()
		with_world(function(w)
			local cloud = entry("a", "cloud")
			w.entries, w.active = { cloud }, cloud
			local open = true
			w.page_current = function() return open end
			w.page()
			open = false
			helpers.assert_eq(w.act("cloud/c-def", "test"), false)
			helpers.assert_eq(#w.tests, 0)
			open, w.dispatched = true, false
			helpers.assert_eq(w.act("cloud/c-def", "test"), false)
			helpers.assert_true(logged(w, "could not be sent") ~= nil)
		end)
	end)

	helpers.it("tests an entry that is no chat model while it is stored", function()
		with_world(function(w)
			local jev = entry("a", "jev")
			w.entries = { jev }
			w.page()
			helpers.assert_eq(w.act("jev/jev-1", "test"), true)
			helpers.assert_eq(w.tests[1].admit(), true)
			w.entries = {}
			helpers.assert_eq(w.tests[1].admit(), false)
		end)
	end)
end)

helpers.describe("backend rows: adding an entry (1/6)", function()
	helpers.it("asks key and model, selects the entry, then tests it", function()
		with_world(function(w)
			w.answers = { " secret ", " m-7 " }
			helpers.assert_eq(w.add("cloud"), true)
			helpers.assert_eq(w.prompts, {
				{ title = HEADING .. "Cloud", text = "menu.llm.api_prompt_token", initial = "", hidden = true },
				{ title = HEADING .. "Cloud", text = "menu.llm.api_prompt_model", initial = "c-def" } })
			local added = w.adds[1]
			helpers.assert_eq(added.fields, { provider = "cloud", token = " secret ", label = "cloud/m-7",
				model = "m-7", base_url = "" })
			helpers.assert_eq(added.select, true)
			helpers.assert_eq(added.admit(), true)
			helpers.assert_eq(#w.backends, 0, "the api backend was already selected")
			helpers.assert_eq(w.finishes, { { true, true, true } })
			helpers.assert_eq(w.changes, 1)
			helpers.assert_eq(#w.tests, 1)
			helpers.assert_eq(w.tests[1].entry.id, "new")
			helpers.assert_eq(w.tests[1].admit(), true)
			w.source_ok = false
			helpers.assert_eq(w.tests[1].admit(), false)
			w.source_ok, w.active = true, nil
			helpers.assert_eq(w.tests[1].admit(), false)
			helpers.assert_eq(#w.errors, 0)
		end)
	end)

	helpers.it("stores the default model as empty and labels with it", function()
		with_world(function(w)
			w.answers = { "k", "  " }
			helpers.assert_eq(w.add("cloud"), true)
			helpers.assert_eq(w.adds[1].fields.model, "")
			helpers.assert_eq(w.adds[1].fields.label, "cloud/c-def")
		end)
	end)

	helpers.it("switches to the api backend first", function()
		with_world(function(w)
			w.backend = "ollama"
			w.answers = { "k", "m" }
			helpers.assert_eq(w.add("cloud"), true)
			helpers.assert_eq(w.backends, { "api" })
			helpers.assert_eq(w.backend_admit(), true)
		end)
	end)

	helpers.it("adds an entry that is no chat model without touching the selection", function()
		with_world(function(w)
			w.backend = "ollama"
			local previous = entry("p", "cloud")
			w.entries, w.active = { previous }, previous
			w.answers = { "k", "" }
			helpers.assert_eq(w.add("jev"), true)
			helpers.assert_eq(w.adds[1].select, false)
			helpers.assert_nil(w.adds[1].admit)
			helpers.assert_eq(w.adds[1].fields.label, "jev/jev-1")
			helpers.assert_eq(#w.backends + #w.finishes, 0)
			helpers.assert_true(logged(w, "'new' serves the agent's System 1 only") ~= nil)
			helpers.assert_eq(w.changes, 1)
			helpers.assert_eq(w.tests[1].admit(), true)
			w.entries = { previous }
			helpers.assert_eq(w.tests[1].admit(), false)
		end)
	end)

	helpers.it("reports failure when a non-chat entry vanished during the refresh", function()
		with_world(function(w)
			w.answers = { "k", "" }
			w.on_changed = function() w.entries = {} end
			helpers.assert_eq(w.add("jev"), false)
		end)
	end)
end)

helpers.describe("backend rows: adding an entry (2/6)", function()
	helpers.it("fills a per-account address from one prompt per field", function()
		with_world(function(w)
			w.answers = { " eu ", "corp", "k", "m" }
			helpers.assert_eq(w.add("account"), true)
			helpers.assert_eq(w.prompts[1].text, "menu.llm.api_prompt_field.region")
			helpers.assert_eq(w.prompts[2].text, "menu.llm.api_prompt_field.name")
			helpers.assert_eq(w.prompts[1].initial, "")
			helpers.assert_eq(w.adds[1].fields.base_url, "https://eu.corp.test/v1")
			helpers.assert_true(logged(w, "provider 'account' (2 account field(s))") ~= nil)
		end)
	end)

	helpers.it("refuses an invalid account field", function()
		with_world(function(w)
			w.answers = { "not valid!" }
			helpers.assert_nil(w.add("account"))
			helpers.assert_eq(w.errors, { { "menu.llm.api_prompt_field.region menu.llm.api_prompt_field_invalid",
				HEADING .. "Account" } })
			helpers.assert_eq(#w.prompts, 1)
			helpers.assert_eq(#w.adds, 0)
		end)
	end)

	helpers.it("takes an optional address when one is typed", function()
		with_world(function(w)
			w.answers = { " mine.test ", "k", "" }
			helpers.assert_eq(w.add("dedicated"), true)
			helpers.assert_eq(w.prompts[1].text, "menu.llm.api_prompt_field.workspace")
			helpers.assert_eq(w.adds[1].fields.base_url, "https://mine.test/v1")
		end)
		with_world(function(w)
			w.answers = { "", "k", "" }
			helpers.assert_eq(w.add("dedicated"), true)
			helpers.assert_eq(w.adds[1].fields.base_url, "")
		end)
		with_world(function(w)
			w.answers = { "elsewhere.example" }
			helpers.assert_nil(w.add("dedicated"))
			helpers.assert_eq(w.errors, { { "menu.llm.api_prompt_field_invalid.workspace", HEADING .. "Dedicated" } })
			helpers.assert_eq(#w.adds, 0)
		end)
	end)

	helpers.it("asks the address of a provider that has none, and lets OpenAI's be changed", function()
		for _, case in ipairs({ { "custom", "" }, { "openai", "https://api.openai.test/v1" } }) do
			with_world(function(w)
				w.answers = { "http://own.test/v1", "k", "m" }
				helpers.assert_eq(w.add(case[1]), true)
				helpers.assert_eq(w.prompts[1].text, "menu.llm.api_prompt_url")
				helpers.assert_eq(w.prompts[1].initial, case[2])
				helpers.assert_eq(w.adds[1].fields.base_url, "http://own.test/v1")
			end)
			with_world(function(w)
				w.answers = { "junk" }
				helpers.assert_nil(w.add(case[1]))
				helpers.assert_eq(w.errors[1][1], "menu.llm.api_prompt_url junk")
				helpers.assert_eq(#w.prompts, 1)
			end)
			with_world(function(w)
				w.answers = { "" }
				helpers.assert_eq(w.add(case[1]), false)
				helpers.assert_eq(#w.errors, 0)
				helpers.assert_eq(#w.prompts, 1)
			end)
		end
	end)
end)

helpers.describe("backend rows: adding an entry (3/6)", function()
	helpers.it("accepts an empty key only where the address allows it", function()
		with_world(function(w)
			w.optional_key = true
			w.answers = { "", "m" }
			helpers.assert_eq(w.add("cloud"), true)
			helpers.assert_eq(w.prompts[1].text, "optional key of Cloud")
			helpers.assert_eq(w.adds[1].fields.token, "")
		end)
		with_world(function(w)
			w.answers = { "" }
			helpers.assert_nil(w.add("cloud"))
			helpers.assert_eq(#w.prompts, 1)
			helpers.assert_eq(w.allowed_asked, { "cloud", "", "" })
		end)
		with_world(function(w)
			w.remote.token_allowed = nil
			w.answers = { "" }
			helpers.assert_nil(w.add("cloud"))
			helpers.assert_eq(w.prompts[1].text, "menu.llm.api_prompt_token")
			helpers.assert_eq(#w.prompts, 1)
		end)
	end)

	helpers.it("adds nothing for a provider with no model at all", function()
		with_world(function(w)
			w.answers = { "http://own.test", "k", "" }
			helpers.assert_nil(w.add("custom"))
			helpers.assert_eq(#w.adds + #w.backends, 0)
		end)
	end)

	helpers.it("stops at each cancelled prompt", function()
		local flows = { cloud = { "k", "m" }, account = { "eu", "corp", "k", "m" },
			dedicated = { "", "k", "m" }, custom = { "http://own.test", "k", "m" } }
		for provider, answers in pairs(flows) do
			for cancelled = 1, #answers do
				with_world(function(w)
					for index = 1, cancelled - 1 do w.answers[index] = answers[index] end
					helpers.assert_eq(w.add(provider), false, provider .. " " .. cancelled)
					helpers.assert_eq(#w.prompts, cancelled, provider .. " " .. cancelled)
					helpers.assert_eq(#w.adds, 0)
				end)
			end
			for closing = 1, #answers do
				with_world(function(w)
					for index = 1, #answers do w.answers[index] = answers[index] end
					local open = true
					w.page_current = function() return open end
					w.on_prompt = function(index) if index == closing then open = false end end
					helpers.assert_eq(w.add(provider), false, provider .. " " .. closing)
					helpers.assert_eq(#w.prompts, closing, provider .. " " .. closing)
					helpers.assert_eq(#w.adds, 0)
				end)
			end
		end
	end)

	helpers.it("asks nothing from a retired page", function()
		with_world(function(w)
			local open = true
			w.page_current = function() return open end
			local providers = w.page().providers
			open = false
			helpers.assert_eq(providers[1].run(), false)
			helpers.assert_eq(#w.prompts, 0)
		end)
	end)
end)

helpers.describe("backend rows: adding an entry (4/6)", function()
	for name, arrange in pairs(REFUSED) do
		helpers.it("says the save failed when " .. name, function()
			with_world(function(w)
				w.answers = { "k", "m" }
				arrange(w)
				helpers.assert_eq(w.add("cloud"), false)
				helpers.assert_eq(w.errors, { { SAVE_FAILED, HEADING .. "Cloud" } })
				helpers.assert_eq(#w.adds, 0)
			end)
		end)
	end

	helpers.it("says nothing when the page closed as the backend was refused or changed", function()
		for _, case in ipairs({ "changed", "refused", "switched" }) do
			with_world(function(w)
				local open = true
				w.page_current = function() return open end
				w.answers = { "k", "m" }
				if case == "changed" then
					local calls = 0
					w.llm.get_backend = function()
						calls = calls + 1
						if calls == 1 then return "api" end
						open = false
						return "ollama"
					end
				else
					w.backend, w.backend_refused = "ollama", case == "refused"
					w.on_backend = function() open = false end
				end
				helpers.assert_eq(w.add("cloud"), false, case)
				helpers.assert_eq(#w.errors + #w.adds, 0, case)
			end)
		end
	end)

	helpers.it("retires its ticket when the page closes as it was granted", function()
		for _, failure in ipairs({ "none", "unacknowledged", "raising" }) do
			with_world(function(w)
				local open = true
				w.page_current = function() return open end
				w.answers = { "k", "m" }
				w.on_begin = function() open = false end
				if failure == "unacknowledged" then w.finish_ack = false end
				if failure == "raising" then w.finish_raises = true end
				helpers.assert_eq(w.add("cloud"), false)
				helpers.assert_eq(w.finishes, { { true, false, true } })
				helpers.assert_eq(#w.adds, 0)
				helpers.assert_eq(logged(w, "could not retire") ~= nil, failure ~= "none", failure)
			end)
		end
	end)

	for _, case in ipairs({ "add_raises", "add_refused" }) do
		helpers.it("finishes the ticket and reports when the store " .. case, function()
			with_world(function(w)
				w.answers = { "k", "m" }
				w[case] = true
				helpers.assert_eq(w.add("cloud"), false)
				helpers.assert_eq(w.finishes, { { true, false, case == "add_refused" } })
				helpers.assert_eq(w.errors, { { SAVE_FAILED, HEADING .. "Cloud" } })
				helpers.assert_eq(w.changes + #w.tests, 0)
			end)
		end)
	end
end)
