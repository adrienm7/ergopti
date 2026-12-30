--- tests/support/menu/builder_world_mut.lua

--- ==============================================================================
--- MODULE: Menu Builder World
--- DESCRIPTION:
--- Loads the menu builder over doubles of the manifest renderer and of every
--- owner it asks, so a test reads the exact rows, callbacks and arguments the
--- builder hands over, and the order it asks for them in.
--- ==============================================================================

local Recorder = require("tests.support.menu.builder_recorder_mut")

local M = {}

local MODULE = "menu.ui.builder.builder"

--- Calls every reader of a table and keeps its answers.
--- @param readers table Name -> function or value.
--- @return table answers
local function read_all(readers)
	local answers = {}
	for name, reader in pairs(readers) do
		if type(reader) == "function" then answers[name] = reader() else answers[name] = reader end
	end
	return answers
end

--- The manifest renderer double: every row names what it was asked.
--- @param f table The fixture.
--- @param event function Records one event.
--- @param answer function Reads the answer the test set.
--- @return table renderer
local function renderer_double(f, event, answer)
	local renderer = {}
	f.renderer = renderer
	function renderer.top_level_separator_receiver()
		event("factory")
		if f.no_receiver then return nil end
		return function(row)
			if row == "current" then return f.current end
			event("boundary")
			if f.no_boundary then return nil end
			return { separator = true, of = row }
		end, f.declared or f.root.top_level
	end
	function renderer.render_rows(rows, id)
		event("render " .. id)
		if id == "top_level" then
			f.items = rows
			f.rendered = { { title = "rendered" } }
			return f.rendered
		end
		return { "rendered", id, rows }
	end
	function renderer.get_root() return f.root end
	function renderer.get_array(key) return f.root[key] or {} end
	function renderer.group_receiver(menu, id)
		if f.refused["receiver " .. menu .. " " .. id] then return nil end
		return function(child, getters)
			f.parent_getters = getters
			if f.refused["parent " .. id] then return nil end
			return { group = id, menu = menu, child = child, getters = read_all(getters) }
		end
	end
	function renderer.template_rows(key, commands, getters, children)
		if f.refused[key] then return nil end
		return { { template = key, commands = commands, getters = read_all(getters), children = read_all(children) } }
	end
	function renderer.command_row(menu, id, commands)
		if f.refused[id] then return nil end
		return { command = id, menu = menu, run = commands[id] }
	end
	function renderer.check_row(menu, id, commands, getters)
		if f.refused[id] then return nil end
		return { check = id, menu = menu, run = commands[id], getters = getters }
	end
	function renderer.group_row(menu, id, child, getters)
		if f.refused["group " .. id] then return nil end
		return { group = id, menu = menu, child = child, getters = getters }
	end
	function renderer.status_rows(menu, id, status)
		if f.refused[status] then return nil end
		return { { status = status, of = menu .. "." .. id } }
	end
	function renderer.build(key, category, actions, groups, ctx, providers)
		f.built[key] = { category = category, actions = actions, groups = groups, ctx = ctx, providers = providers }
		if f.on["build " .. key] then f.on["build " .. key]() end
		return answer("build " .. key, { { title = key } })
	end
	function renderer.native_composition(key)
		event("composition " .. key)
		if f.refused[key] then return nil end
		return function(parts)
			f.compositions[key] = parts
			return answer("composed", true)
		end
	end
	return renderer
end

