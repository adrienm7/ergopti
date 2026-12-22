--- tests/unit/hotstrings/ui/test_hotstring_palette_window.lua

--- ==============================================================================
--- MODULE: Hotstring Palette Window Test (macOS driver)
--- DESCRIPTION:
--- The macOS host of the hotstring palette over stubbed native owners: the
--- window takes its size from the shared manifest, the page receives the live
--- hotstrings with ⌘ and the digit row of the active input source, a chosen
--- hotstring is typed into the application the palette was opened from once
--- the window closed, and New hands the hotstring to the personal editor.
--- ==============================================================================

local helpers = require("tests.helpers")
local SessionWindow = require("tests.support.session_window_fixture")

--- Runs `run` with the palette window over stubbed native owners.
--- @param run function Receives the window module and the recorded context.
local function with_window(run)
	local context = { timers = {}, typed = {}, intents = {}, activated = 0 }
	-- The insertion delay is read from the real timing registry.
	helpers.provide_timings()
	local keymap = {
		palette_mappings = function()
			return {
				{ trigger = "brb", output = "be right back", repl = "be right back", group = "personal",
					section = "main", personal = true, kind = "text" },
				{ trigger = "go", output = "", repl = "{Left}", group = "magickey", section = "s", kind = "keys" },
			}
		end,
		get_meta_description = function() return nil end,
	}
	local stubs = {
		["core.ui.ui.tooltip.renderer"] = {
			resolve_placement = function() return { type = "caret", x = 50, y = 60, h = 10 }, { x = 0, y = 0, w = 1000, h = 800 } end,
			compute_position = function(anchor) return { x = anchor.x, y = anchor.y } end,
		},
		["hotstrings.engine.expander.utils"] = {
			emit_text = function(text) context.typed[#context.typed + 1] = text; return #text end,
			tokens_from_repl = function(repl) return { repl } end,
			emit_tokens = function(tokens) context.typed[#context.typed + 1] = tokens; return 1 end,
		},
		["core.events.timer_scheduler"] = {
			after = function(seconds, fn) context.timers[#context.timers + 1] = { seconds = seconds, fn = fn }; return {} end,
		},
		["clipboard.adapters.clipboard"] = {
			read_for_preview = function() return { concealed = true } end,
			write = function(text) context.copied = text; return true end,
		},
		["hotstrings.ui.hotstring_editor"] = {
			open_with_intent = function(intent) context.intents[#context.intents + 1] = { intent = intent }; return true end,
		},
	}
	local digits = { [18] = "&", [19] = "é", [20] = "\"", [21] = "'", [23] = "(", [22] = "§", [26] = "è", [28] = "!", [25] = "ç" }
	SessionWindow.with_window("hotstrings.ui.hotstring_palette", {
		size = { width = 600, height = 480, min_width = 400, min_height = 320 },
		stubs = stubs,
		hs = {
			keycodes = { map = digits },
			processInfo = { processID = 42 },
			application = { frontmostApplication = function()
				return { activate = function() context.activated = context.activated + 1 end,
					pid = function() return context.front_pid or 42 end }
			end },
		},
	}, context, function(window)
		window.init(keymap)
		run(window, context)
	end)
end

--- The state the page last received.
local function last_state(context)
	return SessionWindow.last_state(context, "receiveHotstringPalette")
end

helpers.describe("hotstring palette window (macOS)", function()
	helpers.it("lists the live hotstrings with ⌘ and the keys of the active input source", function()
		with_window(function(window, context)
			helpers.assert_eq(window.open(), true)
			helpers.assert_eq(context.bridge, "hotstring_palette_bridge")
			helpers.assert_eq(context.geometry, "hotstring_palette", "the shared manifest sizes the window")
			context.callbacks[1]({ body = "ready" })
			local state = last_state(context)
			helpers.assert_eq(#state.entries, 2)
			helpers.assert_eq(state.keys.modifier, "meta")
			helpers.assert_eq(state.keys.digits[1], "&", "an AZERTY Mac names the key the user presses")
			helpers.assert_eq(state.keys.digits[2], "é", "a letter outside ASCII keeps its case")
			helpers.assert_true(state.clipboard.concealed == true, "a password manager's secret is never sent")
		end)
	end)

	helpers.it("types the chosen hotstring into the application it was opened from, once closed", function()
		with_window(function(window, context)
			window.open()
			context.callbacks[1]({ body = "ready" })
			local state = last_state(context)
			context.callbacks[1]({ body = { action = "insert", session = state.session, id = state.entries[2].id } })
			helpers.assert_eq(context.views[1].deleted, 1, "the window closes first")
			helpers.assert_eq(context.activated, 1, "the application the user came from comes forward")
			helpers.assert_eq(#context.typed, 0, "nothing is typed before the focus is back")
			context.timers[1].fn()
			helpers.assert_eq(context.typed[1], { "{Left}" }, "a key output presses its keys")
		end)
	end)

	helpers.it("hands New to the personal editor and copies the share line", function()
		with_window(function(window, context)
			window.open()
			context.callbacks[1]({ body = "ready" })
			local state = last_state(context)
			context.callbacks[1]({ body = { action = "create", session = state.session, trigger = "ty", output = "thank you" } })
			helpers.assert_eq(context.intents[1].intent, { kind = "create", trigger = "ty", output = "thank you" })
			window.open()
			context.callbacks[#context.callbacks]({ body = "ready" })
			state = last_state(context)
			context.callbacks[#context.callbacks]({ body = { action = "share", session = state.session, id = state.entries[1].id } })
			helpers.assert_eq(context.copied, '"brb" = { output = "be right back" }')
		end)
	end)
end)

helpers.describe("hotstring palette window (macOS): a template that waits", function()
	helpers.it("(template-choices) shows a short list at the caret and reports the choice once the application is back", function()
		with_window(function(window, context)
			local settled = {}
			local request = { lines = { "Hello", "Hey" }, chosen = function(index) settled[#settled + 1] = index end,
				cancelled = function() settled[#settled + 1] = "cancelled" end }
			helpers.assert_eq(window.choose(request), true)
			helpers.assert_eq(context.options.frame, { x = 50, y = 60, w = 400, h = 320 }, "the preview's place, at the smallest size")
			helpers.assert_eq(window.choose(request), false, "one list at a time")
			context.callbacks[1]({ body = "ready" })
			local state = last_state(context)
			helpers.assert_eq(state.mode, "choose")
			context.callbacks[1]({ body = { action = "insert", session = state.session, id = "r2" } })
			helpers.assert_eq(context.views[1].deleted, 1)
			helpers.assert_eq(context.activated, 1)
			helpers.assert_eq(#settled, 0)
			context.timers[1].fn()
			helpers.assert_eq(settled, { 2 })
		end)
	end)

	helpers.it("(template-choices) a user who left for another application is not brought back", function()
		with_window(function(window, context)
			local settled = {}
			window.choose({ lines = { "a", "b" }, chosen = function() end, cancelled = function() settled[#settled + 1] = "cancelled" end })
			context.front_pid = 7
			context.callbacks[1]({ body = { action = "cancel", session = "" } })
			helpers.assert_eq(context.activated, 0)
			context.timers[1].fn()
			helpers.assert_eq(settled, { "cancelled" })
		end)
	end)

	helpers.it("(template-choices) the palette of a category hands its record over, or says none was chosen", function()
		with_window(function(window, context)
			local entries, records = window.catalogue()
			local settled = {}
			local options = { catalogue = { entries = { entries[1] }, records = records },
				chosen = function(record) settled[#settled + 1] = record.trigger end,
				cancelled = function() settled[#settled + 1] = "cancelled" end }
			window.open(options)
			context.callbacks[1]({ body = "ready" })
			local state = last_state(context)
			helpers.assert_eq(#state.entries, 1)
			context.callbacks[1]({ body = { action = "insert", session = state.session, id = state.entries[1].id } })
			window.open(options)
			context.callbacks[2]({ body = { action = "cancel", session = "" } })
			for _, timer in ipairs(context.timers) do timer.fn() end
			helpers.assert_eq(settled, { "brb", "cancelled" })
			helpers.assert_eq(#context.typed, 0, "the template types it, with the trigger erased")
		end)
	end)
end)
