--- tests/unit/hotstrings/engine/injector/test_undo_owner.lua

--- ==============================================================================
--- MODULE: Hotstring Undo Destination And Privacy
--- DESCRIPTION:
--- Executes Main's actual character and control callbacks, then the real
--- injector, clipboard, focus guard and logger against controlled native ports.
--- The initial expansion ACK is scripted; Undo output and refusal are real Lua.
--- ==============================================================================
local helpers = require("tests.helpers")
local ClipboardTargets = require("tests.support.platform.input.synthetic_input.clipboard_targets")
local Fixture = require("tests.support.core.text_owner_fixture")

--- Extracts the actual two callbacks without reproducing their Undo protocol.
--- @param environment table Controlled callback dependencies.
--- @return function character
--- @return function control
--- @return function undo Current Undo receipt.
local function main_callbacks(environment)
	local file = assert(io.open(helpers.driver_root() .. "/ergopti_hotstrings.lua", "r"))
	local source = file:read("*a"); assert(file:close())
	local first = assert(source:find("\tlocal function handle_char(", 1, true))
	local last = assert(source:find("\n\ton_char = input_capture_gate.guard(handle_char)", first, true))
	local body = "local _undoable; local on_char; " .. source:sub(first, last - 1)
	first = assert(source:find("\tlocal function handle_control(", 1, true))
	last = assert(source:find("\n\tlocal on_control = input_capture_gate.guard(handle_control)", first, true))
	body = body .. source:sub(first, last - 1)
		.. "\non_char=handle_char; return handle_char,handle_control,function() return _undoable end"
	local chunk
	if loadstring then chunk = assert(loadstring(body)); setfenv(chunk, environment)
	else chunk = assert(load(body, "actual Main hotstring Undo callbacks", "t", environment)) end
	return chunk()
end

--- The text without its last user-perceived character.
--- @param text string
--- @param injector table The real injector, whose caret_steps counts characters.
--- @return string
local function without_last_cluster(text, injector)
	local steps = injector.caret_steps(text)
	for cut = #text, 0, -1 do
		local head = text:sub(1, cut)
		local boundary = cut == 0 or not text:sub(cut + 1, cut + 1):match("[\128-\191]")
		if boundary and injector.caret_steps(head) == steps - 1 then return head end
	end
	return ""
end