--- The doubles of every owner the builder asks while it generates.
--- @param f table The fixture.
--- @param event function Records one event.
--- @param answer function Reads the answer the test set.
--- @param logger table
--- @param renderer table
--- @return table doubles Module name -> double.
local function owner_doubles(f, event, answer, logger, renderer)
	return {
		["core.logger.engine.logger"] = logger,
		["menu.engine.manifest_menu"] = renderer,
		["metrics.engine.perf.phase_stats"] = {
			now = function() f.ticks = f.ticks + 1; return f.ticks end,
			stop = function(name, started) return name .. " from " .. started end,
		},
		["core.fs.engine.paths"] = { shared = function(relative) return "/shared/" .. relative end },
		["core.i18n.engine.i18n"] = {
			get = function(key) return f.texts[key] or key end,
			decorate_section = function(text) return "[" .. text .. "]" end,
		},
		["core.timing.engine.timings"] = { sec = function(section, key) return section .. "." .. key end },
		["hotstrings.ui.menu.counter"] = {
			count_all = function(ctx, bound) f.counted = { ctx = ctx, bound = bound }; return f.counts end,
			fmt_grand = function(count) return "#" .. count end,
		},
		["hotstrings.ui.menu.status"] = { read = function(keymap, paused)
			f.status_asked = { keymap = keymap, paused = paused }
			return f.status, f.signature
		end },
		["menu.ui.title_status"] = {
			new_watch = function(name, interval, options)
				f.watch_made = { name, interval, options }
				return { watch = function(painted, read, repaint)
					f.watches[#f.watches + 1] = { painted = painted, read = read, repaint = repaint }
				end }
			end,
			decorate = function(row, status) row.status = status; return row end,
		},
		["menu.ui.keyboard.keymap_lifecycle"] = {
			ensure_started = function(ctx, reason) event("start " .. reason); f.switched_ctx = ctx; return f.started end,
			ensure_stopped = function(ctx, reason) event("stop " .. reason); f.switched_ctx = ctx; return f.started end,
		},
		["menu.ui.builder.canvas_badge"] = {
			measure_rows_in = function(font) event("measure"); f.measured_in = font; answer("measure") end,
			prepend_to = function(rows, ctx, on_click, drawn)
				event("badge")
				f.badge = { rows = rows, ctx = ctx, click = on_click, drawn = drawn }
				return answer("badge", 120)
			end,
		},
		["menu.ui.builder.shortcut_hint"] = {
			preview = function(rows, control, font)
				event("preview")
				f.previewed = { rows = rows, control = control, font = font }
				return answer("preview", "drawn titles")
			end,
			decorate = function(rows, control, layout)
				event("hints")
				f.hinted = { rows = rows, control = control, layout = layout }
			end,
		},
		["menu.ui.builder.reading_font"] = {
			font = function() event("font"); return answer("font") end,
			apply = function(rows, options) event("restyle"); f.restyled = { rows, options }; answer("restyle") end,
		},
		["core.text.engine.toml_codec.codec"] = { decode = function(text)
			event("decode " .. text)
			return f.index
		end },
		["_generated.locale_table"] = { { code = "fr", flag = "FR", name = "Français" }, { code = "de", flag = "DE", name = "Deutsch" } },
	}
end

--- Runs a body over a fresh builder.
--- @param body function Receives the fixture.
function M.with_builder(body)
	local recorder = Recorder.new("builder")
	local f = { take = recorder.take, note = recorder.note, logger = recorder.logger, on = {}, refused = {}, answers = {},
		built = {}, compositions = {}, current = true, started = true, texts = {}, ticks = 0, watches = {},
		ctx = { state = {}, hotfiles = {} }, mods = {}, actions = {} }
	f.root = { top_level = {}, debug_menu = {}, configuration_menu = {} }
	f.counts = { common = 1, personal = 2, ext = 3, ergopti = 4, grand = 10, has_grand = true, has_personal = true,
		has_ext = false, has_ergopti = false, ext_details = {}, group_counts = {} }
	f.index = { languages = { order = {} } }

	--- Records one event and lets the test act on it.
	local function event(name)
		recorder.note(name)
		if f.on[name] then f.on[name]() end
	end
	f.event = event
	--- A double answering f.answers[name], or raising { raises = message }.
	local function answer(name, default)
		local value = f.answers[name]
		if type(value) == "table" and value.raises then error(value.raises, 0) end
		if value ~= nil then return value or nil end
		return default
	end

	local doubles = owner_doubles(f, event, answer, recorder.logger, renderer_double(f, event, answer))
	--- Adds the doubles of the owners a row asks only when it is built or clicked.
	function f.provide(modules)
		for name, double in pairs(modules) do package.loaded[name] = double end
	end
	local lazy = {}
	for _, name in ipairs(M.LAZY) do lazy[name] = false end
	for name in pairs(lazy) do doubles[name] = false end

	--- Generates the menu.
	function f.generate() return f.builder.generate(f.ctx, f.mods, f.actions) end
	--- Generates a menu declaring one row and answers the rows its builder gave.
	function f.rows_of(entry)
		f.root.top_level = { type(entry) == "table" and entry or { id = entry } }
		f.generate()
		return f.items
	end

	local open = io.open
	io.open = function(path, mode)
		if path:sub(1, 8) ~= "/shared/" then return open(path, mode) end
		event("open " .. path .. " " .. mode)
		if f.no_index then return nil end
		return { read = function(_, format) return "index " .. format end, close = function() event("close") end }
	end
	local ok, err = xpcall(function()
		Recorder.with_hs({}, function()
			Recorder.with_modules({ MODULE }, doubles, function()
				for name in pairs(lazy) do package.loaded[name] = nil end
				f.builder = require(MODULE)
				body(f)
			end)
		end)
	end, debug.traceback)
	io.open = open
	if not ok then error(err, 0) end
end

-- Owners a row requires when it is built or clicked; a test provides the ones it reads.
M.LAZY = {
	"core.ui.engine.window_opener", "hotstrings.ui.menu.language_rows", "dictionary.menu_rows",
	"hotstrings.ui.menu.typography_rows", "menu.ui.keyboard_map", "layouts.ui.layout_manager", "layouts.ui.ergotype",
	"core.network.proxy_override", "updater.adapters.update_launcher", "updater.engine",
	"onboarding.ui.permission_dialog.assistant", "core.lifecycle.engine.shutdown.quit_confirmation",
	"core.ui.engine.dock_icon", "core.ui.engine.webview.reading_font", "core.ui.engine.webview.reading_spacing",
	"diagnostics.ui.healthcheck", "core.logger.engine.level_setting", "menu.engine.manifest_reader",
	"diagnostics.ui.log_export", "diagnostics.ui.field_check", "ai.ui.benchmark", "diagnostics.ui.healthcheck.report",
	"diagnostics.ui.error_dialog",
}

return M
