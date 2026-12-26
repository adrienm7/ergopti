--- tests/support/hotstrings/menu_world/desk.lua

--- ==============================================================================
--- MODULE: Hotstring Menu World — Desk
--- DESCRIPTION:
--- The user's side of a hotstring menu: the dialogs it opens, the answers typed
--- into them, the notifications it posts, and the menu context whose saves and
--- redraws are counted.
---
--- FEATURES & RATIONALE:
--- 1. Answers are queued in the order the dialogs appear; a dialog that was
---    not expected fails the test instead of answering itself.
--- 2. Every doubled module is restored after the test, whatever it did.
--- ==============================================================================

local helpers = require("tests.helpers")
local Keymap = require("tests.support.hotstrings.menu_world.keymap")

local M = {}

local OWNED = {
	"core.ui.engine.dialog_util", "core.ui.engine.notifications", "core.timing.engine.deferred_work",
	"core.process.adapters.shell_runner", "hotstrings.engine.catalogue.config",
	"hotstrings.ui.menu.hotstrings", "hotstrings.ui.menu.management", "hotstrings.ui.menu.custom",
	"layouts.engine.layers.terminators", "layouts.engine.layers.terminators_catalogue",
	"menu.engine.manifest_menu",
}

-- A category delay store holding one value per category, as the override file does.
local function delay_store(desk)
	local store = { inherited = 0.75, overrides = {}, refuse = false }
	function store.resolve(category)
		local own = store.overrides[category]
		return { delay = own or store.inherited, has_override = own ~= nil, show_tooltip = true }
	end
	function store.set_override(category, _, _, value)
		if store.refuse then return false end
		store.overrides[category] = value
		return true
	end
	function store.clear_override(category)
		if store.refuse then return false end
		store.overrides[category] = nil
		return true
	end
	function store.get_user_override() return {} end
	desk.store = store
	return store
end

local function doubles(desk)
	package.loaded["core.ui.engine.dialog_util"] = {
		text_prompt = function(title, message, default, ok, cancel)
			desk.prompts[#desk.prompts + 1] = { title = title, message = message, default = default,
				ok = ok, cancel = cancel }
			local answer = table.remove(desk.answers, 1)
			assert(answer, "an unexpected prompt opened: " .. tostring(title))
			if answer.cancel then return cancel, default end
			return ok, answer[1]
		end,
		block_alert = function(title, message, first, second, third)
			desk.alerts[#desk.alerts + 1] = { title = title, message = message, buttons = { first, second, third } }
			local choice = table.remove(desk.choices, 1)
			return choice or first
		end,
	}
	package.loaded["core.ui.engine.notifications"] = {
		notify = function(title, body, kind) desk.notices[#desk.notices + 1] = { title, body, kind } end,
	}
	package.loaded["core.timing.engine.deferred_work"] = {
		after = function(_, body) desk.deferred[#desk.deferred + 1] = body return true end,
	}
	package.loaded["core.process.adapters.shell_runner"] = {
		open = function(path) desk.opened[#desk.opened + 1] = path return desk.open_answer end,
		run = function(command, arguments)
			desk.runs[#desk.runs + 1] = { command, arguments }
			return desk.open_answer
		end,
	}
	package.loaded["hotstrings.engine.catalogue.config"] = delay_store(desk)
end

--- Runs the work the menu deferred past its own click.
function M.drain(desk)
	local pending = desk.deferred
	desk.deferred = {}
	for _, body in ipairs(pending) do body() end
end

--- A menu context over a fresh engine double.
--- @param desk table
--- @return table ctx
local function context(desk)
	return {
		state = { delays = {}, trigger_char = "★", terminator_states = {}, custom_terminators = {}, hotstrings = {} },
		paused = false,
		keymap = desk.keymap,
		save_prefs = function()
			desk.saves = desk.saves + 1
			return desk.save_answer
		end,
		updateMenu = function() desk.redraws = desk.redraws + 1 end,
		notify_feature = function(label, on) desk.features[#desk.features + 1] = { label, on } end,
		applyTriggerChar = function(text) return text end,
		get_group_name = function(file) return file end,
		hotfiles = {},
		hotfile_paths = {},
	}
end

-- The echoing catalogue drops what a sentence is filled with, so the keys a test
-- reads the filled text of get a format here.
local function with_formats(desk, body)
	local I18n = require("core.i18n.engine.i18n")
	local get = I18n.get
	I18n.get = function(key, ...) return desk.formats[key] or get(key, ...) end
	local ok, err = xpcall(body, debug.traceback)
	I18n.get = get
	if not ok then error(err, 0) end
end

--- Runs `body(desk, ctx)` with the doubled user side, then restores every module.
--- @param body function
function M.run(body)
	helpers.with_fresh_modules(OWNED, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		for _, name in ipairs(OWNED) do package.loaded[name] = nil end
		local desk = { prompts = {}, answers = {}, alerts = {}, choices = {}, notices = {}, deferred = {},
			opened = {}, runs = {}, features = {}, saves = 0, redraws = 0, save_answer = true, open_answer = true }
		doubles(desk)
		desk.formats, desk.keymap = {}, Keymap.new()
		with_formats(desk, function() body(desk, context(desk)) end)
	end)
end

return M
