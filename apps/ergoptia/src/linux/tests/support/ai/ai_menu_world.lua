--- tests/support/ai/ai_menu_world.lua

--- ==============================================================================
--- MODULE: Linux AI Submenu World
--- DESCRIPTION:
--- Loads ai/ui/menu/llm.lua over the real AI settings owners and a private
--- config.toml, with recording dialog, notifier and runtime ports, for the
--- behaviour suites that click its rows.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.DEFAULT_CONFIG = "[llm]\nenabled = true\n"

--- The translation of a key, as the tray reads it.
function M.tr(key) return require("core.i18n.engine.i18n").get(key) end

--- The literal start of a translated format, before its first placeholder.
function M.head(key) return (M.tr(key):match("^[^%%{]*")) end

function M.read_file(path)
	local handle = io.open(path, "rb")
	if not handle then return "" end
	local bytes = handle:read("*a")
	handle:close()
	return bytes
end

function M.write_file(path, text)
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

--- The first row, at any depth, whose title starts with `prefix`.
function M.find(rows, prefix)
	for index, row in ipairs(rows or {}) do
		if type(row.title) == "string" and row.title:sub(1, #prefix) == prefix then return row, rows, index end
		local found, siblings, at = M.find(row.menu, prefix)
		if found then return found, siblings, at end
	end
end

function M.must(rows, prefix)
	local row = M.find(rows, prefix)
	helpers.assert_true(row ~= nil, "no row titled " .. prefix)
	return row
end

--- The child of a row with exactly this title.
function M.choice(row, title)
	for _, item in ipairs(row.menu) do
		if item.title == title then return item end
	end
	error("no choice " .. title .. " under " .. row.title)
end

--- Runs `body` with every logger warning and error recorded as "level: text".
--- @param body function Receives a fragment search, then the recorded lines.
function M.with_log(body)
	local Logger = require("core.logger.engine.shim")
	local original = { warn = Logger.warn, error = Logger.error }
	local lines = {}
	for level in pairs(original) do
		Logger[level] = function(_, format, ...) lines[#lines + 1] = level .. ": " .. string.format(format, ...) end
	end
	local function logged(fragment)
		for _, line in ipairs(lines) do
			if line:find(fragment, 1, true) then return true end
		end
		return false
	end
	local ok, err = pcall(body, logged, lines)
	Logger.warn, Logger.error = original.warn, original.error
	if not ok then error(err, 0) end
end

local function new_world(options, path)
	return { path = path, changed = 0, notices = {}, app_notices = {}, asked = {}, shown = {}, errors = {},
		infos = {}, questions = {}, numeric = {}, editor = {}, exclusion = {}, uninstalls = {}, no_model = 0,
		bound = {}, confirm = true, answers = {}, installed = false, toggles = 0,
		paused = options.paused == true, enabled = options.enabled ~= false, backend = "ollama", revision = 1 }
end

local function stub_notifiers_and_prompts(world)
	package.loaded["platform.system.notifier"] = { send = function(message, opts)
		world.notices[#world.notices + 1] = { message = message, level = opts and opts.level }; return true
	end }
	package.loaded["platform.focus.application_notifier"] = { send = function(message, opts)
		world.app_notices[#world.app_notices + 1] = { message = message, options = opts }
		return world.delivered ~= false
	end }
	package.loaded["core.ui.ui.text_prompt"] = {
		await = function(...) world.asked.await = { ... }; return "typed" end,
		ask_async = function(...) world.asked.async = { ... }; return true end,
	}
	package.loaded["core.ui.ui.numeric_prompt"] = { ask = function(spec, webview)
		world.numeric[#world.numeric + 1] = { spec = spec, webview = webview }
	end }
end

local function stub_dialogs(world)
	package.loaded["menu.ui.builder.dialogs"] = {
		_fill = function(text) return text end,
		succeeded = function() return true end,
		show_error = function(...) world.errors[#world.errors + 1] = { ... }; return "error-shown" end,
		show_info = function(...) world.infos[#world.infos + 1] = { ... }; return "info-shown" end,
		plain_markup = function(text) return "plain:" .. tostring(text) end,
		ask_yes_no = function(title, text, yes, no)
			world.questions[#world.questions + 1] = { title = title, text = text, yes = yes, no = no }
			if world.during_question then world.during_question() end
			if #world.answers > 0 then return table.remove(world.answers, 1) end
			return world.confirm
		end,
	}
end

local function stub_features(world)
	package.loaded["ai.ui.menu.backend_rows"] = {
		bind_page = function(llm, opts) world.bound[#world.bound + 1] = { llm = llm, options = opts } end,
		caption = function(llm) return "model-of:" .. llm.get_backend() end,
	}
	package.loaded["ai.ui.prompt_editor.bridge"] = { open = function(existing, on_save, opts)
		world.editor[#world.editor + 1] = { existing = existing, on_save = on_save, opts = opts }
		return true
	end }
	package.loaded["ai.engine.ollama.install_state"] = { managed_installed = function() return world.installed end }
	package.loaded["ai.engine.ollama.runtime_uninstall_ports"] = {
		uninstall = function(...) world.uninstalls[#world.uninstalls + 1] = { n = select("#", ...), ... } end,
		no_model_notice = function(send, translate)
			world.no_model = world.no_model + 1
			world.no_model_ports = { send = send, translate = translate }
			return "no-model"
		end,
	}
end

--- Forgets the settings and AI owners so each case reads its own configuration.
local function install_ports(world)
	for name in pairs(package.loaded) do
		if name:match("^ai%.") or name:match("^settings%.") then package.loaded[name] = nil end
	end
	package.loaded["core.text.engine.toml_codec.writer"] = nil
	package.loaded["settings.engine.paths"] = { config = function(file)
		if file == "config.toml" then return world.root or world.path end
		return world.path .. "." .. file
	end }
	_G.i18n_safe = M.tr
	stub_notifiers_and_prompts(world)
	stub_dialogs(world)
	stub_features(world)
end

local function new_engine(world, options)
	local llm = {
		is_enabled = function() return world.enabled end,
		toggle = function(changed)
			world.toggles = world.toggles + 1
			world.toggle_callback = changed
			world.enabled = not world.enabled
		end,
		get_backend = function() return world.backend end,
		streaming_revision = function() return world.revision end,
	}
	for key, value in pairs(options.llm or {}) do llm[key] = value end
	for _, key in ipairs(options.without or {}) do llm[key] = nil end
	return llm
end

local function new_context(world, options)
	local ctx = { llm = world.llm, paused = world.paused,
		is_paused = options.is_paused or function() return world.paused end,
		on_menu_changed = function() world.changed = world.changed + 1 end,
		webview = { show = function(app) world.shown[#world.shown + 1] = app; return world.show_result ~= false end } }
	for key, value in pairs(options.ctx or {}) do ctx[key] = value end
	for _, key in ipairs(options.ctx_without or {}) do ctx[key] = nil end
	return ctx
end

local function add_probes(world)
	world.build = function()
		local parent = world.menu.build(world.ctx)
		return parent and parent.submenu
	end
	world.settings = function(name) return require("ai.engine.settings." .. name) end
	world.text = function() return M.read_file(world.path) end
	--- Runs `run` while the atomic replacement of config.toml fails.
	world.refuse_writes = function(run)
		local rename = os.rename
		os.rename = function(from, to)
			if to == world.path then return false, "refused" end
			return rename(from, to)
		end
		local called, result = pcall(run)
		os.rename = rename
		if not called then error(result, 0) end
		return result
	end
end

local function restore(saved, saved_safe, path)
	_G.i18n_safe = saved_safe
	os.remove(path)
	os.remove(path .. ".bak")
	os.remove(path .. ".tmp")
	for name in pairs(package.loaded) do if saved[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(saved) do package.loaded[name] = value end
end

--- Runs `body` with the AI menu loaded afresh over a private configuration.
--- @param options table { config, paused, enabled, llm, without, ctx, ctx_without, is_paused, before }
--- @param body function Receives the world.
function M.with_menu(options, body)
	-- The catalogue and the renderer hold no case state, and dropping them after
	-- each case made every case parse the whole locale again.
	require("core.i18n.engine.i18n").get("button.cancel")
	require("menu.engine.manifest_menu")
	local saved = {}
	for name, value in pairs(package.loaded) do saved[name] = value end
	local saved_safe = rawget(_G, "i18n_safe")
	local path = os.tmpname()
	M.write_file(path, options.config or M.DEFAULT_CONFIG)
	local world = new_world(options, path)
	local ok, failure = xpcall(function()
		install_ports(world)
		world.llm = new_engine(world, options)
		world.ctx = new_context(world, options)
		add_probes(world)
		if options.before then options.before(world) end
		world.menu = require("ai.ui.menu.llm")
		body(world)
	end, debug.traceback)
	restore(saved, saved_safe, path)
	if not ok then error(failure, 0) end
end

return M
