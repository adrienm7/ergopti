--- tests/support/shortcuts/menu_utils_fixture.lua

--- ==============================================================================
--- MODULE: Menu Shortcut Utils Fixture
--- DESCRIPTION:
--- Loads the real menu shortcut helpers over scripted native dialogs and records
--- everything the user would be shown: prompts, lists, alerts and log records.
--- ==============================================================================

local M = {}

local OWNED = {
	"shortcuts.ui.menu.utils", "core.ui.engine.dialog_util", "core.i18n.engine.i18n",
	"core.logger.engine.logger", "platform.input.send_input", "menu.engine.native_presentation",
	"shortcuts.adapters.apple_shortcuts_native", "shortcuts.adapters.apple_shortcuts_cli",
	"shortcuts.engine.workflows", "gestures.engine.actions", "gestures.engine.actions_aux_owner",
	"shortcuts.engine.ai_actions", "_generated.action_catalogue",
}

--- Returns the next scripted answer of one dialog kind.
local function take(queue, kind)
	local answer = table.remove(queue, 1)
	assert(answer ~= nil, "unexpected " .. kind .. " dialog")
	return answer
end

--- Builds the dialog stand-in. Answers are consumed in order:
--- text = { { "save", typed } | { "cancel" } | { "raise" } }, choose = { index | false }.
local function dialogs(seen, script)
	local Dialog = {}
	function Dialog.text_prompt(title, message, prior, ok, cancel)
		seen.text[#seen.text + 1] = { title = title, message = message, prior = prior, ok = ok, cancel = cancel }
		local answer = take(script.text, "text")
		if answer[1] == "raise" then error("native dialog failed") end
		if answer[1] == "save" then return ok, answer[2] end
		return cancel, answer[2]
	end
	function Dialog.choose(title, message, labels, cancel, ok)
		seen.choose[#seen.choose + 1] = { title = title, message = message, labels = labels, cancel = cancel, ok = ok }
		return take(script.choose, "choose") or nil
	end
	function Dialog.block_alert(title, message, button, second, style)
		seen.alerts[#seen.alerts + 1] = { title = title, message = message, button = button, second = second, style = style }
		return button
	end
	function Dialog.choose_application(prompt, title)
		seen.application = { prompt = prompt, title = title }
		return script.application
	end
	function Dialog.choose_path(prompt, title, start)
		seen.path = { prompt = prompt, title = title, start = start }
		return script.path
	end
	return Dialog
end

--- Builds a logger stand-in that keeps every formatted record with its level.
local function recording_logger(seen)
	return setmetatable({}, { __index = function(_, level)
		return function(module, message, ...)
			seen.logs[#seen.logs + 1] = { level = level, module = module, text = string.format(message, ...) }
		end
	end })
end

--- Runs one case over freshly loaded helpers and restores every module.
--- @param options table { script?, texts? (locale overrides), modules? (stand-ins by module name) }
--- @param body function body(utils, seen)
function M.run(options, body)
	local saved = {}
	for _, name in ipairs(OWNED) do saved[name] = package.loaded[name] end
	local seen = { text = {}, choose = {}, alerts = {}, logs = {}, presentation = {} }
	local script = options.script or {}
	script.text, script.choose = script.text or {}, script.choose or {}
	local texts = options.texts or {}
	local ok, failure = xpcall(function()
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		package.loaded["core.ui.engine.dialog_util"] = dialogs(seen, script)
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return texts[key] or key end }
		package.loaded["core.logger.engine.logger"] = recording_logger(seen)
		package.loaded["platform.input.send_input"] = {
			KINDS = { send_text = true, send_key = true, send_shortcut = true },
		}
		package.loaded["menu.engine.native_presentation"] = {
			prepare = function(id, kind)
				seen.presentation[#seen.presentation + 1] = { id = id, kind = kind }
				return script.receipt
			end,
			title = function(receipt)
				assert(receipt == script.receipt, "foreign presentation receipt")
				local title = table.remove(script.titles, 1)
				return title or nil
			end,
		}
		for name, module in pairs(options.modules or {}) do package.loaded[name] = module end
		body(require("shortcuts.ui.menu.utils"), seen)
		assert(#script.text == 0 and #script.choose == 0, "a scripted dialog answer was never asked for")
	end, debug.traceback)
	for _, name in ipairs(OWNED) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end

--- Whether a record of that level containing that text was logged by the module.
--- @param seen table The observations of one case.
--- @param level string Logger variant.
--- @param text string Plain fragment of the formatted message.
--- @return boolean
function M.logged(seen, level, text)
	for _, record in ipairs(seen.logs) do
		if record.level == level and record.module == "menu.shortcut_utils" and record.text:find(text, 1, true) then
			return true
		end
	end
	return false
end

return M
