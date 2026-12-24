--- tests/unit/ai/ui/test_backend_rows_outcomes.lua

--- ==============================================================================
--- MODULE: AI Backend Rows Outcomes
--- DESCRIPTION:
--- Drives ai/ui/menu/backend_rows.lua (the API group of the model selector page
--- and the tray's model button) with a fake provider client, entry store,
--- dialogs and engine, and checks the rows, what each action writes and in which
--- order it gives up.
--- ==============================================================================

local helpers = require("tests.helpers")

local SWAPPED = { "ai.engine.api.api_remote", "ai.engine.settings.api_entries", "core.i18n.engine.i18n",
	"core.logger.engine.shim", "ai.ui.menu.backend_rows", "ai.ui.menu.local_server_rows",
	"ai.ui.model_browser.bridge", "ai.engine.ollama.install_state",
	"ai.engine.local_servers.model_download" }

local TEMPLATES = {
	["menu.llm.api_test_ok_body"] = "{1} in {2} ms: {3}",
	["menu.llm.api_key_refused_body"] = "refused %s",
	["menu.llm.api_unreachable_body"] = "unreachable %s",
	["menu.llm.api_remove_confirm_title"] = "Remove %s?",
	["dialog.local_servers.key_prompt"] = "optional key of {1}",
}

local PROVIDERS = {
	{ id = "cloud", label = "Cloud", format = "openai", base_url = "https://cloud.test/v1", default_model = "c-def",
		model_extras = { ["c-extra"] = {} } },
	{ id = "jev", label = "Jev", format = "decisions", base_url = "https://jev.test/one", default_model = "jev-1" },
	{ id = "openai", label = "OpenAI", format = "openai", base_url = "https://api.openai.test/v1",
		default_model = "gpt" },
	{ id = "custom", label = "Custom", format = "openai", base_url = "", default_model = "" },
	{ id = "account", label = "Account", format = "openai", base_url = "https://{region}.{name}.test/v1",
		default_model = "" },
	{ id = "dedicated", label = "Dedicated", format = "openai", base_url = "https://shared.test/v1",
		default_model = "d-def",
		optional_address = { field = "workspace", template = "https://{workspace}/v1", host_suffix = ".test" } },
}

local function provider_by_id(id)
	for _, provider in ipairs(PROVIDERS) do if provider.id == id then return provider end end
end

--- A stored entry.
local function entry(id, provider, model, base_url)
	return { id = id, provider = provider, model = model or "", base_url = base_url or "", token = "t-" .. id }
end

--- Builds the fake world and runs a body against a private module instance.
local function with_world(body)
	local previous = {}
	for _, name in ipairs(SWAPPED) do previous[name] = package.loaded[name] end
	local w = { entries = {}, prompts = {}, answers = {}, errors = {}, infos = {}, confirms = {}, tests = {},
		sets = {}, adds = {}, backends = {}, logs = {}, changes = 0, backend = "api", confirm = true,
		chat = { jev = false }, missing = {}, dispatched = true, finishes = {}, current_checks = 0 }
	w.remote = {
		providers = function() return PROVIDERS end,
		provider = provider_by_id,
		serves = function(id, use) w.served_use = use; return w.chat[id] ~= false end,
		normalize_base_url = function(url) return url:match("^https?://") and url or nil end,
		token_allowed = function(id, token, base_url)
			w.allowed_asked = { id, token, base_url }
			return w.optional_key == true or token ~= ""
		end,
		test = function(tested, done, admit)
			if w.on_dispatch then w.on_dispatch() end
			w.tests[#w.tests + 1] = { entry = tested, done = done, admit = admit }
			return w.dispatched
		end,
		list_models = function(listed, done) w.listed = { listed, done }; return "listing" end,
	}
	w.api = {
		list = function() if w.list_raises then error("list") end; return w.entries end,
		active = function() return w.active end,
		key_missing = function(id) return w.missing[id] == true end,
		store_refusal = function() return w.refusal end,
		set_token = function(id, token) w.sets[#w.sets + 1] = { "token", id, token }; return w.store_ok ~= false end,
		set_active = function(id) w.sets[#w.sets + 1] = { "active", id }; return w.store_ok ~= false end,
		set_model = function(id, model) w.sets[#w.sets + 1] = { "model", id, model }; return w.store_ok ~= false end,
		remove = function(id) w.sets[#w.sets + 1] = { "remove", id }; return w.store_ok ~= false end,
		source_is_current = function(source) return source == w.source and w.source_ok ~= false end,
		add = function(fields, select, admit)
			w.adds[#w.adds + 1] = { fields = fields, select = select, admit = admit }
			if w.add_raises then error("add") end
			if w.add_refused then return nil, "refused", true end
			local added = entry("new", fields.provider, fields.model, fields.base_url)
			w.entries[#w.entries + 1] = added
			if select then w.active = added end
			w.source = {}
			return added, nil, w.settled ~= false, w.source
		end,
	}
	w.llm = {
		get_backend = function() return w.backend end,
		get_current_model = function() return w.model end,
		set_backend = function(kind, admit)
			w.backends[#w.backends + 1] = kind
			w.backend_admit = admit
			if w.on_backend then w.on_backend() end
			if w.backend_refused then return false end
			w.backend = kind
			return true
		end,
		begin_api_selection = function()
			if w.begin_raises then error("begin") end
			if w.no_ticket then return nil end
			w.ticket = {}
			if w.on_begin then w.on_begin() end
			return w.ticket
		end,
		api_selection_is_current = function(ticket, source_current)
			w.current_checks = w.current_checks + 1
			if w.current_raises then error("current") end
			if ticket ~= w.ticket or w.stale_selection then return false end
			if source_current and source_current() ~= true then return false end
			return true
		end,
		finish_api_selection = function(ticket, committed, settled)
			w.finishes[#w.finishes + 1] = { ticket == w.ticket, committed, settled }
			if w.finish_raises then error("finish") end
			return w.finish_ack == nil or w.finish_ack
		end,
	}
	w.dialogs = {
		prompt = function(title, text, initial, hidden)
			w.prompts[#w.prompts + 1] = { title = title, text = text, initial = initial, hidden = hidden }
			if w.on_prompt then w.on_prompt(#w.prompts) end
			return table.remove(w.answers, 1)
		end,
		error = function(text, title) w.errors[#w.errors + 1] = { text, title } end,
		info = function(title, text) w.infos[#w.infos + 1] = { title, text } end,
		confirm = function(title, text)
			w.confirms[#w.confirms + 1] = { title, text }
			if w.on_confirm then w.on_confirm() end
			return w.confirm
		end,
	}
	package.loaded["ai.engine.api.api_remote"] = w.remote
	package.loaded["ai.engine.settings.api_entries"] = w.api
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return TEMPLATES[key] or key end }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "info", "warn", "error" }) do
		logger[level] = function(_, template, ...)
			w.logs[#w.logs + 1] = level .. ": " .. string.format(template, ...)
		end
	end
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded["ai.ui.menu.backend_rows"] = nil
	w.module = require("ai.ui.menu.backend_rows")
	function w.page(listings, context)
		w.api_page = w.module.api_page(w.llm, w.dialogs, function()
			w.changes = w.changes + 1
			if w.on_changed then w.on_changed() end
		end, context, listings, w.page_current)
		return w.api_page
	end
	function w.row(name)
		for _, row in ipairs(w.api_page.rows) do if row.name == name then return row end end
	end
	function w.act(name, id)
		for _, action in ipairs(assert(w.row(name), "row " .. name).actions) do
			if action.id == id then return action.run() end
		end
		error("no action " .. id)
	end
	function w.add(provider_id)
		for _, provider in ipairs(w.page().providers) do
			if provider.id == provider_id then return provider.run() end
		end
	end
	local ok, err = xpcall(function() body(w) end, debug.traceback)
	for _, name in ipairs(SWAPPED) do package.loaded[name] = previous[name] end
	if not ok then error(err, 0) end
end

local function names(rows)
	local out = {}
	for index, row in ipairs(rows) do out[index] = row.name end
	return out
end

local function action_ids(row)
	local out = {}
	for index, action in ipairs(row.actions or {}) do out[index] = action.id end
	return out
end

local function logged(w, text)
	for _, line in ipairs(w.logs) do if line:find(text, 1, true) then return line end end
end

local SAVE_FAILED = "dialog.bulk_toggle.save_failed"

helpers.describe("backend rows: the tray's model button", function()
	local Brands = require("ai.engine.api.backend_brands")

	helpers.it("names Ollama's model, or says none", function()
		with_world(function(w)
			w.backend, w.model = "ollama", "qwen3:4b"
			helpers.assert_eq(w.module.caption(w.llm), Brands.selector_caption("ollama", "qwen3:4b"))
			for _, none in ipairs({ "", 4 }) do
				w.model = none
				helpers.assert_eq(w.module.caption(w.llm), Brands.selector_caption("ollama", "menu.llm.no_model_none"))
			end
			helpers.assert_eq(w.module.caption({}), Brands.selector_caption("ollama", "menu.llm.no_model_none"))
		end)
	end)

	helpers.it("names the active API entry by its provider and model", function()
		with_world(function(w)
			local cases = { { entry("a", "cloud", "m9"), "Cloud/m9" }, { entry("a", "cloud"), "Cloud/c-def" },
				{ entry("a", "custom"), "Custom" }, { entry("a", "unknown"), "menu.llm.no_model_none" } }
			for _, case in ipairs(cases) do
				w.active = case[1]
				helpers.assert_eq(w.module.caption(w.llm), Brands.selector_caption("api", case[2]))
			end
			w.active = nil
			helpers.assert_eq(w.module.caption(w.llm), Brands.selector_caption("api", "menu.llm.no_model_none"))
		end)
	end)

	helpers.it("shows no model for a provider without a display name", function()
		with_world(function(w)
			for _, label in ipairs({ "", 3 }) do
				w.remote.provider = function() return { label = label, default_model = "x" } end
				w.active = entry("a", "cloud", "m")
				helpers.assert_eq(w.module.caption(w.llm), Brands.selector_caption("api", "menu.llm.no_model_none"))
			end
		end)
	end)
end)

helpers.describe("backend rows: the page binding", function()
	helpers.it("binds the dialogs, the Ollama install ports and the listing port", function()
		with_world(function(w)
			local bound, listener
			package.loaded["ai.ui.model_browser.bridge"] = {
				bind = function(options) bound = options end,
				on_download_progress = function(tag, percent) return tag .. "=" .. percent end,
			}
			package.loaded["ai.engine.ollama.install_state"] = { capture = function(engine) return engine, "why" end }
			package.loaded["ai.engine.local_servers.model_download"] = {
				set_progress_listener = function(fn) listener = fn end }
			local options = { dialogs = {}, on_changed = {}, delete_model = {}, context = {} }
			w.module.bind_page(w.llm, options)
			helpers.assert_true(bound.llm == w.llm)
			helpers.assert_true(bound.dialogs == options.dialogs)
			helpers.assert_true(bound.on_changed == options.on_changed)
			helpers.assert_true(bound.delete_model == options.delete_model)
			helpers.assert_true(bound.context == options.context)
			helpers.assert_eq({ bound.ollama_state("engine") }, { "engine", "why" })
			helpers.assert_eq(listener("m", 4), "m=4")
			local function engine(pending, enabled)
				return { runtime_pending = function() return pending end, is_enabled = function() return enabled end,
					enable = function(callback) return callback() end }
			end
			helpers.assert_eq(bound.ollama_install_phase(engine(true, true)), "running")
			helpers.assert_eq(bound.ollama_install_phase(engine(false, true)), "ai_on")
			helpers.assert_eq(bound.ollama_install_phase(engine(nil, false)), "idle")
			helpers.assert_eq(bound.install_ollama(engine(), function() return true end), true)
			helpers.assert_eq(bound.install_ollama(engine(), function() return "no" end), false)
			helpers.assert_true(bound.listing.targets == w.module.listing_targets)
			helpers.assert_eq(bound.listing.list("entry", "done"), "listing")
			helpers.assert_eq(w.listed, { "entry", "done" })
		end)
	end)

	helpers.it("lists only chat entries of listing providers whose key is accepted", function()
		with_world(function(w)
			local good, jev, unknown, no_key = entry("a", "cloud"), entry("b", "jev"), entry("c", "nope"),
				entry("d", "openai")
			no_key.token = ""
			local mute = entry("e", "custom")
			w.chat.custom = false
			w.entries = { jev, unknown, no_key, mute, good }
			local targets = w.module.listing_targets()
			helpers.assert_eq(#targets, 1)
			helpers.assert_true(targets[1] == good)
			helpers.assert_eq(w.served_use, "chat")
			helpers.assert_eq(w.allowed_asked, { "cloud", "t-a", "" })
		end)
	end)

	helpers.it("lists at most the shared entry limit", function()
		with_world(function(w)
			local max = require("ai.engine.api.model_listing").MAX_ENTRIES
			for index = 1, max + 2 do w.entries[index] = entry("e" .. index, "cloud") end
			helpers.assert_eq(#w.module.listing_targets(), max)
		end)
	end)

	for _, gone in ipairs({ "ai.engine.api.api_remote", "ai.engine.settings.api_entries" }) do
		helpers.it("lists nothing without " .. gone, function()
			with_world(function(w)
				w.entries = { entry("a", "cloud") }
				package.loaded[gone] = nil
				package.preload[gone] = function() error("absent") end
				local targets = w.module.listing_targets()
				local page = w.page()
				package.preload[gone] = nil
				helpers.assert_eq(targets, {})
				helpers.assert_eq(page, { rows = {}, providers = {}, tools = {} })
				helpers.assert_true(logged(w, "error: ") ~= nil)
			end)
		end)
	end
end)

helpers.describe("backend rows: the entries of the page", function()
	helpers.it("lists each entry's models, then its other models and typed row", function()
		with_world(function(w)
			local cloud, jev = entry("a", "cloud"), entry("b", "jev")
			w.entries, w.active = { cloud, jev }, cloud
			local api = w.page()
			helpers.assert_eq(names(api.rows), { "cloud/c-def", "jev/jev-1", "cloud/c-extra", "cloud" })
			local own, other, typed, decisions = w.row("cloud/c-def"), w.row("cloud/c-extra"), w.row("cloud"),
				w.row("jev/jev-1")
			helpers.assert_eq({ own.runtime_name, own.provider, own.installed, own.available, own.current },
				{ "c-def", "cloud", true, true, true })
			helpers.assert_nil(own.alternative)
			helpers.assert_eq(action_ids(own), { "test", "remove" })
			helpers.assert_eq({ other.runtime_name, other.alternative, other.current, other.available },
				{ "c-extra", true, false, true })
			helpers.assert_eq(other.actions, {})
			helpers.assert_eq({ typed.runtime_name, typed.typed, typed.available, typed.installed },
				{ "c-def", true, false, true })
			helpers.assert_eq(typed.hint_key, "model_browser.hint_api_listing_unavailable")
			helpers.assert_eq(action_ids(typed), { "other_model" })
			helpers.assert_eq({ decisions.available, decisions.current, decisions.runtime_name },
				{ false, false, "jev-1" })
			helpers.assert_nil(decisions.run)
			helpers.assert_eq(action_ids(decisions), { "test", "remove" })
			local providers = {}
			for index, provider in ipairs(api.providers) do providers[index] = provider.id .. "/" .. provider.label end
			helpers.assert_eq(providers[1], "cloud/Cloud")
			helpers.assert_eq(#providers, #PROVIDERS)
			helpers.assert_eq(api.tools, {})
		end)
	end)

	helpers.it("gives an inactive chat entry no action and no current mark", function()
		with_world(function(w)
			w.entries, w.active = { entry("a", "cloud"), entry("b", "openai") }, nil
			w.page()
			helpers.assert_eq(w.row("cloud/c-def").current, false)
			helpers.assert_eq(w.row("cloud/c-def").actions, {})
		end)
	end)

	helpers.it("shows the listed models once the provider answered", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud", "kept") }
			w.page({ a = { state = "listed", ids = { "one", "kept" } } })
			helpers.assert_eq(names(w.api_page.rows), { "cloud/kept", "cloud/one" })
		end)
	end)

	helpers.it("keeps one row when two entries share a name, the entry's own model first", function()
		with_world(function(w)
			local first, second = entry("a", "cloud", "m1", "https://h.test"), entry("b", "cloud", "m2", "https://h.test")
			w.entries = { first, second }
			w.page({ a = { state = "listed", ids = { "m1", "m2" } }, b = { state = "listed", ids = { "m1", "m2" } } })
			local seen = names(w.api_page.rows)
			helpers.assert_eq(seen, { "cloud/m1", "cloud/m2" })
			w.row("cloud/m2").run()
			helpers.assert_eq(w.sets, { { "active", "b" } })
		end)
	end)

	helpers.it("names entries apart by address, falling back to the provider's", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud"), entry("b", "cloud", "c-def", "https://other.test/v1") }
			w.page()
			helpers.assert_true(w.row("cloud/c-def (cloud.test)") ~= nil)
			helpers.assert_true(w.row("cloud/c-def (other.test)") ~= nil)
		end)
	end)

	helpers.it("selects an entry's own model", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			helpers.assert_eq(w.row("cloud/c-def").run(), true)
			helpers.assert_eq(w.backends, { "api" })
			helpers.assert_eq(w.sets, { { "active", "a" } })
			helpers.assert_eq(w.changes, 1)
		end)
	end)

	helpers.it("selects another of an entry's models", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			helpers.assert_eq(w.row("cloud/c-extra").run(), true)
			helpers.assert_eq(w.sets, { { "model", "a", "c-extra" } })
		end)
	end)

	helpers.it("uses a typed model, trimmed", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			w.answers = { "  typed-1 " }
			helpers.assert_eq(w.act("cloud", "other_model"), true)
			helpers.assert_eq(w.prompts[1], { title = "cloud/c-def", text = "menu.llm.api_prompt_model",
				initial = "c-def" })
			helpers.assert_eq(w.backends, { "api" })
			helpers.assert_eq(w.sets, { { "model", "a", "typed-1" } })
			helpers.assert_eq(w.changes, 1)
		end)
	end)

	helpers.it("ignores a cancelled or blank typed model", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			for _, answer in ipairs({ "   ", "", false }) do
				w.answers = { answer or nil }
				helpers.assert_eq(w.act("cloud", "other_model"), false)
			end
			helpers.assert_eq(#w.backends, 0)
			helpers.assert_eq(#w.sets, 0)
		end)
	end)

	helpers.it("tests and removes the active entry", function()
		with_world(function(w)
			local cloud = entry("a", "cloud")
			w.entries, w.active = { cloud }, cloud
			w.page()
			helpers.assert_eq(w.act("cloud/c-def", "test"), true)
			helpers.assert_true(w.tests[1].entry == cloud)
			helpers.assert_eq(w.tests[1].admit(), true)
			helpers.assert_eq(w.act("cloud/c-def", "remove"), true)
			helpers.assert_eq(w.confirms[1], { "Remove cloud/c-def?", "menu.llm.api_remove_confirm_body" })
			helpers.assert_eq(w.backends, { "api" })
			helpers.assert_eq(w.sets, { { "remove", "a" } })
			helpers.assert_eq(w.changes, 1)
			w.active = nil
			helpers.assert_eq(w.tests[1].admit(), false)
			helpers.assert_eq(w.act("cloud/c-def", "test"), false)
			helpers.assert_eq(w.act("cloud/c-def", "remove"), false)
			helpers.assert_eq(#w.sets, 1)
		end)
	end)

	for _, id in ipairs({ "jev", "missing" }) do
		helpers.it("removes a " .. id .. " entry after confirmation", function()
			with_world(function(w)
				local held = entry("a", "jev")
				w.entries = { held }
				if id == "missing" then w.missing.a = true end
				w.page()
				local name = "jev/jev-1"
				w.confirm = false
				helpers.assert_eq(w.act(name, "remove"), false)
				w.confirm = "yes"
				helpers.assert_eq(w.act(name, "remove"), false)
				helpers.assert_eq(#w.sets, 0)
				w.confirm = true
				helpers.assert_eq(w.act(name, "remove"), true)
				helpers.assert_eq(w.sets, { { "remove", "a" } })
				helpers.assert_eq(w.changes, 1)
				helpers.assert_eq(w.confirms[1], { "Remove jev/jev-1?", "menu.llm.api_remove_confirm_body" })
				w.store_ok = false
				helpers.assert_eq(w.act(name, "remove"), false)
				helpers.assert_eq(w.errors[1], { SAVE_FAILED, "common.error_title" })
				helpers.assert_eq(w.changes, 1)
				w.store_ok = true
				w.on_confirm = function() w.entries = {} end
				helpers.assert_eq(w.act(name, "remove"), false)
				w.on_confirm = nil
				helpers.assert_eq(w.act(name, "remove"), false)
				helpers.assert_eq(#w.sets, 2)
			end)
		end)
	end

	helpers.it("greys an entry restored without its key and takes the key again", function()
		with_world(function(w)
			w.entries, w.active = { entry("a", "cloud") }, nil
			w.missing.a = true
			w.page()
			helpers.assert_eq(#w.api_page.rows, 1)
			local row = w.row("cloud/c-def")
			helpers.assert_eq({ row.provider, row.installed, row.available, row.hint_key },
				{ "cloud", true, false, "model_browser.hint_api_key_reenter" })
			helpers.assert_eq(action_ids(row), { "set_key", "remove" })
			helpers.assert_eq(row.actions[1].text, "menu.llm.local_servers.api_key")
			helpers.assert_eq(row.actions[2].text, "menu.llm.api_remove_entry")
			w.answers = { "fresh" }
			helpers.assert_eq(w.act("cloud/c-def", "set_key"), true)
			helpers.assert_eq(w.prompts[1], { title = "cloud/c-def", text = "menu.llm.api_prompt_token",
				initial = "", hidden = true })
			helpers.assert_eq(w.sets, { { "token", "a", "fresh" } })
			helpers.assert_eq(w.changes, 1)
			for _, answer in ipairs({ "", 5 }) do
				w.answers = { answer }
				helpers.assert_eq(w.act("cloud/c-def", "set_key"), false)
			end
			w.answers = { "k" }
			w.on_prompt = function() w.entries = {} end
			helpers.assert_eq(w.act("cloud/c-def", "set_key"), false)
			w.on_prompt = nil
			w.answers = { "k" }
			helpers.assert_eq(w.act("cloud/c-def", "set_key"), false)
			helpers.assert_eq(#w.sets, 1)
		end)
	end)

	helpers.it("names why a key was not stored", function()
		local Store = require("ai.engine.settings.api_token_store")
		local cases = { { Store.TOOL_MISSING, "menu.llm.api_key_secret_tool_missing" },
			{ "no collection", "menu.llm.api_key_no_secret_store" }, { false, SAVE_FAILED } }
		for _, case in ipairs(cases) do
			with_world(function(w)
				w.entries = { entry("a", "cloud") }
				w.missing.a, w.store_ok, w.refusal = true, false, case[1] or nil
				w.page()
				w.answers = { "k" }
				helpers.assert_eq(w.act("cloud/c-def", "set_key"), false)
				helpers.assert_eq(w.errors, { { case[2], "common.error_title" } })
				helpers.assert_eq(w.changes, 0)
				if case[1] then helpers.assert_true(logged(w, case[1]) ~= nil) end
			end)
		end
	end)

	local STALE = {
		["the page is retired"] = function(w) w.page_ok = false end,
		["the entry was removed"] = function(w) w.entries = {} end,
		["the page probe raises"] = function(w) w.page_raises = true end,
	}
	for name, make_stale in pairs(STALE) do
		helpers.it("does nothing from a row once " .. name, function()
			with_world(function(w)
				local jev = entry("b", "jev")
				w.entries, w.page_ok = { entry("a", "cloud"), jev }, true
				w.page_current = function()
					if w.page_raises then error("gone") end
					return w.page_ok
				end
				w.page()
				make_stale(w)
				w.answers = { "x", "x" }
				helpers.assert_eq(w.row("cloud/c-def").run(), false)
				helpers.assert_eq(w.row("cloud/c-extra").run(), false)
				helpers.assert_eq(w.act("cloud", "other_model"), false)
				helpers.assert_eq(w.act("jev/jev-1", "remove"), false)
				helpers.assert_eq(#w.backends + #w.sets + #w.confirms + #w.prompts, 0)
			end)
		end)
	end

	helpers.it("gives up when the entry leaves while the backend switches", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			local held = w.entries[1]
			w.on_backend = function() w.entries = {} end
			helpers.assert_eq(w.row("cloud/c-def").run(), false)
			w.entries = { held }
			w.answers = { "typed" }
			helpers.assert_eq(w.act("cloud", "other_model"), false)
			helpers.assert_eq(#w.sets, 0)
			helpers.assert_eq(#w.errors, 0)
		end)
	end)

	helpers.it("gives up when the entry leaves during the typed model dialog", function()
		with_world(function(w)
			w.entries = { entry("a", "cloud") }
			w.page()
			w.answers = { "typed" }
			w.on_prompt = function() w.entries = {} end
			helpers.assert_eq(w.act("cloud", "other_model"), false)
			helpers.assert_eq(#w.backends, 0)
		end)
	end)

	helpers.it("reports a refused backend switch or selection save", function()
		for _, case in ipairs({ "backend", "store" }) do
			with_world(function(w)
				local cloud = entry("a", "cloud")
				w.entries = { cloud }
				w.page()
				if case == "backend" then w.backend_refused = true else w.store_ok = false end
				w.answers = { "typed" }
				helpers.assert_eq(w.row("cloud/c-def").run(), false)
				helpers.assert_eq(w.act("cloud", "other_model"), false)
				helpers.assert_eq(w.changes, 0)
				helpers.assert_eq(#w.errors, 2)
				helpers.assert_eq(w.errors[1], { SAVE_FAILED, "common.error_title" })
				helpers.assert_eq(#w.sets, case == "backend" and 0 or 2)
			end)
		end
	end)

	for _, case in ipairs({ "backend", "store" }) do
		helpers.it("keeps the active entry when its removal is refused by the " .. case, function()
			with_world(function(w)
				local cloud = entry("a", "cloud")
				w.entries, w.active = { cloud }, cloud
				w.page()
				if case == "backend" then w.backend_refused = true else w.store_ok = false end
				helpers.assert_eq(w.act("cloud/c-def", "remove"), false)
				helpers.assert_eq(w.errors, { { SAVE_FAILED, "common.error_title" } })
				helpers.assert_eq(w.changes, 0)
				helpers.assert_eq(#w.sets, case == "backend" and 0 or 1)
			end)
		end)
	end

	helpers.it("rechecks the active entry around the removal dialog and backend switch", function()
		for _, moment in ipairs({ "confirm", "on_backend", "declined", "page" }) do
			with_world(function(w)
				local cloud = entry("a", "cloud")
				w.entries, w.active, w.page_ok = { cloud }, cloud, true
				w.page_current = function() return w.page_ok end
				w.page()
				if moment == "confirm" then w.on_confirm = function() w.active = nil end
				elseif moment == "on_backend" then w.on_backend = function() w.active = nil end
				elseif moment == "declined" then w.confirm = 1
				else w.on_confirm = function() w.page_ok = false end end
				helpers.assert_eq(w.act("cloud/c-def", "remove"), false, moment)
				helpers.assert_eq(#w.sets, 0, moment)
				helpers.assert_eq(#w.backends, moment == "on_backend" and 1 or 0, moment)
				helpers.assert_eq(#w.errors, 0, moment)
			end)
		end
	end)
end)

helpers.describe("backend rows: the test verdict", function()
	local function tested(w)
		local cloud = entry("a", "cloud")
		w.entries, w.active = { cloud }, cloud
		w.page()
		w.act("cloud/c-def", "test")
		return w.tests[1].done
	end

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

helpers.describe("backend rows: adding an entry", function()
	local HEADING = "menu.llm.api_dialog_title — "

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
