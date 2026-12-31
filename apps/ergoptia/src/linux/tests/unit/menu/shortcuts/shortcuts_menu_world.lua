--- tests/unit/menu/shortcuts/shortcuts_menu_world.lua

--- ==============================================================================
--- MODULE: Shortcuts Menu World (Linux) Fixture
--- DESCRIPTION:
--- Builds the shortcuts submenu over the real manifest and the real shared
--- renderer, with recording doubles for the engines, dialogs and windows its
--- rows reach. Every translated text reads « <locale key> », so a case names the
--- row a user sees without depending on one language.
---
--- FEATURES & RATIONALE:
--- 1. An engine can be made unloadable (BROKEN) and a manifest template withdrawn:
---    the submenu has to survive both, and neither happens on a sound install.
--- 2. Every module loaded while a world is open is forgotten with it, so no
---    double outlives its case.
--- ==============================================================================

local M = {}

--- Stands for a module whose load raises.
M.BROKEN = setmetatable({}, { __name = "broken" })

local MODULE = "shortcuts.ui.menu.shortcuts"
local RENDERER = "menu.engine.manifest_menu"
local I18N = {
	-- The one shared text whose placeholders the renderer reads.
	get = function(key) return key == "common.label_value" and "{1}: {2}" or "<" .. tostring(key) .. ">" end,
	section = function(key) return "== " .. tostring(key) .. " ==" end,
}

