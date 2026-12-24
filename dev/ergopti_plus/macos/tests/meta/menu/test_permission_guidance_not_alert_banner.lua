--- tests/meta/menu/test_permission_guidance_not_alert_banner.lua

--- ==============================================================================
--- MODULE: Permission guidance is never a one-line banner (permission-dialog-native)
--- DESCRIPTION:
--- After an update, the Accessibility wait printed its instructions with
--- hs.alert: one long line along the Dock that could not be clicked. Those
--- instructions now live in ui.permission_dialog. This guard scans the whole
--- driver so no permission or onboarding instruction returns to hs.alert; the
--- only banners left are short transient confirmations, listed below with the
--- exact locale keys they may show.
--- ==============================================================================

local helpers = require("tests.helpers")

-- The only banners allowed: the locale keys of short transient confirmations.
-- Keep-awake confirms a toggle for a moment; it explains nothing.
local ALLOWED_BANNER_KEYS = {
	["keepawake.started"] = true,
	["shortcuts.keep_awake_ended"] = true,
}

-- The timed Debug test countdown (« About 26 s left ») is a transient progress
-- line, drawn by its one adapter (diagnostics/adapters/progress_banner.lua):
-- a banner never takes the key window, so the keys typed during the key
-- accounting check keep going to their application. Exact line, found once.
local ALLOWED_PROGRESS_LINE = "local ok, id = pcall(hs.alert.show, text, math.huge)"

-- The hotstring reminder (hotstrings/adapters/reminder_notice.lua) names a
-- trigger for a few seconds while the user keeps typing: nothing to act on, and
-- a dialog would take their keys. Exact line, found once.
local ALLOWED_REMINDER_LINE = "local shown, id = pcall(hs.alert.show, text, seconds)"


