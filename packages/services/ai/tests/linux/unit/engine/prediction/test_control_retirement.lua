--- tests/unit/ai/engine/prediction/test_control_retirement.lua

--- ==============================================================================
--- MODULE: Prediction Retirement On Forwarded Document Controls
--- DESCRIPTION:
--- Executes Main's real input, consumption and acceptance callbacks with the
--- shared matcher, AI engine and focus guard. The receiving document/caret is
--- independent of the matcher's buffer; only desktop, scheduler and transport
--- ports are controlled. No native keyboard or window is claimed here.
--- ==============================================================================
local helpers = require("tests.helpers")

--- Compiles actual Main callbacks, including its control-policy declarations.
--- @param environment table Existing callback dependencies.
--- @return table callbacks
local function main_callbacks(environment)
	local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
	local source = assert(file:read("*a")); assert(file:close())
	local function section(first_marker, last_marker)
		local first = assert(source:find(first_marker, 1, true))
		local last = assert(source:find(last_marker, first, true))
		return source:sub(first, last - 1)
	end
	local text = "local _undoable; local _last_offered; local physical_privacy_admission; local capture_owned_scancodes={}; local on_char;\n"
		.. section("\tlocal function handle_char(", "\n\ton_char = input_capture_gate.guard(handle_char)")
		.. section("\tlocal function handle_physical(", "\n\tlocal on_physical = input_capture_gate.guard(handle_physical,")
		.. section("\t-- 8.7) Define the control-key callback.", "\n\tlocal on_control = input_capture_gate.guard(handle_control)")
		.. section("\tlocal on_consume = input_capture_gate.guard(function(detail)", "\n\t-- Bind the same privacy owner")
		.. "\non_char=handle_char;return {char=handle_char,physical=handle_physical,control=handle_control,consume=on_consume}"
	local first = assert(source:find("\t\t\tapply_prediction = function(", 1, true))
	local last = assert(source:find("\n\t\t\tend,", first, true))
	local apply = source:sub(first + #"\t\t\tapply_prediction = ", last + #"\n\t\t\tend" - 1)
	local function compile(body)
		if loadstring then local chunk = assert(loadstring(body)); setfenv(chunk, environment); return chunk end
		return assert(load(body, "actual Main document-control callbacks", "t", environment))
	end
	local callbacks = compile(text)()
	callbacks.apply = compile("return " .. apply)()
	return callbacks
end

--- The text of every message the model was sent, joined.
--- @param messages table One request's messages.
--- @return string
local function prompt_text(messages)
	local parts = {}
	for _, message in ipairs(messages) do parts[#parts + 1] = tostring(message.content) end
	return table.concat(parts, "\n")
end

--- Gives each case a real stable native field and an independent document.
--- @param options table Optional count and hotstring word-reset policy.
--- @param body function Receives real engines, callbacks and observed wire state.
local function scenario(options, body)
	local journal = {}; for name, value in pairs(package.loaded) do journal[name] = value end
	local prediction, guard, injector
	local ok, failure = xpcall(function()
		for name in pairs(package.loaded) do
			if helpers.in_module_family(name, "modules.llm", true) then package.loaded[name] = nil end
		end
		for _, name in ipairs({ "metrics.engine.focus_guard", "metrics.engine.keystats", "platform.focus.secure_field_detector",
			"hotstrings.engine.word_reset", "hotstrings.engine.matcher.preferences", "layouts.adapters.keyboard_layout",
			"hotstrings.engine.injector", "clipboard.adapters.clipboard" }) do package.loaded[name] = nil end
		local state = { text = "", caret = 0, wire = {}, held = {}, requests = {}, submissions = {},
			cancelled = 0, offers = {}, overlay_showing = false, controls = 0, moves = 0, outputs = 0 }
		local logger = assert(dofile(require("core.fs.engine.paths").shared("core/logger/engine/init.lua")))
		logger.set_sink(function() end); package.loaded["core.logger.engine.shim"] = logger
		local preferences = require("tests.support.ai.preferences_fixture").new({ initial = {
			["llm.models.selected"] = "api", ["llm.profiles.auto_profile_for_model"] = false,
			["llm.profiles.active"] = "basic", ["llm.profiles.num_predictions"] = options.count or 1,
			["llm.trigger.secure_filter_enabled"] = true, ["llm.trigger.debounce_ms"] = 500,
			["llm.trigger.instant_on_word_end"] = false, ["llm.trigger.after_hotstring"] = false,
			["llm.display.streaming"] = true, ["llm.display.streaming_multi"] = true,
			["llm.generation.reset_on_nav"] = options.reset_on_nav,
		} })
		package.loaded["ai.engine.preferences"] = preferences
		package.loaded["ai.engine.settings.profiles"] = { init = function() return true end, is_enabled = function() return true end }
		package.loaded["ai.engine.settings.api_entries"] = { active = function()
			return { id = "owned", provider = "openai_compat", model = "fixture-model" }
		end }
		package.loaded["ai.engine.api.api_remote"] = {
			provider = function() return { default_model = "fixture-model" } end, serves = function() return true end,
			chat = function(_, _, messages, _, stream, done)
				state.submissions[#state.submissions + 1] = messages
				state.requests[#state.requests + 1] = { stream = stream, done = done }; return true
			end,
			cancel = function() state.cancelled = state.cancelled + 1; return true end,
		}
		prediction = require("ai.engine.prediction.engine")
		local policy = require("metrics.engine.keystats")
		local configuration = assert(policy.configuration_snapshot()); configuration.private_filter_enabled = false
		assert(policy.apply_configuration(configuration))
		local listener, snapshot
		local watch = { on_change = function(fn) listener = fn end, pump = function() end,
			barrier = function()
				snapshot = { bus = ":1.23", path = "/field/original", role = 61 }; listener(snapshot); return snapshot
			end, snapshot = function() return snapshot end,
			invalidate = function() snapshot = nil; listener(nil) end }
		local scheduler = require("tests.fakes").timer_scheduler()
		guard = require("metrics.engine.focus_guard").new({ watch = watch,
			detector = require("platform.focus.secure_field_detector"), keystats = policy, prediction = prediction,
			now_ms = function() return 1000 + scheduler.now * 1000 end,
			capture_context = function() return { app_id = "owned-editor", title = "owned-field", native_identity = "owned-window" } end,
			publish_context = function(context) return true, policy.is_context_protected(context.app_id, context.title) end,
		})
		package.loaded["core.ui.engine.display_server"] = { is_x11 = function() return true end,
			is_wayland = function() return false end, kind = function() return "x11" end }
		package.loaded["platform.input.keyboard_hook"] = { held_text_modifier_codes = function() return {} end,
			held_shortcut_modifier_codes = function() return {} end, held_forwarded_keys = function() return {} end,
			-- The fixture's evdev A=30 and space=57 belong to this physical provider.
			get_layout = function() return "qwerty" end,
			emergency_stop = function() state.stopped = true end }
		local layout = require("layouts.adapters.keyboard_layout")
		layout._set_table_for_test({ o = { keycode = 24, mods = {} }, k = { keycode = 37, mods = {} },
			a = { keycode = 30, mods = {} }, b = { keycode = 48, mods = {} }, [" "] = { keycode = 57, mods = {} } })
		local characters = { [24] = "o", [37] = "k", [30] = "a", [48] = "b", [57] = " " }
		local function edit(deletes, text)
			if state.selection then
				local first, last = state.selection[1], state.selection[2]
				state.text = state.text:sub(1, first) .. text .. state.text:sub(last + 1)
				state.caret, state.selection = first + #text, nil
				return
			end
			local start = math.max(0, state.caret - deletes)
			state.text = state.text:sub(1, start) .. text .. state.text:sub(state.caret + 1)
			state.caret = start + #text
		end
		injector = require("hotstrings.engine.injector")
		injector._set_uinput({ is_open = function() return true end, emit = function(code, value)
			state.wire[#state.wire + 1] = { code = code, value = value, caret = state.caret }
			state.held[code] = value == 1 or nil
			if value == 1 then
				if code == 14 then edit(1, "") elseif characters[code] then edit(0, characters[code]) end
			end
			return true
		end })
		injector._set_nanosleep_for_test(function() end)
		local matcher = require("hotstrings.engine.engine").new()
		matcher:attach_ai_context(require("ai.engine.api.context").new({ is_active = function() return prediction.is_enabled() end }))
		local WordReset = require("hotstrings.engine.word_reset")
		local settings = WordReset.snapshot(); settings.idle_seconds = 0
		settings.arrow_resets_word = options.arrow_resets_word ~= false
		if options.shortcut_resets_word ~= nil then settings.shortcut_resets_word = options.shortcut_resets_word end
		assert(WordReset.restore_configuration(settings)); WordReset.forget_last_key()
		local gate = require("platform.input.capture_gate").new()
		local keyboard_identity = require("shortcuts.engine.keyboard_shortcuts").collision_identity
		local environment = setmetatable({ engine = matcher, engine_mod = require("hotstrings.engine.engine"),
			TapHold = { observe_copy_activity = function() end },
			prediction_engine = prediction, injector = injector, secure_focus_guard = guard,
			shortcuts = options.restart_prediction and { is_enabled = function() return true end,
				is_caps_word_active = function() return false end } or nil,
			script_actions = require("shortcuts.engine.script_actions").new({ reset = function() end,
				reload = function() end, quit = function() end }),
			keystats = policy, WordReset = WordReset, InputEvent = require("platform.input.event"),
			Monotonic = { now_ms = function() return 1000 + scheduler.now * 1000 end }, _cached_app_id = "owned-editor",
			terminators_mod = { is_terminator = function() return false end },
			-- Main sizes the expansion delay from the physically held modifiers.
			keyboard_hook = { held_modifiers = function() return {} end, held_modifier_role = function() return false end },
			RepeatKey = { is_enabled = function() return false end }, opts = { dry_run = false }, Logger = logger,
			input_capture_gate = gate,
			-- Main delegates the committed expansion's follow-up to its own owner.
			CommitFollowup = require("hotstrings.engine.expander.commit_followup"),
			MagicKey = { get = function() return "★" end },
			script_chords = { on_key = function() return false end }, tap_keys = { on_key = function() return false end },
			wrap_on_type = { on_key = function() return false end, end_selection_window = function() return true end },
			consume_bound_chord = options.consume_bound_chord or function() return false end,
			keyboard_shortcuts = { collision_identity = keyboard_identity, chord_name = function() return nil end,
				dispatch = function()
					if options.restart_prediction then return prediction.trigger_now() end
					return false
				end },
		}, { __index = _G })
		-- Main requires the emulation per key; a case may stand in for it.
		if options.emulation then package.loaded["layouts.engine.registry.emulation"] = options.emulation end
		local callbacks = main_callbacks(environment)
		local overlay = { show = function(rows)
			state.offers = rows; state.overlay_showing = #rows > 0; return true
		end, hide = function() state.offers = {}; state.overlay_showing = false end,
			is_showing = function() return state.overlay_showing end,
			move = function(delta) state.moves = state.moves + delta; return true end,
			active_index = function() return 1 end }
		prediction.init({ engine = matcher, context = matcher:ai_context(), scheduler = scheduler, clock_ms = function() return scheduler.now * 1000 end,
			is_paused = environment.script_actions.is_paused, focus_id = guard.focused_text_identity,
			privacy_guard = guard.blocks_text, privacy_context = guard.current_context,
			overlay = overlay, apply_prediction = callbacks.apply, on_output = function() state.outputs = state.outputs + 1 end })
		assert(guard.prime())
		local target = assert(guard.focused_text_identity())
		function state.type(text)
			for char in text:gmatch(".") do
				callbacks.physical(30, "a", char, 1); edit(0, char); callbacks.char(char, 30)
			end
		end
		function state.control(name, code, mods)
			callbacks.physical(code, name, nil, 1)
			if callbacks.consume({ code = code, key = name, mods = mods or {} }) == true then return true end
			if name == "home" or name == "pageup" or name == "up" then state.caret = 0
			elseif name == "end" or name == "pagedown" or name == "down" then state.caret = #state.text
			elseif name == "left" then state.caret = math.max(0, state.caret - 1)
			elseif name == "right" then state.caret = math.min(#state.text, state.caret + 1)
			elseif name == "backspace" then edit(1, "")
			elseif name == "delete" then state.text = state.text:sub(1, state.caret) .. state.text:sub(state.caret + 2) end
			state.controls = state.controls + 1; callbacks.control(name, { mods = mods or {} })
			return false
		end
		function state.shortcut(vector)
			local original_hook = package.loaded["platform.input.keyboard_hook"]
			local hook = helpers.load_module("platform.input.keyboard_hook")
			local events, modifiers, raw_held = {}, {}, {}
			for _, pair in ipairs({ { "ctrl", 29 }, { "shift", 42 }, { "alt", 56 }, { "meta", 125 }, { "altgr", 100 } }) do
				if vector.mods[pair[1]] then modifiers[#modifiers + 1] = pair[2] end
			end
			local function event(code, value) events[#events + 1] = { type = 1, code = code, value = value } end
			for _, code in ipairs(modifiers) do event(code, 1) end
			event(vector.code, 1); event(vector.code, 0)
			for index = #modifiers, 1, -1 do event(modifiers[index], 0) end
			local forwarded, semantic, chars = false, nil, 0
			local driven, problem = pcall(hook._test_drive, events, {
				onPhysical = callbacks.physical, onConsume = callbacks.consume,
				captureEvent = function(code, value)
					if code ~= vector.code or value == 0 then return nil, nil, nil end
					local identity = vector.mods.shift and vector.key:upper() or vector.key
					return identity, identity, nil
				end,
				onChar = function() chars = chars + 1 end,
				onEmitRaw = function(code, value)
					raw_held[code] = value == 1 or nil
					if code == vector.code and value == 1 then
						forwarded = true
						if vector.effect == "paste" then edit(0, "PASTED")
						elseif vector.effect == "cut" then state.selection = { 3, 5 }; edit(0, "")
						elseif vector.effect == "undo" then state.text, state.caret = "hell", 4
						elseif vector.effect == "redo" then state.text, state.caret = "hello!", 6
						elseif vector.effect == "select" then state.selection = { 0, #state.text }; state.caret = #state.text end
					end
					return true
				end,
				onKey = function(name, detail)
					helpers.assert_true(forwarded, "the receiver edits before the actual semantic callback")
					semantic = { name = name, detail = detail }
					state.controls = state.controls + 1
					callbacks.control(name, detail)
				end,
			}, true)
			package.loaded["platform.input.keyboard_hook"] = original_hook
			if not driven then error(problem, 0) end
			helpers.assert_true(forwarded, "the actual Hook must forward the unbound editing chord")
			helpers.assert_eq(raw_held, {}, "all physical forwarded modifiers and keys must be released")
			helpers.assert_eq(chars, 0, "pasted or undone text must not become invented on_char input")
			helpers.assert_true(semantic ~= nil)
			helpers.assert_eq(semantic.name, "shortcut")
			helpers.assert_eq(semantic.detail.key, vector.mods.shift and vector.key:upper() or vector.key)
			helpers.assert_eq(semantic.detail.mods, vector.mods, "Main receives the actual named modifier map")
			return { state.text, state.caret, state.selection }
		end
		function state.respond(index, text)
			local request = assert(state.requests[index], "the real prediction engine must dispatch before completion")
			if request.stream then request.stream(text) end
			request.done(text, nil)
		end
		state.matcher, state.prediction, state.scheduler, state.callbacks = matcher, prediction, scheduler, callbacks
		body(state)
		helpers.assert_eq(guard.focused_text_identity(), target, "the same original field identity survives every caret edit")
		helpers.assert_eq(state.held, {}, "all controlled native key DOWNs receive cleanup UPs")
		helpers.assert_eq(state.stopped, nil, "context retirement does not stop a healthy input channel")
	end, debug.traceback)
	if injector then injector._set_uinput(nil); injector._set_nanosleep_for_test(nil) end
	if guard then guard.stop() end
	if prediction then prediction.shutdown_runtime() end
	for name in pairs(package.loaded) do if journal[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(journal) do package.loaded[name] = value end
	if not ok then error(failure, 0) end
end

local RESPONSE = " ok ok ok ok ok ok"
-- Every scenario types a completed word: an automatic prediction is armed at a
-- word boundary only (the shared ends_at_word_boundary rule), never inside one.

helpers.describe("Main feeds the AI its own typing context (llm.generation.reset_on_nav)", function()
	for _, control in ipairs({ { "left", 105 }, { "enter", 28 }, { "escape", 1 } }) do
		helpers.it("(ai-context) keeps the sentence across " .. control[1] .. " when navigation is not to reset it", function()
			scenario({ reset_on_nav = false }, function(s)
				s.type("hello "); s.control(control[1], control[2])
				helpers.assert_eq(s.matcher:current_buffer(), "", "the hotstring word was forgotten")
				s.type("x "); s.scheduler.test.advance(.5)
				helpers.assert_eq(#s.requests, 1, "the typed word still triggers a prediction")
				helpers.assert_contains(prompt_text(s.submissions[1]), "hello x ")
			end)
		end)

		helpers.it("(ai-context) starts the sentence over after " .. control[1] .. " by default", function()
			scenario({}, function(s)
				s.type("hello "); s.control(control[1], control[2])
				s.type("x "); s.scheduler.test.advance(.5)
				helpers.assert_true(#s.submissions >= 1, "the typed word must reach a prediction request")
				for _, submitted in ipairs(s.submissions) do
					helpers.assert_eq(prompt_text(submitted):find("hello", 1, true), nil,
						"the sentence left behind the caret must not reach the model")
				end
			end)
		end)
	end

	helpers.it("(ai-context) lets a manual request see the sentence that navigation did not clear", function()
		scenario({ reset_on_nav = false }, function(s)
			s.type("hello"); s.control("left", 105)
			helpers.assert_eq(s.prediction.trigger_now(), true)
			s.scheduler.test.advance(0)
			helpers.assert_contains(prompt_text(s.submissions[#s.submissions]), "hello")
		end)
	end)
end)

helpers.describe("Main retires AI at forwarded document controls", function()
	helpers.it("does not submit the pre-Home context after debounce", function()
		scenario({}, function(s)
			s.type("hello "); helpers.assert_eq(s.matcher:current_buffer(), "hello ")
			helpers.assert_eq(s.control("home", 102), false)
			helpers.assert_eq(s.matcher:current_buffer(), "")
			s.scheduler.test.advance(.5)
			if #s.requests > 0 then s.respond(1, RESPONSE) end
			local accepted = s.prediction.accept(1)
			helpers.assert_eq(#s.requests, 0, "obsolete debounce submitted; accepted=" .. tostring(accepted) .. ", document=" .. s.text)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(s.text, "hello "); helpers.assert_eq(s.caret, 0)
		end)
	end)

	for _, control in ipairs({ { "home", 102 }, { "end", 107 }, { "pageup", 104 }, { "pagedown", 109 },
		{ "left", 105 }, { "right", 106 }, { "up", 103 }, { "down", 108 }, { "delete", 111 },
		{ "insert", 110 }, { "enter", 28, { ctrl = true } }, { "escape", 1 }, { "backspace", 14 } }) do
		helpers.it("rejects late streaming, completion and acceptance after " .. control[1], function()
			scenario({}, function(s)
				s.type("hello "); s.scheduler.test.advance(.5)
				helpers.assert_eq(#s.requests, 1)
				helpers.assert_eq(s.control(control[1], control[2], control[3]), false)
				local document, caret = s.text, s.caret
				s.respond(1, RESPONSE)
				local offered, visible = s.prediction.has_suggestions(), s.overlay_showing
				local accepted = s.prediction.accept(1)
				helpers.assert_eq(offered, false, "late offer remained; accepted=" .. tostring(accepted) .. ", document=" .. s.text)
				helpers.assert_eq(visible, false); helpers.assert_eq(accepted, false)
				helpers.assert_eq({ s.text, s.caret }, { document, caret }); helpers.assert_eq(s.outputs, 0)
			end)
		end)
	end

	helpers.it("withdraws an already visible prediction before Home can relocate acceptance", function()
		scenario({}, function(s)
			s.type("hello "); s.scheduler.test.advance(.5); s.respond(1, RESPONSE)
			helpers.assert_true(s.prediction.has_suggestions() and s.overlay_showing)
			s.control("home", 102)
			local offered = s.prediction.has_suggestions(); local accepted = s.prediction.accept(1)
			helpers.assert_eq(offered, false, "Home kept an obsolete visible offer; accepted=" .. tostring(accepted))
			helpers.assert_eq(accepted, false); helpers.assert_eq(s.text, "hello "); helpers.assert_eq(s.caret, 0)
		end)
	end)

	helpers.it("retires a forwarded arrow even when hotstring word reset is off", function()
		scenario({ arrow_resets_word = false }, function(s)
			s.type("hello "); s.scheduler.test.advance(.5); s.control("left", 105)
			helpers.assert_eq(s.matcher:current_buffer(), "hello ", "the hotstring preference keeps its original meaning")
			s.respond(1, RESPONSE)
			helpers.assert_eq(s.prediction.has_suggestions(), false)
			helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq({ s.text, s.caret }, { "hello ", 5 })
		end)
	end)

	-- Predictions run only while the user does nothing (2026-11-06): a key the
	-- tooltip does not own is activity even when the document is unchanged.
	for _, control in ipairs({ { "f1", 59 }, { "f12", 88 }, { "shortcut", 31, { ctrl = true } } }) do
		helpers.it("cancels the request in flight and its late offer through " .. control[1], function()
			scenario({}, function(s)
				s.type("hello "); s.scheduler.test.advance(.5); s.control(control[1], control[2], control[3])
				s.respond(1, RESPONSE)
				helpers.assert_eq(s.prediction.has_suggestions(), false)
				helpers.assert_eq(s.overlay_showing, false)
				helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq(s.text, "hello ")
			end)
		end)

		helpers.it("hides a shown offer through " .. control[1], function()
			scenario({}, function(s)
				s.type("hello "); s.scheduler.test.advance(.5); s.respond(1, RESPONSE)
				helpers.assert_true(s.prediction.has_suggestions() and s.overlay_showing)
				s.control(control[1], control[2], control[3])
				helpers.assert_eq(s.prediction.has_suggestions(), false)
				helpers.assert_eq(s.overlay_showing, false)
			end)
		end)
	end

	helpers.it("does not retire an offer for physical modifiers or locks", function()
		scenario({}, function(s)
			s.type("hello "); s.scheduler.test.advance(.5)
			-- The actual hook returns before semantic control dispatch for these keys.
			for _, code in ipairs({ 42, 29, 58 }) do s.callbacks.physical(code, "modifier", nil, 1) end
			s.respond(1, RESPONSE)
			helpers.assert_true(s.prediction.has_suggestions()); helpers.assert_true(s.prediction.accept(1))
			helpers.assert_eq(s.text, "hello" .. RESPONSE)
		end)
	end)

	helpers.it("keeps a genuinely consumed tooltip arrow out of the document-control handler", function()
		scenario({ count = 2 }, function(s)
			s.type("hello "); s.scheduler.test.advance(.5); s.respond(1, RESPONSE)
			s.scheduler.test.advance(1); s.respond(2, " ko ko ko ko ko ko")
			helpers.assert_eq(#s.prediction.get_suggestions(), 2)
			helpers.assert_true(s.control("left", 105))
			helpers.assert_eq({ s.controls, s.moves, s.caret, s.text }, { 0, -1, 6, "hello " })
			helpers.assert_eq(#s.prediction.get_suggestions(), 2)
		end)
	end)

	helpers.it("lets the actual consumed validation chord commit the current offer", function()
		scenario({}, function(s)
			s.type("hello "); s.scheduler.test.advance(.5); s.respond(1, RESPONSE)
			helpers.assert_true(s.control("1", 2))
			helpers.assert_eq(s.controls, 0); helpers.assert_eq(s.text, "hello" .. RESPONSE)
			helpers.assert_eq(s.outputs, 1); helpers.assert_eq(s.prediction.has_suggestions(), false)
		end)
	end)

	-- The layout emulation types every key it maps in the key's place. It once
	-- ran first, so an emulated digit never reached the shown offer and a bound
	-- keyboard slot never fired: Windows runs the slot first and macOS lets the
	-- digit accept (ILL-001, ILL-002, emulation-consume-order).
	local function emulating_everything(calls)
		return { on_key = function(detail) calls[#calls + 1] = detail.key; return true end }
	end

	helpers.it("lets the validation digit accept the offer under the layout emulation (emulation-consume-order)", function()
		local emulated = {}
		scenario({ emulation = emulating_everything(emulated) }, function(s)
			s.type("hello "); s.scheduler.test.advance(.5); s.respond(1, RESPONSE)
			helpers.assert_true(s.control("1", 2), "the digit is the offer's")
			helpers.assert_eq(s.text, "hello" .. RESPONSE)
			helpers.assert_eq(emulated, {}, "the emulation never typed the digit")
		end)
	end)

	helpers.it("fires a bound keyboard slot before the layout emulation (emulation-consume-order)", function()
		local emulated, bound = {}, {}
		local function consume_bound_chord(detail)
			if detail.key == "u" and detail.mods.ctrl then bound[#bound + 1] = detail.key; return true end
			return false
		end
		scenario({ emulation = emulating_everything(emulated), consume_bound_chord = consume_bound_chord }, function(s)
			helpers.assert_eq(s.callbacks.consume({ code = 22, key = "u", mods = { ctrl = true } }), true)
			helpers.assert_eq(bound, { "u" }, "the slot ran")
			helpers.assert_eq(emulated, {}, "and the emulation never saw its chord")
			helpers.assert_eq(s.callbacks.consume({ code = 30, key = "a", mods = {} }), true)
			helpers.assert_eq(emulated, { "a" }, "an unbound key is still emulated")
		end)
	end)

	helpers.it("retires replacement-context work before the hotstring Undo early return", function()
		scenario({}, function(s)
			helpers.assert_true(s.matcher:load_mappings({ { trigger = "ab", replacement = "ok ", auto_expand = true } }))
			s.type("ab"); helpers.assert_eq(s.text, "ok ")
			s.scheduler.test.advance(.5); helpers.assert_eq(#s.requests, 1)
			s.control("backspace", 14); helpers.assert_eq(s.text, "ab")
			s.respond(1, RESPONSE)
			helpers.assert_eq(s.prediction.has_suggestions(), false)
			helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq(s.text, "ab")
		end)
	end)
end)

--- Compiles Main's real pointer callback against the scenario's engine.
--- @param prediction table The real prediction engine.
--- @return function on_pointer_event
local function main_pointer_callback(prediction)
	local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "rb"))
	local source = assert(file:read("*a")); assert(file:close())
	local first = assert(source:find("\tlocal function on_pointer_event(", 1, true))
	local last = assert(source:find("\n\tend\n", first, true))
	local body = source:sub(first, last + #"\n\tend") .. "\nreturn on_pointer_event"
	local environment = setmetatable({
		keystats = { record_pointer = function() end },
		shortcuts = nil,
		prediction_engine = prediction,
	}, { __index = _G })
	local chunk
	if loadstring then chunk = assert(loadstring(body)); setfenv(chunk, environment)
	else chunk = assert(load(body, "actual Main pointer callback", "t", environment)) end
	return chunk()
end

helpers.describe("Main cancels AI on pointer activity (predictions run only while idle)", function()
	local REL_X, REL_WHEEL = 0, 8
	for _, vector in ipairs({
		{ label = "a pointer move", kind = "motion", code = REL_X, value = 3 },
		{ label = "a wheel turn", kind = "motion", code = REL_WHEEL, value = -1 },
		{ label = "a touchpad coordinate", kind = "absolute_motion", code = 0, value = 512 },
	}) do
		helpers.it("cancels the request in flight and drops its late answer on " .. vector.label, function()
			scenario({}, function(s)
				local on_pointer_event = main_pointer_callback(s.prediction)
				s.type("hello "); s.scheduler.test.advance(.5)
				helpers.assert_eq(#s.requests, 1)
				on_pointer_event(vector.kind, vector.code, vector.value, "mouse")
				s.respond(1, RESPONSE)
				helpers.assert_eq(s.prediction.has_suggestions(), false)
				helpers.assert_eq(s.overlay_showing, false)
				helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq(s.text, "hello ")
			end)
		end)

		helpers.it("hides a shown prediction on " .. vector.label, function()
			scenario({}, function(s)
				local on_pointer_event = main_pointer_callback(s.prediction)
				s.type("hello "); s.scheduler.test.advance(.5); s.respond(1, RESPONSE)
				helpers.assert_true(s.prediction.has_suggestions() and s.overlay_showing)
				on_pointer_event(vector.kind, vector.code, vector.value, "mouse")
				helpers.assert_eq(s.prediction.has_suggestions(), false)
				helpers.assert_eq(s.overlay_showing, false)
			end)
		end)
	end

	helpers.it("cancels a debounce still waiting, so no request leaves", function()
		scenario({}, function(s)
			local on_pointer_event = main_pointer_callback(s.prediction)
			s.type("hello ")
			on_pointer_event("motion", REL_X, 1, "mouse")
			s.scheduler.test.advance(.5)
			helpers.assert_eq(#s.requests, 0, "the pause was interrupted by the pointer")
		end)
	end)

	helpers.it("ignores a zero-distance report and frames", function()
		scenario({}, function(s)
			local on_pointer_event = main_pointer_callback(s.prediction)
			s.type("hello "); s.scheduler.test.advance(.5)
			on_pointer_event("motion", REL_X, 0, "mouse")
			on_pointer_event("frame", 0, 0, "mouse")
			s.respond(1, RESPONSE)
			helpers.assert_true(s.prediction.has_suggestions(), "an idle user sees the answer")
			helpers.assert_true(s.prediction.accept(1)); helpers.assert_eq(s.text, "hello" .. RESPONSE)
		end)
	end)
end)

helpers.describe("Main retires AI at forwarded standard editing chords", function()
	local vectors = {
		{ label = "Ctrl+V", key = "v", code = 47, mods = { ctrl = true }, effect = "paste" },
		{ label = "Ctrl+Shift+V", key = "v", code = 47, mods = { ctrl = true, shift = true }, effect = "paste" },
		{ label = "Ctrl+X", key = "x", code = 45, mods = { ctrl = true }, effect = "cut" },
		{ label = "Ctrl+Z", key = "z", code = 44, mods = { ctrl = true }, effect = "undo" },
		{ label = "Ctrl+Shift+Z", key = "z", code = 44, mods = { ctrl = true, shift = true }, effect = "redo" },
		{ label = "Ctrl+Y", key = "y", code = 21, mods = { ctrl = true }, effect = "redo" },
		{ label = "Ctrl+A", key = "a", code = 30, mods = { ctrl = true }, effect = "select" },
	}
	for _, vector in ipairs(vectors) do
		for _, phase in ipairs({ "debounce", "late", "visible" }) do
			helpers.it("editing-chord-owner retires " .. phase .. " through " .. vector.label, function()
				scenario({}, function(s)
					s.type("hello ")
					if phase ~= "debounce" then s.scheduler.test.advance(.5); helpers.assert_eq(#s.requests, 1) end
					if phase == "visible" then
						s.respond(1, RESPONSE)
						helpers.assert_true(s.prediction.has_suggestions() and s.overlay_showing)
					end
					local received = s.shortcut(vector)
					local expected = vector.effect == "paste" and { "hello PASTED", 12 }
						or vector.effect == "cut" and { "hel ", 3 }
						or vector.effect == "undo" and { "hell", 4 }
						or vector.effect == "redo" and { "hello!", 6 } or { "hello ", 6, { 0, 6 } }
					helpers.assert_eq(received, expected, "the forwarded chord must actually edit the independent receiver")
					if phase == "debounce" then s.scheduler.test.advance(.5) end
					if phase ~= "visible" and #s.requests > 0 then s.respond(1, RESPONSE) end
					local offered, visible = s.prediction.has_suggestions(), s.overlay_showing
					local accepted = s.prediction.accept(1)
					if phase == "debounce" then helpers.assert_eq(#s.requests, 0, "editing must retire the original pending prompt") end
					helpers.assert_eq(offered, false, "a standard edit cannot retain its old AI offer; accepted=" .. tostring(accepted))
					helpers.assert_eq(visible, false); helpers.assert_eq(accepted, false)
					helpers.assert_eq({ s.text, s.caret, s.selection }, received, "obsolete acceptance must not mutate the independently edited document")
					helpers.assert_eq(s.outputs, 0)
				end)
			end)
		end
	end

	helpers.it("(ai-context) a paste or undo changes the text by an unknown amount, so navigation retention does not keep it", function()
		for _, vector in ipairs({ vectors[1], vectors[4] }) do
			scenario({ reset_on_nav = false }, function(s)
				s.type("hello "); s.shortcut(vector)
				s.type("x "); s.scheduler.test.advance(.5)
				helpers.assert_true(#s.submissions >= 1, "the control must reach a prediction request")
				for _, submitted in ipairs(s.submissions) do
					helpers.assert_eq(prompt_text(submitted):find("hello", 1, true), nil,
						vector.label .. " left a context that no longer describes the field")
				end
			end)
		end
	end)

	helpers.it("editing-chord-owner retires paste even when shortcut word reset is off", function()
		scenario({ shortcut_resets_word = false }, function(s)
			s.type("hello "); s.scheduler.test.advance(.5)
			local received = s.shortcut(vectors[1])
			helpers.assert_eq(s.matcher:current_buffer(), "hello ", "the matcher preference remains independent of AI caret retirement")
			s.respond(1, RESPONSE)
			helpers.assert_eq(s.prediction.has_suggestions(), false)
			helpers.assert_eq(s.prediction.accept(1), false)
			helpers.assert_eq({ s.text, s.caret, s.selection }, received)
		end)
	end)

	for _, vector in ipairs({
		{ label = "Ctrl+C", key = "c", code = 46, mods = { ctrl = true } },
		{ label = "Ctrl+S", key = "s", code = 31, mods = { ctrl = true } },
		{ label = "Ctrl+Alt+V", key = "v", code = 47, mods = { ctrl = true, alt = true } },
		{ label = "Ctrl+Meta+V", key = "v", code = 47, mods = { ctrl = true, meta = true } },
		{ label = "Ctrl+AltGr+V", key = "v", code = 47, mods = { ctrl = true, altgr = true } },
	}) do
		-- An unclassified chord leaves the document alone, but it is still a key
		-- the tooltip does not own: predictions run only while the user does
		-- nothing (2026-11-06), so the request in flight and its answer go.
		helpers.it("editing-chord-owner keeps the document but cancels the offer through unclassified " .. vector.label, function()
			scenario({}, function(s)
				s.type("hello "); s.scheduler.test.advance(.5)
				s.shortcut(vector); s.respond(1, RESPONSE)
				helpers.assert_eq(s.prediction.has_suggestions(), false)
				helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq(s.text, "hello ")
			end)
		end)
	end

	helpers.it("editing-chord-owner retires before the dispatch port starts a successor request", function()
		scenario({ restart_prediction = true }, function(s)
			s.type("hello "); s.scheduler.test.advance(.5)
			s.shortcut(vectors[1])
			s.respond(1, RESPONSE); helpers.assert_eq(s.prediction.has_suggestions(), false)
			-- The actual rate limiter delays a same-tick successor; it must survive
			-- the remaining control callback before its transport is dispatched.
			s.scheduler.test.advance(1)
			helpers.assert_eq(#s.requests, 2, "the bound action must actually start its new request")
			s.respond(2, RESPONSE); helpers.assert_true(s.prediction.has_suggestions(), "the later action's own request must survive")
		end)
	end)
end)


-- Whole-Main regression fixture: configuration/desktop/input/transport ports are
-- controlled. Main is loaded intact and initializes the actual AI/focus owners.
do
	local shared_engine = require("hotstrings.engine.matcher")
	local shared_new = shared_engine.new

	local function whole_main(options, body)
		local journal, path_before = {}, package.path
		for name, value in pairs(package.loaded) do journal[name] = value end
		local marker = assert(os.tmpname())
		local owned_paths = { [marker] = true }
		local fixture_state, fixture_prediction
		local ok, failure = xpcall(function()
			for name in pairs(package.loaded) do
				if helpers.in_module_family(name, "modules.llm", true) or helpers.in_module_family(name, "modules.keystats", true)
					or helpers.in_module_family(name, "modules.hotstrings", true) or helpers.in_module_family(name, "modules.shortcuts", true) then package.loaded[name] = nil end
			end
			for _, name in ipairs({ "platform.input.keyboard_hook", "platform.input.evdev_reader", "platform.input.modifier_broker",
				"layouts.adapters.keyboard_layout", "platform.focus.secure_field_detector", "clipboard.adapters.clipboard", "core.events.timer_scheduler",
				"hotstrings.engine.matcher.preferences", "ai.engine.preferences", "metrics.engine.preferences", "core.logger.engine.monotonic",
				"settings.engine.paths", "settings.engine.migration.migrate", "core.text.engine.toml_codec.writer",
				-- Main initializes these owners once; an earlier suite may have loaded them.
				"layouts.engine.emulation.pause_layout_switch", "layouts.engine.registry.emulation",
				"platform.focus.text_automation_status" }) do package.loaded[name] = nil end
			local root, key, phase, modifier = helpers.driver_root(), options.key or "u", options.phase or "late", options.modifier or "ctrl"
			local app = options.app or "gnome-terminal"
			local action_mode = options.mode or "none"
			local terminal = app == "gnome-terminal"
			local role = terminal and 60 or 61
			package.path = root .. "/?.lua;" .. root .. "/?/init.lua;" .. root .. "/../common/?.lua;" .. root .. "/../common/?/init.lua;" .. package.path
			require("core.lifecycle.engine.compat.utf8").install()
			local Json = require("core.text.engine.json")
			local state = { requests = {}, cancellations = 0, text = "", caret = 0, output = 0, overlays = {}, chars = 0, controls = 0, forwarded = 0, read_frame = 1 }
			fixture_state = state
			local function noop() end
			local function yes() return true end
			local function no() return false end
			local function put(name, module) package.loaded[name] = module; return module end
			put("settings.engine.paths", { config = function(name)
			  local file = marker .. "." .. name; owned_paths[file] = true; return file
			end, get_config_dir = function() return marker .. ".config-dir" end,
			  -- The layout registry reads its data folder when Main loads it first.
			  data = function() return marker .. ".data-dir" end,
			  -- What belongs to this computer, such as the widgets of its desktop: nothing here.
			  state = function() return marker .. ".state-dir" end })
			put("core.fs.adapters.storage", require("tests.fakes").storage())
			local scheduler = require("tests.fakes").timer_scheduler()
			put("core.events.timer_scheduler", scheduler)
			put("core.logger.engine.monotonic", { now_ms = function() return 1000 + scheduler.now * 1000 end, resolution_ms = function() return .001 end })
			local logger = assert(dofile(root .. "/../common/core/logger/engine/init.lua")); logger.set_sink(function(line) state.last_log = tostring(line) end)
			put("core.logger.engine.shim", logger)
			put("core.logger.engine.sink", { install = yes })
			put("core.lifecycle.engine.shutdown.session_lock", { protect = yes, acquire = yes })
			put("settings.engine.scope.script_settings", { apply = yes, current = function() return "ERROR" end })
			put("core.logger.engine.boot_profiler", { begin = noop, stage = noop, stage_done = noop, complete = function() return 0 end })
			put("diagnostics.engine.reports.snapshot", { pid = function() return "controlled" end, prepare = function() return noop end })
			put("diagnostics.engine.reports.crash_reporter", { remove_legacy_dumps = function() return 0 end, protect = function(_, body)
			  local ok, result = xpcall(body, debug.traceback)
			  if not ok then io.stderr:write("MAIN_SETUP_FAILURE " .. tostring(result) .. "\n") end
			  return ok, result
			end })
			put("platform.input.access", { is_denied = no, missing_program = function() return nil end, report = function() error("unexpected input access") end })
			put("core.lifecycle.engine.shutdown.signal_handlers", { start = yes, stop = yes, is_settled = yes, reserve_webkit_gc_signal = yes, survive_closed_pipes = noop })
			put("core.lifecycle.engine.reload.restart_pause", { restore = yes })
			put("hotstrings.engine.legacy_hotstring_storage", { import = yes })
			local config = { init = noop, migrate_legacy_delays = yes, set_magic_key = yes, load_all = function() return 0, true, nil, { complete = true } end,
			  parse_error_count = function() return 0 end, get_categories = function() return {} end }
			put("hotstrings.engine.catalogue.config", config)
			put("tap_hold.engine.manager", { init = yes, observe_copy_activity = function() end, user_path = function() return marker .. ".tap_hold.toml" end, config_path = function() return marker .. ".config.toml" end,
			  reload = yes, is_tap_action = no, canonical_hold = function() return "none" end, is_active = no, keys = function() return {} end, set_paused = yes })
			put("tap_hold.engine.writer", { FILE_NAME = "tap_hold.toml", init = noop, migrate_file = noop })
			-- Gesture/action sources have no configured bindings in this scope.
			put("shortcuts.engine.star_key_source", { init = noop, on_key = no, cancel_capture = yes })
			put("hotstrings.engine.repeat_key", { is_enabled = no })
			put("shortcuts.engine.wrap_on_type", { new = function() return { on_key = no, end_selection_window = yes, on_pointer_down = noop } end })
			-- The history of copies has its own tests (tests/unit/clipboard/engine/test_history_owner.lua).
			put("clipboard.engine.history_owner", { start = noop, stop = noop, session_left = noop })
			put("clipboard.adapters.selection_transaction", { new = function() return { cancel = yes, stop = yes } end })
			-- The boot arms the payload hint once (arm_transient_hint); no selection read is permitted.
			put("clipboard.adapters.clipboard", { arm_transient_hint = noop,
				read_primary = function() error("no selection read is permitted") end })
			put("core.ui.engine.display_server", { is_x11 = yes, is_wayland = no, kind = function() return "x11" end })
			local layout = put("layouts.adapters.keyboard_layout", require("tests.support.layouts.cohort_fixture").layout(function() return 30 end))
			layout.refresh, layout.is_ready, layout.publish_current_capture = yes, yes, yes
			local injector = put("hotstrings.engine.injector", {
			  _is_injecting = no, _queue_char = function() error("unexpected queued text") end,
			  open_fast_channel = yes, close_fast_channel = yes, output_broker = function() return {} end, emit_key = yes, set_output_observer = yes, set_erase_pacing = yes, set_inline_completion = yes, set_insertion_rule = yes,
			  inject = function(deletes, text, _, _, publication)
			    assert(publication.current() and publication.cached(), "real Main must admit original field")
			    state.output = state.output + 1
			    local start = math.max(0, state.caret - deletes)
			    state.text = state.text:sub(1, start) .. text .. state.text:sub(state.caret + 1); state.caret = start + #text
			    return { ok = true }
			  end,
			})
			local preferences = require("tests.support.ai.preferences_fixture").new({ initial = {
			  ["llm.models.selected"] = "api", ["llm.profiles.auto_profile_for_model"] = false, ["llm.profiles.active"] = "basic",
			  ["llm.profiles.num_predictions"] = 1, ["llm.trigger.secure_filter_enabled"] = true,
			  ["llm.trigger.debounce_ms"] = 500, ["llm.trigger.instant_on_word_end"] = false,
			  ["llm.trigger.after_hotstring"] = false, ["llm.display.streaming"] = true, ["llm.display.streaming_multi"] = true,
			} })
			put("ai.engine.preferences", preferences)
			put("ai.engine.settings.profiles", { init = yes, is_enabled = yes })
			put("ai.engine.settings.api_entries", { active = function() return { id = "owned", provider = "openai_compat", model = "fixture-model" } end,
			  migrate_plaintext = yes, plaintext_keys = function() return {} end })
			put("ai.engine.api.api_remote", { serves = yes, provider = function() return { default_model = "fixture-model" } end,
			  chat = function(_, _, messages, _, stream, done) state.requests[#state.requests + 1] = { messages = messages, stream = stream, done = done }; return true end,
			  cancel = function() state.cancellations = state.cancellations + 1; return true end })
			local overlay = { show = function(rows, meta) state.overlays = rows; state.visible = #rows > 0; state.loading = meta and meta.loading; return true end,
			  hide = function() state.overlays = {}; state.visible = false; return true end, is_showing = function() return state.visible == true end,
			  move = yes, active_index = function() return 1 end }
			local policy = require("metrics.engine.keystats")
			-- Metrics persistence is outside this semantic audit; privacy policy methods remain real.
			for _, name in ipairs({ "init", "record_physical_key", "record_synthetic_output", "record_suggestion", "record_shortcut", "on_keydown", "on_hotstring", "record_correction", "row_marker", "record_marker", "cancel_hold_intervals" }) do policy[name] = noop end
			local watch = require("tests.support.platform.focus_watch_fixture").new()
			local original_barrier, original_snapshot = watch.barrier, watch.snapshot
			watch.barrier = function() local receipt = original_barrier(); receipt.role = role; return receipt end
			watch.snapshot = function() local receipt = original_snapshot(); receipt.role = role; return receipt end
			put("platform.focus.atspi_focus_watch", { new = function() return watch end })
			-- Main binds the metrics sources at boot; none is granted, as on Wayland.
			local window = { getFocused = function() return { appId = app, windowTitle = "owned ordinary field" } end,
			  metrics_sources = function() return {} end,
			  start_privacy_context = function(field, opts, callback)
			    assert(field.role == role and opts.authorized())
			    callback({ app_id = app, title = "owned ordinary field", native_identity = "owned-audit-frame" })
			    return { cancel = yes, is_settled = yes }
			  end }
			local focus_module = require("metrics.engine.focus_guard")
			local original_focus_new = focus_module.new
			focus_module.new = function(options) state.guard = original_focus_new(options); return state.guard end
			local engine_module = require("hotstrings.engine.engine")
			local original_engine_new = engine_module.new
			-- The driver engine inherits the shared API through its metatable, so
			-- the wrapper inherits it too instead of copying only its own fields.
			local main_engine = setmetatable({}, { __index = engine_module })
			main_engine.new = function(...)
				state.matcher = original_engine_new(...)
				if options.semantic_input then
					local reset = state.matcher.reset
					state.resets = {}
					state.matcher.reset = function(owner, boundary, line_start)
						state.resets[#state.resets + 1] = { boundary = boundary, line_start = line_start }
						return reset(owner, boundary, line_start)
					end
				end
				return state.matcher
			end
			put("hotstrings.engine.engine", main_engine)
			local prediction = require("ai.engine.prediction.engine"); fixture_prediction = prediction
			local hook = require("platform.input.keyboard_hook")
			hook.start = function(options) state.callbacks = options; coroutine.yield("actual Hook.start callback capture"); return true end
			hook.isRunning, hook.get_mode = yes, function() return "intercept" end
			local optional = { ["ai.engine.prediction.engine"] = prediction, ["core.ui.ui.tooltip.llm"] = overlay,
			  ["platform.focus.window_info"] = window, ["platform.focus.secure_field_detector"] = require("platform.focus.secure_field_detector") }
			put("core.lifecycle.engine.runtime_guard", { optional_require = function(name) return optional[name] end,
			  call = function(_, callback) return true, callback() end })
			put("core.events.loop", { run = function() error("probe must remain before actual event-loop launch") end, stop = yes, defer = function(fn) state.deferred = state.deferred or {}; state.deferred[#state.deferred + 1] = fn; return true end })
			-- Selected keyboard bindings are absent; the classifier itself is the production module.
			local keyboard_shortcuts = require("shortcuts.engine.keyboard_shortcuts")
			local function start_successor(port)
			  state.action_entry = { port = port, old_offer = prediction.has_suggestions(), cancellations = state.cancellations,
			    predecessor_retired = phase == "visible" and not prediction.has_suggestions() or phase == "late" and state.cancellations > 0 }
			  state.action_started = prediction.trigger_now({ app_id = app })
			end
			keyboard_shortcuts.consume = function(detail, options)
			  if action_mode == "consumed" and detail.key == "u" then
			    state.bound_consumed = true; options.defer(function() start_successor("consumed deferred action") end); return true
			  end
			  return false
			end
			keyboard_shortcuts.dispatch = function(detail)
			  if action_mode == "dispatch" and detail.key == key then start_successor("forwarded Main dispatch"); return true end
			  return false
			end
			keyboard_shortcuts.init = noop
			local launch_args = { "--device", marker .. ".event-placeholder", "--config", marker .. ".config.toml" }
			local main = assert(loadfile(root .. "/ergopti_hotstrings.lua"))
			-- Migration/persistence is an explicit inert Main boundary; canonical writer imports stay real.
			local migration = require("settings.engine.migration.migrate")
			local startup_migration = { REGISTRY_PATH = migration.REGISTRY_PATH, boot = function() return {} end,
			  read_only_notice_key = function() return nil end }
			local environment = setmetatable({ arg = launch_args, require = function(name)
			  if name == "settings.engine.migration.migrate" then return startup_migration end
			  -- The legacy folder move is an inert boundary too: no account folder moves.
			  if name == "settings.engine.migration.legacy_folder_migration" then return require("tests.support.legacy_folder_migration_stub") end
			  return require(name)
			end, os = setmetatable({ exit = function(code) error("controlled Main exit " .. tostring(code)) end }, { __index = os }) }, { __index = _G })
			if setfenv then setfenv(main, environment) else main = assert(loadfile(root .. "/ergopti_hotstrings.lua", "t", environment)) end
			state.thread = coroutine.create(main)
			local resumed, detail = coroutine.resume(state.thread)
			assert(resumed, tostring(detail))
			assert(state.callbacks and coroutine.status(state.thread) == "suspended", tostring(detail) .. " last log=" .. tostring(state.last_log))
			local guard = assert(state.guard)
			guard.refresh(true); guard.refresh(true)
			assert(guard.blocks_text() == false and guard.focused_text_identity(), "actual Main focus guard must admit this ordinary field")
			local original_focus = guard.focused_text_identity()
			assert(policy.is_context_protected(app, "owned ordinary field") == false)
			local WordReset = require("hotstrings.engine.word_reset")
			assert(WordReset.is_terminal_app(app) == terminal, "production classifier owns terminal scope")
			local settings = WordReset.snapshot(); settings.idle_seconds = 0; settings.shortcut_resets_word = options.reset == true
			assert(WordReset.restore_configuration(settings)); WordReset.forget_last_key()
			local callbacks = state.callbacks
			state.prediction, state.scheduler, state.guard = prediction, scheduler, guard
			state.word_reset = WordReset.shortcut_resets_word
			state.original_focus, state.response = original_focus, " ok ok ok ok ok ok"
			function state.type(text)
				for char in text:gmatch(".") do
					callbacks.onPhysical(30, "a", char, 1)
					state.text = state.text:sub(1, state.caret) .. char .. state.text:sub(state.caret + 1)
					state.caret = state.caret + #char
					callbacks.onChar(char, 30)
				end
			end
			function state.prepare()
				-- Each typed run ends a word: an automatic prediction is armed at a
				-- word boundary only (the shared ends_at_word_boundary rule).
				if terminal and key == "n" then
					state.text = "owned latest history "; state.caret = #state.text
					state.history_saved_draft, state.history_selected = "hello world", true
					state.type("typed ")
				else
					local before_suffix = terminal and (key == "k" or key == "e" or key == "f" or key == "d")
					if before_suffix then state.text = "world" end
					state.type(before_suffix and "hello " or "hello world ")
				end
				if phase ~= "debounce" then scheduler.test.advance(.5); helpers.assert_eq(#state.requests, 1) end
				if phase == "visible" then state.requests[1].done(state.response, nil); helpers.assert_true(prediction.has_suggestions()) end
			end
			function state.control()
				if options.semantic_input then
					local input = options.semantic_input
					local code, held = input.code or 71, {}
					state.before_control = { text = state.text, caret = state.caret }
					hook._test_drive({ { type = 1, code = code, value = 1 }, { type = 1, code = code, value = 0 } }, {
						onPhysical = callbacks.onPhysical, onConsume = callbacks.onConsume,
						captureEvent = function(c, value)
							if c == code and value == 1 then return input.text, input.identity, nil, input.control end
						end,
						onChar = function(ch, c)
							state.chars = state.chars + 1; state.last_char = ch; callbacks.onChar(ch, c)
						end,
						onKey = function(name, detail)
							state.controls = state.controls + 1; state.semantic = { name = name, key = detail.key, mods = detail.mods }
							callbacks.onKey(name, detail)
						end,
						onEmitRaw = function(c, value)
							held[c] = value == 1 or nil
							if c == code and value == 1 then
								state.forwarded = state.forwarded + 1
								-- Independent controlled receiver; no actual GUI/caret claim.
								if input.control == "home" then state.caret = 0
								elseif input.text then
									state.text = state.text:sub(1, state.caret) .. input.text .. state.text:sub(state.caret + 1)
									state.caret = state.caret + #input.text
								end
							end
							return true
						end,
					}, true)
					helpers.assert_eq(held, {}, "semantic input must release its private forwarded press")
					helpers.assert_eq(guard.focused_text_identity(), original_focus)
					helpers.assert_eq(guard.blocks_text(), false)
					state.after_control = { text = state.text, caret = state.caret }
					return
				end
				local codes = { u = 22, h = 35, k = 37, w = 17, c = 46, s = 31, v = 47,
					b = 48, f = 33, e = 18, d = 32, t = 20, p = 25, n = 49, j = 36, m = 50 }
				local control_text = { p = string.char(16), n = string.char(14), j = "\n", m = "\r" }
				local code, modifiers = assert(codes[key]), { 29 }
				if modifier == "ctrl-alt" then modifiers[#modifiers + 1] = 56
				elseif modifier == "ctrl-meta" then modifiers[#modifiers + 1] = 125
				elseif modifier == "ctrl-altgr" then modifiers[#modifiers + 1] = 100
				elseif modifier == "ctrl-shift" then modifiers[#modifiers + 1] = 42
				elseif modifier == "alt" then modifiers = { 56 }
				elseif modifier == "altgr" then modifiers = { 100 }
				elseif modifier == "meta" then modifiers = { 125 }
				elseif modifier == "alt-shift" then modifiers = { 56, 42 } end
				local events, held = {}, {}
				local function event(c, value) events[#events + 1] = { type = 1, code = c, value = value } end
				for _, c in ipairs(modifiers) do event(c, 1) end
				event(code, 1); event(code, 0)
				for i = #modifiers, 1, -1 do event(modifiers[i], 0) end
				state.before_control = { text = state.text, caret = state.caret }
				hook._test_drive(events, {
					onPhysical = callbacks.onPhysical, onConsume = callbacks.onConsume,
					captureEvent = function(c, value)
						if c ~= code or value ~= 1 then return nil, nil, nil end
						if modifier == "altgr" then return "x", key, nil end
						if modifier == "alt-shift" then return key:upper(), key:upper(), nil end
						return control_text[key] or key, key, nil
					end,
					onChar = function(ch, c)
						state.chars = state.chars + 1; state.last_char = ch
						callbacks.onChar(ch, c)
					end,
					onKey = function(name, detail)
						state.controls = state.controls + 1; state.semantic = { name = name, key = detail.key, mods = detail.mods }
						callbacks.onKey(name, detail)
					end,
					onEmitRaw = function(c, value)
						held[c] = value == 1 or nil
						if c == code and value == 1 then
							state.forwarded = state.forwarded + 1
							if modifier == "ctrl" then
								if terminal and key == "u" then state.text, state.caret = state.text:sub(state.caret + 1), 0
								elseif terminal and key == "h" then state.text = state.text:sub(1, state.caret - 1) .. state.text:sub(state.caret + 1); state.caret = state.caret - 1
								elseif terminal and key == "k" then state.text = state.text:sub(1, state.caret)
								elseif terminal and key == "w" then
									-- unix-word-rubout also erases the whitespace after the word.
									local start = state.text:sub(1, state.caret):match("^.*()%s%S+%s*$") or 0
									state.text = state.text:sub(1, start) .. state.text:sub(state.caret + 1); state.caret = start
								elseif terminal and key == "b" then state.caret = state.caret - 1
								elseif terminal and key == "f" then state.caret = state.caret + 1
								elseif terminal and key == "e" then state.caret = #state.text
								elseif terminal and key == "d" then state.text = state.text:sub(1, state.caret) .. state.text:sub(state.caret + 2)
								elseif terminal and key == "t" then
									assert(state.caret == #state.text and state.caret >= 2, "the measured transpose case starts at the line end")
									state.text = state.text:sub(1, state.caret - 2) .. state.text:sub(state.caret, state.caret)
										.. state.text:sub(state.caret - 1, state.caret - 1) .. state.text:sub(state.caret + 1)
								elseif terminal and key == "p" then
									state.text = "owned latest history"; state.caret = #state.text; state.history_selected = true
								elseif terminal and key == "n" then
									assert(state.history_selected and state.history_saved_draft == "hello world")
									state.text = state.history_saved_draft; state.caret = #state.text; state.history_selected = false
								elseif terminal and (key == "j" or key == "m") then
									assert(state.read_frame == 1)
									state.submitted_line = state.text; state.text = ""; state.caret = 0; state.read_frame = 2
								elseif not terminal and key == "v" then state.text = state.text:sub(1, state.caret) .. "PASTED" .. state.text:sub(state.caret + 1); state.caret = state.caret + 6
								elseif not terminal and key == "c" then state.copy_observed = true
								elseif not terminal and key == "s" then state.saved_text = state.text end
							elseif modifier == "alt" and terminal then
								-- This receiving profile is conditional on the measured ESC-word
								-- bindings; physical Alt-to-terminal transport is not assumed.
								if key == "b" then
									local prefix = state.text:sub(1, state.caret)
									-- backward-word skips the separators after the word first.
									state.caret = assert(prefix:find("%w+%W*$")) - 1
								elseif key == "f" or key == "d" then
									local suffix = state.text:sub(state.caret + 1)
									local _, last = suffix:find("%w+"); assert(last)
									if key == "f" then state.caret = state.caret + last
									else state.text = state.text:sub(1, state.caret) .. suffix:sub(last + 1) end
								end
							elseif modifier == "altgr" then
								state.text = state.text:sub(1, state.caret) .. "x" .. state.text:sub(state.caret + 1)
								state.caret = state.caret + 1
							end
						end
						return true
					end,
				}, true)
				helpers.assert_eq(held, {}, "all controlled forwarded DOWNs have UPs")
				if modifier == "altgr" then
					helpers.assert_eq(state.chars, 1); helpers.assert_eq(state.last_char, "x")
				else
					helpers.assert_eq(state.chars, 0, "Ctrl-letter edits are not invented character input")
				end
				helpers.assert_eq(guard.focused_text_identity(), original_focus)
				helpers.assert_eq(guard.blocks_text(), false)
				state.after_control = { text = state.text, caret = state.caret }
			end
			body(state)
			helpers.assert_eq(guard.focused_text_identity(), original_focus, "no focus change may vacuously retire this case")
		end, debug.traceback)
		if fixture_prediction then pcall(fixture_prediction.cancel) end
		if fixture_state and fixture_state.guard then pcall(fixture_state.guard.stop) end
		for name in pairs(package.loaded) do if journal[name] == nil then package.loaded[name] = nil end end
		for name, value in pairs(journal) do package.loaded[name] = value end
		package.path = path_before
		local cleaned = true
		for file in pairs(owned_paths) do
			os.remove(file)
			local remaining = io.open(file, "rb")
			if remaining then remaining:close(); cleaned = false end
		end
		helpers.assert_true(shared_engine.new == shared_new, "a preloaded shared matcher constructor must remain unchanged")
		helpers.assert_true(cleaned, "every temporary file owned by this fixture must be removed")
		if not ok then error(failure, 0) end
	end

	local function finish_old(s, phase)
		if phase == "debounce" then s.scheduler.test.advance(.5) end
		if phase ~= "visible" and #s.requests > 0 then s.requests[1].done(s.response, nil) end
	end

	helpers.describe("whole Main retires Readline editing controls", function()
		local receiver = { u = { text = "", caret = 0 }, h = { text = "hello world", caret = 11 },
			k = { text = "hello ", caret = 6 }, w = { text = "hello ", caret = 6 } }
		for _, key in ipairs({ "u", "h", "k", "w" }) do
			for _, phase in ipairs({ "debounce", "late", "visible" }) do
				for _, reset in ipairs({ false, true }) do
					helpers.it("readline-control-retirement " .. key .. " " .. phase .. " reset=" .. tostring(reset), function()
						whole_main({ key = key, phase = phase, reset = reset }, function(s)
							s.prepare(); s.control()
							helpers.assert_eq(s.after_control, receiver[key], "independent receiver must match native Readline receipt")
							finish_old(s, phase)
							if phase == "debounce" then helpers.assert_eq(#s.requests, 0, "the pending old prompt must not dispatch") end
							helpers.assert_eq(s.prediction.has_suggestions(), false, "the edited document cannot retain its old offer")
							helpers.assert_eq(s.visible, false)
							helpers.assert_eq(s.prediction.accept(1), false)
							helpers.assert_eq({ text = s.text, caret = s.caret }, s.after_control)
							helpers.assert_eq(s.output, 0)
						end)
					end)
				end
			end
		end

		for _, specimen in ipairs({ { "c", "ctrl", "owned-gui-editor" }, { "s", "ctrl", "owned-gui-editor" },
			{ "u", "ctrl", "owned-gui-editor" }, { "u", "ctrl-alt", "gnome-terminal" },
			{ "u", "ctrl-meta", "gnome-terminal" }, { "u", "ctrl-altgr", "gnome-terminal" }, { "u", "ctrl-shift", "gnome-terminal" } }) do
			-- Out of Readline scope the chord leaves the field unchanged, yet it is
			-- a key the tooltip does not own: the offer goes (2026-11-06).
			helpers.it("readline-control-scope " .. table.concat(specimen, " "), function()
				whole_main({ key = specimen[1], modifier = specimen[2], app = specimen[3] }, function(s)
					s.prepare(); s.control(); finish_old(s, "late")
					helpers.assert_eq(s.after_control, s.before_control)
					if specimen[1] == "c" then helpers.assert_true(s.copy_observed) end
					if specimen[1] == "s" then helpers.assert_eq(s.saved_text, s.before_control.text) end
					helpers.assert_eq(s.prediction.has_suggestions(), false)
					helpers.assert_eq(s.prediction.accept(1), false)
					helpers.assert_eq({ text = s.text, caret = s.caret }, s.before_control)
				end)
			end)
		end

		helpers.it("readline-control whole-Main GUI paste still retires", function()
			whole_main({ key = "v", app = "owned-gui-editor" }, function(s)
				s.prepare(); s.control(); helpers.assert_eq(s.text, "hello world PASTED")
				finish_old(s, "late"); helpers.assert_eq(s.prediction.has_suggestions(), false)
				helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq(s.output, 0)
			end)
		end)

		for _, mode in ipairs({ "dispatch", "consumed" }) do
			for _, phase in ipairs({ "late", "visible" }) do
				for _, reset in ipairs({ false, true }) do
					helpers.it("readline-control-successor " .. mode .. " " .. phase .. " reset=" .. tostring(reset), function()
						whole_main({ key = "u", mode = mode, phase = phase, reset = reset }, function(s)
							s.prepare(); s.control()
							if mode == "consumed" then
								helpers.assert_eq(s.forwarded, 0); helpers.assert_eq(s.controls, 0)
								helpers.assert_eq(s.after_control, s.before_control)
								for _, fn in ipairs(s.deferred or {}) do fn() end
							else
								helpers.assert_eq(s.forwarded, 1); helpers.assert_eq(s.controls, 1)
								helpers.assert_true(s.action_entry.predecessor_retired, "retire before dispatch, never erase its successor afterwards")
							end
							helpers.assert_true(s.action_started)
							s.requests[1].done(s.response, nil); helpers.assert_eq(s.prediction.has_suggestions(), false)
							s.scheduler.test.advance(2); helpers.assert_eq(#s.requests, 2)
							s.requests[2].done(s.response, nil); helpers.assert_true(s.prediction.has_suggestions())
						end)
					end)
				end
			end
		end
	end)

	helpers.describe("whole Main retires Readline caret and text edits", function()
		-- The native marker receipt establishes these caret positions; X is not
		-- typed through Main or included in the independent receiving document.
		local receiver = { b = { text = "hello world ", caret = 11 }, f = { text = "hello world", caret = 7 },
			e = { text = "hello world", caret = 11 }, d = { text = "hello orld", caret = 6 },
			t = { text = "hello worl d", caret = 12 } }
		for _, key in ipairs({ "b", "f", "e", "d", "t" }) do
			for _, phase in ipairs({ "debounce", "late", "visible" }) do
				for _, reset in ipairs({ false, true }) do
					helpers.it("readline-terminal-retirement " .. key .. " " .. phase .. " reset=" .. tostring(reset), function()
						whole_main({ key = key, phase = phase, reset = reset }, function(s)
							s.prepare(); s.control()
							helpers.assert_eq(s.forwarded, 1); helpers.assert_eq(s.controls, 1)
							helpers.assert_eq(s.after_control, receiver[key], "independent receiver must match native Readline movement/edit")
							finish_old(s, phase)
							if phase == "debounce" then helpers.assert_eq(#s.requests, 0, "the pending pre-edit prompt must not dispatch") end
							helpers.assert_eq(s.prediction.has_suggestions(), false, "caret or text edits must retire the original offer")
							helpers.assert_eq(s.visible, false)
							helpers.assert_eq(s.prediction.accept(1), false)
							helpers.assert_eq({ text = s.text, caret = s.caret }, s.after_control)
							helpers.assert_eq(s.output, 0)
						end)
					end)
				end
			end
		end

		-- These receiving ports model no edit outside plain terminal Ctrl. They
		-- check classification only, not native GUI or modified C0 semantics.
		for _, specimen in ipairs({ { "b", "ctrl", "owned-gui-editor" }, { "b", "ctrl-alt", "gnome-terminal" },
			{ "b", "ctrl-meta", "gnome-terminal" }, { "b", "ctrl-altgr", "gnome-terminal" }, { "b", "ctrl-shift", "gnome-terminal" } }) do
			helpers.it("readline-terminal-scope " .. table.concat(specimen, " "), function()
				whole_main({ key = specimen[1], modifier = specimen[2], app = specimen[3] }, function(s)
					s.prepare(); s.control(); finish_old(s, "late")
					helpers.assert_eq(s.after_control, s.before_control)
					helpers.assert_eq(s.forwarded, 1); helpers.assert_eq(s.controls, 1)
					-- Unchanged field, yet a key the tooltip does not own: the
					-- offer goes, as no prediction outlives user activity (2026-11-06).
					helpers.assert_eq(s.prediction.has_suggestions(), false)
					helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq(s.output, 0)
				end)
			end)
		end

		for _, phase in ipairs({ "late", "visible" }) do
			helpers.it("readline-terminal-successor dispatch " .. phase, function()
				whole_main({ key = "b", mode = "dispatch", phase = phase, reset = false }, function(s)
					s.prepare(); s.control()
					helpers.assert_eq(s.after_control, receiver.b)
					helpers.assert_eq(s.forwarded, 1); helpers.assert_eq(s.controls, 1)
					helpers.assert_true(s.action_entry.predecessor_retired, "retire before the configured action starts its successor")
					helpers.assert_true(s.action_started)
					s.requests[1].done(s.response, nil); helpers.assert_eq(s.prediction.has_suggestions(), false)
					s.scheduler.test.advance(2); helpers.assert_eq(#s.requests, 2)
					s.requests[2].done(s.response, nil); helpers.assert_true(s.prediction.has_suggestions())
					helpers.assert_eq(s.output, 0, "an offered successor is not an accepted insertion")
				end)
			end)
		end
	end)

	helpers.describe("whole Main retires Readline history and submitted lines", function()
		local receiver = { p = { text = "owned latest history", caret = 20 }, n = { text = "hello world", caret = 11 },
			j = { text = "", caret = 0 }, m = { text = "", caret = 0 } }
		for _, key in ipairs({ "p", "n", "j", "m" }) do
			for _, phase in ipairs({ "debounce", "late", "visible" }) do
				for _, reset in ipairs({ false, true }) do
					helpers.it("readline-history-retirement " .. key .. " " .. phase .. " reset=" .. tostring(reset), function()
						whole_main({ key = key, phase = phase, reset = reset }, function(s)
							s.prepare(); s.control()
							helpers.assert_eq(s.forwarded, 1); helpers.assert_eq(s.controls, 1)
							helpers.assert_eq(s.after_control, receiver[key], "receiver must match the separately measured history/read transition")
							if key == "n" then helpers.assert_eq(s.before_control.text, "owned latest history typed ") end
							if key == "j" or key == "m" then
								helpers.assert_eq(s.submitted_line, "hello world "); helpers.assert_eq(s.read_frame, 2)
							end
							finish_old(s, phase)
							if phase == "debounce" then helpers.assert_eq(#s.requests, 0, "a pre-transition pending prompt must not dispatch") end
							helpers.assert_eq(s.prediction.has_suggestions(), false)
							helpers.assert_eq(s.visible, false); helpers.assert_eq(s.prediction.accept(1), false)
							helpers.assert_eq({ text = s.text, caret = s.caret }, s.after_control)
							helpers.assert_eq(s.output, 0)
						end)
					end)
				end
			end
		end

		-- GUI printing and modified chords are controlled scope ports only;
		-- no native GUI or modified C0 meaning is inferred from these checks.
		for _, specimen in ipairs({ { "p", "ctrl", "owned-gui-editor" }, { "p", "ctrl-alt", "gnome-terminal" },
			{ "p", "ctrl-meta", "gnome-terminal" }, { "p", "ctrl-altgr", "gnome-terminal" }, { "p", "ctrl-shift", "gnome-terminal" } }) do
			helpers.it("readline-history-scope " .. table.concat(specimen, " "), function()
				whole_main({ key = specimen[1], modifier = specimen[2], app = specimen[3] }, function(s)
					s.prepare(); s.control(); finish_old(s, "late")
					helpers.assert_eq(s.after_control, s.before_control)
					-- Unchanged field, yet a key the tooltip does not own: the
					-- offer goes, as no prediction outlives user activity (2026-11-06).
					helpers.assert_eq(s.prediction.has_suggestions(), false)
					helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq(s.output, 0)
				end)
			end)
		end

		for _, phase in ipairs({ "late", "visible" }) do
			helpers.it("readline-history-successor dispatch " .. phase, function()
				whole_main({ key = "p", mode = "dispatch", phase = phase, reset = false }, function(s)
					s.prepare(); s.control(); helpers.assert_eq(s.after_control, receiver.p)
					helpers.assert_eq(s.forwarded, 1); helpers.assert_eq(s.controls, 1)
					helpers.assert_true(s.action_entry.predecessor_retired, "retire the old history context before configured dispatch")
					helpers.assert_true(s.action_started)
					s.requests[1].done(s.response, nil); helpers.assert_eq(s.prediction.has_suggestions(), false)
					s.scheduler.test.advance(2); helpers.assert_eq(#s.requests, 2)
					s.requests[2].done(s.response, nil); helpers.assert_true(s.prediction.has_suggestions())
					helpers.assert_eq(s.output, 0)
				end)
			end)
		end
	end)

	-- These are conditional Readline receiving profiles, not a claim that every
	-- terminal translates physical Alt into the measured ESC-word byte bindings.
	helpers.describe("whole Main retires terminal Alt word edits", function()
		local receiver = { b = { text = "hello world ", caret = 6 }, f = { text = "hello world", caret = 11 }, d = { text = "hello ", caret = 6 } }
		for _, key in ipairs({ "b", "f", "d" }) do
			for _, phase in ipairs({ "debounce", "late", "visible" }) do
				for _, reset in ipairs({ false, true }) do
					helpers.it("readline-meta-word-retirement " .. key .. " " .. phase .. " reset=" .. tostring(reset), function()
						whole_main({ key = key, modifier = "alt", phase = phase, reset = reset }, function(s)
							s.prepare()
							local request, pending = s.requests[1], {}
							local callback = request and request.done
							for id, handle in pairs(s.scheduler.pending) do pending[id] = { handle = handle, callback = handle.fn } end
							if phase == "debounce" then helpers.assert_eq(#s.requests, 0); helpers.assert_true(next(pending) ~= nil) end
							s.control()
							helpers.assert_eq(s.forwarded, 1); helpers.assert_eq(s.controls, 1); helpers.assert_eq(s.chars, 0)
							helpers.assert_eq(s.semantic, { name = "shortcut", key = key, mods = { alt = true } })
							helpers.assert_eq(s.after_control, receiver[key], "independent receiver must match measured ESC-word semantics")
							helpers.assert_eq(s.word_reset(), reset, "retirement must not change the matcher preference")
							finish_old(s, phase)
							if phase == "debounce" then
								helpers.assert_eq(#s.requests, 0, "the actual pending original prompt must not dispatch after the edit")
								for id, ref in pairs(pending) do
									helpers.assert_eq(ref.handle.fn, ref.callback)
									helpers.assert_true(s.scheduler.pending[id] ~= ref.handle, "the old pending handle must be retired")
								end
							else
								helpers.assert_eq(s.requests[1], request); helpers.assert_eq(request.done, callback)
							end
							helpers.assert_eq(s.prediction.has_suggestions(), false, "an edited terminal cannot retain its original offer")
							helpers.assert_eq(s.visible, false); helpers.assert_eq(s.prediction.accept(1), false)
							helpers.assert_eq(s.output, 0); helpers.assert_eq({ text = s.text, caret = s.caret }, s.after_control)
						end)
					end)
				end
			end
		end

		-- Ctrl+B and Ctrl+Alt+B remain covered by their original unchanged cases.
		-- GUI/Super/combined-modifier receivers here intentionally model no edit.
		for _, specimen in ipairs({ { "b", "alt", "owned-gui-editor" }, { "b", "altgr", "gnome-terminal" },
			{ "b", "meta", "gnome-terminal" }, { "b", "alt-shift", "gnome-terminal" } }) do
			helpers.it("readline-meta-word-scope " .. table.concat(specimen, " "), function()
				whole_main({ key = specimen[1], modifier = specimen[2], app = specimen[3], phase = "visible" }, function(s)
					s.prepare(); local request, callback = s.requests[1], s.requests[1].done
					s.control(); helpers.assert_eq(s.forwarded, 1)
					if specimen[2] == "altgr" then
						helpers.assert_eq(s.controls, 0); helpers.assert_eq(s.chars, 1); helpers.assert_eq(s.last_char, "x")
						helpers.assert_eq(s.after_control, { text = "hello world x", caret = 13 })
						callback(s.response, nil)
						helpers.assert_eq(s.prediction.has_suggestions(), false); helpers.assert_eq(s.visible, false)
						helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq(s.output, 0)
						helpers.assert_eq({ text = s.text, caret = s.caret }, s.after_control)
					else
						helpers.assert_eq(s.chars, 0); helpers.assert_eq(s.controls, 1)
						helpers.assert_eq(s.after_control, s.before_control)
						-- Unchanged field, yet a key the tooltip does not own: the
						-- offer goes, as no prediction outlives user activity (2026-11-06).
						helpers.assert_eq(s.prediction.has_suggestions(), false); helpers.assert_eq(s.visible, false)
						helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq(s.output, 0)
					end
					helpers.assert_eq(s.requests[1], request); helpers.assert_eq(request.done, callback)
				end)
			end)
		end

		for _, phase in ipairs({ "late", "visible" }) do
			helpers.it("readline-meta-word-successor dispatch " .. phase, function()
				whole_main({ key = "b", modifier = "alt", mode = "dispatch", phase = phase, reset = false }, function(s)
					s.prepare(); local request, callback = s.requests[1], s.requests[1].done
					s.control(); helpers.assert_eq(s.after_control, receiver.b)
					helpers.assert_eq(s.forwarded, 1); helpers.assert_eq(s.controls, 1); helpers.assert_eq(s.chars, 0)
					helpers.assert_true(s.action_entry.predecessor_retired, "retire before the bound action starts its successor")
					helpers.assert_true(s.action_started)
					helpers.assert_eq(s.requests[1], request); helpers.assert_eq(request.done, callback)
					callback(s.response, nil); helpers.assert_eq(s.prediction.has_suggestions(), false)
					s.scheduler.test.advance(2); helpers.assert_eq(#s.requests, 2)
					s.requests[2].done(s.response, nil); helpers.assert_true(s.prediction.has_suggestions()); helpers.assert_true(s.visible)
					helpers.assert_eq(s.output, 0); helpers.assert_eq({ text = s.text, caret = s.caret }, s.after_control)
				end)
			end)
		end
	end)

	helpers.describe("whole Main receives selected keypad Home conservatively", function()
		for _, app in ipairs({ "gnome-terminal", "owned-gui-editor" }) do
			for _, phase in ipairs({ "debounce", "late", "visible" }) do
				for _, reset in ipairs({ false, true }) do
					helpers.it("keypad-home-retirement " .. app .. " " .. phase .. " reset=" .. tostring(reset), function()
						whole_main({ semantic_input = { control = "home" }, app = app, phase = phase, reset = reset }, function(s)
							s.prepare()
							local request, callback = s.requests[1], s.requests[1] and s.requests[1].done
							local pending = {}; for id, handle in pairs(s.scheduler.pending) do pending[id] = { handle = handle, callback = handle.fn } end
							s.control()
							helpers.assert_eq(s.forwarded, 1); helpers.assert_eq(s.controls, 1); helpers.assert_eq(s.chars, 0)
							helpers.assert_eq(s.semantic, { name = "home", mods = {} })
							helpers.assert_eq(s.after_control, { text = "hello world ", caret = 0 })
							helpers.assert_eq(s.matcher:current_buffer(), ""); helpers.assert_eq(s.matcher:buffer_starts_at_word_boundary(), false)
							helpers.assert_eq(s.resets[#s.resets], { boundary = false, line_start = false }, "real Main must reach the existing unknown Home reset")
							helpers.assert_eq(s.word_reset(), reset)
							finish_old(s, phase)
							if phase == "debounce" then
								helpers.assert_eq(#s.requests, 0)
								for id, ref in pairs(pending) do
									helpers.assert_eq(ref.handle.fn, ref.callback); helpers.assert_true(s.scheduler.pending[id] ~= ref.handle)
								end
							else helpers.assert_eq(s.requests[1], request); helpers.assert_eq(request.done, callback) end
							helpers.assert_eq(s.prediction.has_suggestions(), false); helpers.assert_eq(s.visible, false)
							helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq(s.output, 0)
							helpers.assert_eq({ text = s.text, caret = s.caret }, s.after_control)
							-- Empty Backspace through actual Main cannot acquire an empty-line promise.
							s.callbacks.onPhysical(14, "backspace", nil, 1); s.callbacks.onKey("backspace", { mods = {} })
							helpers.assert_eq(s.matcher:buffer_starts_at_word_boundary(), false)
						end)
					end)
				end
			end
		end

		helpers.it("keypad numeric text reaches actual Main onChar without acquiring Home policy", function()
			whole_main({ semantic_input = { text = "7", identity = "7" }, phase = "visible" }, function(s)
				s.prepare(); local buffer, resets = s.matcher:current_buffer(), #s.resets
				local request, callback = s.requests[1], s.requests[1].done
				s.control(); helpers.assert_eq(s.controls, 0); helpers.assert_eq(s.chars, 1); helpers.assert_eq(s.last_char, "7")
				helpers.assert_eq(s.after_control, { text = "hello world 7", caret = 13 })
				helpers.assert_eq(s.matcher:current_buffer(), buffer .. "7"); helpers.assert_eq(#s.resets, resets)
				callback(s.response, nil); helpers.assert_eq(s.requests[1], request); helpers.assert_eq(request.done, callback)
				helpers.assert_eq(s.prediction.has_suggestions(), false); helpers.assert_eq(s.output, 0)
			end)
		end)

		-- The key is still a press the tooltip does not own: predictions run
		-- only while the user does nothing (2026-11-06), so the offer goes while
		-- the field and the hotstring buffer stay untouched.
		helpers.it("an unclassified nil-text input leaves the unchanged Main field alone and hides the offer", function()
			whole_main({ semantic_input = {}, phase = "visible" }, function(s)
				s.prepare(); local buffer, resets = s.matcher:current_buffer(), #s.resets
				s.control(); helpers.assert_eq(s.controls, 0); helpers.assert_eq(s.chars, 0)
				helpers.assert_eq(s.after_control, s.before_control); helpers.assert_eq(s.matcher:current_buffer(), buffer)
				helpers.assert_eq(#s.resets, resets); helpers.assert_eq(s.prediction.has_suggestions(), false)
				helpers.assert_eq(s.prediction.accept(1), false); helpers.assert_eq(s.output, 0)
			end)
		end)
	end)
end