--- Runs a real Undo after the actual Main callback publishes its commit record.
--- @param options table Trigger, private flag and controlled transition boundary.
--- @param body function Receives observations after the control callback.
local function with_undo(options, body)
	Fixture.with(function(guard, state)
		local names = { "clipboard.adapters.clipboard", "core.process.adapters.shell_runner", "core.ui.engine.display_server",
			"layouts.adapters.keyboard_layout", "hotstrings.engine.injector", "platform.input.keyboard_hook", "core.logger.engine.shim" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		local observations = { wire = {}, writes = {}, logs = {}, documents = {
			["/field/original"] = options.document or "Z", ["/field/successor"] = "SAFE" }, calls = 0, moved = false }
		local function transition(point)
			if options.boundary == point and not observations.moved then
				observations.moved = true; state.path = "/field/successor"
			end
		end
		local logger = assert(dofile(require("core.fs.engine.paths").shared("core/logger/engine/init.lua")))
		logger.set_level("trace")
		logger.set_sink(function(line)
			observations.logs[#observations.logs + 1] = line
			if line:find("Undo: restoring", 1, true) then transition("undo-log") end
		end)
		package.loaded["core.logger.engine.shim"] = logger
		local commands, clipboard = {}, "SAVED"
		package.loaded["core.process.adapters.shell_runner"] = {
			has_command = function() return true end,
			exec_checked = function(command)
				if ClipboardTargets.is_listing(command) then return true, ClipboardTargets.TEXT_ONLY end
				transition("clipboard-read"); return true, clipboard
			end,
			with_exact_stdin = function(_, text)
				local command = "undo-clipboard-" .. tostring(#commands + 1)
				commands[#commands + 1] = { command = command, text = text }; return command
			end,
			run = function(command)
				for _, item in ipairs(commands) do
					if command == item.command then
						clipboard = item.text; observations.writes[#observations.writes + 1] = item.text
						if item.text == options.trigger then transition("clipboard-write") end
						return true
					end
				end
				return false
			end,
		}
		package.loaded["core.ui.engine.display_server"] = { is_wayland = function() return false end,
			is_x11 = function() return true end, kind = function() return "x11" end }
		package.loaded["platform.input.keyboard_hook"] = { held_text_modifier_codes = function() return {} end,
			held_shortcut_modifier_codes = function() return {} end, held_forwarded_keys = function() return {} end,
			emergency_stop = function() observations.stopped = true end }
		local injector
		local passed, failure = pcall(function()
			local layout = helpers.load_module("layouts.adapters.keyboard_layout")
			layout._set_table_for_test({ o = { keycode = 24, mods = {} }, k = { keycode = 37, mods = {} } })
			helpers.load_module("clipboard.adapters.clipboard")
			injector = helpers.load_module("hotstrings.engine.injector")
			injector._set_uinput({ is_open = function() return true end, emit = function(code, value)
				observations.wire[#observations.wire + 1] = code .. ":" .. value
				if value == 1 then
					local text = observations.documents[state.path]
					-- Backspace deletes one user-perceived character, as GTK 3 does
					-- (run_hotstring_fields_live.lua): a whole emoji or accent cluster.
					if code == 14 then text = without_last_cluster(text, injector)
					elseif code == 47 then text = text .. clipboard
					elseif code == 24 then text = text .. "o"
					elseif code == 37 then text = text .. "k" end
					observations.documents[state.path] = text
				end
				return true
			end })
			injector._set_nanosleep_for_test(function(seconds)
				if seconds == .03 then transition("erase-settle") end
			end)
			local wrapped = setmetatable({ inject = function(...)
				observations.calls = observations.calls + 1
				if observations.calls == 1 then return { ok = true, cleanup_ok = true } end
				local _, _, private, _, publication = ...
				observations.private, observations.publication = private, publication
				observations.result = injector.inject(...); return observations.result
			end }, { __index = injector })
			local environment = setmetatable({ secure_focus_guard = guard,
				script_actions = { is_paused = function() return false end },
				-- Bare keys: the shared expansion delay reads the held modifiers per key.
				keyboard_hook = { held_modifiers = function() return {} end },
				Monotonic = { now_ms = function() return state.now end }, _cached_app_id = "owned-editor",
				WordReset = { observe_key = function() return false end, apply_typed_newline = function() return false end, cascade_max_arrows = function() return 0 end,
					backspace_restore_enabled = function() return true end, backspace_restore_window_ms = function() return 500 end },
				MagicKey = { get = function() return "★" end },
				terminators_mod = { is_terminator = function() return false end },
				CommitFollowup = require("hotstrings.engine.expander.commit_followup"),
				RepeatKey = { is_enabled = function() return false end }, opts = { dry_run = false },
				keyboard_hook = { held_modifiers = function() return {} end },
				keystats = { is_password_app = function() return false end, is_unrecorded_app = function() return false end, suppress = function() end,
					unsuppress = function() end, on_keydown = function() end, record_roi_text = function() end,
					discard_roi = function() end, record_roi_key = function() end, record_hotstring = function() end,
					-- The physical Backspace that requests the Undo is a manual correction.
					row_marker = function() end, record_correction = function() observations.corrections = (observations.corrections or 0) + 1 end },
				engine = { reset = function() end, apply_expansion = function() end,
					-- What the one erased codepoint leaves: nothing before the trigger.
					current_buffer = function() return options.trigger:match("[%z\1-\127\194-\244][\128-\191]*$") end,
					buffer_starts_at_word_boundary = function() return true end,
					restore = function(_, text) observations.restored_buffer = text end, on_char = function()
					return { trigger = options.stored_trigger or options.trigger,
						typed_trigger = options.trigger, replacement = options.replacement or "ZZ", backspace_count = 1,
						is_private = options.private == true }
				end }, Logger = logger, injector = wrapped,
			}, { __index = _G })
			local character, control, undo = main_callbacks(environment)
			character("x", 30)
			helpers.assert_type(undo(), "table", "Main must arm the Undo through its real expansion ACK path")
			control("backspace", {})
			helpers.assert_eq(observations.corrections, 1, "the Undo Backspace still counts as one manual correction")
			observations.undo = undo(); observations.clipboard = clipboard
			body(observations)
		end)
		if injector then injector._set_uinput(nil); injector._set_nanosleep_for_test(nil) end
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not passed then error(failure, 0) end
	end)
end

helpers.describe("Main Undo retains its original expansion authority", function()
	for _, trigger in ipairs({ "ok", "☃" }) do
		helpers.it("restores the original trigger on the stable " .. (trigger == "ok" and "native" or "clipboard") .. " route (undo-owner)", function()
			with_undo({ trigger = trigger }, function(state)
				helpers.assert_true(state.result.ok and state.result.cleanup_ok)
				helpers.assert_eq(state.documents["/field/original"], trigger)
				helpers.assert_eq(state.documents["/field/successor"], "SAFE")
				helpers.assert_eq(state.clipboard, "SAVED")
				helpers.assert_eq(state.undo, nil)
				helpers.assert_eq(state.restored_buffer, trigger, "the buffer holds the restored trigger")
			end)
		end)
	end
	for _, boundary in ipairs({ "undo-log", "clipboard-read", "clipboard-write", "erase-settle" }) do
		helpers.it("refuses a successor text field at " .. boundary .. " (undo-owner)", function()
			with_undo({ trigger = "☃", boundary = boundary }, function(state)
				helpers.assert_true(state.moved, "the controlled boundary must actually execute")
				helpers.assert_eq(state.documents["/field/successor"], "SAFE", "Undo must never erase or type into another field")
				helpers.assert_eq(state.result.ok, false)
				helpers.assert_eq(state.result.cleanup_ok, true)
				helpers.assert_eq(state.stopped, nil, "a healthy destination refusal must not stop the keyboard")
				helpers.assert_eq(state.clipboard, "SAVED")
				helpers.assert_eq(state.undo, nil)
				-- Windows logs a failed restore as an error; Main dropped the receipt.
				helpers.assert_true(table.concat(state.logs, "\n"):find("Undo: the trigger was not restored", 1, true) ~= nil,
					"a refused restore must be reported (undo-refusal-reported)")
			end)
		end)
	end
	-- The user's Backspace took the whole emoji, as GTK deletes a cluster; the
	-- Undo counted the replacement in code points and also erased the "A"
	-- typed before the expansion (run_hotstring_fields_live.lua).
	helpers.it("erases what is left of an emoji replacement by character (linux-undo-graphemes)", function()
		with_undo({ trigger = "ok", replacement = "Z\u{1F44D}\u{1F3FD}", document = "AZ" }, function(state)
			helpers.assert_true(state.result.ok and state.result.cleanup_ok)
			helpers.assert_eq(state.documents["/field/original"], "Aok", "only the replacement's own character is erased")
		end)
	end)
	-- A conform rule stores `adn` and fires on `Adn`: Windows (the buffer) and
	-- macOS (the matched text) type back what the user typed. Main used the
	-- stored trigger and restored `adn`.
	helpers.it("restores the trigger with the casing the user typed (undo-typed-casing)", function()
		with_undo({ trigger = "ok", stored_trigger = "OK" }, function(state)
			helpers.assert_true(state.result.ok and state.result.cleanup_ok)
			helpers.assert_eq(state.documents["/field/original"], "ok", "the typed spelling comes back")
		end)
	end)
	helpers.it("keeps the private trigger out of the actual injector trace (undo-owner)", function()
		with_undo({ trigger = "★PRIVATE_UNDO★", private = true }, function(state)
			helpers.assert_true(state.result.ok)
			helpers.assert_eq(table.concat(state.logs, "\n"):find("PRIVATE_UNDO", 1, true), nil,
				"a private trigger must not reach the persistent logger")
			helpers.assert_true(state.private, "the private classification must survive the Undo commit record")
			local logs = table.concat(state.logs, "\n")
			helpers.assert_true(logs:find("Undo: restoring a private trigger (content withheld)", 1, true) ~= nil,
				"a private restore says only that it happened, as on Windows and macOS (undo-private-log)")
			helpers.assert_eq(logs:find("Undo: restoring the trigger (", 1, true), nil,
				"not even the private trigger's length")
			-- The final magic key is an action, not text: it does not come back.
			helpers.assert_eq(state.documents["/field/original"], "★PRIVATE_UNDO")
		end)
	end)
end)
