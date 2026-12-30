--- _shared/tests/lua/layouts/manager/manager_bridge_studio_contract.lua

--- ==============================================================================
--- MODULE: Studio Bridge Contract
--- DESCRIPTION:
--- The Studio half of layouts/engine/manager_bridge.lua: the numbered
--- requests its page sends and the answer each one gets.
---
--- FEATURES & RATIONALE:
--- 1. One table states, for each request, what the host is asked and what the
---    page receives. The rules every request shares (editor window only, a whole
---    positive number, a refusal when the host lacks the operation, a failure's
---    code and detail as text) run over all of them.
--- ==============================================================================

local M = {}

local World = require("tests.lua.layouts.manager.manager_bridge_world")

-- action: the page's message; fields: what it carries; asks: the collaborator
-- called and its argument; answer: the page function; given and shown: a
-- success as the host gives it and as the page receives it; needs: what the
-- host must have.
local REQUESTS = {
	{ action = "studio_layouts", asks = { "studio_list" }, answer = "studioLayouts",
		given = { true, { "{}" } }, shown = { layouts = { "{}" } },
		needs = { "studio_list", "studio_save", "studio_remove", "studio_profile_load", "studio_profile_save" } },
	{ action = "studio_layout_save", fields = { id = "a", text = "{}" }, asks = { "studio_save", { id = "a", text = "{}" } },
		answer = "studioLayoutResult", given = { true, "ignored" }, shown = {}, needs = { "studio_save" } },
	{ action = "studio_layout_remove", fields = { id = "a", text = "{}" }, asks = { "studio_remove", { id = "a" } },
		answer = "studioLayoutResult", given = { true }, shown = {}, needs = { "studio_remove" } },
	{ action = "studio_profile_load", asks = { "studio_profile_load" }, answer = "studioProfile",
		given = { true, "{}" }, shown = { profile = "{}" }, needs = { "studio_profile_load" } },
	{ action = "studio_profile_save", fields = { text = "{}", reset = true },
		asks = { "studio_profile_save", { text = "{}", reset = true } },
		answer = "studioProfileResult", given = { true, "ignored" }, shown = {}, needs = { "studio_profile_save" } },
	{ action = "studio_workspace_load", asks = { "studio_workspace_load" }, answer = "studioWorkspace",
		given = { true, "{}" }, shown = { workspace = "{}" }, needs = { "studio_workspace_load", "studio_workspace_save" } },
	{ action = "studio_workspace_save", fields = { text = "{}", reset = "yes" },
		asks = { "studio_workspace_save", { text = "{}", reset = false } },
		answer = "studioWorkspaceResult", given = { true }, shown = {}, needs = { "studio_workspace_save" } },
	{ action = "studio_hotstrings", fields = { sections = { "s" } }, asks = { "read_hotstrings", { "s" } },
		answer = "studioHotstrings", given = { true, { "h" } }, shown = { hotstrings = { "h" } }, needs = { "read_hotstrings" } },
	{ action = "studio_corpus_text", fields = { path = "p", sha256 = "d", bytes = 3, refresh = true, id = "x" },
		asks = { "read_corpus_text", { path = "p", sha256 = "d", bytes = 3, refresh = true } },
		answer = "studioCorpusText", given = { true, "abc" }, shown = { data = "YWJj" }, needs = { "read_corpus_text" } },
	{ action = "lua_export", fields = { step = "xkb", input = "{}", id = "x" },
		asks = { "source_export_step", { step = "xkb", input = "{}" } },
		answer = "luaExportResult", given = { true, "out" }, shown = { output = "out" }, needs = { "source_export_step" } },
	{ action = "kbd_setup_stub", asks = { "studio_setup_stub" }, answer = "kbdSetupStub",
		given = { true, "abc" }, shown = { data = "YWJj" }, needs = { "studio_setup_stub" } },
	{ action = "source_saved", asks = { "source_saved", {} }, answer = "sourceSaved",
		given = { true, { sources = { { file = "a.toml", name = "A" } } } },
		shown = { sources = { { file = "a.toml", name = "A" } } }, needs = { "source_saved" } },
	{ action = "source_saved", label = "one saved source", fields = { filename = "a.toml", id = "x" }, asks = { "source_saved", { filename = "a.toml" } },
		answer = "sourceSaved", given = { true, { filename = "a.toml", text = "A" } },
		shown = { filename = "a.toml", text = "A" }, needs = { "source_saved" } },
	{ action = "studio_corpus", fields = { id = "fr" }, asks = { "studio_corpus", { id = "fr" } },
		answer = "studioCorpus", given = { true, "tables()" }, runs = "tables()", shown = {},
		needs = { "studio_corpus", "run_script" } },
}

--- The message of a request.
--- @param request table One of REQUESTS.
--- @param number any Its request number.
--- @return table message
local function message(request, number)
	local built = { action = request.action, request = number }
	for name, value in pairs(request.fields or {}) do built[name] = value end
	return built
end

--- The push that answers a request.
--- @param request table One of REQUESTS.
--- @param number number
--- @param ok boolean
--- @param fields table
--- @return table event
local function answered(request, number, ok, fields)
	local payload = { request = number, ok = ok }
	for name, value in pairs(fields) do payload[name] = value end
	return { request.answer, payload }
