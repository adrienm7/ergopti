--- tests/unit/menu/ui/tap_holds/test_tap_hold_menu_remap_rows.lua

--- ==============================================================================
--- MODULE: Why The Tap-Holds Wait, And The Way Out
--- DESCRIPTION:
--- The first rows of the Tap-Holds submenu say what keeps the settings from
--- applying (old Karabiner rules, the remap guardian, Ergopti's own runtime) and
--- offer the way out. A row that cannot be read or drawn never costs the delays
--- below it, and a window that does not open says so in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.tap_hold_world")

local run = World.run

local ROW = {
	legacy = "menu.tapholds.legacy_rules_pending", approval = "menu.tapholds.guardian_requires_approval",
	steps = "menu.tapholds.show_login_items_steps", unavailable = "menu.tapholds.guardian_unavailable",
	open = "menu.tapholds.open_login_items", closed = "notify.karabiner.user_closed",
	consent = "menu.tapholds.close_other_karabiner", vhid = "menu.tapholds.vhid_update",
	install = "menu.tapholds.owned_install", repair = "menu.tapholds.owned_repair",
	reload = "menu.global.reload_macos", not_active = "menu.tapholds.vhid_not_active",
	hold = "menu.tapholds.tap_hold_title", sticky = "menu.tapholds.sticky_title",
}
local KNOWN = {}
for _, title in pairs(ROW) do KNOWN[title] = true end

--- The rows above the lone-tap choice that this test names, drawn afresh.
local function titles(world) return World.known_titles(World.rows(world), KNOWN) end

local function click(world, title) return assert(World.find(World.rows(world), title), title).fn() end

--- Runs `body` with a window module replaced by one function.
local function with_window(module_name, method, answer, body)
	return helpers.with_stub_scope({ module_name }, function()
		package.loaded[module_name] = { [method] = answer }
		body()
	end)
end

--- Makes one shared template undrawable, as a caption a locale breaks does.
local function break_template(name)
	local manifest = require("menu.engine.manifest_menu")
	local template_rows = manifest.template_rows
	manifest.template_rows = function(section, ...)
		if section == name then return nil end
		return template_rows(section, ...)
	end
end

local function answers(value) return function() return value end end
local function refuses() error("unreadable", 0) end

--- What a facade that asks for nothing draws.
local DELAYS = { ROW.hold, ROW.sticky }

helpers.describe("the rows above the delays", function()
	helpers.it("are drawn whole, in one order", function()
		run(function(world)
			world.native.legacy_rule_conflicts = answers({ "rule" })
			world.native.guardian_state = answers("requires_approval")
			world.native.open_guardian_settings = answers(true)
			world.native.owned_runtime_status = answers({ state = "unavailable", reason = "virtual_hid_not_active" })
			world.native.owned_runtime_selected = answers(true)
			world.native.get_close_other_instances = answers(false)
			world.native.user_karabiner_closed = answers(true)
			helpers.assert_eq(titles(world), { ROW.legacy, ROW.approval, ROW.steps, ROW.open, ROW.not_active,
				ROW.consent, ROW.closed, ROW.hold, ROW.sticky })
			helpers.assert_eq(World.lines(world, "error"), {})
		end)
	end)

	helpers.it("are absent, the delays kept, while nothing blocks the settings", function()
		run(function(world)
			helpers.assert_eq(titles(world), DELAYS)
			world.native.legacy_rule_conflicts = answers(nil)
			world.native.guardian_state = answers("ready")
			world.native.owned_runtime_status = answers({ state = "ready" })
			world.native.owned_runtime_selected = answers(false)
			world.native.get_close_other_instances = answers(true)
			world.native.user_karabiner_closed = answers(false)
			helpers.assert_eq(titles(world), DELAYS)
			world.native.user_karabiner_closed = refuses
			world.native.guardian_state = refuses
			world.native.owned_runtime_status = refuses
			helpers.assert_eq(titles(world), DELAYS)
		end)
	end)

	helpers.it("show no consent where the runtime or its setting is missing", function()
		run(function(world)
			world.native.get_close_other_instances = answers(true)
			helpers.assert_eq(titles(world), DELAYS)
			world.native.get_close_other_instances = nil
			world.native.owned_runtime_selected = answers(true)
			helpers.assert_eq(titles(world), DELAYS)
			helpers.assert_eq(World.lines(world, "error"), {})
		end)
	end)

	helpers.it("say that the old rules could not be read, and keep the delays", function()
		run(function(world)
			world.native.legacy_rule_conflicts = refuses
			helpers.assert_eq(titles(world), DELAYS)
			helpers.assert_true(World.logged(world, "error",
				"The pending legacy Karabiner rules could not be read: unreadable."))
		end)
	end)

	for _, case in ipairs({
		{ template = "tap_hold_guardian_approval_rows", left = DELAYS },
		{ template = "tap_hold_login_items_open_rows", left = { ROW.approval, ROW.steps, ROW.hold, ROW.sticky } },
	}) do
		helpers.it("keep the others when " .. case.template .. " cannot be drawn", function()
			run(function(world)
				world.native.guardian_state = answers("requires_approval")
				world.native.open_guardian_settings = answers(true)
				break_template(case.template)
				helpers.assert_eq(titles(world), case.left)
			end)
		end)
	end
end)

helpers.describe("the Login Items pane", function()
	helpers.it("opens from the row, and says so in the log", function()
		run(function(world)
			world.native.guardian_state = answers("unavailable")
			world.native.open_login_items = answers(true)
			helpers.assert_eq(click(world, ROW.open), true)
			helpers.assert_eq(World.lines(world, "info"), { "Opening Login Items for the remap guardian (unavailable)." })
		end)
	end)
end)

--- Every row that opens a window: what it needs, what it says, what it opens.
local WINDOWS = {
	{ row = ROW.steps, module = "onboarding.ui.permission_dialog.login_items_guide", method = "reopen",
		prepare = function(native) native.guardian_state = answers("requires_approval") end,
		said = "Showing the Login Items steps again from the Tap-Holds menu.",
		failed = "The Login Items steps could not be shown: " },
	{ row = ROW.legacy, module = "keyboard.ui.legacy_rules_cleanup", method = "open",
		prepare = function(native) native.legacy_rule_conflicts = answers({ "rule" }) end,
		said = "Showing the legacy Karabiner rules cleanup from the Tap-Holds menu.",
		failed = "The legacy Karabiner rules cleanup could not be shown: " },
	{ row = ROW.vhid, module = "keyboard.ui.virtual_hid_update", method = "open",
		prepare = function(native)
			native.owned_runtime_status = answers({ state = "unavailable", reason = "virtual_hid_incompatible" })
			native.update_virtual_hid_driver = answers(true)
		end,
		said = "Showing the VirtualHIDDevice driver update from the Tap-Holds menu.",
		failed = "The VirtualHIDDevice driver update could not be shown: " },
	{ row = ROW.repair, module = "ai.ui.owned_runtime_install", method = "open_repair",
		prepare = function(native)
			native.owned_runtime_status = answers({ state = "unavailable", reason = "runtime_job_not_loaded" })
			native.repair_owned_runtime = answers(true)
		end,
		said = "Showing the owned runtime service repair from the Tap-Holds menu.",
		failed = "The owned runtime service repair could not be shown: " },
}

for _, window in ipairs(WINDOWS) do
	helpers.describe("the window of " .. window.row, function()
		local function open(answer, check)
			run(function(world)
				window.prepare(world.native)
				local asked = {}
				with_window(window.module, window.method, function(remap)
					asked[#asked + 1] = remap
					return answer()
				end, function() check(world, click(world, window.row), asked) end)
			end)
		end

		helpers.it("opens over the remap facade and says so", function()
			open(answers(true), function(world, shown, asked)
				helpers.assert_eq(shown, true)
				helpers.assert_eq(#asked, 1)
				helpers.assert_true(asked[1] == world.native)
				helpers.assert_eq(World.lines(world, "info"), { window.said })
				helpers.assert_eq(World.lines(world, "error"), {})
			end)
		end)

		helpers.it("is not shown when it answers anything else", function()
			open(answers("later"), function(world, shown)
				helpers.assert_eq(shown, false)
				helpers.assert_eq(World.lines(world, "error"), {})
			end)
		end)

		helpers.it("says why it could not be shown", function()
			open(refuses, function(world, shown)
				helpers.assert_eq(shown, false)
				local errors = World.lines(world, "error")
				helpers.assert_eq(#errors, 1)
				helpers.assert_eq(errors[1]:sub(1, #window.failed), window.failed)
				helpers.assert_true(errors[1]:find("unreadable", 1, true) ~= nil, errors[1])
			end)
		end)
	end)
end

helpers.describe("the install window", function()
	helpers.it("names the owned runtime install in the log", function()
		run(function(world)
			world.native.owned_runtime_status = answers({ state = "unavailable", reason = "runtime_not_installed" })
			world.native.install_owned_runtime = answers(true)
			helpers.with_stub_scope({ "ai.ui.owned_runtime_install" }, function()
				package.loaded["ai.ui.owned_runtime_install"] = { attempt_text = answers(nil), open = answers(true) }
				helpers.assert_eq(click(world, ROW.install), true)
			end)
			helpers.assert_eq(World.lines(world, "info"),
				{ "Showing the owned runtime install from the Tap-Holds menu." })
		end)
	end)
end)

helpers.describe("the consent to close another Karabiner", function()
	for _, consent in ipairs({ true, false }) do
		helpers.it("is turned from " .. tostring(consent) .. ", and the log says to what", function()
			run(function(world)
				world.native.owned_runtime_selected = answers(true)
				world.native.get_close_other_instances = answers(consent)
				helpers.assert_eq(click(world, ROW.consent), true)
				helpers.assert_eq(world.writes, { { "set_close_other_instances", not consent } })
				helpers.assert_eq(World.lines(world, "info"), { "Close other Karabiner instances toggled to "
					.. tostring(not consent) .. " from the Tap-Holds menu." })
			end)
		end)
	end

	helpers.it("names itself when it cannot be saved", function()
		run(function(world)
			world.native.owned_runtime_selected = answers(true)
			world.native.get_close_other_instances = answers(true)
			world.receipt = false
			helpers.assert_eq(click(world, ROW.consent), false)
			helpers.assert_eq(World.lines(world, "error"),
				{ "Close other Karabiner instances setting mutation failed: false." })
		end)
	end)
end)

helpers.describe("the Reload of a runtime that needs a launch", function()
	local function blocked(world, reason)
		world.native.owned_runtime_status = answers({ state = "failed", reason = reason })
	end

	helpers.it("runs the tray's own action, and a second click joins it", function()
		run(function(world)
			blocked(world, "capture_lost")
			world.ctx.reload_from_menu = answers("reloading")
			helpers.assert_eq(titles(world), { ROW.reload, ROW.hold, ROW.sticky })
			helpers.assert_eq(World.find(World.rows(world), ROW.reload).joins_reload, true)
			helpers.assert_eq(click(world, ROW.reload), "reloading")
			helpers.assert_eq(World.lines(world, "info"),
				{ "Reloading from the Tap-Holds menu to start the remap runtime again." })
		end)
	end)

	helpers.it("is not offered without that action", function()
		run(function(world)
			blocked(world, "capture_lost")
			helpers.assert_eq(titles(world), DELAYS)
		end)
	end)

	helpers.it("is not offered for a block the user resolves alone", function()
		run(function(world)
			blocked(world, "virtual_hid_not_active")
			world.ctx.reload_from_menu = answers(true)
			helpers.assert_eq(titles(world), { ROW.not_active, ROW.hold, ROW.sticky })
		end)
	end)

	helpers.it("is one of the four fixes this menu knows", function()
		run(function(world)
			local reasons = {}
			for reason, kind in pairs(world.menu._block_fixes()) do
				reasons[kind] = reasons[kind] or {}
				table.insert(reasons[kind], reason)
			end
			for _, list in pairs(reasons) do table.sort(list) end
			helpers.assert_eq(reasons, {
				install = { "capture_identity_refused", "runtime_not_installed", "virtual_hid_absent" },
				repair = { "runtime_job_not_loaded" },
				vhid_update = { "virtual_hid_incompatible" },
				reload = { "artifact_fetch_failed", "artifact_unpinned", "capture_app_identity_refused", "capture_lost",
					"capture_start_refused", "capture_start_timeout", "capture_unpinned", "close_other_failed",
					"close_other_unsupported", "coexistence_probe_failed", "launchd_unreadable",
					"other_karabiner_still_running", "owned_configuration_missing", "readiness_timer_refused",
					"system_extension_listing_failed", "virtual_hid_unreadable" },
			})
		end)
	end)
end)
