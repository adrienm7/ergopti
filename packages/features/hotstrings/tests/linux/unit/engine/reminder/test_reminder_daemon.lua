--- tests/unit/hotstrings/engine/reminder/test_reminder_daemon.lua

--- ==============================================================================
--- MODULE: Hotstring Reminder In The Daemon's Key Callbacks
--- DESCRIPTION:
--- Executes Main's actual character and control callbacks with the real
--- hotstring engine, the real reminder and the real word-reset rules; only the
--- output device, the focus guard, the notice and the metrics are doubles.
--- A text field stands behind the injector, so every case reads what the user
--- would see on screen after an erase and after its undo.
--- ==============================================================================

local helpers = require("tests.helpers")
local DaemonCallbacks = require("tests.support.hotstrings.daemon_callbacks")
local Engine = require("hotstrings.engine.engine")

local REMINDER = "hotstrings.engine.expander.reminder"
local WORD_RESET = "hotstrings.engine.word_reset"

local function codepoints(text)
	local out = {}
	for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = ch end
	return out
end

--- The text field behind the injector: what the user would see.
--- @param state table { field, queued, injections }.
--- @return table injector
--- @return function erase (count) Deletes the last characters.
local function text_field(state)
	local function erase(count)
		local cps = codepoints(state.field)
		state.field = table.concat(cps, "", 1, math.max(0, #cps - count))
	end
	return {
		_is_injecting = function() return false end,
		_begin_injection = function() end,
		_end_injection = function() return state.queued or {} end,
		caret_steps = function(text) return utf8.len(text) end,
		inject = function(count, text, _, replay)
			erase(count)
			state.field = state.field .. text .. (replay or "")
			state.injections = (state.injections or 0) + 1
			return { ok = true, cleanup_ok = true }
		end,
	}, erase
end

--- The focus guard's verdict of a case.
local function focus_guard(options)
	return {
		text_automation = function() return options.field_mode ~= "refused", options.field_mode or "field" end,
		blocks_text = function() return false end,
		current_context = function() return nil end,
		capture_text_owner = function() return { field = "owned" } end,
		invalidate = function() end,
	}
end

--- The callbacks' dependencies with the real reminder and word-reset rules.
local function environment_of(state, engine, injector, options)
	local WordReset = helpers.load_module(WORD_RESET)
	assert(WordReset.adopt_configuration({ hotstrings = { reminder_mode = options.mode or "reminder" } }))
	local reminder = helpers.load_module(REMINDER)
	local environment = DaemonCallbacks.environment(state, engine, {
		injector = injector, secure_focus_guard = focus_guard(options), WordReset = WordReset,
		script_actions = { is_paused = function() return state.paused end },
		keyboard_shortcuts = { collision_identity = function(key) return key end, chord_name = function() end,
			dispatch = function() end },
		terminators_mod = { is_terminator = function(ch) return ch == " " or ch == "." or ch == "\n" end,
			terminator_is_consumed = function() return false end },
		_cached_app_id = options.app or "gedit",
		require = function(name)
			if name == REMINDER then return reminder end
			if name == "layouts.engine.game_keys_focus" then
				return { gaming = function() return false end, hotstrings_on = function() return options.off_here ~= true end }
			end
			return require(name)
		end,
	})
	environment.keystats.record_hotstring = function() state.recorded = state.recorded + 1 end
	return environment, reminder
end

--- Builds the daemon callbacks over a fresh engine and a text field.
--- @param options table { mode, app, field_mode, off_here, mappings }
--- @return table world
local function daemon(options)
	options = options or {}
	local state = { now = 1000, notices = {}, field = "", recorded = 0, paused = false, turns = {} }
	local engine = Engine.new()
	engine:load_mappings(options.mappings or {
		{ trigger = "ct★", replacement = "c’était", is_word = true, auto_expand = true },
		{ trigger = "rdv", replacement = "rendez-vous", is_word = true },
		{ trigger = "iban", replacement = "FR7612345678", is_word = true, is_case_sensitive = true, is_private = true },
	})
	local injector, erase = text_field(state)
	local environment, reminder = environment_of(state, engine, injector, options)
	local character, control = DaemonCallbacks.load(environment)
	reminder.init({
		engine = engine, defer = function(fn) state.turns[#state.turns + 1] = fn end,
		notify = function(text) state.notices[#state.notices + 1] = text end,
		translate = function(key) return key .. " {1} {2}" end,
		caret_steps = injector.caret_steps,
		is_blocked = require("hotstrings.engine.matcher.app_gate").blocks,
	})
	local world = { engine = engine, state = state }
	function world.settle()
		local turns = state.turns
		state.turns = {}
		for _, fn in ipairs(turns) do fn() end
	end
	--- Types text one key at a time; the field receives each key first.
	function world.type(text)
		for _, ch in ipairs(codepoints(text)) do
			state.now = state.now + 50
			state.field = state.field .. ch
			character(ch, 0)
		end
		world.settle()
	end
	--- A plain Backspace, which the field receives first as under the grab.
	function world.backspace()
		state.now = state.now + 50
		erase(1)
		control("backspace", {})
		world.settle()
	end
	function world.chord(key)
		control("shortcut", { key = key, mods = { ctrl = true } })
	end
	world.settle()
	return world
end

local function notice(kind, typed, trigger)
	return "hotstring_reminder." .. kind .. " " .. typed .. " " .. trigger
end

helpers.describe("hotstring reminder in the daemon callbacks: the text left alone", function()
	helpers.it("(leave-text-alone) reminds and erases nothing", function()
		local Quiet = require("hotstrings.engine.matcher.quiet_typing")
		Quiet.install(function() return "★" end)
		for _, mode in ipairs({ "reminder", "strict" }) do
			local world = daemon({ mode = mode })
			Quiet.toggle()
			local ok, err = pcall(world.type, "c'était ")
			Quiet.toggle()
			assert(ok, err)
			world.settle()
			helpers.assert_eq(world.state.notices, {}, mode)
			helpers.assert_eq(world.state.field, "c'était ", mode)
			world.type("c'était ")
			world.settle()
			helpers.assert_eq(#world.state.notices, 1, mode .. " is back")
		end
	end)
end)

helpers.describe("hotstring reminder in the daemon callbacks", function()
	helpers.it("a text typed by hand is reminded once, and left as typed", function()
		local world = daemon()
		world.type("hier c'était bien ")
		helpers.assert_eq(world.state.notices, { notice("notice", "c'était", "ct★") })
		helpers.assert_eq(world.state.field, "hier c'était bien ")
		world.type("c'était ")
		helpers.assert_eq(#world.state.notices, 1, "the trigger is silent for its pause")
	end)

	helpers.it("strict mode erases the text, its mark and the space, and records no hotstring use", function()
		local world = daemon({ mode = "strict" })
		world.type("hier c'était. ")
		helpers.assert_eq(world.state.field, "hier ")
		helpers.assert_eq(world.engine:current_buffer(), "hier ", "the buffer reads what the field holds")
		helpers.assert_eq(world.state.notices, { notice("notice_erased", "c'était", "ct★") })
		helpers.assert_eq(world.state.recorded, 0)
		world.type("ct★")
		helpers.assert_eq(world.state.field, "hier c’était", "the trigger types it")
		helpers.assert_eq(world.state.recorded, 1)
	end)

	helpers.it("a Backspace right after an erase brings the text back, whole, and it stays", function()
		local world = daemon({ mode = "strict" })
		world.type("hier c'était ")
		world.backspace()
		helpers.assert_eq(world.state.field, "hier c'était ", "with the space that Backspace had deleted")
		helpers.assert_eq(world.engine:current_buffer(), "hier c'était ")
		world.type("bien, c'était ")
		helpers.assert_eq(world.state.field, "hier c'était bien, c'était ", "typed again, it is the user's choice")
		helpers.assert_eq(#world.state.notices, 1)
	end)

	helpers.it("a Backspace is an ordinary one once the notice is gone, or with nothing known before the text", function()
		local world = daemon({ mode = "strict" })
		world.type("hier c'était ")
		world.state.now = world.state.now + 60000
		world.backspace()
		helpers.assert_eq(world.state.field, "hier")
		world = daemon({ mode = "strict" })
		world.type("c'était ")
		helpers.assert_eq(world.state.field, "")
		world.state.field = "unseen "
		world.backspace()
		helpers.assert_eq(world.state.field, "unseen", "only what the key itself deleted is gone")
	end)
end)

helpers.describe("hotstring reminder in the daemon callbacks: what counts as typed by hand", function()
	helpers.it("the application's own undo keeps the text it brings back", function()
		local world = daemon({ mode = "strict" })
		world.type("hier c'était ")
		world.chord("z")
		world.type("puis c'était ")
		helpers.assert_eq(world.state.field, "hier puis c'était ")
	end)

	helpers.it("keys typed while the text is erased are kept, in order", function()
		local world = daemon({ mode = "strict" })
		world.type("hier c'était")
		world.state.queued = { "a", "b" }
		world.type(" ")
		helpers.assert_eq(world.engine:current_buffer(), "hier ab")
	end)

	helpers.it("a terminal and Enter are reminded, never erased", function()
		local world = daemon({ mode = "strict", app = "kitty" })
		world.type("echo c'était ")
		helpers.assert_eq(world.state.field, "echo c'était ")
		helpers.assert_eq(world.state.notices, { notice("notice", "c'était", "ct★") })
		world = daemon({ mode = "strict" })
		world.type("c'était\n")
		helpers.assert_eq(world.state.field, "c'était\n")
		helpers.assert_eq(#world.state.notices, 1)
	end)

	helpers.it("an expansion, its undo and a text around the caret's move are not typed by hand", function()
		local world = daemon()
		world.type("ct★ rdv ")
		helpers.assert_eq(world.state.field, "c’était rendez-vous ", "both expanded")
		helpers.assert_eq(#world.state.notices, 0)
		world = daemon({ mappings = { { trigger = "rdv", replacement = "rendez-vous", is_word = true } } })
		world.type("rendez-")
		world.engine:navigated()
		world.type("vous ")
		helpers.assert_eq(#world.state.notices, 0)
	end)

	helpers.it("the word corrected with Backspace is still typed by hand", function()
		local world = daemon()
		world.type("c'étaot")
		world.backspace()
		world.backspace()
		world.type("it ")
		helpers.assert_eq(#world.state.notices, 1)
	end)

	helpers.it("off, an unread or refused field, a listed application, a pause and a private output stay silent", function()
		for name, options in pairs({ off = { mode = "off" }, unread = { field_mode = "window" },
			refused = { field_mode = "refused" }, listed = { off_here = true } }) do
			local world = daemon(options)
			world.type("c'était ")
			helpers.assert_eq(#world.state.notices, 0, name)
			helpers.assert_eq(world.state.field, "c'était ", name)
		end
		local world = daemon({ mode = "strict" })
		world.state.paused = true
		world.type("c'était ")
		world.state.paused = false
		world.type(" FR7612345678 ")
		helpers.assert_eq(#world.state.notices, 0)
	end)
end)

helpers.describe("hotstring reminder in the daemon callbacks: the application's own scope", function()
	helpers.it("(hotstrings-personal-only-apps) only the user's own triggers are named where only those run", function()
		local AppGate = require("hotstrings.engine.matcher.app_gate")
		AppGate.set_personal_only(true)
		local ok, err = pcall(function()
			local world = daemon({ mappings = {
				{ trigger = "ct★", replacement = "c’était", is_word = true, auto_expand = true, group = "rolls" },
				{ trigger = "rdv", replacement = "rendez-vous", is_word = true, group = "personal" },
			} })
			world.type("c'était ")
			helpers.assert_eq(#world.state.notices, 0, "the pack's trigger types nothing there")
			world.type("rendez-vous ")
			helpers.assert_eq(world.state.notices, { notice("notice", "rendez-vous", "rdv") })
		end)
		AppGate.set_personal_only(false)
		if not ok then error(err, 0) end
	end)

	helpers.it("the daemon's own start gives the reminder every port it needs", function()
		local reminder = helpers.load_module(REMINDER)
		local turns, sent = {}, {}
		reminder.start({ engine = Engine.new(), defer = function(fn) turns[#turns + 1] = fn end,
			caret_steps = function(text) return #text end,
			notifier = { send = function(text, options) sent = { text, options } end } })
		helpers.assert_eq(#turns, 1, "the boot does not wait for it")
		turns[1]()
		helpers.assert_eq(pcall(reminder.init, {}), false, "it is started: a second start is refused")
		helpers.assert_eq(select(2, pcall(reminder.init, {})):find("already initialized", 1, true) ~= nil, true)
		reminder._reset_for_tests()
	end)
end)

helpers.load_module(WORD_RESET)
helpers.load_module(REMINDER)
