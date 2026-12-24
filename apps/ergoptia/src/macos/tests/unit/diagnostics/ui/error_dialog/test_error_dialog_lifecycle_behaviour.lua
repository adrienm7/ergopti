--- tests/unit/diagnostics/ui/error_dialog/test_error_dialog_lifecycle_behaviour.lua

--- ==============================================================================
--- MODULE: Error Window Lifecycle Behaviour (macOS)
--- DESCRIPTION:
--- What diagnostics/ui/error_dialog.lua keeps and releases: the script delivery
--- receipts, the closing window, the counts after a failure or a reset, and the
--- admission of the configuration scope transaction over its switch.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.diagnostics.ui.error_dialog.fixture")
local with_dialog, fire, open, messages = Fixture.with_dialog, Fixture.fire, Fixture.open, Fixture.messages
local logged, logged_prefix = Fixture.logged, Fixture.logged_prefix

local TEMPLATE = "Karabiner lease %s failed; fencing before publishing failure: %s"

local function error_lines(world)
	local lines = {}
	for _, entry in ipairs(world.logs) do
		if entry:find("error|", 1, true) == 1 then lines[#lines + 1] = entry end
	end
	return lines
end

--- A transaction token whose primary compensation is settled.
local function token()
	return { pending = function() return false end }
end

helpers.describe("error window behaviour: script receipts", function()
	for name, case in pairs({
		["raised"] = { function() error("boom", 0) end, "error|Error-window JavaScript submission raised." },
		["refused"] = { function() return nil end, "error|Error-window JavaScript submission refused." },
		["failed before its refusal"] = {
			function(_, callback) callback(nil, { code = 4 }); return nil end,
			"error|Error-window JavaScript execution failed." },
	}) do
		helpers.it("logs one fixed line for a script that " .. name, function()
			with_dialog({ evaluate = case[1] }, function(Dialog, world)
				open(Dialog, world)
				world.page({ body = "ready" })
				helpers.assert_eq(error_lines(world), { case[2] })
			end)
		end)
	end

	helpers.it("ignores a second completion of the same script", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = "ready" })
			world.completion(nil, nil)
			world.completion(nil, { code = 4 })
			helpers.assert_eq(error_lines(world), {})
		end)
	end)

	helpers.it("logs a message it cannot encode and submits nothing", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			local encode = hs.json.encode
			for _, answer in ipairs({ function() error("bad", 0) end, function() return 5 end }) do
				hs.json.encode = answer
				world.page({ body = "ready" })
			end
			hs.json.encode = encode
			helpers.assert_eq(#world.scripts, 0)
			helpers.assert_eq(error_lines(world), { "error|An error window message could not be encoded.",
				"error|An error window message could not be encoded." })
		end)
	end)

	helpers.it("submits nothing once another module instance owns the window", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			package.loaded["diagnostics.ui.error_dialog"] = {}
			world.navigation("didFinishNavigation")
			helpers.assert_eq(#world.scripts, 0)
		end)
	end)
end)

helpers.describe("error window behaviour: a closing window", function()
	helpers.it("is inert while its native delete is pending", function()
		with_dialog({ delete_answer = true }, function(Dialog, world)
			open(Dialog, world, "a")
			world.page({ body = { action = "close" } })
			world.page({ body = "ready" })
			world.page({ body = { action = "copy" } })
			Dialog.on_error("b", "t", "t")
			helpers.assert_eq(#world.scripts, 0, "neither a reply nor the folded count reaches it")
			helpers.assert_eq(#world.performed, 0)
		end)
	end)

	helpers.it("cancels the pending action as soon as a deferred delete is requested", function()
		with_dialog({ delete_answer = true }, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "copy" } })
			world.page({ body = { action = "close" } })
			helpers.assert_eq(world.cancels, 1)
		end)
	end)

	helpers.it("cancels the pending action when its close box closes it, and logs a refused release", function()
		with_dialog({ release_error = true }, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "copy" } })
			world.window_callback("closing")
			helpers.assert_eq(world.cancels, 1)
			helpers.assert_eq(error_lines(world),
				{ "error|The error window's message handler could not be released: release refused." })
		end)
	end)

	helpers.it("is not retired by the late notice of its predecessor", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world, "a")
			local old = world.window_callback
			world.page({ body = { action = "close" } })
			Dialog.on_error("b", "t", "t")
			fire(world)
			old("closing")
			world.page({ body = "ready" })
			helpers.assert_eq(messages(world)[1].module, "b")
		end)
	end)

	helpers.it("runs only the reentrant action when a cancellation starts one", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "copy" } })
			world.on_cancel = function()
				world.on_cancel = nil
				world.page({ body = { action = "report" } })
			end
			world.page({ body = { action = "open_log" } })
			helpers.assert_eq(#world.performed, 2)
			helpers.assert_eq(world.performed[2].action.action, "report")
		end)
	end)
