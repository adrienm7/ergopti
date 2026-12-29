--- tests/unit/shortcuts/engine/sequences/sequences_adapter_world.lua

--- ==============================================================================
--- MODULE: Sequence adapter world (test support)
--- DESCRIPTION:
--- The macOS sequence adapter over a real config.toml, a recording clock,
--- keystroke, tooltip and logger, and a keyboard module each case can answer
--- for. Everything is put back after the case.
--- ==============================================================================

local Shared = require("tests.lua.shortcuts.sequences_world")

local M = {}

M.LEFT_SHIFT, M.LEFT_CTRL, M.RIGHT_SHIFT = 56, 59, 60

-- keycode -> what hs.keycodes.map names it under the test layout.
local MAP = { [8] = "c", [40] = "k", [1] = "s", [53] = "escape", [49] = "space", [27] = "_" }

local function ports(w, replace)
	replace("settings.engine.paths", { get = function(key)
		assert(key == "ConfigTomlPath", "the adapter reads config.toml only")
		return w.path
	end })
	replace("core.i18n.engine.i18n", { get = function(key) return key end })
	replace("core.ui.ui.tooltip", {
		show = function(text, ...)
			w.shown[#w.shown + 1] = text
			w.show_options = { ... }
			return w.tooltip_accepts
		end,
		capture_cleanup = function() return function() w.hidden = w.hidden + 1 end end,
	})
	replace("shortcuts.engine.keyboard_shortcuts", { get_assignments = function() return w.slots end })
	replace("keyboard.engine", w.keyboard)
	replace("keyboard.engine.capsword_reports", { running = function() return w.capsword end,
		action = function() end, key = function() end, chord = function() end })
	replace("core.timing.engine.deferred_work", { after = function(delay, fn)
		w.queue[#w.queue + 1] = { at = w.now + delay * 1000, fn = fn }
		return true
	end })
	local logger = {}
	for _, level in ipairs({ "debug", "info", "warn", "error", "start", "success", "done", "trace" }) do
		logger[level] = function(tag, message, ...) w.logs[#w.logs + 1] = { level, message:format(...), tag } end
	end
	replace("core.logger.engine.logger", logger)
end

local function dependencies(w)
	return {
		execute = function(action, binding) w.executed[#w.executed + 1] = action .. "@" .. binding end,
		press = function(key, modifiers) w.pressed[#w.pressed + 1] = table.concat(modifiers, "+") .. "+" .. key end,
		notify = function(title, message) w.notices[#w.notices + 1] = { title, message } end,
		app = function() return w.app end,
		active = function() return w.active end,
		action_label = function(action) return "<" .. action .. ">" end,
	}
end

local function gestures(w)
	function w.advance(to) Shared.advance(w, to) end
	function w.flags(code, flags, at)
		if at then w.advance(at) end
		w.sequences.on_flags_changed(code, flags or {})
	end
	--- One lone tap of a modifier key: down with its flag, up 40 ms later.
	function w.tap(code, flag, at)
		w.flags(code, { [flag] = true }, at)
		w.flags(code, {}, at + 40)
	end
	function w.down(code, flags, is_repeat)
		local saved = hs.keycodes.map
		hs.keycodes.map = MAP
		local consumed = w.sequences.on_key_down(code, flags or {}, is_repeat)
		hs.keycodes.map = saved
		return consumed
	end
	function w.decides(code, flags)
		local saved = hs.keycodes.map
		hs.keycodes.map = MAP
		local decided = w.sequences.decides(code, flags)
		hs.keycodes.map = saved
		return decided
	end
	--- Both Shift-side and Control keys pressed and let go together.
	function w.release_pair(first, second, at, between)
		local flag = { [M.LEFT_SHIFT] = "shift", [M.RIGHT_SHIFT] = "shift", [M.LEFT_CTRL] = "ctrl" }
		w.flags(first, { [flag[first]] = true }, at)
		w.flags(second, { [flag[first]] = true, [flag[second]] = true }, at + 10)
		if between then between() end
		w.flags(first, flag[first] ~= flag[second] and { [flag[second]] = true } or { [flag[second]] = true }, at + 60)
		w.flags(second, {}, at + 70)
	end
end

--- Runs a body over a started adapter.
--- @param config string The config.toml body.
--- @param setup function|nil (w) before start.
function M.run(config, body, setup)
	local replace, put_back = Shared.replacements()
	local w = { executed = {}, pressed = {}, notices = {}, shown = {}, logs = {}, queue = {}, slots = {},
		now = 1000, hidden = 0, regenerated = 0, active = true, capsword = false, tooltip_accepts = true,
		claims = {} }
	w.keyboard = {
		claims_tap = function(id) return w.claims[id] == true end,
		get_enabled = function() return w.enabled ~= false end,
		regenerate = function() w.regenerated = w.regenerated + 1 end,
	}
	local absolute_time = hs.timer.absoluteTime
	local saved_init = package.loaded["keyboard.engine.init"]
	package.loaded["keyboard.engine.init"] = nil
	local ok, reason = pcall(function()
		w.path = Shared.config_file(config)
		if setup then setup(w) end
		ports(w, replace)
		hs.timer.absoluteTime = function() return w.now * 1000000 end
		package.loaded["shortcuts.engine.sequences"] = nil
		w.sequences = require("shortcuts.engine.sequences")
		w.deps = dependencies(w)
		gestures(w)
		if not w.unstarted then w.sequences.start(w.deps) end
		body(w)
	end)
	if w.sequences then w.sequences.stop() end
	package.loaded["shortcuts.engine.sequences"] = nil
	package.loaded["keyboard.engine.init"] = saved_init
	hs.timer.absoluteTime = absolute_time
	put_back()
	os.remove(w.path)
	if not ok then error(reason, 0) end
end

return M
