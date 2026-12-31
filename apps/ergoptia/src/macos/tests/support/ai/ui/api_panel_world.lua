--- tests/support/ai/ui/api_panel_world.lua

--- ==============================================================================
--- MODULE: Recording world for the API panel tests
--- DESCRIPTION:
--- Loads the real api_panel over recording doubles of its ports: the remote
--- backend, the entry persistence, the dialogs, the notices, the logger and the
--- keymap. The real manifest renderer draws the declared rows, and every other
--- module (entry names, identities, URL templates, local auth) is the real one.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local OWNED = {
	"ai.engine", "core.i18n.engine.i18n", "core.logger.engine.logger", "core.ui.engine.dialog_util",
	"core.ui.engine.notifications", "menu.engine.manifest_menu", "ai.ui.menu.panels.api_panel",
	"ai.engine.local_servers.local_servers",
}

--- Localized templates whose placeholders the panel fills; every other key echoes itself.
local TEMPLATES = {
	["menu.llm.api_unreachable_body"] = "%s is unreachable",
	["menu.llm.api_key_refused_body"] = "%s refused the key",
	["menu.llm.api_validated_body"] = "%s is validated",
	["menu.llm.api_remove_confirm_title"] = "Remove %s?",
	["menu.llm.api_test_ok_body"] = "{1}|{2}|{3}",
}

--- The catalogue the fake remote backend serves.
function M.providers()
	return {
		openai = { label = "OpenAI", default_model = "gpt-d", format = "openai", base_url = "https://api.openai.test/v1" },
		anth = { label = "Anthropic", default_model = "claude-d", format = "anthropic", base_url = "https://api.anth.test/v1" },
		openai_compat = { label = "Compatible", default_model = "", format = "openai", base_url = "" },
		acct = { label = "Account", default_model = "", format = "openai",
			base_url = "https://{resource}.host.test/{region}/v1" },
		dash = { label = "Dash", default_model = "dash-d", format = "openai", base_url = "https://dash.test/v1",
			optional_address = { field = "workspace_domain", template = "https://{workspace_domain}/v1",
				host_suffix = ".maas.test" } },
		jev = { label = "Jev", default_model = "jev-d", format = "decisions", base_url = "https://jev.test/v1" },
	}
end

--- One stored entry.
function M.entry(id, provider, model, token, base_url)
	return { id = id, provider = provider or "openai", model = model or (id .. "-model"),
		token = token or ("key-" .. id), base_url = base_url or "" }
end

