--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_permissions.lua

--- ==============================================================================
--- MODULE: Boot Accessibility and First-run Tests
--- DESCRIPTION:
--- The first-run wizard holds the boot; without the Accessibility permission the
--- boot goes on with its taps closed and walks the user through the grant.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local PERMISSION = "onboarding.adapters.accessibility_permission"
local WAIT = "onboarding.engine.accessibility_wait"
local ASSISTANT = "onboarding.ui.permission_dialog.assistant"
local DIALOG = "onboarding.ui.permission_dialog"
local NOTICE = "onboarding.engine.former_identity_notice"
local GATE = "keyboard.adapters.event_tap_gate"
local IDENTITY = "1.2.3:7:99"

local function untrusted(extra)
	local fields = { is_trusted = function() return false end }
	for key, value in pairs(extra or {}) do fields[key] = value end
	return fields
end

--- Boots without the permission and returns the ports the wait was started with.
local function waiting(options)
	options = options or {}
	local ports = {}
	local modules = options.modules or {}
	modules[PERMISSION] = modules[PERMISSION] or untrusted()
	modules[WAIT] = modules[WAIT] or { POLL_SECONDS = 1, is_waiting = function() return false end,
		ask_again = function() return false end,
		start = function(given)
			ports.wait = given
			return true
		end }
	local world = World.booted({ modules = modules, env = options.env })
	return world, ports.wait
end

