--- tests/unit/updater/ui/menu_about/menu_about_world.lua

--- ==============================================================================
--- MODULE: About Submenu World
--- DESCRIPTION:
--- The real Linux About submenu provider over a controlled manifest renderer and
--- controlled updater, Versions page, update window, dialogs and removal
--- transaction, so every row and click can be read back.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

local NAMES = { "menu.engine.manifest_menu", "menu.engine.frames.parent_source", "updater.engine.version",
	"menu.ui.builder.dialogs", "updater.ui.changelog.bridge", "updater.ui.update_check",
	"menu.ui.transactions.uninstall", "onboarding.ui.menu_start_at_login", "core.process.engine.system_commands",
	"core.logger.engine.shim", "core.i18n.engine.i18n", "updater.ui.menu_about" }

local function add(list, value) list[#list + 1] = value end

local function logger(world)
	local stub = helpers.make_logger_stub()
	for _, level in ipairs({ "debug", "info", "warn", "error" }) do
		stub[level] = function(tag, format, ...)
			add(world.logs, { level = level, tag = tag, text = string.format(format, ...) })
		end
	end
	return stub
end

local function renderer_of(world)
	local renderer = {}
	function renderer.template_rows(name)
		add(world.templates, name)
		return world.separator
	end
	function renderer.choice_row(name, command, handlers, getters)
		local row = { name = name, command = command, handlers = handlers, getters = getters, items = { "item" } }
		world.choices[name] = row
		return row
	end
	function renderer.command_row(name, command, handlers, getters)
		world.source_command = { name = name, command = command, handlers = handlers, getters = getters }
		return world.source_row
	end
	function renderer.command_caption_receiver(menu, id)
		add(world.caption_asked, menu .. "/" .. id)
		return function()
			if world.on_receive then return world.on_receive() end
			return "Uninstall title"
		end, function() return world.caption_current() end
	end
	function renderer.build(name, label, a, b, ctx, providers)
		world.built = { name = name, label = label, ctx = ctx, providers = providers, extra = { a, b } }
		return world.built_rows
	end
	function renderer.group_row(level, id, rows, getters)
		return { level = level, id = id, rows = rows, getters = getters }
	end
	return renderer
end

local function source_ports(world)
	package.loaded["menu.engine.frames.parent_source"] = {
		read = function(renderer, platform, id)
			add(world.reads, { renderer = renderer, platform = platform, id = id })
			local source = world.sources[math.min(#world.reads, #world.sources)]
			return source[1], source[2], source[3], source[4], source[5]
		end,
		dense = function(value, records)
			world.dense_asked = { value, records }
			return world.dense
		end,
		unchanged = function(parent, fields)
			world.unchanged_asked = { parent, fields }
			return world.unchanged
		end,
	}
end

local function page_ports(world)
	package.loaded["updater.ui.changelog.bridge"] = {
		push_subscribed_channel = function(id) add(world.pushed_channels, id) end,
		set_pending_install_observer = function(observer) world.observer = observer end,
		pending_install = function() return world.pending end,
		complete_pending_install = function() world.completions = world.completions + 1 end,
	}
	package.loaded["updater.ui.update_check"] = {
		open = function(ctx) world.opened = ctx; return world.open_answer end,
		download_offered = function(...) world.offered = { ... } end,
	}
end

local function dialog_ports(world)
	package.loaded["menu.ui.builder.dialogs"] = {
		_fill = function(text, placeholder, value) return text .. "|" .. placeholder .. "=" .. value end,
		shell_quote = function(text) return "'" .. text .. "'" end,
		show_error = function(text, title) add(world.errors_shown, { text, title }) end,
		plain_markup = function(text) return "plain:" .. text end,
		ask_yes_no = function(title, text, yes, no) world.asked = { title, text, yes, no }; return world.confirm end,
	}
	package.loaded["menu.ui.transactions.uninstall"] = { run = function(options) add(world.runs, options) end }
	package.loaded["onboarding.ui.menu_start_at_login"] = {
		toggle = function() world.toggles = world.toggles + 1; return world.toggle_answer end,
		snapshot = function()
			world.snapshots = world.snapshots + 1
			return world.startup
		end,
	}
	package.loaded["core.process.engine.system_commands"] = { path = function(name) return "/bin/" .. name end }
end

local function updater_of(world)
	local up = { TIMING = world.timing }
	function up.get_channel() return "dev" end
	function up.set_channel(id)
		add(world.sets, id)
		if world.on_set then return world.on_set() end
		return true
	end
	function up.get_check_interval() return world.interval end
	function up.set_check_interval(seconds)
		add(world.intervals, seconds)
		return world.store_answer
	end
	function up.start_background_checks() world.starts = world.starts + 1; return world.start_answer end
	function up.get_state() return world.state end
	function up.get_cached_release() return world.release end
	function up.get_menu_label() return "Check label" end
	function up.check_for_updates(channel, callback) world.checked = { channel = channel, callback = callback } end
	function up.current_version() return "1.0.0" end
	function up.check_record() return world.record end
	function up.releases_page_url() return "https://x.invalid/releases" end
	return up
end

local function fresh_world()
	local world = { texts = {}, separator = { "sep" }, dense = true, unchanged = true, built_rows = { "row" }, confirm = true,
		toggle_answer = true, state = "idle", interval = 3600, store_answer = true, start_answer = true,
		open_answer = true, completions = 0, toggles = 0, snapshots = 0, starts = 0,
		startup = { command_available = true, enabled = false },
		source_row = { label = "Source check" } }
	for _, list in ipairs({ "logs", "templates", "choices", "caption_asked", "reads", "pushed_channels",
		"errors_shown", "runs", "sets", "intervals", "executed" }) do
		world[list] = {}
	end
	local Paths = require("core.fs.engine.paths")
	local file = assert(io.open(Paths.shared("updater/data/defaults.json"), "rb"))
	world.timing = require("core.text.engine.json").decode(assert(file:read("*a"))).timing
	file:close()
	world.caption_current = function() return true end
	world.sources = { { {}, {}, {}, {}, {} } }
	world.sources[2] = world.sources[1]
	return world
end

--- Runs a body against a fresh provider and restores every replaced module.
--- @param body function(world)
--- @param prepare function|nil(world) Runs before the provider loads.
function M.with(body, prepare)
	local restore = helpers.keep_loaded(NAMES)
	local Installation = require("core.lifecycle.engine.installation")
	local is_source_run, execute, safe = Installation.is_source_run, os.execute, rawget(_G, "i18n_safe")
	local world = fresh_world()
	local ok, err = xpcall(function()
		Installation.is_source_run = function() return world.source_run == true end
		package.loaded["core.logger.engine.shim"] = logger(world)
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		package.loaded["updater.engine.version"] = { identity = function()
			return { kind = "release", version = "1.0.0", commit = "abc" }
		end }
		rawset(_G, "i18n_safe", function(key)
			if world.on_translate then world.on_translate(key) end
			return world.texts[key] or key
		end)
		world.renderer = renderer_of(world)
		package.loaded["menu.engine.manifest_menu"] = world.renderer
		source_ports(world)
		page_ports(world)
		dialog_ports(world)
		if prepare then prepare(world) end
		package.loaded["updater.ui.menu_about"] = nil
		world.about = require("updater.ui.menu_about")
		world.updater = updater_of(world)
		world.ctx = { updater = world.updater, on_menu_changed = function() world.redrawn = (world.redrawn or 0) + 1 end }
		if world.no_redraw then world.ctx.on_menu_changed = nil end
		if world.ctx_getters then world.ctx.state_getters = { mine = function() return "kept" end } end
		world.rows = function() return world.about._about_update_rows(world.ctx) end
		if world.after then world.after(world) end
		os.execute = function(command) add(world.executed, command); return true end
		body(world)
	end, debug.traceback)
	os.execute = execute
	Installation.is_source_run = is_source_run
	rawset(_G, "i18n_safe", safe)
	restore()
	if not ok then error(err, 0) end
end

--- The first row whose label starts with the text.
function M.row(rows, text)
	for _, row in ipairs(rows) do
		if type(row.label) == "string" and row.label:sub(1, #text) == text then return row end
	end
	return nil
end

return M
