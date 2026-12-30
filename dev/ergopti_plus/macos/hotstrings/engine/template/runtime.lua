--- hotstrings/engine/template/runtime.lua

--- ==============================================================================
--- MODULE: Template Runtime (macOS)
--- DESCRIPTION:
--- Owns the one template executor of the macOS driver and the load-time check of
--- the keys macOS cannot press. The executor
--- (hotstrings/engine/template/executor.lua) is built on first use over the real
--- collaborators: the shared engine and registry, the providers over the desktop
--- adapter (hotstrings/adapters/template_desktop.lua), the counters file in the
--- configuration folder, the timer scheduler and the keymap token emitter.
---
--- FEATURES & RATIONALE:
--- 1. One owner: the expander asks `executor()`, the loader asks `admit`; a test
---    replaces the executor with `install` and removes it with `reset`.
--- 2. Lazy: nothing is read until the first template entry loads or fires, so a
---    user without a template pays nothing at boot.
--- 3. Duplicate installation is refused, as for every stateful module.
--- ==============================================================================

local M = {}

local _executor = nil
local _keys = nil
-- The window of the choices, given by the boot: the engine never requires a window.
local _palette = nil

--- The key resolver over the shared send-input vocabulary.
--- @return table keys
local function keys()
	if _keys == nil then
		_keys = require("hotstrings.engine.template.keys").new(require("hotstrings.engine.expander.utils").send_vocabulary())
	end
	return _keys
end

--- The real counters file of the configuration folder.
--- @return table store
local function counters()
	local FileSystem = require("core.fs.adapters.file_system")
	local Json = require("core.fs.adapters.json_codec")
	local Counters = require("hotstrings.engine.template.counters")
	return Counters.new({
		path = function()
			return (require("settings.engine.paths").get_config_dir():gsub("/+$", "")) .. "/" .. Counters.FILE_NAME
		end,
		read = function(path)
			local content, status = FileSystem.read_with_status(path)
			return content, status
		end,
		write = function(path, content) return FileSystem.write(path, content) == true end,
		encode = Json.encode,
		decode = Json.decode,
	})
end

--- Builds the real executor.
--- @return table executor
local function build()
	local Desktop = require("hotstrings.adapters.template_desktop")
	local TemplateEntry = require("hotstrings.engine.template.entry")
	local engine = TemplateEntry.shared_engine(require("core.fs.engine.paths").shared,
		require("core.fs.engine.file_head").read)
	local Timings = require("core.timing.engine.timings")
	local utils = require("hotstrings.engine.expander.utils")
	return require("hotstrings.engine.template.executor").new({
		engine = engine,
		providers = require("hotstrings.engine.template.providers").new(Desktop, engine.limits),
		keys = keys(),
		counters = counters(),
		timer = require("core.events.timer_scheduler"),
		emit_tokens = utils.emit_tokens,
		caret_steps = require("keyboard.engine.composed_text").count,
		desktop = Desktop,
		clock = { now = function() return os.date("*t") end, time = os.time },
		language = Desktop.lang,
		random = M.random,
		secure_random = require("core.crypto.engine.os_random").integer,
		secure_field = function() return (utils.is_secure_field()) end,
		deadline_sec = Timings.sec("hotstrings", "template_prefetch_deadline_ms"),
		translate = function(key) return require("core.i18n.engine.i18n").get(key) end,
		notice = function(text) require("platform.system.notifier").send(text, { kind = "warn" }) end,
	})
end

--- The template executor, built on first use.
--- @return table executor
function M.executor()
	if _executor == nil then _executor = build() end
	return _executor
end

--- The generator of the draws that are not secret: which result, which hotstring.
M.random = math.random

--- Takes the result an entry types now: the entry itself, or one drawn from several.
--- @param compiled table The mapping's compiled template.
--- @return table taken
--- @return function typed Call it once the text landed.
function M.take(compiled)
	return require("hotstrings.engine.template.results").take(compiled, M.random)
end

--- Checks a compiled template against what macOS can press, when its entry loads.
--- @param compiled table A successful template compile result.
--- @return boolean admitted
--- @return table|nil refusal { reason, name }
function M.admit(compiled)
	local Executor = require("hotstrings.engine.template.executor")
	for _, result in ipairs(compiled.results or { compiled }) do
		local admitted, refusal = Executor.admit(result, keys())
		if not admitted then return false, refusal end
	end
	return true
end

--- Gives the engine the window that shows a choice (hotstrings/ui/hotstring_palette.lua).
--- @param load_palette function () -> module, called at the first choice.
function M.set_palette(load_palette)
	assert(type(load_palette) == "function", "the template runtime needs the palette's loader")
	_palette = load_palette
end

--- The window that shows a choice.
--- @return table palette { catalogue, open, choose }
function M.palette()
	return assert(_palette, "the boot gave the template runtime no palette")()
end

--- Installs a prepared executor (the unit tests).
--- @param executor table
function M.install(executor)
	assert(_executor == nil, "the template executor is already installed")
	_executor = executor
end

--- A guard that says whether a template expansion is still wanted: no physical key,
--- no suspension of the engine, no stop or reload and no change of the focused
--- field since the trigger was typed. Call it when the trigger fires.
--- @param state table The expander's shared state (lifecycle_generation, last_key_time, processing_paused).
--- @param utils table The keymap utilities (capture_text_destination, owns_text_destination).
--- @return function current fn() -> true, or false and the reason
function M.guard(state, utils)
	local generation, key_time = state.lifecycle_generation, state.last_key_time
	local destination = utils.capture_text_destination()
	return function()
		if state.lifecycle_generation ~= generation then return false, "driver_stopped" end
		if state.processing_paused == true then return false, "paused" end
		if state.last_key_time ~= key_time then return false, "new_input" end
		if destination and not utils.owns_text_destination(destination) then return false, "focus_changed" end
		return true
	end
end

--- Stops every running template sequence (the driver stops or pauses).
--- @param reason string
function M.stop(reason)
	if _executor then _executor.stop(reason) end
end

--- Forgets the executor and the key resolver (the unit tests, a reload).
function M.reset()
	_executor, _keys = nil, nil
end

return M