--- Builds the fake remote backend over world.entries and world.active.
local function remote_for(world, options)
	local remote = {
		PROVIDER_ORDER = options.order or { "openai", "anth" },
		PROVIDERS = M.providers(),
	}
	function remote.get_entries() return world.entries end
	function remote.set_entries(value)
		world.entries = value
		world.identity = world.identity + 1
		world.note("set_entries")
	end
	function remote.get_active_entry_id() return world.active end
	function remote.set_active_entry_id(value)
		world.active = value
		world.identity = world.identity + 1
		world.note("set_active:" .. tostring(value))
	end
	function remote.get_active_entry()
		for _, e in ipairs(world.entries) do if e.id == world.active then return e end end
		return nil
	end
	function remote.entry_key_missing(e) return e.token == "" end
	if options.key_absent then
		function remote.entry_key_absent(e) return options.key_absent[e.id] == true end
	end
	function remote.get_test_request_spec() return world.spec end
	function remote.test_request(entry, spec, on_ok, on_fail)
		world.tests[#world.tests + 1] = { entry = entry, spec = spec, ok = on_ok, fail = on_fail }
		if world.test_raises then error("probe exploded") end
		if world.test_dispatched ~= nil then return world.test_dispatched end
		return true
	end
	function remote.check_availability(model, on_ok, on_fail, on_cancel)
		world.checks[#world.checks + 1] = { model = model, ok = on_ok, fail = on_fail, cancel = on_cancel }
		world.note("check")
		if world.check_raises then error("check exploded") end
		if world.check_result ~= nil then return world.check_result end
		return true
	end
	function remote.get_identity_generation() return world.identity end
	function remote.is_local_server_view(id) return world.servers[id] ~= nil end
	function remote.local_server_descriptor(id) return world.servers[id] end
	function remote.local_server_entry(id)
		for _, e in ipairs(world.entries) do
			if e.id == world.server_entry_ids[id] then return e end
		end
		return nil
	end
	return remote
end

--- Installs the logger, locale, notice, dialog and engine doubles.
local function install_ports(world, options)
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		logger[level] = function(tag, fmt, ...)
			world.logs[#world.logs + 1] = { level = level, tag = tag,
				text = select("#", ...) > 0 and string.format(fmt, ...) or fmt }
		end
	end
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return TEMPLATES[key] or key end }
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(title, body, level)
			world.notices[#world.notices + 1] = { title = title, body = body, level = level }
			return true
		end,
	}
	package.loaded["core.ui.engine.dialog_util"] = {
		-- answers: per prompt, a string (OK), false (cancel), or { swapped = text }
		text_prompt = function(title, hint, default, ok_label, cancel_label, secret)
			world.dialogs[#world.dialogs + 1] = { title = title, hint = hint, default = default,
				ok = ok_label, cancel = cancel_label, secret = secret }
			local answer = world.answers[#world.dialogs]
			if world.on_prompt then world.on_prompt(#world.dialogs) end
			if answer == nil or answer == false then return cancel_label, "ignored" end
			if type(answer) == "table" then
				if answer.raise then error("dialog exploded") end
				return answer.swapped, ok_label
			end
			return ok_label, answer
		end,
		block_alert = function(title, message, first, second, style)
			world.alerts[#world.alerts + 1] = { title = title, message = message, first = first, second = second,
				style = style }
			if world.alert_choice == "first" then return first end
			return second
		end,
	}
	package.loaded["ai.engine"] = {
		api_remote = remote_for(world, options),
		persist_api_entries = function(callback, persist_options)
			world.persists[#world.persists + 1] = { done = callback, options = persist_options }
			world.note("persist")
			if world.persist_mode == "raise" then error("persist exploded") end
			if world.persist_mode == "ok" then callback(true, nil, true)
			elseif world.persist_mode == "fail" then callback(false, "disk", false)
			elseif world.persist_mode == "debt" then callback(false, "cleanup", true)
			end
		end,
	}
end

--- Installs the real manifest renderer over the fake locale.
local function install_renderer()
	local Renderer = require("menu.engine.renderer")
	local translate = package.loaded["core.i18n.engine.i18n"].get
	local manifest = helpers.shared("menu/_generated/menu_manifest.json")
	local options = { platform = "hs", logger = helpers.make_logger_stub() }
	options.i18n = { get = translate, section = function() return {} end }
	options.json_decode = require("core.fs.adapters.json_codec").decode
	options.manifest_path = function() return manifest end
	local renderer = assert(Renderer.new(options))
	local ports = { render_rows = function(rows) return rows end }
	for _, name in ipairs({ "command_row", "template_rows", "get_array" }) do ports[name] = renderer[name] end
	package.loaded["menu.engine.manifest_menu"] = ports
end

--- The menu context the panel reads.
local function context_for(world)
	return {
		state = { llm_backend = "api", llm_model = "old-model" },
		paused = false,
		is_paused = function() return world.paused end,
		runtime_is_paused = function() return world.paused end,
		keymap = { reset_predictions_for_configuration = function()
			world.resets = world.resets + 1
			world.note("reset")
			return world.reset_result
		end },
		update_menu = function() world.updates = world.updates + 1; world.note("update") end,
		WarmupCtrl = { warmup = function(reason) world.warmups[#world.warmups + 1] = reason; world.note("warmup:" .. reason) end },
	}
end

--- Runs one scenario over a fresh panel.
--- @param options table { entries, active, order, key_absent, servers, server_entry_ids }.
--- @param scenario function Receives the world.
function M.run(options, scenario)
	helpers.with_fresh_modules(OWNED, function()
		local world = {
			entries = options.entries or {}, active = options.active or "", identity = 0,
			servers = options.servers or {}, server_entry_ids = options.server_entry_ids or {},
			events = {}, logs = {}, notices = {}, dialogs = {}, alerts = {}, answers = {}, tests = {}, checks = {},
			persists = {}, persist_mode = "ok", spec = { user_text = "ping" }, alert_choice = nil,
			updates = 0, warmups = {}, resets = 0, reset_result = true, paused = false,
		}
		function world.note(event) world.events[#world.events + 1] = event end

		install_ports(world, options)
		install_renderer()
		world.manifest = package.loaded["menu.engine.manifest_menu"]
		world.panel = require("ai.ui.menu.panels.api_panel")
		world.ctx = context_for(world)
		scenario(world)
	end)
end

--- The first row whose label starts with a prefix.
function M.row(rows, prefix)
	for _, row in ipairs(rows) do
		if type(row.label) == "string" and row.label:sub(1, #prefix) == prefix then return row end
	end
	return nil
end

--- The add submenu's row of one provider.
function M.add_row(rows, label)
	local group = M.row(rows, "➕ menu.llm.api_add_entry")
	return group and M.row(group.items, "➕ " .. label) or nil
end

--- The log lines of one level, joined.
function M.logged(world, level)
	local lines = {}
	for _, line in ipairs(world.logs) do
		if line.level == level then lines[#lines + 1] = line.text end
	end
	return table.concat(lines, "\n")
end

--- The rows of the last built menu.
function M.build(world)
	local title, rows = world.panel.build(world.ctx)
	world.title = title
	return rows, title
end

return M
