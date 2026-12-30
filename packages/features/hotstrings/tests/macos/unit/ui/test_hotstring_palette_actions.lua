--- tests/unit/hotstrings/ui/test_hotstring_palette_actions.lua

--- ==============================================================================
--- MODULE: Hotstring Palette Actions Tests
--- DESCRIPTION:
--- What the macOS palette does around a choice: the keycaps and category names
--- it shows, the typing into the application the user came from, the personal
--- editor, the pause, and each refusal and failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local SessionWindow = require("tests.support.session_window_fixture")

local DIGITS = { [18] = "a", [19] = "b", [20] = "c", [21] = "d", [23] = "e", [22] = "f", [26] = "g",
	[28] = "h", [25] = "i" }





-- ===============================
-- ===============================
-- ======= 1/ Harness ============
-- ===============================
-- ===============================

local function doubles(world)
	local logger = helpers.make_logger_stub()
	logger.warn = function(_, message, ...) world.warnings[#world.warnings + 1] = string.format(message, ...) end
	logger.error = function(_, message, ...) world.errors[#world.errors + 1] = string.format(message, ...) end
	logger.start = function(_, message) world.starts[#world.starts + 1] = message end
	logger.debug = function(_, message) world.traces[#world.traces + 1] = message end
	logger.success = function(_, message) world.successes[#world.successes + 1] = message end
	return {
		["core.logger.engine.logger"] = logger,
		["core.i18n.engine.i18n"] = { get = function(key) return world.translations[key] or key end },
		["platform.input.keycodes"] = { character_for = function(code) return world.digits[code] end },
		["core.ui.ui.tooltip.renderer"] = {
			resolve_placement = function() return "anchor", "screen" end,
			compute_position = function(anchor, size, screen)
				world.placed = { anchor, size.w, size.h, screen }
				return { x = 3, y = 4 }
			end,
		},
		["hotstrings.engine.expander.utils"] = {
			emit_text = function(text)
				world.typed[#world.typed + 1] = { "text", text }
				if world.answers.emit == "raise" then error("no target") end
				return world.answers.emit ~= "refuse"
			end,
			tokens_from_repl = function(repl) return { "tokens of " .. repl } end,
			emit_tokens = function(tokens) world.typed[#world.typed + 1] = { "keys", tokens[1] } end,
		},
		["core.events.timer_scheduler"] = {
			after = function(seconds, fn) world.timers[#world.timers + 1] = { seconds = seconds, fn = fn } end,
		},
		["clipboard.adapters.clipboard"] = {
			read_for_display = function() return "clip", "plain" end,
			write = function(text) world.copied = text; return true end,
		},
		["hotstrings.ui.hotstring_editor"] = {
			open_with_intent = function(intent) world.intents[#world.intents + 1] = intent; return world.answers.editor end,
		},
		["shortcuts.engine.timed_pause_owner"] = {
			start = function(minutes) world.paused[#world.paused + 1] = minutes; return true end,
		},
	}
end

--- Runs the real palette over one application the user came from.
local function with_palette(run)
	helpers.provide_timings()
	local world = { timers = {}, traces = {}, typed = {}, intents = {}, paused = {}, warnings = {}, errors = {},
		successes = {}, starts = {}, translations = {}, answers = {}, digits = DIGITS, activations = {}, front = 1 }
	world.delay = require("core.timing.engine.timings").ms("ui", "hotstring_palette_insert_delay_ms") / 1000
	local keymap = {
		palette_mappings = function()
			return {
				{ trigger = "brb", output = "be right back", repl = "be right back", group = "named", section = "a" },
				{ trigger = "go", output = "Left", repl = "{Left}", group = "described", section = "a", kind = "keys" },
				{ trigger = "zz", output = "sleep", group = "blank", section = "a" },
			}
		end,
		get_meta_description = function(id) return ({ described = "My own file", blank = "" })[id] end,
	}
	world.translations["category.named"] = "Translated"
	local application = { frontmostApplication = function()
		if world.front == nil then return nil end
		local pid = world.front
		return { pid = function() return pid end,
			activate = function() world.activations[#world.activations + 1] = pid end }
	end }
	SessionWindow.with_window("hotstrings.ui.hotstring_palette", {
		size = { width = 600, height = 480, min_width = 400, min_height = 320 },
		stubs = doubles(world),
		hs = { processInfo = { processID = 42 }, application = application },
	}, world, function(window)
		world.window = window
		window.init(keymap)
		--- Opens the page and returns the state it receives.
		function world.open(options)
			helpers.assert_eq(window.open(options), true)
			world.callbacks[#world.callbacks]({ body = "ready" })
			world.state = SessionWindow.last_state(world, "receiveHotstringPalette")
			return world.state
		end
		--- One page action on the row of this index.
		function world.act(action, index, extra)
			local body = { action = action, session = world.state.session,
				id = index and world.state.entries[index].id }
			for key, value in pairs(extra or {}) do body[key] = value end
			world.callbacks[#world.callbacks]({ body = body })
		end
		run(world)
	end)
end





-- ===============================
-- ===============================
-- ======= 2/ What Is Seen =======
-- ===============================
-- ===============================

helpers.describe("hotstring palette: what it shows", function()
	helpers.it("names categories by translation, then the file's description, then the id", function()
		with_palette(function(world)
			local entries = world.open().entries
			helpers.assert_eq({ entries[1].category_label, entries[2].category_label, entries[3].category_label },
				{ "Translated", "My own file", "blank" })
			helpers.assert_eq(world.state.keys, { modifier = "meta", modifier_label = "⌘",
				digits = { "A", "B", "C", "D", "E", "F", "G", "H", "I" } })
			helpers.assert_eq(world.state.clipboard.text, "clip")
			helpers.assert_eq(world.state.clipboard.concealed, nil)
		end)
	end)

	helpers.it("sends no keycap when one digit key has no character", function()
		for _, missing in ipairs({ false, "" }) do
			with_palette(function(world)
				local digits = {}
				for code, char in pairs(DIGITS) do digits[code] = char end
				digits[25] = missing or nil
				world.digits = digits
				helpers.assert_eq(world.open().keys, { modifier = "meta", modifier_label = "⌘" })
			end)
		end
	end)

	helpers.it("refuses a keymap without the palette's mappings, and to open without one", function()
		with_palette(function(world)
			for _, keymap in ipairs({ false, {}, { palette_mappings = true } }) do
				local ok, err = pcall(world.window.init, keymap or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "needs the hotstring engine")
			end
			local ok, err = pcall(function() world.window.init(nil) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "test_hotstring_palette_actions", "the caller is named")
		end)
		with_palette(function(world)
			package.loaded["hotstrings.ui.hotstring_palette"] = nil
			local fresh = require("hotstrings.ui.hotstring_palette")
			helpers.assert_eq(fresh.open(), false)
			helpers.assert_contains(world.errors[1], "not loaded")
			helpers.assert_eq(#world.views, 0)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Typing =============
-- ===============================
-- ===============================

helpers.describe("hotstring palette: typing the choice", function()
	helpers.it("types the text after the shared delay, once the application is forward", function()
		with_palette(function(world)
			world.open()
			world.act("insert", 1)
			helpers.assert_eq(world.activations, { 1 })
			helpers.assert_eq(world.timers[1].seconds, world.delay)
			world.timers[1].fn()
			helpers.assert_eq(world.starts[#world.starts], "Typing the hotstring chosen in the palette…")
			helpers.assert_eq(world.typed, { { "text", "be right back" } })
			helpers.assert_eq(#world.successes >= 1, true)
			helpers.assert_eq(world.successes[#world.successes], "Hotstring typed.")
			helpers.assert_eq(#world.warnings, 0)
		end)
	end)

	helpers.it("presses the keys of a key output", function()
		with_palette(function(world)
			world.open()
			world.act("insert", 2)
			world.timers[1].fn()
			helpers.assert_eq(world.typed, { { "keys", "tokens of {Left}" } })
			helpers.assert_eq(world.successes[#world.successes], "Hotstring typed.")
		end)
	end)

	helpers.it("warns when the text cannot be typed", function()
		for _, failure in ipairs({ "refuse", "raise" }) do
			with_palette(function(world)
				world.answers.emit = failure
				world.open()
				world.act("insert", 1)
				world.timers[1].fn()
				helpers.assert_contains(world.warnings[1], "could not be typed")
				helpers.assert_true(world.successes[#world.successes] ~= "Hotstring typed.")
			end)
		end
	end)

	helpers.it("types nothing when no application was in front", function()
		with_palette(function(world)
			world.front = nil
			world.open()
			world.act("insert", 1)
			helpers.assert_eq(#world.timers, 0)
			helpers.assert_contains(world.warnings[1], "no application was frontmost")
			helpers.assert_eq(world.views[1].deleted, 0, "the palette stays to say so")
			helpers.assert_eq(SessionWindow.last_state(world, "receiveHotstringPalette").notice,
				"hotstring_palette.refused")
		end)
	end)

	helpers.it("brings the application back when nothing is in front, not one the user chose", function()
		for _, front in ipairs({ { nil, 1 }, { 42, 1 }, { 9, 0 } }) do
			with_palette(function(world)
				local chosen = 0
				world.window.choose({ lines = { "x" }, chosen = function() end,
					cancelled = function() chosen = chosen + 1 end })
				world.front = front[1]
				world.window.choose({ lines = { "y" } })
				world.callbacks[1]({ body = { action = "cancel", session = "" } })
				helpers.assert_eq(#world.activations, front[2])
				helpers.assert_eq(world.timers[1].seconds, world.delay)
				world.timers[1].fn()
				helpers.assert_eq(chosen, 1)
				helpers.assert_contains(table.concat(world.traces, "\n"), "The choice list closed without a choice.")
			end)
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 4/ Hand-overs =========
-- ===============================
-- ===============================

helpers.describe("hotstring palette: editor, pause and lists", function()
	helpers.it("opens the editor on the chosen hotstring and leaves the application behind", function()
		with_palette(function(world)
			local settled = 0
			world.open({ cancelled = function() settled = settled + 1 end })
			world.act("edit", 1)
			helpers.assert_eq(world.intents, { { kind = "edit", trigger = "brb" } })
			helpers.assert_eq(world.views[1].deleted, 1)
			helpers.assert_eq({ #world.activations, #world.timers, settled }, { 0, 0, 0 })
		end)
	end)

	helpers.it("stays open when the editor refuses", function()
		with_palette(function(world)
			world.answers.editor = false
			world.open()
			world.act("create", nil, { trigger = "ty", output = "thanks" })
			helpers.assert_eq(world.views[1].deleted, 0)
			helpers.assert_eq(SessionWindow.last_state(world, "receiveHotstringPalette").notice,
				"hotstring_palette.new.refused")
		end)
	end)

	helpers.it("pauses for the minutes asked and copies an output", function()
		with_palette(function(world)
			world.open()
			world.act("copy", 1)
			helpers.assert_eq(world.copied, "be right back")
			world.open()
			world.act("pause", nil, { minutes = 15 })
			helpers.assert_eq(world.paused, { 15 })
		end)
	end)

	helpers.it("reports a palette closed without a choice, once", function()
		with_palette(function(world)
			local settled = 0
			world.open({ cancelled = function() settled = settled + 1 end })
			world.act("cancel")
			for _, timer in ipairs(world.timers) do timer.fn() end
			helpers.assert_eq(settled, 1)
		end)
	end)

	helpers.it("focuses an open palette, but gives a waiting trigger none of it", function()
		with_palette(function(world)
			world.open()
			helpers.assert_eq(world.window.open(), true)
			helpers.assert_eq(world.focused, true)
			world.focused = nil
			helpers.assert_eq(world.window.open({ chosen = function() end }), false)
			helpers.assert_eq(world.window.choose({ lines = { "a" } }), false)
			helpers.assert_eq(world.focused, nil)
			helpers.assert_eq(#world.views, 1)
		end)
	end)

	helpers.it("shows the choice list at the caret and reports only the choice", function()
		with_palette(function(world)
			local got = {}
			helpers.assert_eq(world.window.choose({ lines = { "a", "b" },
				chosen = function(index) got[#got + 1] = index end,
				cancelled = function() got[#got + 1] = "cancelled" end }), true)
			helpers.assert_eq(world.placed, { "anchor", 400, 320, "screen" })
			helpers.assert_eq(world.options.frame, { x = 3, y = 4, w = 400, h = 320 })
			world.callbacks[1]({ body = "ready" })
			world.state = SessionWindow.last_state(world, "receiveHotstringPalette")
			helpers.assert_eq(world.state.keys.modifier_label, "⌘")
			world.act("insert", nil, { id = "r1" })
			for _, timer in ipairs(world.timers) do timer.fn() end
			helpers.assert_eq(got, { 1 })
		end)
	end)
end)

helpers.describe("hotstring palette: editor, pause and lists (2)", function()
	helpers.it("lists the catalogue with its category names", function()
		with_palette(function(world)
			local entries, records = world.window.catalogue()
			helpers.assert_eq(#entries, 3)
			helpers.assert_eq(entries[1].category_label, "Translated")
			helpers.assert_eq(records[entries[2].id].trigger, "go")
		end)
	end)
end)