helpers.describe("first run", function()
	local UI = "onboarding.ui"

	helpers.it("stops at the wizard, arming nothing, and lets a release swap keep the build", function()
		local world = World.booted({ modules = { [UI] = { should_run = function() return true end } } })
		helpers.assert_eq(world:calls(UI .. ".should_run")[1][1], "/cfg/ConfigTomlPath/")
		helpers.assert_eq(world:calls(UI .. ".run")[1][1], "/cfg/ConfigTomlPath/")
		helpers.assert_eq(world:calls("updater.engine.boot_ready.report")[1][1], "onboarding")
		helpers.assert_eq(world:called("shortcuts.engine.start"), false)
		helpers.assert_eq(world:called("menu.ui.start"), false)
		helpers.assert_eq(world:logged("info", "boot SUCCESSFUL"), nil)
		helpers.assert_true(world:logged("info", "opening the first-run wizard") ~= nil)
		helpers.assert_eq(#world.exits, 0)
	end)

	helpers.it("continues the full boot when the configuration exists", function()
		local world = World.booted()
		helpers.assert_eq(world:called("onboarding.ui.run"), false)
		helpers.assert_true(world:logged("info", "the full boot continues") ~= nil)
		helpers.assert_eq(world:calls("updater.engine.boot_ready.report")[1][1], "boot complete")
	end)
end)

helpers.describe("trusted boot", function()
	helpers.it("bounds Accessibility calls, offers missing permissions and starts no wait", function()
		local world = World.booted()
		helpers.assert_true(world:called(PERMISSION .. ".bound_messaging_timeout"))
		local offer = world:calls(ASSISTANT .. ".offer_once")[1][1]
		helpers.assert_eq(offer.install_identity, IDENTITY)
		helpers.assert_eq(offer.force, false)
		helpers.assert_eq(world:called(WAIT .. ".start"), false)
		helpers.assert_eq(world:called(GATE .. ".close"), false)
		helpers.assert_eq(world:logged("error", ""), nil)
	end)

	helpers.it("logs a bound or an offer that fails and boots on", function()
		local world = World.booted({ modules = {
			[PERMISSION] = { is_trusted = function() return true end,
				bound_messaging_timeout = function() return false, "refused" end },
			[ASSISTANT] = { offer_once = function() error("no view") end },
		} })
		helpers.assert_true(world:logged("error", "Accessibility calls stay unbounded") ~= nil)
		helpers.assert_true(world:logged("error", "permissions check could not run") ~= nil)
		helpers.assert_true(world:called("menu.ui.start"))
	end)

	for _, missing in ipairs({ "ERGOPTI_LAUNCHER_VERSION", "ERGOPTI_LAUNCHER_DEVICE",
		"ERGOPTI_LAUNCHER_INODE" }) do
		helpers.it("offers without an identity when " .. missing .. " is not exported", function()
			local world = World.booted({ env = { [missing] = false } })
			helpers.assert_eq(world:calls(ASSISTANT .. ".offer_once")[1][1].install_identity, nil)
		end)
	end

	for _, notice in ipairs({
		{ run = "run", forced = true }, { run = "run_engine_rename", forced = true },
	}) do
		helpers.it("forces the assistant after " .. notice.run, function()
			local world = World.booted({ modules = { [NOTICE] = {
				production_deps = function() return {} end,
				[notice.run] = function() return true end,
			} } })
			helpers.assert_eq(world:calls(ASSISTANT .. ".offer_once")[1][1].force, true)
		end)
	end

	for _, notice in ipairs({
		{ run = "run", said = "renamed app's permission notice failed" },
		{ run = "run_rename_failure", said = "rename failure notice failed" },
		{ run = "run_engine_rename", said = "renamed engine's permission notice failed" },
	}) do
		helpers.it("logs a failing " .. notice.run .. " notice and boots on", function()
			local world = World.booted({ modules = { [NOTICE] = {
				production_deps = function() return {} end,
				[notice.run] = function() error("boom") end,
			} } })
			helpers.assert_true(world:logged("error", notice.said) ~= nil)
			helpers.assert_true(world:called("menu.ui.start"))
		end)
	end
end)

helpers.describe("boot without the Accessibility permission", function()
	helpers.it("closes the event taps before the first module and walks through the grant", function()
		local world, ports = waiting()
		helpers.assert_eq(world:calls(GATE .. ".close")[1][1], "not granted at start")
		helpers.assert_true(world:position(GATE .. ".close") < world:position("shortcuts.engine.start"))
		helpers.assert_true(world:logged("warn", "everything but the event taps starts now") ~= nil)
		helpers.assert_eq(ports.install_identity, IDENTITY)
		helpers.assert_true(world:called("menu.ui.start"))
		helpers.assert_eq(world:called(PERMISSION .. ".bound_messaging_timeout"), false)
	end)

	helpers.it("logs a guide that cannot be shown", function()
		local world = waiting({ env = { ERGOPTI_LAUNCHER_INODE = false } })
		helpers.assert_true(world:logged("error",
			"no install identity: ERGOPTI_LAUNCHER_INODE is not exported") ~= nil)
		helpers.assert_eq(world:called(WAIT .. ".start"), false)
	end)

	helpers.it("remembers the one stale-entry reset", function()
		local _, ports = waiting()
		ports.reset_memory.set("x")
		ports.reset_memory.get()
		helpers.assert_true(ports.on_trusted ~= nil)
	end)

	helpers.it("opens the floating assistant for a lone copy and closes it unless granted", function()
		local trusted = false
		local world, ports = waiting({ modules = {
			[PERMISSION] = { is_trusted = function() return trusted end },
		} })
		world.journal = {}
		local close = ports.show_guide({})
		local opened = world:calls(ASSISTANT .. ".open")[1][1]
		helpers.assert_eq(opened.focus, "accessibility")
		helpers.assert_eq(opened.start, "guide")
		helpers.assert_eq(opened.floating, true)
		close()
		helpers.assert_true(world:called(ASSISTANT .. ".close"))
		world.journal = {}
		trusted = true
		close()
		helpers.assert_eq(world:called(ASSISTANT .. ".close"), false, "it stays open after the grant")
	end)

	helpers.it("shows the written steps naming the other copies", function()
		local world, ports = waiting()
		world.journal = {}
		ports.show_guide({ "/other.app" })
		helpers.assert_eq(world:called(ASSISTANT .. ".open"), false)
		helpers.assert_eq(world:calls(DIALOG .. ".guide_accessibility")[1][2][1], "/other.app")
	end)

	helpers.it("falls back to the written steps when the assistant does not open", function()
		local world, ports = waiting({ modules = { [ASSISTANT] = { open = function() return false end } } })
		ports.show_guide({})
		helpers.assert_true(world:logged("error", "assistant did not open") ~= nil)
		helpers.assert_true(world:called(DIALOG .. ".guide_accessibility"))
	end)
end)

helpers.describe("following the Accessibility permission", function()
	helpers.it("watches for the app being opened again", function()
		local stopped = function() end
		local seen = {}
		local _, ports = waiting({ modules = { ["core.lifecycle.engine.launcher_guard"] = {
			watch_activation = function(fn)
				seen.fn = fn
				return stopped
			end,
		} } })
		local reopen = function() end
		helpers.assert_true(ports.watch_reopen(reopen) == stopped)
		helpers.assert_true(seen.fn == reopen)
	end)

	helpers.it("reports a watch that cannot be set", function()
		local _, ports = waiting({ modules = { ["core.lifecycle.engine.launcher_guard"] = {
			watch_activation = function() error("no watcher") end,
		} } })
		local stop, detail = ports.watch_reopen(function() end)
		helpers.assert_eq(stop, nil)
		helpers.assert_contains(detail, "no watcher")
		local _, without = waiting({ env = { ERGOPTI_LAUNCHER_PID = false },
			modules = {} })
		helpers.assert_true(without.watch_reopen ~= nil)
	end)

	helpers.it("says the guard is missing when it did not load", function()
		local ports
		local world = World.booted({ env = { ERGOPTI_LAUNCHER_PID = false },
			refuse = { ["core.lifecycle.engine.launcher_guard"] = true },
			modules = { [PERMISSION] = untrusted(), [WAIT] = { POLL_SECONDS = 1,
				is_waiting = function() return false end, ask_again = function() return false end,
				start = function(given)
					ports = given
					return true
				end } } })
		local stop, detail = ports.watch_reopen(function() end)
		helpers.assert_eq(stop, nil)
		helpers.assert_eq(detail, "the launcher guard is not loaded")
		helpers.assert_true(world.ok)
	end)
end)

helpers.describe("the permission monitor and the menu steps", function()
	helpers.it("follows the permission: opens the gate only outside a reset, warns on removal", function()
		local waiting_now = true
		local world = waiting({ modules = { [WAIT] = { POLL_SECONDS = 3,
			is_waiting = function() return waiting_now end, ask_again = function() return false end,
			start = function() return true end } } })
		helpers.assert_eq(world.monitor.poll_seconds, 3)
		helpers.assert_eq(world.monitor.may_open(), false)
		waiting_now = false
		helpers.assert_eq(world.monitor.may_open(), true)
		world.journal, world.notifications = {}, {}
		world.monitor.before_open()
		world.monitor.after_open()
		helpers.assert_true(world:called(ASSISTANT .. ".offer_once"))
		world.monitor.after_removal()
		helpers.assert_eq(world.notifications[1].title,
			"i18n:startup.permission_missing|i18n:permission_assistant.accessibility.name")
		helpers.assert_eq(world.notifications[1].body, "i18n:menu.accessibility.waiting")
		helpers.assert_eq(world.notifications[1].kind, "warning")
	end)

	helpers.it("logs a monitor that does not start", function()
		local world = World.booted({ modules = { ["onboarding.engine.accessibility_monitor"] = {
			start = function() return false, "no timer" end,
		} } })
		helpers.assert_true(world:logged("error", "permission is not followed: no timer") ~= nil)
	end)

	helpers.it("brings the steps back from the menu: the running wait's, else the assistant", function()
		local answers = false
		local steps
		local world = World.booted({ modules = {
			[WAIT] = { POLL_SECONDS = 1, is_waiting = function() return false end,
				ask_again = function() return answers end },
			["menu.ui.builder.accessibility_rows"] = { set_steps = function(fn) steps = fn end },
		} })
		world.journal = {}
		steps()
		helpers.assert_eq(world:calls(ASSISTANT .. ".open")[1][1].floating, true)
		world.journal = {}
		answers = true
		steps()
		helpers.assert_eq(world:called(ASSISTANT .. ".open"), false)
	end)
end)
