--- tests/unit/platform/input/synthetic_input/test_clipboard_taken_report.lua

--- ==============================================================================
--- MODULE: A Paste Holds the Keyboard Until the Text Is Taken
--- DESCRIPTION:
--- A character the layout lacks is pasted, and the paste held the keyboard for
--- its fixed delays: about 200 ms on every such expansion (2026-12-23). The
--- clipboard owner now reports the formats an application takes, the wait ends
--- there and the user's clipboard goes back from a timer. The real clipboard
--- adapter, owed restore and injector run here over a controlled owner, timer
--- and clock; the owner's own report is proved on a real X server by
--- tests/hardware/clipboard/run_owner.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local EvdevCodes = require("platform.input.evdev_codes")
local ClipboardTargets = require("tests.support.platform.input.synthetic_input.clipboard_targets")

local NAMES = { "clipboard.adapters.clipboard", "clipboard.adapters.owed_restore", "clipboard.adapters.owner",
	"clipboard.adapters.paste_report", "clipboard.adapters.field_report",
	"core.events.timer_scheduler", "core.process.adapters.shell_runner", "core.ui.engine.display_server",
	"core.logger.engine.shim", "layouts.adapters.keyboard_layout", "layouts.adapters.xkb_capture",
	"hotstrings.engine.injector", "platform.input.keyboard_hook" }
local TEXT = "thé"
local KEY_V, KEY_K = 47, 37
-- The fixed delay a paste without a report keeps, and the settle before it.
local PASTE_DELAY_MS, SETTLE_MS = 120, 30