end

--- Registers what each request asks and answers.
--- @param helpers table The driver's test helpers.
local function register_requests(helpers)
	helpers.describe("Studio requests (shared contract)", function()
		for _, request in ipairs(REQUESTS) do
			helpers.it("answers " .. (request.label or request.action) .. " with its request number", function()
				local world = World.new({ editor_window = true })
				local operation = request.asks[1]
				World.assert_taken(helpers, world, message(request, 1), { request.asks })
				local success = { answered(request, 1, true, request.shown) }
				if request.runs then table.insert(success, 1, { "run_script", request.runs }) end
				World.assert_completed(helpers, world, operation, request.given, success)

				World.assert_taken(helpers, world, message(request, 7), { request.asks })
				World.assert_completed(helpers, world, operation, { false, 5, 6 },
					{ answered(request, 7, false, { code = "5", detail = "6" }) })
				World.assert_completed(helpers, world, operation, { false, "unreadable" },
					{ answered(request, 7, false, { code = "unreadable" }) })
				helpers.assert_eq(world.levels, {})
			end)

			helpers.it("refuses " .. (request.label or request.action) .. " without a number, elsewhere or on a host without it", function()
				local world = World.new({ editor_window = true })
				for _, number in ipairs({ 0, -1, 1.5, 0.5, "1", false }) do
					World.assert_refused(helpers, world, message(request, number), tostring(number))
				end
				World.assert_refused(helpers, world, message(request), "no number")
				World.assert_refused(helpers, World.new(), message(request, 1), "the manager window")
				for _, needed in ipairs(request.needs) do
					World.assert_refused(helpers, World.new({ editor_window = true, without = { needed } }),
						message(request, 1), needed)
				end
			end)
		end
	end)
end

--- Registers what only one request does.
--- @param helpers table The driver's test helpers.
local function register_particulars(helpers)
	helpers.describe("Studio particulars (shared contract)", function()
		helpers.it("reports a save that failed without a code", function()
			local saves = {
				{ "studio_layout_save", "studio_save", "studioLayoutResult" },
				{ "studio_profile_save", "studio_profile_save", "studioProfileResult" },
			}
			for _, save in ipairs(saves) do
				local world = World.new({ editor_window = true })
				world.send({ action = save[1], request = 2 })
				World.assert_completed(helpers, world, save[2], { nil, nil, "disk", n = 3 },
					{ { save[3], { request = 2, ok = false, detail = "disk" } } })
			end
		end)

		helpers.it("reports a corpus the page refused", function()
			local world = World.new({ editor_window = true })
			world.returns.run_script = false
			world.send({ action = "studio_corpus", request = 3, id = "fr" })
			world.take()
			world.done.studio_corpus(true, "tables()", "not_shown")
			local events = world.take()
			helpers.assert_eq({ #events, events[1] }, { 2, { "run_script", "tables()" } })
			local answer = events[2][2]
			helpers.assert_true(type(answer.detail) == "string" and answer.detail ~= "", "the page is told why")
			answer.detail = nil
			helpers.assert_eq(events[2], { "studioCorpus", { request = 3, ok = false, code = "not_shown" } })
			helpers.assert_eq(world.levels, { "error" })
		end)

		helpers.it("opens an https link from the Studio window alone", function()
			local world = World.new({ editor_window = true })
			World.assert_taken(helpers, world, { action = "open_link", url = "https://a.org/b" }, { { "open_url", "https://a.org/b" } })
			for _, url in ipairs({ "http://a.org", "https://", "https://a b", "xhttps://a.org", "https://a.org\n", 5 }) do
				World.assert_refused(helpers, world, { action = "open_link", url = url }, tostring(url))
			end
			World.assert_refused(helpers, World.new(), { action = "open_link", url = "https://a.org/b" }, "the manager window")
		end)

		helpers.it("answers the user's own typing, as often as the store does", function()
			local world = World.new({ editor_window = true })
			World.assert_taken(helpers, world, { action = "keystats_ngrams" }, { { "read_keystats" } })
			local answers = {
				{ { ok = true, ngrams = { a = 1 }, path = "/db" }, { ok = true, ngrams = { a = 1 } } },
				{ { ok = false, code = "absent", ngrams = {} }, { ok = false, code = "absent" } },
				{ { ok = true, ngrams = "a" }, { ok = false, code = "keystats_unreadable" } },
				{ { ok = false, code = 5 }, { ok = false, code = "keystats_unreadable" } },
				{ "a", { ok = false, code = "keystats_unreadable" } },
				{ 5, { ok = false, code = "keystats_unreadable" } },
			}
			for _, answer in ipairs(answers) do
				World.assert_completed(helpers, world, "read_keystats", { answer[1] }, { { "keystatsNgrams", answer[2] } })
			end
			World.assert_refused(helpers, World.new(), { action = "keystats_ngrams" }, "the manager window")
			World.assert_refused(helpers, World.new({ editor_window = true, without = { "read_keystats" } }),
				{ action = "keystats_ngrams" }, "a host without a store")
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	register_requests(helpers)
	register_particulars(helpers)
end

return M
