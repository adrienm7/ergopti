--- onboarding/ui/accessibility_menu.lua

--- ==============================================================================
--- MODULE: Accessibility Wait Menu
--- DESCRIPTION:
--- The menu-bar item shown while the boot waits for the Accessibility
--- permission. It names the missing permission, opens the settings pane that
--- grants it, and keeps what does not need the keyboard: the steps, the update
--- check, the bug report and Quit.
---
--- FEATURES & RATIONALE:
--- 1. A user may refuse or postpone. Without this item the boot had no menu at
---    all while it waited, so the app looked gone once its window was closed,
---    and it had to stop by itself after ten minutes to leave no invisible
---    process behind. With it the wait lasts as long as the user wants.
--- 2. The paused logo: nothing types or remaps yet, and the item must not look
---    like a running app.
--- 3. The full menu replaces this one: starting() leaves a single greyed row, so
---    no click lands in the middle of the boot, and the tray owner removes this
---    item when it adopts the full one.
--- 4. A row that raises costs that row only, never the wait.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "onboarding.accessibility_menu"

--- The displayed side of the logo, that of the running item's simple logo.
M.ICON_SIDE = 19

local _tray = nil

--- Builds the rows of the waiting menu.
--- @param deps table See show().
--- @return table items Native menu rows.
function M.rows(deps)
	local function row(label, name)
		return { title = label, fn = function()
			local ok, err = xpcall(deps.actions[name], debug.traceback)
			if not ok then Logger.error(LOG, "The waiting menu's '%s' row failed: %s.", name, tostring(err)) end
		end }
	end
	local permission = deps.text("permission_assistant.accessibility.name")
	return {
		{ title = deps.text("startup.permission_missing", permission), disabled = true },
		{ title = deps.text("startup.permission_missing_effect"), disabled = true },
		row(deps.text("permission_dialog.open_settings"), "open_settings"),
		row(deps.text("menu.global.permissions_assistant"), "show_steps"),
		{ title = "-" },
		row(deps.text("menu.about.check_for_updates"), "check_updates"),
		row(deps.text("menu.debug.report_bug"), "bug_report"),
		{ title = "-" },
		row(deps.text("menu.global.quit_macos"), "quit"),
	}
end

--- Draws the paused logo, or the sign the full menu draws for a missing one.
--- @param deps table See show().
--- @return boolean drawn
local function draw_icon(deps)
	local image = deps.load_logo()
	if image ~= nil then
		image:setSize({ w = M.ICON_SIDE, h = M.ICON_SIDE })
		return deps.tray.setIcon({ imageData = image, title = "" })
	end
	return deps.tray.setTitle(deps.missing_title)
end

--- Shows the waiting item.
--- @param deps table { tray = TrayMenu adapter, text = fn(key, ...) -> string,
---        load_logo = fn() -> hs.image|nil, missing_title = string,
---        actions = { open_settings, show_steps, check_updates, bug_report, quit } }.
--- @return boolean shown False when macOS refused the item; the refusal is logged.
function M.show(deps)
	for _, name in ipairs({ "open_settings", "show_steps", "check_updates", "bug_report", "quit" }) do
		if type(deps.actions[name]) ~= "function" then
			error("accessibility_menu.show: actions." .. name .. " must be a function", 2)
		end
	end
	local ok, shown = xpcall(function()
		return deps.tray.setMenu(M.rows(deps)) == true and draw_icon(deps) == true
			and deps.tray.setTooltip(deps.text("startup.permission_missing",
				deps.text("permission_assistant.accessibility.name"))) == true
	end, debug.traceback)
	if not ok or shown ~= true then
		Logger.error(LOG, "The menu-bar item of the Accessibility wait did not show: %s.", tostring(shown))
		return false
	end
	_tray = deps.tray
	Logger.info(LOG, "The menu-bar item names the missing Accessibility permission.")
	return true
end

--- The real tray, logo and texts, with the rows any stage of the boot can run.
--- @param actions table { open_settings, show_steps, quit }: the wait's own rows.
--- @return table deps See show().
function M.production_deps(actions)
	local Logo = require("menu.ui.menubar_logo")
	return {
		tray = require("tray.adapters.menu"),
		text = require("core.i18n.engine.i18n").get,
		missing_title = Logo.MISSING_TITLE,
		load_logo = function()
			local variant = require("menu.engine.manifest_reader").default_for(
				require("settings.engine.keys").KEY.UI_MENUBAR_ICON)
			local logo = Logo.choose(require("core.fs.engine.paths").shared("tray/data/") or "", variant, true,
				Logo.file_exists)
			return logo and Logo.load_image(logo) or nil
		end,
		actions = {
			open_settings = actions.open_settings,
			show_steps = actions.show_steps,
			check_updates = function() return require("updater.adapters.update_launcher").request_check() end,
			bug_report = function() return require("diagnostics.ui.healthcheck.report").report_bug({}) end,
			quit = actions.quit,
		},
	}
end

--- Leaves one greyed row while the rest of the boot runs.
--- @param text function fn(key) -> string.
function M.starting(text)
	if _tray == nil then return end
	local tray = _tray
	_tray = nil
	local label = text("startup.permission_granted_starting")
	if tray.setMenu({ { title = label, disabled = true } }) ~= true or tray.setTooltip(label) ~= true then
		Logger.warn(LOG, "The waiting menu could not be closed; the full menu replaces it.")
	end
end

return M