--- Installs the session: its clipboard tools, its owner and its timer.
local function install_session(s, options)
	local wayland = options.wayland == true
	package.loaded["core.logger.engine.shim"] = helpers.make_logger_stub()
	package.loaded["core.ui.engine.display_server"] = { is_wayland = function() return wayland end,
		is_x11 = function() return not wayland end, kind = function() return wayland and "wayland" or "x11" end }
	package.loaded["core.process.adapters.shell_runner"] = {
		has_command = function() return true end,
		exec = function() return s.value end,
		exec_checked = function(command)
			if ClipboardTargets.is_listing(command) then return true, ClipboardTargets.TEXT_ONLY end
			return true, s.value
		end,
		with_exact_stdin = function(_, value) return { value = value } end,
		run = function(command)
			s.value = command.value
			if command.value == "mine" then s.restores = s.restores + 1 end
			return true
		end,
	}
	package.loaded["clipboard.adapters.owner"] = {
		available = function() return true end,
		write = function(targets, reported)
			s.value = targets[1].data
			if options.refused then return false end
			if options.early then s.lines[#s.lines + 1] = { at = s.now, name = "UTF8_STRING" } end
			if not reported or options.unreported then return true end
			return true, { taken = function()
				local names, later = {}, {}
				for _, line in ipairs(s.lines) do
					if line.at <= s.now then names[#names + 1] = line.name else later[#later + 1] = line end
				end
				s.lines = later
				return names
			end, close = function() s.closed = s.closed + 1 end }
		end,
	}
	package.loaded["core.events.timer_scheduler"] = {
		after = function(seconds, callback)
			s.timer = { armed = true, delay_ms = seconds * 1000, fire = callback }
			return s.timer
		end,
		cancel = function(timer) timer.armed = false; return true end,
	}
end

--- Installs a layout that cannot type the text and a keyboard at rest.
local function install_keyboard()
	package.loaded["layouts.adapters.keyboard_layout"] = {
		is_ready = function() return true end, plan = function() return nil, "é" end,
		plan_current = function() return true end, plan_view = function() return nil end,
		shortcut_keycode = function() return KEY_V end,
	}
	package.loaded["layouts.adapters.xkb_capture"] = { caps_locked = function() return false end }
	package.loaded["platform.input.keyboard_hook"] = { held_text_modifier_codes = function() return {} end,
		held_shortcut_modifier_codes = function() return {} end, held_forwarded_keys = function() return {} end,
		emergency_stop = function(reason) error(reason) end }
end

--- Runs `body` over a session whose application takes a paste `taken_after_ms`
--- after the chord (nil: never), and whose user had copied « mine ».
--- @param options table { taken_after_ms?, unreported?, wayland?, early?, target? }
--- @param body function body(s)
local function with_session(options, body)
	local previous = {}
	for _, name in ipairs(NAMES) do previous[name] = package.loaded[name]; package.loaded[name] = nil end
	local s = { value = "mine", now = 0, lines = {}, restores = 0, keys = {}, closed = 0 }
	install_session(s, options)
	install_keyboard()
	function s.sleep(ms) s.now = s.now + ms end
	s.channel = { is_open = function() return true end, emit = function(code, value)
		s.keys[#s.keys + 1] = code .. ":" .. value
		if code == KEY_V and value == 1 then
			s.pasted, s.pasted_at = s.value, s.now
			if options.taken_after_ms then
				s.lines[#s.lines + 1] = { at = s.now + options.taken_after_ms, name = options.target or "UTF8_STRING" }
			end
		end
		return true
	end }
	local ok, detail = xpcall(function()
		s.clipboard = require("clipboard.adapters.clipboard")
		s.clipboard.arm_transient_hint()
		if options.field_after_ms then
			require("clipboard.adapters.field_report").attach({
				announce_paste = function(length) s.length, s.announced_at = length, s.now; return true end,
				paste_taken = function() return s.pasted_at ~= nil and s.now >= s.pasted_at + options.field_after_ms end,
			})
		end
		body(s)
	end, debug.traceback)
	for _, name in ipairs(NAMES) do package.loaded[name] = previous[name] end
	if not ok then error(detail, 0) end
end

--- Prepares, pastes until taken and closes, as an expansion does.
local function deliver(s)
	local stage = s.clipboard.new_paste_stage(TEXT, s.sleep, KEY_V)
	helpers.assert_true(stage.prepare())
	helpers.assert_true(stage.paste(s.channel, true))
	helpers.assert_eq(s.pasted, TEXT)
	s.held_ms = s.now - s.pasted_at
	stage.close(true)
	return stage
end

helpers.describe("a paste holds the keyboard until its text is taken (paste-taken-report)", function()
	helpers.it("(paste-taken-report) an expansion releases the keyboard when the application took it, and restores later", function()
		with_session({ taken_after_ms = 4 }, function(s)
			local injector = require("hotstrings.engine.injector")
			injector._set_uinput(s.channel)
			injector._set_nanosleep_for_test(function(seconds) s.sleep(seconds * 1000) end)
			injector.set_erase_pacing(function() return false end)
			local result = injector.inject(3, TEXT)
			helpers.assert_true(result.ok, tostring(result.error))
			helpers.assert_eq(s.pasted, TEXT)
			helpers.assert_true(s.now <= 4 + 2, "the input thread waited " .. s.now .. " ms")
			helpers.assert_eq(s.value, TEXT, "the application may still ask for the text")
			helpers.assert_eq(s.timer.delay_ms, PASTE_DELAY_MS - 4, "the restore keeps the fixed delay's end")
			s.timer.fire()
			helpers.assert_eq(s.value, "mine")
			helpers.assert_eq(s.closed, 1, "the report is closed")
			injector._set_uinput(nil)
		end)
	end)

	helpers.it("(paste-taken-report) a text nobody took waits the fixed delay and restores at once", function()
		with_session({}, function(s)
			deliver(s)
			helpers.assert_eq(s.held_ms, PASTE_DELAY_MS)
			helpers.assert_nil(s.timer)
			helpers.assert_eq(s.value, "mine")
		end)
	end)

	helpers.it("(paste-taken-report) without a report the settle and the fixed delay stay", function()
		with_session({ unreported = true, taken_after_ms = 4 }, function(s)
			deliver(s)
			helpers.assert_eq(s.now, SETTLE_MS + PASTE_DELAY_MS)
			helpers.assert_eq(s.value, "mine")
		end)
	end)

	helpers.it("(paste-taken-report) a clipboard manager's read before the chord, or of the hint, is not the paste", function()
		with_session({ early = true }, function(s)
			deliver(s)
			helpers.assert_eq(s.held_ms, PASTE_DELAY_MS)
		end)
		with_session({ taken_after_ms = 4, target = "x-kde-passwordManagerHint" }, function(s)
			deliver(s)
			helpers.assert_eq(s.held_ms, PASTE_DELAY_MS)
		end)
	end)

	helpers.it("(paste-taken-report) a Wayland reader gets time to read its pipe", function()
		with_session({ taken_after_ms = 4, wayland = true }, function(s)
			deliver(s)
			helpers.assert_eq(s.pasted_at, SETTLE_MS, "the compositor announces a new selection asynchronously")
			helpers.assert_eq(s.held_ms, 4 + SETTLE_MS)
		end)
	end)

	helpers.it("(paste-field-report) where no owner can tell, the focused field ends the wait", function()
		with_session({ refused = true, field_after_ms = 10, wayland = true }, function(s)
			deliver(s)
			helpers.assert_eq(s.length, 3, "characters, not bytes")
			helpers.assert_eq(s.announced_at, s.pasted_at, "the field is asked right before the chord")
			helpers.assert_eq(s.held_ms, 10, "the text is in the field: no pipe is left to read")
			helpers.assert_eq(s.timer.delay_ms, PASTE_DELAY_MS - 10)
			s.timer.fire()
			helpers.assert_eq(s.value, "mine")
		end)
		with_session({ refused = true, field_after_ms = 1000, wayland = true }, function(s)
			deliver(s)
			helpers.assert_eq(s.held_ms, PASTE_DELAY_MS, "a silent field keeps the fixed delay")
		end)
	end)
end)

helpers.describe("the clipboard a paste borrowed goes back (paste-taken-report)", function()
	helpers.it("(paste-taken-report) a caller that restores at once keeps the fixed delay", function()
		with_session({ taken_after_ms = 4 }, function(s)
			local stage = s.clipboard.new_paste_stage(TEXT, s.sleep, KEY_V)
			helpers.assert_true(stage.prepare() and stage.paste(s.channel))
			helpers.assert_eq(s.now - s.pasted_at, PASTE_DELAY_MS)
			helpers.assert_true(stage.close())
			helpers.assert_eq(s.value, "mine")
		end)
	end)

	helpers.it("(paste-taken-report) every use of the clipboard and the user's own paste find it restored", function()
		local function press(code) require("clipboard.adapters.owed_restore").before_press(code) end
		local uses = {
			read = function(s) helpers.assert_eq(s.clipboard.read(), "mine") end,
			read_checked = function(s) helpers.assert_eq(select(2, s.clipboard.read_checked()), "mine") end,
			write = function(s) s.clipboard.write("newer") end,
			ctrl = function() press(EvdevCodes.KEY_LEFTCTRL) end,
			insert = function() press(EvdevCodes.KEY_INSERT) end,
		}
		for name, use in pairs(uses) do
			with_session({ taken_after_ms = 4 }, function(s)
				deliver(s)
				press(KEY_K)
				helpers.assert_eq(s.restores, 0, "a plain key does not cut the application's delay short")
				use(s)
				helpers.assert_eq(s.restores, 1, name)
				helpers.assert_eq(s.timer.armed, false, name .. " retires the timer")
				s.timer.fire()
				helpers.assert_eq(s.restores, 1, name .. ": the restore runs once")
			end)
		end
	end)

	helpers.it("(paste-taken-report) a second paste saves the user's clipboard, not the first paste", function()
		with_session({ taken_after_ms = 4 }, function(s)
			deliver(s)
			helpers.assert_true(s.clipboard.paste_text("naïve", s.channel, s.sleep))
			helpers.assert_eq(s.pasted, "naïve")
			helpers.assert_eq(s.restores, 1, "the first restore ran before the second snapshot")
			s.timer.fire()
			helpers.assert_eq(s.value, "mine")
		end)
	end)

	helpers.it("(paste-taken-report) a copy made meanwhile is kept", function()
		with_session({ taken_after_ms = 4 }, function(s)
			deliver(s)
			s.value = "copied since"
			s.timer.fire()
			helpers.assert_eq(s.value, "copied since")
		end)
	end)
end)

helpers.describe("the report of a paste that ended (paste-field-report)", function()
	helpers.it("(paste-field-report) a closed report does not take the caret of the next paste for its own", function()
		local FieldReport = helpers.load_module("clipboard.adapters.field_report")
		FieldReport.attach({ announce_paste = function() return true end, paste_taken = function() return true end })
		local report = FieldReport.open(TEXT)
		report.announce()
		helpers.assert_eq(report.taken(), { FieldReport.TAKEN })
		report.close()
		helpers.assert_eq(report.taken(), {})
		FieldReport.attach(nil)
	end)
end)
