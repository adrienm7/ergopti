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
local Engine = require("hotstrings.engine.engine")

local REMINDER = "hotstrings.engine.reminder"
local WORD_RESET = "hotstrings.engine.word_reset"

--- Extracts Main's two callbacks, as test_undo_owner.lua does.
--- @param environment table Controlled callback dependencies.
--- @return function character, function control
local function main_callbacks(environment)
	local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
	local source = file:read("*a"); assert(file:close())
	local first = assert(source:find("\tlocal function handle_char(", 1, true))
	local last = assert(source:find("\n\ton_char = input_capture_gate.guard(handle_char)", first, true))
	local body = "local _undoable; local on_char; " .. source:sub(first, last - 1)
	first = assert(source:find("\tlocal function handle_control(", 1, true))
	last = assert(source:find("\n\tlocal on_control = input_capture_gate.guard(handle_control)", first, true))
	body = body .. source:sub(first, last - 1) .. "\non_char=handle_char; return handle_char,handle_control"
	local chunk
	if loadstring then chunk = assert(loadstring(body)); setfenv(chunk, environment)
	else chunk = assert(load(body, "actual Main reminder callbacks", "t", environment)) end
	return chunk()
end

local function codepoints(text)
	local out = {}
	for ch in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do out[#out + 1] = ch end
	return out
end

--- Builds the daemon callbacks over a fresh engine and a text field.
--- @param options table { mode, app, field_mode, off_here, mappings }
--- @return table world
local function daemon(options)
	options = options or {}
	local state = { now = 1000, notices = {}, field = "", recorded = 0, paused = false, turns = {} }
	local WordReset = helpers.load_module(WORD_RESET)
	assert(WordReset.adopt_configuration({ hotstrings = { reminder_mode = options.mode or "reminder" } }))
	local engine = Engine.new()
	engine:load_mappings(options.mappings or {
		{ trigger = "ct★", replacement = "c’était", is_word = true, auto_expand = true },
		{ trigger = "rdv", replacement = "rendez-vous", is_word = true },
		{ trigger = "iban", replacement = "FR7612345678", is_word = true, is_case_sensitive = true, is_private = true },
	})
	local function erase(count)
		local cps = codepoints(state.field)
		state.field = table.concat(cps, "", 1, math.max(0, #cps - count))
	end
	local injector = {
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
	}
	local noop = function() end
	local logger = { debug = noop, info = noop, warn = noop, error = noop, success = noop, start = noop }
	local guard = {
		text_automation = function() return options.field_mode ~= "refused", options.field_mode or "field" end,
		blocks_text = function() return false end,
		current_context = function() return nil end,
		capture_text_owner = function() return { field = "owned" } end,
		invalidate = noop,
	}
	local reminder = helpers.load_module(REMINDER)
	local environment = setmetatable({
		injector = injector, secure_focus_guard = guard, engine = engine, Logger = logger, LOG = "test",
		script_actions = { is_paused = function() return state.paused end },
		keyboard_hook = { held_modifiers = function() return {} end },
		keyboard_shortcuts = { collision_identity = function(key) return key end, chord_name = noop, dispatch = noop },
		Monotonic = { now_ms = function() return state.now end, resolution_ms = function() return 1 end },
		WordReset = WordReset,
		terminators_mod = { is_terminator = function(ch) return ch == " " or ch == "." or ch == "\n" end,
			terminator_is_consumed = function() return false end },
		MagicKey = { get = function() return "★" end },
		RepeatKey = { is_enabled = function() return false end },
		CommitFollowup = require("hotstrings.engine.expander.commit_followup"),
		opts = { dry_run = false }, PREVIEW_MAX_CANDIDATES = 8,
		_cached_app_id = options.app or "gedit",
		keystats = { discard_roi = noop, record_roi_text = noop, is_unrecorded_app = function() return false end,
			suppress = noop, unsuppress = noop, on_keydown = noop, record_suggestion = noop, record_roi_key = noop,
			record_hotstring = function() state.recorded = state.recorded + 1 end,
			record_correction = noop, record_shortcut = noop },
		require = function(name)
			if name == REMINDER then return reminder end
			if name == "layouts.engine.game_keys_focus" then
				return { gaming = function() return false end, hotstrings_on = function() return options.off_here ~= true end }
			end
			return require(name)
		end,
	}, { __index = _G })
	local character, control = main_callbacks(environment)
	reminder.init({
		engine = engine, defer = function(fn) state.turns[#state.turns + 1] = fn end,
		notify = function(text) state.notices[#state.notices + 1] = text end,
		translate = function(key) return key .. " {1} {2}" end,
		caret_steps = injector.caret_steps,
		is_blocked = require("hotstrings.engine.matcher").language_blocked,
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

helpers.load_module(WORD_RESET)
helpers.load_module(REMINDER)
