--- tests/support/ai/ui/backend_rows_world.lua

--- ==============================================================================
--- MODULE: Backend Rows World Test Fixture
--- DESCRIPTION:
--- The fake ports and private module instance shared by the outcome tests of the
--- same Linux AI UI module.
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

local function fake_remote(w)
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
end

local function fake_entries(w)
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
end

local function fake_engine(w)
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
end

local function fake_dialogs(w)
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
end

--- Builds the fake world and runs a body against a private module instance.
local function with_world(body)
	local previous = {}
	for _, name in ipairs(SWAPPED) do previous[name] = package.loaded[name] end
	local w = { entries = {}, prompts = {}, answers = {}, errors = {}, infos = {}, confirms = {}, tests = {},
		sets = {}, adds = {}, backends = {}, logs = {}, changes = 0, backend = "api", confirm = true,
		chat = { jev = false }, missing = {}, dispatched = true, finishes = {}, current_checks = 0 }
	fake_remote(w)
	fake_entries(w)
	fake_engine(w)
	fake_dialogs(w)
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

return {
	PROVIDERS = PROVIDERS,
	entry = entry,
	with_world = with_world,
	names = names,
	action_ids = action_ids,
	logged = logged,
	SAVE_FAILED = SAVE_FAILED,
}
