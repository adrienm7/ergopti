--- tests/unit/menu/ui/tap_holds/test_tap_hold_menu_commits.lua

--- ==============================================================================
--- MODULE: How The Tap-Holds Submenu Commits
--- DESCRIPTION:
--- A click saves through the remap facade, then redeploys and refreshes. Each
--- refusal (setter, regeneration, bulk command, guardian wait, refresh) is
--- reported where the user or the log can see it, and saves nothing more.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.tap_hold_world")

local run = World.run

--- Clicks the lone-tap window choice: one plain setter commit.
local function click_commit(world)
	return World.find(World.rows(world), "1500 ms").fn()
end

--- Clicks a row of the key-combinations group by title.
local function click_combo(world, title)
	return assert(World.find(World.combos(world), title), title).fn()
end

--- A bulk command of the facade that answers as `answer` says, calling its
--- terminal when `answer.terminal` is set.
local function bulk(world, name, answer)
	world.bulk = {}
	world.native[name] = function(first, second)
		local arg, done = first, second
		if type(first) == "function" then arg, done = nil, first end
		world.bulk[#world.bulk + 1] = { arg = arg, done = done }
		if answer.raises then error("bulk refused", 0) end
		for _, terminal in ipairs(answer.terminals or {}) do done(table.unpack(terminal)) end
		return answer.accepted
	end
end

helpers.describe("a setting commit", function()
	helpers.it("redeploys, then refreshes once", function()
		run(function(world)
			helpers.assert_eq(click_commit(world), true)
			helpers.assert_eq(world.regenerations, 1)
			helpers.assert_eq(world.refreshes, 1)
			helpers.assert_eq(World.lines(world, "error"), {})
		end)
	end)

	helpers.it("stops at a setter that raises", function()
		run(function(world)
			world.receipt = "throws"
			helpers.assert_eq(click_commit(world), false)
			helpers.assert_eq(world.regenerations, 0)
			helpers.assert_eq(world.refreshes, 0)
			helpers.assert_true(World.logged(world, "error", "Lone modifier tap window setting mutation failed: "))
			helpers.assert_true(World.logged(world, "error", "setter refused"))
		end)
	end)

	for _, result in ipairs({ false, "throws" }) do
		helpers.it("reports a regeneration answering " .. tostring(result) .. " and still refreshes", function()
			run(function(world)
				world.regenerate_result = result
				helpers.assert_eq(click_commit(world), false)
				helpers.assert_eq(world.refreshes, 1, "the saved setting is shown")
				helpers.assert_true(World.logged(world, "error",
					"Lone modifier tap window exact lease start request failed: "))
			end)
		end)
	end

	helpers.it("reports a refresh that raises without undoing the commit", function()
		run(function(world)
			world.ctx.updateMenu = function() error("menu gone", 0) end
			helpers.assert_eq(click_commit(world), true)
			helpers.assert_true(World.logged(world, "error", "Lone modifier tap window menu refresh failed: menu gone."))
		end)
	end)

	helpers.it("needs no refresh callback", function()
		run(function(world)
			world.ctx.updateMenu = nil
			helpers.assert_eq(click_commit(world), true)
			helpers.assert_eq(World.lines(world, "error"), {})
		end)
	end)
end)

local COPY = "menu.tapholds.copy_tap_to_combo"

helpers.describe("a bulk command", function()
	helpers.it("is reported done, with its count, once its terminal fires later", function()
		run(function(world)
			bulk(world, "copy_tap_actions_to_combos", { accepted = true })
			helpers.assert_eq(click_combo(world, COPY), true)
			helpers.assert_true(World.logged(world, "start", "Propagating tap → combo for all modifier combos…"))
			helpers.assert_eq(World.lines(world, "success"), {}, "no success before the terminal")
			world.bulk[1].done(true, "written", 3)
			helpers.assert_eq(World.lines(world, "success"), { "Tap → combo propagation done (3 combo(s) updated)." })
			helpers.assert_eq(world.refreshes, 1)
			world.bulk[1].done(false, "again", 0)
			helpers.assert_eq(world.refreshes, 1, "a second terminal is ignored")
			helpers.assert_true(World.logged(world, "warn",
				"Duplicate Karabiner bulk command 'copy_tap_actions_to_combos' callback ignored."))
			helpers.assert_eq(World.lines(world, "error"), {})
		end)
	end)

	helpers.it("publishes a terminal fired during the request only once accepted, with its count", function()
		run(function(world)
			bulk(world, "copy_tap_actions_to_combos", { accepted = true, terminals = { { true, "written", "2" } } })
			helpers.assert_eq(click_combo(world, COPY), true)
			helpers.assert_eq(World.lines(world, "success"), { "Tap → combo propagation done (2 combo(s) updated)." })
			helpers.assert_eq(world.refreshes, 1)
			helpers.assert_eq(World.lines(world, "warn"), {})
		end)
	end)

	helpers.it("counts zero when the terminal names none", function()
		run(function(world)
			bulk(world, "copy_tap_actions_to_combos", { accepted = true })
			click_combo(world, COPY)
			world.bulk[1].done(true, "written")
			helpers.assert_eq(World.lines(world, "success"), { "Tap → combo propagation done (0 combo(s) updated)." })
		end)
	end)

	helpers.it("says why a later terminal failed, and refreshes", function()
		run(function(world)
			bulk(world, "copy_tap_actions_to_combos", { accepted = true })
			click_combo(world, COPY)
			world.bulk[1].done(false, "disk-full", 0)
			helpers.assert_true(World.logged(world, "error",
				"Karabiner bulk command 'copy_tap_actions_to_combos' failed: disk-full."))
			helpers.assert_eq(world.refreshes, 1)
		end)
	end)

	helpers.it("reports a refresh that raises after the command", function()
		run(function(world)
			bulk(world, "copy_tap_actions_to_combos", { accepted = true })
			world.ctx.updateMenu = function() error("menu gone", 0) end
			click_combo(world, COPY)
			world.bulk[1].done(true, "written", 1)
			helpers.assert_true(World.logged(world, "error",
				"Karabiner menu refresh after 'copy_tap_actions_to_combos' failed: menu gone."))
		end)
	end)

end)

helpers.describe("a refused or one-binding bulk command", function()
	local REFUSALS = {
		{ name = "its own reason", answer = { accepted = false, terminals = { { false, "script-paused" } } },
			cause = "script-paused" },
		{ name = "no terminal", answer = { accepted = false }, cause = "request-refused" },
		{ name = "a success it then refuses", answer = { accepted = false, terminals = { { true, "written" } } },
			cause = "request-refused" },
		{ name = "a raise", answer = { raises = true }, cause = "bulk refused" },
	}
	for _, case in ipairs(REFUSALS) do
		helpers.it("refused with " .. case.name .. " is reported as a failure", function()
			run(function(world)
				bulk(world, "copy_tap_actions_to_combos", case.answer)
				helpers.assert_eq(click_combo(world, COPY), false)
				helpers.assert_eq(World.lines(world, "success"), {})
				local errors = World.lines(world, "error")
				helpers.assert_eq(#errors, 1)
				helpers.assert_true(errors[1]:find(case.cause, 1, true) ~= nil, errors[1])
				helpers.assert_eq(world.refreshes, 1)
			end)
		end)
	end

	helpers.it("the facade does not have is refused", function()
		run(function(world)
			helpers.assert_eq(click_combo(world, COPY), false)
			helpers.assert_true(World.logged(world, "error",
				"Karabiner bulk command 'copy_tap_actions_to_combos' is unavailable."))
		end)
	end)

	helpers.it("clears one pair's and one key's binding by id", function()
		run(function(world)
			world.native.MOD_COMBOS = { { id = "pair_one",
				from = { simultaneous = { { key_code = "left_shift" }, { key_code = "right_shift" } } } } }
			world.values.combo_tap_action = { pair_one = "cut" }
			world.values.tap_action = { tab = "cut" }
			bulk(world, "clear_combo_binding", { accepted = true })
			helpers.assert_eq(click_combo(world, "menu.tapholds.nothing_combo"), true)
			helpers.assert_eq(world.bulk[1].arg, "pair_one")
			world.bulk[1].done(true, "written")
			helpers.assert_true(World.logged(world, "start", "Clearing one modifier combo…"))
			helpers.assert_eq(World.lines(world, "success"), { "Modifier combo cleared." })

			bulk(world, "clear_tap_hold_binding", { accepted = true })
			World.find(World.rows(world), "key_name.tab").menu[1].fn()
			helpers.assert_eq(world.bulk[1].arg, "tab")
			world.bulk[1].done(true, "written")
			helpers.assert_true(World.logged(world, "start", "Clearing one tap/hold binding…"))
			helpers.assert_true(World.logged(world, "success", "Tap/hold binding cleared."))
		end)
	end)
end)

helpers.describe("the restore and clear rows", function()
	local SCOPES = {
		{ rows = World.rows, scope = "tap_holds" },
		{ rows = World.combos, scope = "key_combinations" },
	}
	for _, scope in ipairs(SCOPES) do
		helpers.it("apply the " .. scope.scope .. " scope with its own backup each time", function()
			run(function(world)
				bulk(world, "apply_scope", { accepted = true })
				local submenu = scope.rows(world)
				helpers.assert_eq(World.find(submenu, "common.restore_recommended").fn(), true)
				local first = world.bulk[1].arg
				world.bulk[1].done(true, "written")
				helpers.assert_eq(World.find(submenu, "common.clear_to_system").fn(), true)
				local second = world.bulk[2] and world.bulk[2].arg or world.bulk[1].arg
				helpers.assert_eq({ first.scope, first.mode, second.scope, second.mode },
					{ scope.scope, "recommended", scope.scope, "clear" })
				local prefix = "/scratch/TapHoldConfigPath." .. scope.scope .. "-"
				for _, operation in ipairs({ first, second }) do
					helpers.assert_eq(operation.backup_path:sub(1, #prefix), prefix)
					helpers.assert_true(operation.backup_path:match("%-%d+%-%d+%.bak$") ~= nil, operation.backup_path)
				end
				helpers.assert_true(first.backup_path ~= second.backup_path, "no backup overwrites another")
				helpers.assert_true(World.logged(world, "start",
					"Applying the " .. scope.scope .. " scope (recommended)…"))
				helpers.assert_true(World.logged(world, "success", scope.scope .. " scope recommended applied."))
			end)
		end)
	end
end)

helpers.describe("a bulk edit that waits for the guardian", function()
	local function wait(world, reason)
		bulk(world, "copy_tap_actions_to_combos", { accepted = true })
		click_combo(world, "menu.tapholds.copy_tap_to_combo")
		world.bulk[1].done(true, reason, 1)
	end

	local CASES = {
		{ status = "requires_approval", key = "menu.tapholds.saved_until_guardian", click = true },
		{ status = "unavailable", key = "menu.tapholds.saved_until_guardian_restart", click = true },
		{ status = "probe_failed", key = "menu.tapholds.saved_until_helper", click = false },
	}
	for _, case in ipairs(CASES) do
		helpers.it("tells what makes the guardian ready for " .. case.status, function()
			run(function(world)
				local opened = {}
				world.native.open_login_items = function(report) opened[#opened + 1] = report; return true end
				wait(world, "persisted-guardian-" .. case.status)
				helpers.assert_eq(#world.notices, 1)
				local notice = world.notices[1]
				helpers.assert_eq({ notice.text, notice.kind }, { case.key, "info" })
				helpers.assert_eq(notice.on_click ~= nil, case.click)
				if case.click then
					helpers.assert_eq(notice.on_click(), true)
					helpers.assert_eq(#opened, 1)
				end
				helpers.assert_true(World.logged(world, "info", "persisted-guardian-" .. case.status))
				helpers.assert_eq(World.lines(world, "error"), {})
			end)
		end)
	end

	helpers.it("gives no click without a pane opener, and none for a plain success", function()
		run(function(world)
			wait(world, "persisted-guardian-requires_approval")
			helpers.assert_nil(world.notices[1].on_click)
			wait(world, "written")
			helpers.assert_eq(#world.notices, 1)
		end)
	end)

	for _, result in ipairs({ false, "throws" }) do
		helpers.it("reports a notice not delivered (" .. tostring(result) .. ")", function()
			run(function(world)
				world.notify_result = result
				wait(world, "persisted-guardian-unavailable")
				helpers.assert_true(World.logged(world, "error", "Saved-until-guardian notice was not delivered: "))
			end)
		end)
	end

	helpers.it("warns and notifies when the clicked pane does not open", function()
		run(function(world)
			local report
			world.native.open_login_items = function(given) report = given; return false end
			wait(world, "persisted-guardian-requires_approval")
			helpers.assert_eq(world.notices[1].on_click(), false)
			report(true)
			helpers.assert_eq(#world.notices, 1, "an opened pane says nothing")
			report(false, "refused launch")
			helpers.assert_true(World.logged(world, "warn", "Login Items settings could not be opened: refused launch."))
			helpers.assert_eq({ world.notices[2].text, world.notices[2].kind },
				{ "karabiner.guardian_settings_open_failed", "error" })
			helpers.assert_eq(World.lines(world, "error"), {})
			world.notify_result = false
			report(false, "again")
			helpers.assert_true(World.logged(world, "error", "Login Items failure notice was not delivered: "))
			world.notify_result = "throws"
			world.logs[#world.logs] = nil
			report(false, "once more")
			helpers.assert_true(World.logged(world, "error", "Login Items failure notice was not delivered: "))
		end)
	end)
end)