--- Returns source text with every line comment removed, as a list of lines.
--- @param src string Source text.
--- @return table lines
local function code_lines(src)
	local lines = {}
	for line in (src .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = (line:gsub("%-%-.*$", "")) end
	return lines
end

helpers.describe("permission guidance is a dialog, not a banner (permission-dialog-native)", function()
	helpers.it("no permission or onboarding instruction uses hs.alert", function()
		-- Every production file that mentions hs.alert, found by symbol, not path.
		local src = helpers.read_driver_source("hs.alert")
		helpers.assert_true(type(src) == "string" and src ~= "",
			"the keep-awake confirmation banner must stay discoverable, or the scan is blind")
		local offenders = {}
		local shown = 0
		local progress = 0
		local reminder = 0
		for _, line in ipairs(code_lines(src)) do
			if line:find("%f[%w]hs%.alert") and not line:find("hs%.alert%.close") then
				local key = line:match('i18n%.get%("([^"]+)"%)')
				if key ~= nil and ALLOWED_BANNER_KEYS[key] then
					shown = shown + 1
				elseif line:match("^%s*(.-)%s*$") == ALLOWED_PROGRESS_LINE then
					progress = progress + 1
				elseif line:match("^%s*(.-)%s*$") == ALLOWED_REMINDER_LINE then
					reminder = reminder + 1
				else
					offenders[#offenders + 1] = line
				end
			end
		end
		helpers.assert_eq(shown, 2, "both keep-awake confirmations must still be found by the scan")
		helpers.assert_eq(progress, 1, "the timed test countdown keeps its one progress banner line")
		helpers.assert_eq(reminder, 1, "the hotstring reminder keeps its one banner line")
		helpers.assert_eq(#offenders, 0, "hs.alert banner outside the allowlist:\n" .. table.concat(offenders, "\n"))
	end)

	helpers.it("the boot's Accessibility wait shows the steps that name Ergoptia.app", function()
		-- The 2026-11-05 report retired these steps in favour of macOS's prompt
		-- alone. That prompt adds a "Hammerspoon" entry; turning it on did not
		-- start a first install, and nothing said to add Ergoptia.app with +
		-- or that no reload is needed (field report 2026-11-23). The steps are
		-- back for every wait, and name the other copies when there are some.
		local unit, err = helpers.read_driver_unit("AccessibilityWait.start({")
		helpers.assert_true(unit ~= nil, tostring(err))
		local body = table.concat(code_lines(unit), "\n")
		helpers.assert_true(body:find("guide_accessibility(AccessibilityPermission, copies)", 1, true) ~= nil,
			"the wait must be given the steps, copies included")
		helpers.assert_true(body:find("name_other_copies", 1, true) == nil,
			"a copies-only dialog left a lone copy without steps")
		local dialog = helpers.read_module_source("onboarding.ui.permission_dialog")
		helpers.assert_true(dialog ~= nil and dialog:find("permission.grant_app_path()", 1, true) ~= nil,
			"the steps quote the app the user installed, not the runtime nested in it")
	end)

	helpers.it("a lone copy's wait opens the drag assistant, the steps only as its fallback (permissions-assistant-drag)",
		function()
			local unit, err = helpers.read_driver_unit("AccessibilityWait.start({")
			helpers.assert_true(unit ~= nil, tostring(err))
			local body = table.concat(code_lines(unit), "\n")
			local opened = body:find('Assistant.open({ focus = "accessibility", start = "guide", floating = true })', 1, true)
			local fallback = body:find("guide_accessibility(AccessibilityPermission, copies)", 1, true)
			helpers.assert_true(opened ~= nil, "the lone copy must get the assistant and its drag panel")
			helpers.assert_true(fallback ~= nil and opened < fallback, "the steps stay the fallback and the copies' dialog")
			helpers.assert_true(body:find("#copies == 0", 1, true) ~= nil, "other copies keep the steps naming them")
		end)

	helpers.it("reopening ErgoptiPlus during the wait asks for the prompt again", function()
		local unit, err = helpers.read_driver_unit("local function watch_launcher_reopen(on_reopen)")
		helpers.assert_true(unit ~= nil, tostring(err))
		local body = table.concat(code_lines(unit), "\n")
		local at = body:find("local function watch_launcher_reopen(on_reopen)", 1, true)
		local fn = body:sub(at, body:find("\nend\n", at, true))
		helpers.assert_true(fn:find("LauncherGuard.watch_activation(on_reopen)", 1, true) ~= nil,
			"a reopen only activates the launcher; its guard is the one that sees it")
		helpers.assert_true(fn:find("xpcall(", 1, true) ~= nil, "a watch failure must never stop the boot")
		local wait_at = body:find("AccessibilityWait.start({", 1, true)
		helpers.assert_true(wait_at ~= nil and body:find("watch_reopen = watch_launcher_reopen,", wait_at, true) ~= nil,
			"the wait must be given the reopen watch, or a dismissed prompt cannot come back")
	end)

	-- The unit suite never runs init.lua, so the one registration that makes
	-- the guardian's approval open the Login Items steps is pinned here.
	helpers.it("the boot registers the Login Items steps before its first deploy (guardian-approval-steps)",
		function()
			local unit, err = helpers.read_driver_unit("karabiner.set_approval_presenter(")
			helpers.assert_true(unit ~= nil, tostring(err))
			local body = table.concat(code_lines(unit), "\n")
			local init_at = body:find("karabiner.init(file_system)", 1, true)
			local register_at = body:find("karabiner.set_approval_presenter(function()", 1, true)
			-- The boot deploy is the first regeneration after the bridge init: a relay
			-- callback defined above it (Caps Lock level) regenerates only later.
			local deploy_at = init_at and body:find("karabiner.regenerate()", init_at, true)
			helpers.assert_true(init_at ~= nil and register_at ~= nil and deploy_at ~= nil,
				"the bridge init, the registration and the boot deploy must all be found")
			helpers.assert_true(init_at < register_at and register_at < deploy_at,
				"the presenter must exist before the first guardian answer the boot deploy asks for")
			local registration = body:sub(register_at, body:find("\nend\n", register_at, true))
			helpers.assert_true(registration:find(
				'require("onboarding.ui.permission_dialog.login_items_guide").offer(karabiner)', 1, true) ~= nil,
				"the presenter must offer the steps through the guide, once per launch")
			local guarded = body:sub(1, register_at):match(".*()xpcall%(function%(%)")
			helpers.assert_true(guarded ~= nil and guarded > init_at,
				"a registration failure must cost the steps, never the boot")
		end)
end)