-- The world the shared logger double writes to: the renderer keeps the logger
-- it was bound with, whichever world is open.
local current = nil
local Logger = {}
for _, level in ipairs({ "trace", "debug", "info", "start", "success", "done", "warn", "error" }) do
	Logger[level] = function(tag, format, ...)
		if current then
			current.lines[#current.lines + 1] = level .. "|" .. tag .. "|" .. string.format(format, ...)
		end
	end
end

--- The translated text of a key.
M.T = I18N.get
--- The translated header of a key.
M.H = I18N.section

--- A shortcuts manager with the whole surface the submenu reads.
--- @param w table World.
--- @return table
local function shortcuts_manager(w)
	local state = { enabled = true, caps = false, wrap = true, admitted = true, states = {}, custom = {} }
	w.manager = state
	local sc = {
		is_enabled = function() return state.enabled end,
		set_enabled = function(value) state.enabled = value; return true end,
		configuration_admitted = function() return state.admitted end,
		is_caps_word_active = function() return state.caps end,
		toggle_caps_word = function() state.caps = not state.caps; return true end,
		is_wrap_on_type_enabled = function() return state.wrap end,
		set_wrap_on_type_enabled = function(value) state.wrap = value; return true end,
		get_wrap_pair_list = function() return { M.PAREN, M.QUOTE, M.DASH } end,
		get_wrap_groups = function()
			return { { i18n = "wrap.brackets", pairs = { M.PAREN, M.QUOTE } }, { pairs = { M.DASH } } }
		end,
		get_wrap_choices = function() return { states = state.states, custom = state.custom } end,
	}
	function sc.commit_wrap_choices(change)
		local candidate = { wrap_symbol_states = {}, custom_wrap_symbols = {} }
		for key, value in pairs(state.states) do candidate.wrap_symbol_states[key] = value end
		for index, pair in ipairs(state.custom) do candidate.custom_wrap_symbols[index] = pair end
		if change(candidate) ~= true then return false end
		state.states, state.custom = candidate.wrap_symbol_states, candidate.custom_wrap_symbols
		return true
	end
	for _, name in ipairs({ "transform_uppercase", "transform_lowercase", "transform_titlecase", "select_word",
		"select_line", "paste_plain" }) do
		sc[name] = function() w.note(name); return true end
	end
	return sc
end

-- Catalogue pairs: two on by default, one off until the user checks it.
M.PAREN = { left = "(", right = ")", enabled_by_default = true }
M.QUOTE = { left = '"', right = '"', enabled_by_default = true }
M.DASH = { left = "-", right = "-", enabled_by_default = false, show_codepoint = true }

--- The action catalogue the slots read their labels from.
--- @return table
local function gesture_engine(w)
	return {
		get_action_label = function(action) return "Action " .. action end,
		get_action_parameter = function() return nil end,
		get_action_parameter_spec = function() return nil end,
		execute_action = function(id) w.note("execute " .. id); return true end,
	}
end

--- An owner of slots bound to actions: keyboard slots, tap keys, script chords.
--- @param w table World.
--- @param scope string Binding scope.
--- @param bound table Slot to action.
--- @return table
local function slot_owner(w, scope, bound)
	return {
		get_action = function(slot) return bound[slot] end,
		set_action = function(slot, action)
			w.note("set " .. scope .. " " .. slot .. " " .. action)
			bound[slot] = action
			return true
		end,
		binding_id = function(slot) return scope .. "__" .. slot end,
	}
end

--- The doubles of the shortcut engines.
--- @param w table World.
--- @return table modules
local function engines(w)
	local keyboard = slot_owner(w, "keyboard", { primary_a = "copy" })
	keyboard.SLOT_GROUPS = { { prefix = "primary_", add_key = "ctrl_add" }, { prefix = "meta_" } }
	keyboard.available_slots = function(prefix)
		return prefix == "primary_" and { "primary_a", "primary_b" } or { "meta_star" }
	end
	keyboard.get_slot_label = function(slot, reason) return "Slot " .. slot .. (reason and " (" .. reason .. ")" or "") end
	keyboard.get_group_label = function(group) return "Group " .. group.prefix end
	keyboard.star_slot_decision = function(admission) w.star_admission = admission; return { reason = "no_key" } end
	local taps = slot_owner(w, "tap", { digit1 = "none", digit2 = "paste" })
	taps.keys = function() return { { id = "digit1" }, { id = "digit2" } } end
	taps.display_name = function(id, layout, labels)
		w.tap_layout, w.tap_labels = layout, labels
		return "Tap " .. id
	end
	local chords = slot_owner(w, "script", { reload = "reload_action", pause = "none", quit = "none" })
	w.chords_on = true
	chords.slots = function() return { { id = "reload" }, { id = "pause" }, { id = "quit" } } end
	chords.chords_enabled = function() return w.chords_on end
	chords.set_chords_enabled = function(value) w.chords_on = value; return true end
	return {
		["shortcuts.engine.keyboard_shortcuts"] = keyboard,
		["shortcuts.engine.tap_keys"] = taps,
		["shortcuts.engine.script_chords"] = chords,
		["gestures.engine.manager"] = gesture_engine(w),
		["layouts.adapters.keyboard_layout"] = { name = "layout" },
		["shortcuts.engine.scope"] = { apply = function(mode, scope)
			w.note("scope " .. mode .. " " .. tostring(scope))
			return w.scope_outcome ~= false
		end },
		["shortcuts.engine.key_combinations"] = { is_enabled = function() return w.pairs_on ~= false end },
		["keyboard.ui.menu_key_combinations"] = {
			build = function(ctx, ui) w.pair_ctx, w.pair_ui = ctx, ui; return { { title = "Pairs" } } end,
			assigned_count = function(ctx) w.count_ctx = ctx; return 7 end,
		},
		["shortcuts.engine.sequences"] = { release_pairs = function() return "release pairs" end },
		["shortcuts.engine.layout_switch"] = { meets = function(bound) w.met = bound; return w.layout_switch == true end },
		["shortcuts.engine.actions.auto_click"] = { preset_rows = function() return { {}, {}, {} } end },
		["shortcuts.engine.personal_features"] = {
			is_initialised = function() return w.parts ~= nil end,
			rows = function() return w.parts end,
			toggle = function(name) w.note("part " .. name); return "toggled" end,
		},
		["shortcuts.engine.chatgpt"] = {
			get_url = function() return "https://chat.example/" end,
			set_url = function(url) w.note("url " .. url); return w.url_outcome ~= false end,
		},
		["shortcuts.ui.user_workflows_bridge"] = { open = function() w.note("workflows"); return "workflows" end },
		["shortcuts.ui.sequences_editor"] = { open = function() w.note("sequences"); return "sequences" end },
	}
end

--- The doubles of what ends CapsWord: one delimiter, one key kind, two pointers.
--- @param w table World.
--- @return table modules
local function caps_word(w)
	local settings = { terminators = { "space" }, idle_timeout_seconds = 5, key_kinds = { arrows = true, escape = false },
		pointer = { left_click = true, scroll = false, tilt = true } }
	w.caps_settings, w.caps_outcome = settings, true
	local function setter(name)
		return function(...)
			local words = { name }
			for index = 1, select("#", ...) do words[#words + 1] = tostring((select(index, ...))) end
			w.note(table.concat(words, " "))
			return w.caps_outcome
		end
	end
	return {
		["shortcuts.engine.caps_word_auto_off"] = {
			refresh = function() w.note("refresh"); return true end,
			settings = function() return settings end,
			enabled_count = function() return 4 end,
			set_terminator = setter("terminator"), set_idle_timeout_seconds = setter("idle"),
			set_key_kind = setter("key kind"), set_pointer = setter("pointer"),
			key_kind_rows = function()
				return { { kind = "arrows", label_key = "kind.arrows" }, { kind = "escape", label_key = "kind.escape" } }
			end,
			pointer_kind_rows = function()
				return { { kind = "left_click", label_key = "kind.left", available = true },
					{ kind = "scroll", label_key = "kind.scroll", available = true },
					{ kind = "tilt", label_key = "kind.tilt", available = false, reason_key = "kind.no_tilt" } }
			end,
		},
		["keyboard.engine.caps_word_auto_off"] = { terminator_rows = function()
			return { { key = "space", label_key = "end.space" }, { separator = true }, { key = "minus", label_key = "end.minus" } }
		end },
	}
end

--- The doubles of the dialogs, prompts and notices.
--- @param w table World.
--- @return table modules
local function windows(w)
	return {
		["core.logger.engine.shim"] = Logger,
		["core.i18n.engine.i18n"] = I18N,
		["core.ui.ui.text_prompt"] = {
			ask_async = function(title, prompt, initial, hidden, choices, on_answer, accept)
				w.asked[#w.asked + 1] = { title = title, prompt = prompt, initial = initial, hidden = hidden,
					choices = choices, answer = on_answer, accept = accept }
				return w.prompt_opens ~= false
			end,
			run = function(sequence)
				if w.sequence_raises then return false end
				w.sequence = coroutine.create(sequence)
				assert(coroutine.resume(w.sequence))
				return true
			end,
		},
		["menu.ui.builder.dialogs"] = {
			prompt_text_async = function(title, prompt, initial, on_answer)
				w.asked[#w.asked + 1] = { title = title, prompt = prompt, initial = initial, answer = on_answer }
				return w.prompt_opens ~= false
			end,
			show_error = function(message, title) w.errors[#w.errors + 1] = tostring(message) .. "|" .. tostring(title) end,
			plain_markup = function(text) return "plain(" .. text .. ")" end,
			open_action_picker = function() end,
			assign_parameterized_action = function(ctx, gestures, binding, action, assign, picked, on_done)
				w.assignment = { ctx = ctx, gestures = gestures, binding = binding, action = action, picked = picked, on_done = on_done }
				if w.assign_outcome ~= nil then return w.assign_outcome end
				return assign()
			end,
			slot_binding_rows = function(label, bound, binding, assign, ref)
				w.slots[binding] = { label = label, bound = bound, assign = assign, ref = ref }
				return { { label = "Choose " .. binding, action = function() return assign("cut", "value") end } }
			end,
		},
		["menu.ui.builder.feature_notice"] = {
			feature = function(label, enabled) w.notices[#w.notices + 1] = label .. "=" .. tostring(enabled) end,
		},
		["clipboard.ui.menu_history"] = { build = function(ctx, refused)
			w.copies = { ctx = ctx, refused = refused }
			return { { label = "Copies" } }
		end },
		["menu.ui.builder.keep_awake"] = { build = function() return { { title = "Presets" } } end },
		["settings.engine.publication.save_failure"] = {
			present = function(translate, show) show(translate("save.failed")); return true end,
		},
	}
end

local instance = nil

--- The real shared renderer, bound once to the doubled catalogue and logger.
--- @return table
local function renderer()
	if instance then return instance end
	local saved = {}
	for name, double in pairs({ ["core.i18n.engine.i18n"] = I18N, ["core.logger.engine.shim"] = Logger, [RENDERER] = false }) do
		saved[name] = { value = package.loaded[name] }
		package.loaded[name] = double or nil
	end
	local ok, loaded = pcall(require, RENDERER)
	for name, entry in pairs(saved) do package.loaded[name] = entry.value end
	instance = assert(ok and type(loaded) == "table" and loaded, loaded)
	return instance
end

--- The renderer as the submenu calls it: a template can be withdrawn, and the
--- context each menu was built with is kept.
--- @param w table World.
--- @return table
local function facade(w)
	local real, out = renderer(), {}
	for name, value in pairs(real) do out[name] = value end
	for _, name in ipairs({ "template_rows", "check_row", "command_row" }) do
		out[name] = function(key, ...)
			local replaced = w.templates[key]
			if replaced ~= nil then return replaced() end
			-- The commands follow the menu key, or the row id of a single row.
			w.commands[key], w.getters[key] = select(name == "template_rows" and 1 or 2, ...)
			return real[name](key, ...)
		end
	end
	out.build = function(key, category, handlers, groups, ctx, providers)
		w.contexts[key], w.categories[key] = ctx, category
		w.providers[key], w.groups[key] = providers, groups
		return real.build(key, category, handlers, groups, ctx, providers)
	end
	return out
end

--- What the assertions of a case use.
local function reading(w)
	--- Builds the submenu again and returns its rows.
	function w.build()
		w.row = w.menu.build(w.ctx)
		w.rows = type(w.row) == "table" and w.row.submenu or nil
		return w.rows
	end
	--- The row holding a title, at any depth.
	function w.find(title, rows)
		for _, row in ipairs(rows or w.rows or {}) do
			if row.title == title then return row end
			local nested = type(row.menu) == "table" and w.find(title, row.menu)
			if nested then return nested end
		end
		return nil
	end
	--- The titles of one list of rows, « * » after a ticked one, « ! » after a grayed one.
	function w.titles(rows)
		local out = {}
		for _, row in ipairs(rows) do
			out[#out + 1] = (row.title or row.label) .. (row.checked == true and "*" or "") .. (row.disabled and "!" or "")
		end
		return table.concat(out, "\n")
	end
	--- Clicks the row holding a title, as the tray does.
	function w.click(title, rows)
		local row = assert(w.find(title, rows), "no row « " .. title .. " » to click")
		return assert(row.fn, "the row « " .. title .. " » runs nothing")()
	end
	--- The recorded lines of one level.
	function w.logged(level)
		local out = {}
		for _, line in ipairs(w.lines) do
			if line:sub(1, #level + 1) == level .. "|" then out[#out + 1] = line:sub(#level + 2) end
		end
		return table.concat(out, "\n")
	end
	--- What the engines were asked since the last call.
	function w.took()
		local text = table.concat(w.calls, "\n")
		w.calls = {}
		return text
	end
end

--- Installs the doubles and the tray's translator for one body, then puts back
--- every loaded module, forgetting those the body loaded.
--- @param modules table Module name to double, or BROKEN.
--- @param body function
local function with_doubles(modules, body)
	local loaded, preload, global = {}, {}, rawget(_G, "i18n_safe")
	for name, value in pairs(package.loaded) do loaded[name] = value end
	for name, double in pairs(modules) do
		if double == M.BROKEN then
			preload[name] = { value = package.preload[name] }
			package.loaded[name], package.preload[name] = nil, function() error("unloadable " .. name) end
		else
			package.loaded[name] = double
		end
	end
	rawset(_G, "i18n_safe", I18N.get)
	local ok, detail = xpcall(body, debug.traceback)
	rawset(_G, "i18n_safe", global)
	for name, entry in pairs(preload) do package.preload[name] = entry.value end
	for name in pairs(package.loaded) do if loaded[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(loaded) do package.loaded[name] = value end
	return ok, detail
end

--- A world before anything is built in it.
--- @param options table See M.open.
--- @return table world
local function new_world(options)
	local w = { calls = {}, lines = {}, asked = {}, errors = {}, notices = {}, slots = {}, contexts = {}, categories = {},
		commands = {}, getters = {}, providers = {}, groups = {}, templates = options.templates or {}, redraws = 0, modules = {} }
	function w.note(text) w.calls[#w.calls + 1] = text end
	for _, group in ipairs({ engines(w), caps_word(w), windows(w), { [RENDERER] = facade(w) } }) do
		for name, double in pairs(group) do w.modules[name] = double end
	end
	w.modules["core.fs.engine.paths"] = setmetatable({ extension_roots = function() return {} end },
		{ __index = require("core.fs.engine.paths") })
	w.sc = shortcuts_manager(w)
	w.ctx = { shortcuts = w.sc, on_menu_changed = function() w.redraws = w.redraws + 1 end }
	reading(w)
	return w
end

--- Opens a world, builds the submenu in it and runs the body.
--- @param options table|nil { modules = name to double or BROKEN, templates = key to
---   function replacing its rows, ctx = context fields, setup = function(world, doubles) }.
--- @param body function Receives the world.
function M.open(options, body)
	options = options or {}
	local w, outer = new_world(options), current
	for name, value in pairs(options.ctx or {}) do w.ctx[name] = value end
	if options.setup then options.setup(w, w.modules) end
	for name, double in pairs(options.modules or {}) do w.modules[name] = double end
	current = w
	local ok, detail = with_doubles(w.modules, function()
		w.menu = assert(loadfile(assert(package.searchpath(MODULE, package.path))))()
		w.build()
		body(w)
	end)
	current = outer
	if not ok then error(detail, 0) end
end

return M