end)

helpers.describe("error window behaviour: a window that stays", function()
	helpers.it("retries the delete of a window that was never presented before opening another", function()
		with_dialog({ html = false, delete_answer = false }, function(Dialog, world)
			open(Dialog, world, "a")
			helpers.assert_eq(world.deleted, 1)
			Dialog.on_error("b", "t", "t")
			fire(world)
			helpers.assert_eq(world.deleted, 2)
			helpers.assert_eq(world.windows, 1, "no second window while the first cannot go")
			helpers.assert_eq(#world.alerts, 2)
			world.setup.html, world.setup.delete_answer = nil, nil
			Dialog.on_error("c", "t", "t")
			fire(world)
			helpers.assert_eq(world.deleted, 3)
			helpers.assert_eq(world.windows, 2)
		end)
	end)

	helpers.it("never deletes a presented window twice, and drops it once AppKit consumed it", function()
		with_dialog({ show = false, delete_answer = false }, function(Dialog, world)
			open(Dialog, world, "a")
			local first = world.view
			Dialog.on_error("b", "t", "t")
			fire(world)
			helpers.assert_eq(world.deleted, 1)
			helpers.assert_eq(world.windows, 1)
			setmetatable(first, nil)
			world.setup.show, world.setup.delete_answer = nil, nil
			Dialog.on_error("c", "t", "t")
			fire(world)
			helpers.assert_eq(world.deleted, 1)
			helpers.assert_eq(world.windows, 2)
			helpers.assert_true(logged(world, "success|Error window opened."))
		end)
	end)

	local failures = {
		{ "a page load that raises", { html_raises = true }, "error|The error window page could not be loaded: load refused" },
		{ "a page load answering nothing", { html_nothing = true }, "error|The error window page could not be loaded: nil." },
		{ "a show that raises", { show_raises = true }, "error|The error window could not be shown: show refused" },
		{ "a show answering nothing", { show_nothing = true }, "error|The error window could not be shown: nil." },
		{ "a screen without a frame", { bare_screen = true }, "error|The error window could not open: " },
		{ "a refused child policy", { policy_other = true }, "error|The error window native policy was refused: " },
	}
	for _, case in ipairs(failures) do
		helpers.it("logs " .. case[1] .. " and restarts the folded count", function()
			with_dialog(case[2], function(Dialog, world)
				Dialog.init()
				Dialog.on_error("a", "t", "t")
				Dialog.on_error("folded", "t", "t")
				fire(world)
				helpers.assert_true(logged_prefix(world, case[3]), case[3])
				helpers.assert_eq(#world.alerts, 1)
				for key in pairs(case[2]) do world.setup[key] = nil end
				Dialog.on_error("b", "t", "t")
				fire(world)
				world.page({ body = "ready" })
				helpers.assert_eq(messages(world)[1].more, 0)
			end)
		end)
	end
end)

helpers.describe("error window behaviour: the causes of a refusal", function()
	for key, cause in pairs({ policy_other = "native child-window policy was not acknowledged",
		children_stay = "native child windows remain enabled", bare_screen = "the main screen is unavailable" }) do
		helpers.it("names " .. cause, function()
			with_dialog({ [key] = true }, function(Dialog, world)
				open(Dialog, world)
				local found = false
				for _, line in ipairs(error_lines(world)) do
					if line:find(cause, 1, true) then found = true end
				end
				helpers.assert_true(found, cause)
			end)
		end)
	end

	helpers.it("announces the switch at start, keeps it, and says when the window starts opening", function()
		with_dialog({ stored = false }, function(Dialog, world)
			Dialog.init()
			helpers.assert_true(logged(world, "success|Error window ready (disabled)."))
			world.setup.stored = true
			helpers.assert_eq(Dialog.is_enabled(), false)
		end)
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			helpers.assert_true(logged(world, "start|Opening the error window…"))
		end)
	end)
end)

helpers.describe("error window behaviour: counts and resets", function()
	helpers.it("keeps the open window's slot when the switch is turned off and on", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world, "a")
			Dialog.set_enabled(false)
			Dialog.set_enabled(true)
			Dialog.on_error("b", "t", "t")
			helpers.assert_eq(#world.timers, 0, "folded into the open window")
		end)
	end)

	for _, way in ipairs({ "switch", "reload", "reset" }) do
		helpers.it("forgets the folded errors of a window dropped by " .. way, function()
			with_dialog({}, function(Dialog, world)
				Dialog.init()
				Dialog.on_error("a", "t", "t")
				Dialog.on_error("folded", "t", "t")
				local stale = world.timers[1].fn
				world.timers = {}
				if way == "switch" then
					Dialog.set_enabled(false)
					Dialog.set_enabled(true)
				elseif way == "reload" then
					world.terminal = true
					stale()
					world.terminal = false
				else
					Dialog._reset()
					stale()
					Dialog.init()
				end
				stale()
				helpers.assert_eq(world.windows, 0)
				Dialog.on_error("b", "t", "t")
				fire(world)
				world.page({ body = "ready" })
				helpers.assert_eq(messages(world)[1].more, 0)
			end)
		end)
	end

	helpers.it("answers handled while a reload owns the process", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			world.terminal = true
			helpers.assert_eq(Dialog.on_error("a", "t", "t"), true)
		end)
	end)

	helpers.it("forgets a hold once it fired", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			package.loaded["keyboard.adapters.karabiner.lease_controller"] = { status = function() return "active" end }
			Dialog.on_error("karabiner.lease", TEMPLATE, "one")
			Dialog.on_error("karabiner.lease", TEMPLATE, "two")
			local first, second = world.timers[1], world.timers[2]
			first.fn()
			Dialog._reset()
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(rawequal(world.cancelled[1], second.handle), "only the pending hold is cancelled")
		end)
	end)
