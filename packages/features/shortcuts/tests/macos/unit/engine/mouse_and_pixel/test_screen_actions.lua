--- tests/unit/shortcuts/engine/mouse_and_pixel/test_screen_actions.lua

--- ==============================================================================
--- MODULE: Teleport, Screen Lock and Emoji Picker
--- DESCRIPTION:
--- The cursor goes to the center of the next screen and wraps after the last;
--- lock and emoji answer false when the native call refuses or a pause lands.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.shortcuts.mouse_display_fixture")

helpers.describe("mouse teleport", function()
	for _, case in ipairs({
		{ name = "first to second", current = 1, at = { 1001 + 960, -100 + 540 }, screen = "Desk" },
		{ name = "last wraps to first", current = 2, at = { 500, 400 }, screen = "Built-in" },
		{ name = "unlisted current goes to the first", current = 0, at = { 500, 400 }, screen = "Built-in" },
	}) do
		helpers.it("centers the cursor: " .. case.name, function()
			F.with_mouse(function(fx)
				fx.current = fx.screens[case.current]
					or F.screen(99, { x = 0, y = 0, w = 1, h = 1 }, "Gone")
				helpers.assert_eq(fx.subject.teleport_mouse(), true)
				helpers.assert_eq(fx.moves, { case.at })
				helpers.assert_true(fx.logged("info", "teleported to screen '" .. case.screen .. "'"))
				helpers.assert_eq(fx.timers[2].delay, 3, "the landing spotlight is the short one")
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "a nameless screen", screen = F.screen(9, { x = 10, y = 20, w = 4, h = 6 }) },
		{ name = "a screen whose name raises", screen = {
			id = function() return 9 end,
			frame = function() return { x = 10, y = 20, w = 4, h = 6 } end,
			name = function() error("no name") end,
		} },
	}) do
		helpers.it("still moves to " .. case.name, function()
			F.with_mouse(function(fx)
				fx.screens[2] = case.screen
				helpers.assert_eq(fx.subject.teleport_mouse(), true)
				helpers.assert_eq(fx.moves, { { 12, 23 } })
				helpers.assert_true(fx.logged("info", "teleported to screen 'unknown'"))
			end)
		end)
	end

	helpers.it("warns and does nothing with one screen", function()
		F.with_mouse(function(fx)
			fx.screens = { fx.screens[1] }
			helpers.assert_eq(fx.subject.teleport_mouse(), true)
			helpers.assert_eq(fx.notifications, { { "shortcuts.no_other_monitor", "warning" } })
			helpers.assert_eq(fx.moves, {})
			helpers.assert_true(fx.logged("info", "single screen"))
		end)
	end)
end)

