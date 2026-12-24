--- core/ui/ui/window_toggle.lua

--- ==============================================================================
--- MODULE: Web-View Window Toggle (macOS)
--- DESCRIPTION:
--- The one three-state rule behind the shared `open_*` window actions
--- (_shared/shortcuts/data/actions/actions.toml, group "UI"), so a single shortcut
--- both shows and dismisses an Ergopti page.
---
--- FEATURES & RATIONALE:
--- 1. Closed: the page's own opener runs, which opens and focuses it.
--- 2. Open but hidden or behind another window: ui_builder.force_focus
---    presents it. It is never closed, because the user may not see it; a
---    failed focus lookup therefore reads as "covered".
--- 3. Open and focused: the page's own close() runs, the same transaction as
---    its close button.
--- 4. No window state lives here. Each page module answers window() (its
---    current hs.webview or nil) and close(); this table only names them.
--- 5. Four openers need what only the menu session holds (the remap facade,
---    the update channel owner, the menu state, the AI menu's model context):
---    their owner registers them with set_opener(). A toggle that finds no
---    opener refuses loudly instead of opening a window without its context.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "window_toggle"

--- Every toggleable page: its module, the method that opens it when it needs
--- no session context, and the hook names when they differ from the default
--- window() / close().
local PAGES = {
	metrics_typing           = { module = "metrics.ui.metrics_typing", open = "show" },
	metrics_apps             = { module = "metrics.ui.metrics_apps", open = "show" },
	hotstring_editor         = { module = "hotstrings.ui.hotstring_editor", open = "open" },
	paths_editor             = { module = "settings.ui.menu.paths", open = "open_editor",
		window = "editor_window", close = "close_editor" },
	hotstrings_config_window = { module = "hotstrings.ui.hotstrings_config_window", open = "open" },
	layout_manager           = { module = "layouts.ui.layout_manager", open = "open" },
	typing_trainer           = { module = "layouts.ui.ergotype", open = "open" },
	keyboard_map             = { module = "keyboard.ui.keyboard_map", open = "open" },
	-- Ergopti Studio opened on the source's navigation layer (open_layer_editor).
	studio_nav               = { module = "layouts.ui.layout_manager", window = "editor_window", close = "close_editor" },
	model_browser            = { module = "ai.ui.model_browser" },
	changelog                = { module = "updater.ui.changelog" },
	healthcheck              = { module = "diagnostics.ui.healthcheck", close = "close_window" },
}
M.PAGES = PAGES

-- Openers registered by the owner of their session context, by page id.
local _openers = {}

-- What a page's shortcut does beyond toggling it, by page id.
local _shortcuts = {}

-- The presentation port, replaced only by tests.
local function default_ui_builder() return require("core.ui.ui.builder") end
local _ui_builder = default_ui_builder





-- =============================
-- =============================
-- ======= 1/ Public API =======
-- =============================
-- =============================

--- Registers the opener of a page that needs session context.
--- @param page string A PAGES id.
--- @param open_fn function Opens and focuses the page; returns true on success.
function M.set_opener(page, open_fn)
	if PAGES[page] == nil then error("window_toggle.set_opener: unknown page '" .. tostring(page) .. "'", 2) end
	if type(open_fn) ~= "function" then error("window_toggle.set_opener: opener must be a function", 2) end
	_openers[page] = open_fn
	Logger.debug(LOG, "Opener registered for page '%s'.", page)
end

--- Registers what the shortcut of a page does: it receives the toggle and
--- decides when to run it.
--- @param page string A PAGES id.
--- @param shortcut_fn function fn(toggle) -> boolean accepted.
function M.set_shortcut(page, shortcut_fn)
	if PAGES[page] == nil then error("window_toggle.set_shortcut: unknown page '" .. tostring(page) .. "'", 2) end
	if type(shortcut_fn) ~= "function" then error("window_toggle.set_shortcut: shortcut must be a function", 2) end
	_shortcuts[page] = shortcut_fn
	Logger.debug(LOG, "Shortcut registered for page '%s'.", page)
end

--- Runs the shortcut of a page: its own one when registered, else the toggle. A
--- shortcut that raises still toggles the window.
--- @param page string A PAGES id.
--- @return boolean accepted
function M.press(page)
	local function toggle() return M.toggle(page) end
	local shortcut = _shortcuts[page]
	if shortcut == nil then return toggle() end
	local ok, result = xpcall(shortcut, debug.traceback, toggle)
	if ok then return result ~= false end
	Logger.error(LOG, "Page '%s' shortcut raised: %s; toggling it.", page, tostring(result))
	return toggle()
end

--- Calls one named hook of a page module.
--- @param page string Page id, for diagnostics.
--- @param mod table The page module.
--- @param name string The hook name.
--- @return boolean called, any result
local function call_hook(page, mod, name)
	if type(mod[name]) ~= "function" then
		Logger.error(LOG, "Page '%s' exposes no %s() hook; the toggle cannot run.", page, name)
		return false, nil
	end
	local ok, result = xpcall(mod[name], debug.traceback)
	if not ok then
		Logger.error(LOG, "Page '%s' %s() raised: %s.", page, name, tostring(result))
		return false, nil
	end
	return true, result
end

--- Opens a closed page through its opener.
--- @param page string Page id.
--- @param spec table PAGES entry.
--- @param mod table The page module.
--- @return boolean opened
local function open_page(page, spec, mod)
	local opener = _openers[page]
	if opener == nil and spec.open ~= nil then
		local called, result = call_hook(page, mod, spec.open)
		return called and result ~= false
	end
	if opener == nil then
		Logger.error(LOG, "Page '%s' has no registered opener yet; nothing was opened.", page)
		return false
	end
	local ok, result = xpcall(opener, debug.traceback)
	if not ok then
		Logger.error(LOG, "Page '%s' opener raised: %s.", page, tostring(result))
		return false
	end
	return result ~= false
end

--- Opens a page, or brings the open one to the front: what a menu row does,
--- which never closes a window.
--- @param page string A PAGES id whose module opens and presents itself.
--- @return boolean opened
function M.show(page)
	local spec = PAGES[page] or error("window_toggle.show: unknown page '" .. tostring(page) .. "'", 2)
	return open_page(page, spec, require(spec.module))
end

--- Toggles one page: closed opens it, hidden or covered presents it,
--- focused closes it.
--- @param page string A PAGES id.
--- @return boolean committed The requested transition was accepted.
function M.toggle(page)
	local spec = PAGES[page]
	if spec == nil then
		Logger.error(LOG, "Toggle refused: unknown page '%s'.", tostring(page))
		return false
	end
	local ok_mod, mod = pcall(require, spec.module)
	if not ok_mod or type(mod) ~= "table" then
		Logger.error(LOG, "Page '%s' module '%s' could not be required: %s.", page, spec.module, tostring(mod))
		return false
	end
	local called, view = call_hook(page, mod, spec.window or "window")
	if not called then return false end
	if view == nil then
		Logger.debug(LOG, "Toggle '%s': closed, opening.", page)
		return open_page(page, spec, mod)
	end
	local UiBuilder = _ui_builder()
	if not UiBuilder.is_window_focused(view) then
		Logger.debug(LOG, "Toggle '%s': open but not focused, bringing to front.", page)
		return UiBuilder.force_focus(view, false, { is_current = function()
			local valid, current = call_hook(page, mod, spec.window or "window")
			return valid and rawequal(current, view)
		end }) ~= false
	end
	Logger.debug(LOG, "Toggle '%s': focused, closing.", page)
	local closed, result = call_hook(page, mod, spec.close or "close")
	return closed and result ~= false
end

--- Replaces the presentation port (tests only).
--- @param provider function|nil Returns a ui_builder-shaped table; nil restores it.
function M._set_ui_builder(provider)
	_ui_builder = provider or default_ui_builder
end

--- Forgets every registered opener (tests only).
function M._reset_openers()
	_openers, _shortcuts = {}, {}
end

return M