end)

helpers.describe("error window behaviour: the configuration scope", function()
	helpers.it("refuses every change while a transaction holds the switch", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			local owner = token()
			helpers.assert_eq(Dialog.scope_acquire(owner), true)
			helpers.assert_eq(Dialog.on_error("a", "t", "t"), false)
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_eq(Dialog.set_enabled(false), false)
			helpers.assert_nil(world.rewritten)
			helpers.assert_eq(Dialog.init(), false)
			helpers.assert_eq(error_lines(world), {})
			helpers.assert_eq(Dialog._reset(), false)
			helpers.assert_eq(Dialog.scope_release(owner), true)
			helpers.assert_eq(Dialog.on_error("a", "t", "t"), true)
			helpers.assert_eq(#world.timers, 1)
		end)
	end)

	helpers.it("lends the switch only between windows", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			Dialog.on_error("a", "t", "t")
			helpers.assert_eq(Dialog.scope_acquire(token()), false, "a window is scheduled")
			fire(world)
			helpers.assert_eq(Dialog.scope_acquire(token()), false, "a window is open")
			world.page({ body = { action = "close" } })
			helpers.assert_eq(Dialog.scope_acquire(token()), true)
		end)
	end)

	helpers.it("publishes a boolean only and restores the captured value", function()
		with_dialog({}, function(Dialog)
			Dialog.init()
			local owner = token()
			Dialog.scope_acquire(owner)
			local receipt = Dialog.scope_capture(owner)
			helpers.assert_eq(Dialog.scope_apply(owner, receipt, "off"), false)
			helpers.assert_eq(Dialog.is_enabled(), true)
			helpers.assert_eq(Dialog.scope_apply(owner, receipt, false), true)
			helpers.assert_eq(Dialog.is_enabled(), false)
			helpers.assert_eq(Dialog.scope_restore(owner, receipt), true)
			helpers.assert_eq(Dialog.is_enabled(), true)
		end)
	end)

	helpers.it("lends an uninitialised switch", function()
		with_dialog({}, function(Dialog)
			helpers.assert_eq(Dialog.scope_acquire(token()), true)
		end)
	end)
end)