helpers.describe("mouse teleport, part 2", function()
	for _, case in ipairs({
		{ name = "no current screen", log = { "warn", "could not determine current screen" },
			setup = function(fx) fx.current = nil end },
		{ name = "a raising current screen", log = { "warn", "could not determine current screen" },
			setup = function(fx) fx.on_current_screen = function() error("gone") end end },
		{ name = "a raising screen list", log = { "error", "could not enumerate screens" },
			setup = function(fx) fx.screens = "throw" end },
		{ name = "a non-table screen list", log = { "error", "could not enumerate screens" },
			setup = function(fx) fx.screens = false end },
		{ name = "a raising frame", log = { "warn", "target screen could not be resolved" },
			setup = function(fx) fx.screens[2].frame = function() error("unplugged") end end },
		{ name = "a missing frame", log = { "warn", "target screen could not be resolved" },
			setup = function(fx) fx.screens[2].frame = function() return nil end end },
		{ name = "a frame without x", log = { "warn", "target screen could not be resolved" },
			setup = function(fx) fx.screens[2].frame = function() return { y = 1, w = 2, h = 3 } end end },
		{ name = "a frame without y", log = { "warn", "target screen could not be resolved" },
			setup = function(fx) fx.screens[2].frame = function() return { x = 1, w = 2, h = 3 } end end },
		{ name = "a frame without width", log = { "warn", "target screen could not be resolved" },
			setup = function(fx) fx.screens[2].frame = function() return { x = 1, y = 2, h = 3 } end end },
		{ name = "a frame without height", log = { "warn", "target screen could not be resolved" },
			setup = function(fx) fx.screens[2].frame = function() return { x = 1, y = 2, w = 3 } end end },
		{ name = "a pause while reading the frame", log = { "warn", "target screen could not be resolved" },
			setup = function(fx)
				fx.screens[2].frame = function()
					fx.subject.pause_mouse_actions()
					return { x = 1, y = 2, w = 3, h = 4 }
				end
			end },
		{ name = "a pause and resume while reading the frame", log = { "warn", "could not be resolved" },
			setup = function(fx)
				fx.screens[2].frame = function()
					fx.subject.pause_mouse_actions()
					fx.subject.resume_mouse_actions()
					return { x = 1, y = 2, w = 3, h = 4 }
				end
			end },
	}) do
		helpers.it("refuses on " .. case.name, function()
			F.with_mouse(function(fx)
				case.setup(fx)
				helpers.assert_eq(fx.subject.teleport_mouse(), false)
				helpers.assert_eq(fx.moves, {})
				helpers.assert_eq(#fx.canvases, 0)
				helpers.assert_true(fx.logged(case.log[1], case.log[2]))
			end)
		end)
	end

	for _, case in ipairs({
		{ name = "the warp refuses", setup = function(fx) fx.move_result = false end },
		{ name = "the warp raises", setup = function(fx) fx.move_result = "throw" end },
		{ name = "a pause lands during the warp",
			setup = function(fx) fx.on_move = function() fx.subject.pause_mouse_actions() end end },
	}) do
		helpers.it("answers false and draws nothing when " .. case.name, function()
			F.with_mouse(function(fx)
				case.setup(fx)
				helpers.assert_eq(fx.subject.teleport_mouse(), false)
				helpers.assert_eq(#fx.canvases, 0)
				helpers.assert_true(fx.logged("error", "failed to set mouse position"))
			end)
		end)
	end

	helpers.it("reports the spotlight that could not be shown", function()
		F.with_mouse(function(fx)
			fx.on_canvas = function() return false end
			helpers.assert_eq(fx.subject.teleport_mouse(), false)
			helpers.assert_eq(#fx.moves, 1)
		end)
	end)
end)

helpers.describe("screen lock", function()
	helpers.it("locks through the system and says so", function()
		F.with_mouse(function(fx)
			helpers.assert_eq(fx.subject.lock_screen(), true)
			helpers.assert_eq(fx.locks, 1)
			helpers.assert_true(fx.logged("start", "Locking screen"))
			helpers.assert_true(fx.logged("success", "Screen locked"))
			helpers.assert_eq(fx.tags, { ["shortcuts.actions.system"] = true },
				"the lines file under the system actions")
		end)
	end)

	for _, case in ipairs({
		{ name = "raises", setup = function(fx) fx.lock_result = "throw" end },
		{ name = "is paused mid-call",
			setup = function(fx) fx.on_lock = function() fx.subject.pause_mouse_actions() end end },
	}) do
		helpers.it("answers false when the lock " .. case.name, function()
			F.with_mouse(function(fx)
				case.setup(fx)
				helpers.assert_eq(fx.subject.lock_screen(), false)
				helpers.assert_true(fx.logged("error", "lock_screen: failed"))
			end)
		end)
	end
end)

helpers.describe("emoji picker", function()
	helpers.it("types Ctrl+Cmd+Space once, without a delay", function()
		F.with_mouse(function(fx)
			helpers.assert_eq(fx.subject.open_emoji_picker(), true)
			helpers.assert_eq(fx.strokes, { { { "ctrl", "cmd" }, "space", 0 } })
			helpers.assert_true(fx.logged("start", "Opening emoji picker"))
			helpers.assert_true(fx.logged("success", "Emoji picker triggered"))
		end)
	end)

	-- The user has Ergopti's own picker on that very chord from a fresh install:
	-- typed over a live hotkey, it would open that picker and not the system's.
	helpers.it("lends the chord to macOS before it types it, or types nothing", function()
		F.with_mouse(function(fx)
			fx.subject.open_emoji_picker()
			helpers.assert_eq(fx.loans, { { { "ctrl", "cmd" }, "space", strokes = 0 } })
			fx.lend_result = false
			helpers.assert_eq(fx.subject.open_emoji_picker(), false)
			helpers.assert_eq(#fx.strokes, 1)
			helpers.assert_true(fx.logged("error", "open_emoji_picker: failed", "held by a hotkey"))
		end)
	end)

	for _, case in ipairs({
		{ name = "is refused", setup = function(fx) fx.stroke_result = false end },
		{ name = "answers a truthy non-boolean", setup = function(fx) fx.stroke_result = 1 end },
		{ name = "raises", setup = function(fx) fx.stroke_result = "throw" end },
		{ name = "is paused mid-call",
			setup = function(fx) fx.on_stroke = function() fx.subject.pause_mouse_actions() end end },
	}) do
		helpers.it("answers false when the stroke " .. case.name, function()
			F.with_mouse(function(fx)
				case.setup(fx)
				helpers.assert_eq(fx.subject.open_emoji_picker(), false)
				helpers.assert_true(fx.logged("error", "open_emoji_picker: failed"))
			end)
		end)
	end
end)

helpers.describe("admission while quiesced", function()
	for _, case in ipairs({
		{ call = "teleport_mouse", label = "Mouse teleport" },
		{ call = "lock_screen", label = "Screen lock" },
		{ call = "open_emoji_picker", label = "Emoji picker" },
		{ call = "toggle_display_mirror", label = "Display mirror toggle" },
		{ call = "spotlight_mouse", label = "Mouse spotlight" },
	}) do
		helpers.it("refuses " .. case.call .. " and names it", function()
			F.with_mouse(function(fx)
				helpers.assert_eq(fx.subject.pause_mouse_actions(), true)
				local argument = case.call == "spotlight_mouse" and 2 or nil
				helpers.assert_eq(fx.subject[case.call](argument), false)
				helpers.assert_true(fx.logged("warn", case.label .. " refused"))
				helpers.assert_eq(#fx.moves + fx.locks + #fx.strokes + #fx.processes + #fx.canvases, 0)
			end)
		end)
	end

	helpers.it("refuses a second action while a native call is still on the stack", function()
		F.with_mouse(function(fx)
			local nested, pending
			fx.on_lock = function()
				fx.on_lock = nil
				nested = fx.subject.open_emoji_picker()
				pending = fx.subject.has_pending_mouse_action()
			end
			helpers.assert_eq(fx.subject.lock_screen(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(pending, true)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), false,
				"a returned native call leaves nothing pending")
			helpers.assert_eq(fx.subject.open_emoji_picker(), true)
		end)
	end)
end)

helpers.describe("mouse action parents", function()
	helpers.it("treats no parent, an empty one and a non-string as the shortcut bindings", function()
		F.with_mouse(function(fx)
			for _, alias in ipairs({ "", 12 }) do
				fx.subject.pause_mouse_actions(alias)
				helpers.assert_eq(fx.subject.is_mouse_actions_paused("shortcut_bindings"), true)
				fx.subject.resume_mouse_actions(alias)
				helpers.assert_eq(fx.subject.is_mouse_actions_paused("shortcut_bindings"), false)
			end
			fx.subject.pause_mouse_actions("gestures")
			helpers.assert_eq(fx.subject.is_mouse_actions_paused(), false)
		end)
	end)

	helpers.it("pauses and stops idempotently, and resume answers true when open", function()
		F.with_mouse(function(fx)
			for _, call in ipairs({ "resume_mouse_actions", "pause_mouse_actions",
				"pause_mouse_actions", "stop_mouse_actions", "resume_mouse_actions",
				"stop_mouse_actions", "resume_mouse_actions" }) do
				helpers.assert_eq(fx.subject[call](), true, call)
			end
			helpers.assert_eq(fx.subject.is_mouse_actions_paused(), false)
			helpers.assert_eq(fx.subject.lock_screen(), true)
		end)
	end)

	for _, call in ipairs({ "pause_mouse_actions", "stop_mouse_actions", "resume_mouse_actions" }) do
		helpers.it(call .. " cannot report settled from inside a native call", function()
			F.with_mouse(function(fx)
				local inner
				fx.on_lock = function()
					fx.subject.pause_mouse_actions()
					inner = fx.subject[call]()
				end
				fx.subject.lock_screen()
				helpers.assert_eq(inner, false)
				helpers.assert_eq(fx.subject.is_mouse_actions_paused(), true)
				helpers.assert_eq(fx.subject.resume_mouse_actions(), true)
			end)
		end)
	end

	for _, call in ipairs({ "pause_mouse_actions", "stop_mouse_actions" }) do
		helpers.it(call .. " revokes a frame read even after a later resume", function()
			F.with_mouse(function(fx)
				fx.screens[2].frame = function()
					fx.subject[call]()
					fx.subject.resume_mouse_actions()
					return { x = 1, y = 2, w = 3, h = 4 }
				end
				helpers.assert_eq(fx.subject.teleport_mouse(), false)
				helpers.assert_eq(fx.moves, {})
			end)
		end)
	end
end)

helpers.describe("resume and the lifecycle's own words", function()
	helpers.it("leaves a running overlay alone when nothing is paused", function()
		F.with_mouse(function(fx)
			helpers.assert_eq(fx.subject.spotlight_mouse(), true)
			helpers.assert_eq(fx.subject.resume_mouse_actions(), true)
			helpers.assert_eq(fx.canvases[1].shown, true)
			helpers.assert_eq(fx.subject.has_pending_mouse_action(), true)
		end)
	end)

	helpers.it("closes admission while a resume cannot clear the leftover overlay", function()
		F.with_mouse(function(fx)
			fx.subject.spotlight_mouse()
			fx.canvases[1].delete_result = false
			fx.timers[2].callback()
			helpers.assert_eq(fx.subject.is_mouse_actions_paused(), false)
			helpers.assert_eq(fx.subject.resume_mouse_actions(), false)
			helpers.assert_eq(fx.subject.is_mouse_actions_paused(), true)
			helpers.assert_true(fx.logged("error", "mouse action resume cleanup retained spotlight canvas"))
		end)
	end)

	for _, case in ipairs({
		{ call = "pause_mouse_actions", word = "mouse action pause" },
		{ call = "stop_mouse_actions", word = "mouse action stop" },
	}) do
		helpers.it("names the " .. case.word .. " that retained an overlay", function()
			F.with_mouse(function(fx)
				fx.subject.spotlight_mouse()
				fx.canvases[1].delete_result = false
				helpers.assert_eq(fx.subject[case.call](), false)
				helpers.assert_true(fx.logged("error", case.word .. " retained spotlight canvas"))
			end)
		end)
	end
end)
