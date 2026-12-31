--- menu/ui/row_followers.lua

--- ==============================================================================
--- MODULE: Menu Row Followers (macOS)
--- DESCRIPTION:
--- Has the menu drawn again when an engine changes what one of its rows says,
--- so the menu's own module names no engine for it.
---
--- FEATURES & RATIONALE:
--- 1. « Leave my text alone »: the action and the menu row share one switch, and
---    a notification says its new state.
--- 2. The words of a language that finish downloading take their « coming » row
---    away.
--- 3. What the clipboard history takes is a row of the Shortcuts branch, which is
---    rebuilt alone.
--- 4. The permission macOS waits for, and a release whose restart was refused,
---    which About's check row completes.
--- ==============================================================================

local M = {}

local I18n = require("core.i18n.engine.i18n")

--- Follows every engine a menu row speaks for.
--- @param ports table { update_menu, refresh_shortcuts, clipboard_history|nil }
function M.follow(ports)
	require("hotstrings.engine.matcher.quiet_typing").follow(function(on)
		require("core.ui.engine.notifications").notify(
			I18n.get(on and "notify.leave_text_alone_on" or "notify.leave_text_alone_off"))
		ports.update_menu()
	end)
	require("dictionary.engine.word_downloads").follow(ports.update_menu)
	require("menu.ui.builder.accessibility_rows").follow(ports.update_menu)
	require("updater.ui.changelog").set_pending_install_observer(ports.update_menu)
	if ports.clipboard_history then ports.clipboard_history.on_usage(ports.refresh_shortcuts) end
end

return M
