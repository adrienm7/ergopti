--- hotstrings/engine/injector.lua

--- ==============================================================================
--- MODULE: Hotstring Injector (Linux)
--- DESCRIPTION:
--- OS-facing module responsible for replaying hotstring expansions into the
--- currently focused application on Linux. Given a backspace count and a
--- replacement string, it erases the typed trigger then delivers the
--- replacement — as keystrokes resolved against the session's own XKB layout,
--- or through the clipboard for the rare character no key can produce.
---
--- FEATURES & RATIONALE:
--- 1. Ordered injection: first emits N Backspace keystrokes to erase the trigger
---    and visible terminator, then delivers the replacement and replays a
---    non-consumed terminator after it.
--- 2. One output channel. Everything goes through the driver's own uinput
---    device, the same one the keyboard hook re-emits through, so an injection
---    obeys the same grab and the same ordering as the keystrokes around it.
---    ydotool is gone: it assumes a US layout, needs a daemon, and forks per
---    event, which is what made the grab unaffordable in the first place.
--- 3. Defensive pcall: an injection failure never propagates to the engine or
---    crashes the daemon.
--- 4. Delay between phases: a small inter-phase delay lets the target application
---    process the backspaces before the replacement text arrives, preventing
---    character interleaving in fast editors.
--- ==============================================================================

local M = {}


-- =========================================
-- =========================================
-- ======= 1/ Logger Shim ==================
-- =========================================
-- =========================================

local Errors = require("diagnostics.engine.adapter_errors")
local Logger = require("core.logger.engine.shim")
local Perf = require("core.logger.engine.perf_counters")
local EvdevCodes = require("platform.input.evdev_codes")
local KeyboardLayout = require("layouts.adapters.keyboard_layout")
local layout_plan, layout_plan_current, layout_plan_view = KeyboardLayout.plan, KeyboardLayout.plan_current, KeyboardLayout.plan_view
local XkbCapture = require("layouts.adapters.xkb_capture")
local Clipboard = require("clipboard.adapters.clipboard")
local OutputTransaction = require("hotstrings.engine.output_transaction")
local ModifierBroker = require("platform.input.modifier_broker")
local broker_for_channel = ModifierBroker.for_channel
local NumberPolicy = require("core.text.engine.number_policy")
local InsertionPolicy = require("hotstrings.engine.matcher.insertion_policy")
local SystemCommands = require("core.process.engine.system_commands")

local LOG = "hotstrings.engine.injector"

-- Optional libuv binding — used for a CPU-yielding sleep (uv_sleep) on the
-- inter-phase delay, so injection neither forks /bin/sleep nor busy-waits.
local ok_luv, luv = pcall(require, "luv")
if not ok_luv then luv = nil end


-- =========================================
-- =========================================
-- ======= 2/ Constants ====================
-- =========================================
-- =========================================

-- Milliseconds to pause between the backspace phase and the type phase.
-- Allows slow applications to process the deletes before new characters arrive.
local INTER_PHASE_DELAY_MS = 20

-- evdev EV_KEY event values (linux/input-event-codes.h): a key report carries
-- 0 on release, 1 on press and 2 for a kernel-generated autorepeat.
local EVDEV_VALUE_UP     = 0
local EVDEV_VALUE_DOWN   = 1

-- The keys a synthetic modifier maps to. Named by the level vocabulary the
-- keymap uses ("shift", "altgr") rather than by keycode, so the layout table and
-- the injector cannot disagree about which level means which key.
local MODIFIER_CODES = EvdevCodes.LEVEL_MODIFIER_CODE

-- Told of the text every successful injection typed (an expansion, the magic
-- key's result, a send_text, a consumed key typed in its place): such text
-- never reaches the keyboard hook's character callback, yet CapsWord must end
-- on a delimiter it contains. One owner, set by the daemon.
local _output_observer = nil
local _mutation_observer = nil
-- Answers whether the focused target needs the pause between an erase and the
-- text (set_erase_pacing); nil until the daemon installs it, which pauses.
local _erase_pacing = nil
-- Answers how many characters the focused browser field holds selected
-- (set_inline_completion); nil until the daemon installs it, which erases
-- the exact count.
local _inline_completion = nil
-- Answers the insertion rule of the focused application (set_insertion_rule);
-- nil until the daemon installs it, which types what the layout can type.
local _insertion_rule = nil


-- =========================================
-- =========================================
-- ======= 3/ Internal Helpers =============
-- =========================================
-- =========================================

--- The driver's uinput channel, once opened. It is the ONLY output path: nil
--- means the daemon cannot put a key back, cannot erase a trigger and cannot
--- type a replacement, which is why the daemon refuses to grab without it.
local _uinput = nil
local _clipboard_cleanup = nil

-- The failed phase of a clipboard paste the desktop refused with every key
-- released: a healthy refusal, so the keyboard keeps running.
local CLIPBOARD_PASTE_PHASE = "clipboard paste"

--- Retires the original clipboard owner independently of output admission.
--- Best effort and attempted once: a restoration that does not settle is
--- logged and given up, never kept as output debt. Holding it made one
--- refused restore on KDE Plasma's Wayland stop the keyboard, then refuse the
--- final and the startup output retirement, a crash loop (2026-11-25).
local function retire_clipboard()
	local close = _clipboard_cleanup
	if not close then return end
	_clipboard_cleanup = nil
	local checked, closed = pcall(close)
	if not checked or closed ~= true then
		Logger.error(LOG, "The clipboard restoration did not settle; it is given up so typing goes on.")
	end
end

--- Exact layout-level modifier keycodes the user is physically holding.
--- @return table Ordered evdev keycodes.
local function held_text_modifier_codes()
	local ok, hook = pcall(require, "platform.input.keyboard_hook")
	if not ok or type(hook.held_text_modifier_codes) ~= "function" then return {} end
	local ok_call, held = pcall(hook.held_text_modifier_codes)
	return (ok_call and type(held) == "table") and held or {}
end

--- Shortcut modifiers (Ctrl, Alt, Super) the user is holding.
--- @return table Ordered evdev keycodes.
local function held_shortcut_modifier_codes()
	local ok, hook = pcall(require, "platform.input.keyboard_hook")
	if not ok or type(hook.held_shortcut_modifier_codes) ~= "function" then return {} end
	local ok_call, held = pcall(hook.held_shortcut_modifier_codes)
	return (ok_call and type(held) == "table") and held or {}
end

--- Non-modifier keys the hook forwarded as pressed and not yet released.
--- @return table evdev keycodes.
local function held_forwarded_keys()
	local ok, hook = pcall(require, "platform.input.keyboard_hook")
	if not ok or type(hook.held_forwarded_keys) ~= "function" then return {} end
	local ok_call, held = pcall(hook.held_forwarded_keys)
	return (ok_call and type(held) == "table") and held or {}
end

local function must_emit(tx, code, value, phase, admission)
	if not tx.emit(code, value, phase, admission) then
		error(tx.error() or (phase .. " failed"), 0)
	end
end

--- The FFI nanosleep binding, or false when this runtime has no FFI. Probed once.
local _nanosleep = nil

--- Binds nanosleep(2) through FFI.
---
--- The reason this exists rather than only the luv path: luv is not installed in
--- CI and is optional on a user's machine, so the fallback below is what actually
--- ran everywhere — and it forks /bin/sleep on the injection path, once per
--- expansion. LuaJIT is a hard requirement of this driver, so FFI is not.
--- The shared binding resumes after a child's SIGCHLD: discarding the remainder
--- typed the next phase before the application had settled.
--- @return function|nil sleep(seconds)
local function nanosleep()
	if _nanosleep ~= nil then return _nanosleep or nil end
	local ok_ffi, ffi = pcall(require, "ffi")
	_nanosleep = require("core.timing.engine.native_sleep").bind(ok_ffi and ffi or nil) or false
	return _nanosleep or nil
end

--- Sleeps for the given number of milliseconds without forking or spinning.
---
--- Never busy-waits on the standard CPU clock: on Linux it reports process CPU
--- time, so spinning on it would burn a full core for the delay rather than
--- yield it.
--- Every fallback refuses a wait above the shared timer ceiling, as the FFI
--- binding does: luv and the sleep command would otherwise take a wait that
--- never ends (or a NaN) as an ordinary pause.
--- @param ms integer Milliseconds to sleep.
local function sleep_ms(ms)
	if type(ms) == "number" and ms <= 0 then return end
	if not NumberPolicy.within_timer_ceiling(ms) then
		error("injector sleep refused: " .. tostring(ms) .. " ms is not finite or exceeds the timer ceiling", 0)
	end
	local nap = nanosleep()
	if nap then
		nap(ms / 1000)
		return
	end
	if luv and type(luv.sleep) == "function" then
		luv.sleep(ms)
		return
	end
	-- Last resort, and the only spawn left anywhere on this path: a runtime with
	-- neither FFI nor luv, which is the developer's plain Lua and not the daemon.
	-- Fractional seconds are GNU coreutils syntax.
	pcall(os.execute, string.format("%s %.3f", SystemCommands.path("sleep"), ms / 1000))
end

--- Test seam: forces the nanosleep probe to a known state.
--- @param value function|false|nil
function M._set_nanosleep_for_test(value)
	_nanosleep = value
end

--- Emits count Backspace keystrokes.
---
--- Through the uinput channel when one is open, which is the normal case under a
--- grab: the erase phase then costs no subprocess at all, on the one path where
--- latency is visible to the user as a flicker between the trigger disappearing
--- and the replacement arriving.
--- @param tx table Output transaction.
--- @param count integer Number of Backspace strokes to send.
local require_publication

--- @param paced boolean|number|nil True paces each stroke for a terminal, a number
---   waits that many milliseconds after each one (erase_paced).
local function send_backspaces(tx, count, paced)
	if count < 1 then return end
	-- The single erase choke-point of every replacement (inject, inject_fields,
	-- inject_tokens, inject_template): a browser's inline completion is
	-- counted here, once per replacement, never per key.
	count = M.erase_count_for_field(count)
	-- A terminal or TUI prompt may judge every Backspace against one stale
	-- render: Windows (IsTerminalApp) and macOS (prepare_collected_paced) wait
	-- [debounce] terminal_hotstring_key_delay_ms after each one (HSE-001).
	local delay_ms = paced == true and require("core.timing.engine.timings").ms("debounce", "terminal_hotstring_key_delay_ms")
		or type(paced) == "number" and paced or nil
	for _ = 1, count do
		must_emit(tx, EvdevCodes.KEY_BACKSPACE, EVDEV_VALUE_DOWN, "backspace down")
		must_emit(tx, EvdevCodes.KEY_BACKSPACE, EVDEV_VALUE_UP, "backspace up")
		if delay_ms then sleep_ms(delay_ms) end
	end
end

--- The pause between an erase and the text that replaces it. A terminal or TUI
--- prompt may judge every Backspace against one stale render before the text
--- arrives, which is the one case the Windows and macOS drivers pace
--- ([debounce] terminal_hotstring_key_delay_ms); any other application reads
--- the virtual keyboard's events in order, so the pause only delayed the text.
--- Without a pacing port (tests, tools) every erase pauses once, as before.
--- An application that loses fast keys is paced by its own insertion rule.
--- @param rule table|nil The insertion rule of the focused application.
--- @return boolean|number|nil paced True for a target the erase must be paced for
---   (a failing port included), its rule's delay for an application that loses
---   fast keys, false for one it need not be, nil without a port.
local function erase_paced(rule)
	if rule and rule.paced then return rule.key_delay_ms end
	if not _erase_pacing then return nil end
	local asked, wanted = pcall(_erase_pacing)
	if not asked then
		Logger.error(LOG, "The erase pacing port failed: %s; pacing.", tostring(wanted))
		return true
	end
	return wanted ~= false
end

--- The pause after an erase without a pacing port: a paced erase already
--- waited after its last stroke, an unpaced one needs none.
--- @param paced boolean|nil From erase_paced.
local function erase_pause(paced)
	if paced == nil then sleep_ms(INTER_PHASE_DELAY_MS) end
end

--- Types a string as keystrokes, under the layout the session actually has.
---
--- This is the path that makes accented replacements work at all. uinput sends
--- keycodes and the compositor applies the user's XKB layout on top, so the
--- keycode for "é" is a property of THEIR layout, not of ours. ydotool assumes
--- US and produces gibberish on AZERTY, BÉPO, Dvorak and German — and this
--- driver's replacements are overwhelmingly accented French.
---
--- All-or-nothing by design. A plan that covered only the first few characters
--- would type half a replacement after the trigger had already been erased,
--- which is worse than not typing it: the user loses text they had.
--- @param tx table Output transaction.
--- @param text string
--- @param prepared table|nil Exact ordinary replacement plan retained before erasure.
--- @param key_delay_ms integer|nil Wait after each character, for an application
---   that loses fast keys.
--- @return boolean True when the whole string was typed.
local function send_text_native(tx, text, prepared, key_delay_ms)
	if not (_uinput and _uinput.is_open()) then return false end
	if not prepared and not KeyboardLayout.is_ready() then return false end

	if KeyboardLayout.plan ~= layout_plan or KeyboardLayout.plan_current ~= layout_plan_current
		or KeyboardLayout.plan_view ~= layout_plan_view then return false end
	local offered, blocker, receipt
	if prepared then offered, receipt = prepared.plan, prepared.receipt
	else offered, blocker, receipt = layout_plan(text) end
	local check, view = layout_plan_current, layout_plan_view
	local plan = prepared and prepared.plan or offered and type(view) == "function" and view(receipt) or nil
	if not plan then
		Logger.debug(LOG, "Layout cannot type %s — falling back.", tostring(blocker))
		return false
	end
	local function current_plan(cached)
		local ok, current = pcall(check, receipt, cached)
		if KeyboardLayout.plan ~= layout_plan or KeyboardLayout.plan_current ~= check or KeyboardLayout.plan_view ~= view or not ok or current ~= true then
			error("layout plan is no longer current", 0)
		end
		if prepared then prepared.seal() end
	end
	local function admission()
		current_plan(false)
		-- The source read can reenter another owner. The publication seal runs
		-- next, followed by the captured RAM source seal with no native callback.
		require_publication(tx.publication, true)
		current_plan(true)
	end
	local function press(code, phase)
		must_emit(tx, code, EVDEV_VALUE_DOWN, phase, admission)
	end

	-- The plan is the chord for each character with CapsLock OFF. Typed under a
	-- locked CapsLock every letter inverts ("Bonjour" arrives as "bONJOUR"), and
	-- on Ergopti, whose type maps Lock to its own level, other keys change too.
	-- So the lock is released for the replacement and restored after it —
	-- restored even when an emit fails, or the user is left with CapsLock off.
	local caps = XkbCapture.caps_locked()
	if caps then
		press(EvdevCodes.KEY_CAPSLOCK, "capslock release down")
		must_emit(tx, EvdevCodes.KEY_CAPSLOCK, EVDEV_VALUE_UP, "capslock release up")
	end
	local ok_typed, typed_err = pcall(function()
		require_publication(tx.publication, false)
		for _, step in ipairs(plan) do
			for _, mod in ipairs(step.mods) do
				press(MODIFIER_CODES[mod], "layout modifier down")
			end
			press(step.keycode, Errors.REPLACEMENT_KEY_DOWN)
			must_emit(tx, step.keycode, EVDEV_VALUE_UP, "replacement key up")
			-- Released in reverse, and always: a modifier left held after an
			-- interrupted injection turns every subsequent keystroke into a shortcut.
			for i = #step.mods, 1, -1 do
				must_emit(tx, MODIFIER_CODES[step.mods[i]], EVDEV_VALUE_UP, "layout modifier up")
			end
			if key_delay_ms and key_delay_ms > 0 then sleep_ms(key_delay_ms) end
		end
	end)
	if caps then
		must_emit(tx, EvdevCodes.KEY_CAPSLOCK, EVDEV_VALUE_DOWN, Errors.CAPSLOCK_RESTORE_DOWN)
		must_emit(tx, EvdevCodes.KEY_CAPSLOCK, EVDEV_VALUE_UP, "capslock restore up")
	end
	if not ok_typed then error(typed_err, 0) end
	return true
end

--- Delivers one text through the clipboard: save, set, paste, restore.
--- @param tx table Output transaction.
--- @param text string Text to deliver.
--- @param is_private boolean|nil True when the text must not be logged.
--- @param prepared table|nil The prepared replacement, nil for an explicit paste.
--- @param has_fallback boolean|nil True when the caller types the text after a refusal.
--- @return boolean True when the paste was issued.
local function send_text_by_clipboard(tx, text, is_private, prepared, has_fallback)
	-- Clipboard restores its saved bytes even when admission fails. Retain the
	-- original refusal across its protected cleanup so healthy input is not
	-- emergency-stopped merely because a destination changed during an I/O.
	local admission_error
	local function admission()
		local checked, reason = pcall(require_publication, tx.publication, false)
		if not checked then admission_error = reason; return false end
		return true
	end
	local pause = sleep_ms
	if tx.publication then
		pause = function(ms)
			if not admission() then error(admission_error, 0) end
			sleep_ms(ms)
			if not admission() then error(admission_error, 0) end
		end
	end
	require_publication(tx.publication, false)
	if prepared then prepared.cached() end
	local channel = tx.channel()
	local emit = channel.emit
	channel.emit = function(...)
		local checked, result = pcall(emit, ...)
		if not checked then admission_error = result; error(result, 0) end
		return result
	end
	-- A refused restoration was logged by the adapter and is not a delivery
	-- failure: the paste went through and the keyboard must keep running.
	local pasted = Clipboard.paste_text(text, channel, pause, admission)
	if admission_error ~= nil then error(admission_error, 0) end
	if pasted then
		Logger.debug(LOG, "Replacement delivered by clipboard (untypable on this layout).")
		return true
	end
	if tx.is_failed() then error(tx.error() or "clipboard paste chord failed", 0) end
	if has_fallback then return false end

	-- Reached only when the layout cannot type it AND there is no clipboard tool.
	-- Said loudly: the trigger has already been erased, so the user has lost text
	-- and deserves to know why rather than to wonder. For a private payload the
	-- loudness has to survive without the content, since this log is kept for 14
	-- days and the driver's default level prints it.
	if is_private then
		Logger.error(LOG,
			"Cannot deliver a private replacement — not typable on this layout and no clipboard route.")
	else
		Logger.error(LOG, "Cannot deliver '%s' — not typable on this layout and no clipboard route.", text)
	end
	tx.fail("replacement could not be delivered", "replacement")
	return false
end

--- Delivers a replacement.
---
--- Keystrokes first, clipboard second, and nothing third. ydotool used to be the
--- third and was never a fallback for the case that reaches one: it assumes a US
--- layout, so a character the layout cannot type is exactly the character
--- ydotool gets wrong. It also cannot run under the grab, because `ydotool type`
--- needs a daemon this driver no longer talks to.
---
--- The clipboard is deliberately the rare path now. Before the layout was
--- resolved it would have carried every accented replacement; it now carries
--- only what no key on the user's keyboard can produce. That is a better thing
--- to be rare, because pasting is visible, races clipboard managers, and
--- destroys what the user had copied unless it is put back.
--- @param tx table Output transaction.
--- @param text string
--- @param is_private boolean|nil True when `text` is PII and must not be logged.
--- @param prepared table|nil Admitted ordinary replacement route; nil for other text phases.
--- @param key_delay_ms integer|nil Wait after each typed character.
--- @return boolean True when the whole payload was delivered.
local function send_text(tx, text, is_private, prepared, key_delay_ms)
	if prepared and prepared.clipboard_paste then
		if not prepared.clipboard_paste(tx.channel()) then
			-- A wire failure during the chord already marked the transaction; this
			-- phase only names a paste the clipboard refused (another copy landed).
			tx.fail("prepared clipboard paste refused", CLIPBOARD_PASTE_PHASE)
			error(tx.error(), 0)
		end
		return true
	end
	if not prepared or prepared.native then
		if send_text_native(tx, text, prepared, key_delay_ms) then return true end
		if prepared then error("prepared native replacement is no longer available", 0) end
	end

	return send_text_by_clipboard(tx, text, is_private, prepared)
end

--- Replays one non-consumed terminator after a replacement.
---
--- Enter and Tab are keystrokes, not text: sending them through the layout
--- planner has no answer and a clipboard paste would insert control characters
--- instead of activating the focused control. Printable terminators keep using
--- the normal layout-aware text path.
--- @param tx table Output transaction.
--- @param terminator string Exact carrier returned by the engine.
local function send_terminator(tx, terminator)
	local keycode = nil
	if terminator == "\n" or terminator == "\r" then
		keycode = EvdevCodes.KEY_ENTER
	elseif terminator == "\t" then
		keycode = EvdevCodes.KEY_TAB
	end

	if keycode then
		must_emit(tx, keycode, EVDEV_VALUE_DOWN, "terminator down")
		must_emit(tx, keycode, EVDEV_VALUE_UP, "terminator up")
		return
	end
	if not send_text(tx, terminator, false) then error(tx.error(), 0) end
end

local function stop_after_failure(result, label)
	Logger.error(LOG, "%s failed in %s — %s (cleanup_ok=%s).",
		label, tostring(result.failed_phase), tostring(result.error), tostring(result.cleanup_ok))
	local ok_hook, hook = pcall(require, "platform.input.keyboard_hook")
	if ok_hook and type(hook.emergency_stop) == "function" then
		pcall(hook.emergency_stop, label .. ": " .. tostring(result.error))
	end
end

--- Requires retained programmable admission at an actual native output boundary.
--- @param publication table|nil Optional programmable publication owner.
--- @param cached boolean True for the RAM-only per-key fence.
require_publication = function(publication, cached)
	if publication == nil then return end
	local check = cached and publication.cached or publication.current
	local ok, current = pcall(check)
	if not ok or current ~= true then error(Errors.PROGRAMMABLE_PUBLICATION_STALE, 0) end
end

--- Captures one original output and API set before any planning callback.
--- @return table owner Private original channel, broker and observation ports.
local function capture_replacement_owner()
	local channel = _uinput
	local broker, binding = broker_for_channel(channel)
	return { channel = channel, open = channel and channel.is_open, emit = channel and channel.emit,
		ready = KeyboardLayout.is_ready, available = Clipboard.is_available, paste = Clipboard.paste_text,
		stage = Clipboard.new_paste_stage, paste_key = Clipboard.paste_keycode, shortcut = KeyboardLayout.shortcut_keycode,
		broker = broker, binding = binding, output_current = broker and broker.output_current }
end

--- Prepares the complete replacement without reserving output or erasing text.
--- Clipboard availability proves a tool exists; snapshot or paste can still fail.
--- @param text string Whole replacement payload.
--- @param publication table|nil Retained programmable publication owner.
--- @param owner table|nil Shared original owner for a complete field set.
--- @param paste boolean|nil True to paste a text the layout could type.
--- @return table prepared Exact route and original channel ownership.
local function prepare_replacement(text, publication, owner, paste)
	owner = owner or capture_replacement_owner()
	local channel, open, emit, ready = owner.channel, owner.open, owner.emit, owner.ready
	local available, paste_text = owner.available, owner.paste
	local broker, binding, output_current = owner.broker, owner.binding, owner.output_current
	local stage_factory, paste_key, shortcut = owner.stage, owner.paste_key, owner.shortcut
	local prepared = { channel = channel }
	local clip, clip_prepare, clip_paste, clip_close, owned_close, clip_closed, admission_error
	local function seal()
		local current_broker, current_binding = broker_for_channel(channel)
		if _uinput ~= channel or not channel or channel.is_open ~= open or channel.emit ~= emit
			or KeyboardLayout.is_ready ~= ready or KeyboardLayout.plan ~= layout_plan
			or KeyboardLayout.plan_current ~= layout_plan_current or KeyboardLayout.plan_view ~= layout_plan_view
			or ModifierBroker.for_channel ~= broker_for_channel or current_broker ~= broker or current_binding ~= binding then
			error("replacement preparation is no longer current", 0)
		end
		if broker and (broker.output_current ~= output_current or type(binding) ~= "function" or binding(broker) ~= true) then
			error("replacement output owner is no longer current", 0)
		end
		if prepared.native == false and (Clipboard.is_available ~= available or Clipboard.paste_text ~= paste_text) then
			error("clipboard preparation is no longer current", 0)
		end
		if clip and (Clipboard.new_paste_stage ~= stage_factory or Clipboard.paste_keycode ~= paste_key
			or KeyboardLayout.shortcut_keycode ~= shortcut or clip.prepare ~= clip_prepare
			or clip.paste ~= clip_paste or clip.close ~= clip_close) then
			error("clipboard stage is no longer current", 0)
		end
	end
	prepared.seal = seal
	seal()
	if type(open) ~= "function" or open() ~= true then error("uinput channel is not open", 0) end
	seal()
	local offered, blocker
	if not paste and ready() then
		seal()
		offered, blocker, prepared.receipt = layout_plan(text)
		seal()
		prepared.plan = offered and layout_plan_view(prepared.receipt) or nil
		seal()
		if offered and not prepared.plan then error("layout plan is no longer current", 0) end
	end
	seal()
	prepared.native = prepared.plan ~= nil
	if not prepared.native then
		if type(available) ~= "function" or available() ~= true then error("replacement could not be delivered", 0) end
		seal()
	end
	function prepared.cached()
		seal()
		require_publication(publication, true)
		seal()
		if prepared.native and not prepared.delivered then
			local checked, current = pcall(layout_plan_current, prepared.receipt, true)
			seal()
			if not checked or current ~= true then error("layout plan is no longer current", 0) end
		end
	end
	function prepared.source_current()
		require_publication(publication, false)
		seal()
		if prepared.native then
			local checked, current = pcall(layout_plan_current, prepared.receipt, false)
			seal()
			if not checked or current ~= true then error("layout plan is no longer current", 0) end
		end
		require_publication(publication, true)
		prepared.cached()
	end
	function prepared.current()
		prepared.source_current()
		-- An idle broker's original output epoch must be current before reservation.
		-- While reserved, its native transaction owns that epoch and the RAM seal
		-- checks only the binding, since output_current deliberately refuses busy.
		if broker then
			local checked, current = pcall(output_current)
			seal()
			if not checked or current ~= true then error("replacement output owner is no longer current", 0) end
		end
	end
	--- Prepares only the ordinary single-payload route before destructive keys.
	function prepared.prepare_clipboard()
		if prepared.native then return true end
		if clip or _clipboard_cleanup then error("clipboard preparation already owned", 0) end
		prepared.current()
		if type(stage_factory) ~= "function" or type(paste_key) ~= "function" then
			error("clipboard preparation unavailable", 0)
		end
		local key = paste_key()
		prepared.current()
		local function admission()
			local checked, why = pcall(prepared.source_current)
			if not checked then admission_error = why end
			return checked
		end
		clip = stage_factory(text, sleep_ms, key, admission)
		clip_prepare, clip_paste, clip_close = clip.prepare, clip.paste, clip.close
		assert(type(clip_prepare) == "function" and type(clip_paste) == "function" and type(clip_close) == "function",
			"invalid clipboard stage")
		owned_close = function()
			if clip_close() ~= true then return false end
			clip_closed = true
			return true
		end
		_clipboard_cleanup = owned_close
		seal()
		if clip_prepare() ~= true then error(admission_error or "clipboard preparation failed", 0) end
		prepared.current()
		prepared.clipboard_paste = function(output)
			prepared.source_current()
			local pasted = clip_paste(output)
			if admission_error then error(admission_error, 0) end
			prepared.source_current()
			return pasted == true
		end
		return true
	end
	--- Cleanup uses the captured owner even after its public APIs are replaced.
	function prepared.close_clipboard()
		if not clip or clip_closed then return true end
		if _clipboard_cleanup == owned_close then retire_clipboard() end
		return true
	end
	return prepared
end

--- Copies a dense plain string array without invoking caller-owned metamethods.
--- @param values table Caller-provided field values.
--- @return table|nil snapshot Private immutable-by-ownership string sequence.
local function snapshot_fields(values)
	if getmetatable(values) ~= nil then return nil end
	local count, snapshot = 0, {}
	for index, value in pairs(values) do
		if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or type(value) ~= "string" then return nil end
		count = count + 1
	end
	for index = 1, count do
		local value = rawget(values, index)
		if type(value) ~= "string" then return nil end
		snapshot[index] = value
	end
	return snapshot
end

--- Prepares all field routes once; per-key checks only inspect the active field.
--- @param values table Private string snapshot.
--- @param owner table Common original output captured before diagnostic callbacks.
--- @return table batch Common output guard and active-field admission.
--- @return table fields Exact retained route for each original value.
local function prepare_fields(values, owner, publication)
	local fields = {}
	-- Only the FIRST field is bound to the destination captured when the trigger
	-- was typed: the intended Tabs move focus to the following fields, so holding
	-- those to the original destination would refuse the feature itself.
	for index, value in ipairs(values) do
		fields[index] = prepare_replacement(value, index == 1 and publication or nil, owner)
	end
	local active = 1
	local batch = { channel = owner.channel }
	function batch.current()
		for _, field in ipairs(fields) do field.current() end
		-- Later observations may retire an earlier plan. One final RAM pass joins
		-- every receipt before output is reserved, rather than accepting each alone.
		for _, field in ipairs(fields) do field.cached() end
	end
	-- An output of keys alone has no text field to check.
	function batch.cached() if fields[active] then fields[active].cached() end end
	function batch.activate(index)
		-- The genuine transaction now owns the busy output epoch. Source checking
		-- must not query the broker's idle-only output_current observer here.
		fields[index].source_current()
		active = index
	end
	return batch, fields
end

--- Runs one complete output transaction with unconditional cleanup.
--- @param label string Diagnostic operation name.
--- @param body function Called as body(transaction).
--- @param publication table|nil Retained programmable publication owner.
--- @param prepared table|nil Ordinary replacement guards checked before any output reservation.
--- @param data_attempt function|nil Private mutation latch after admission, before native ACK.
--- @return table Commit result.
local function private_failure(reason, is_private)
	if is_private and reason ~= Errors.PROGRAMMABLE_PUBLICATION_STALE then return "private replacement failed" end
	return tostring(reason)
end

local function run_transaction(label, body, publication, prepared, data_attempt, is_private, physical_input)
	if prepared then
		local checked, reason = pcall(prepared.current)
		if not checked then return { ok = false, error = private_failure(reason, is_private), failed_phase = "replacement preflight", cleanup_ok = true } end
	end
	-- A later refusal can follow real deletion or partial output. Retire physical
	-- fragments before synthetic mutation, without publishing successful text.
	if physical_input ~= true and _mutation_observer then
		local observed, failure = pcall(_mutation_observer)
		if not observed then Logger.error(LOG, "The mutation observer failed: %s.", private_failure(failure, is_private)) end
	end
	local native_tx = OutputTransaction.new(prepared and prepared.channel or _uinput)
	Perf.count("hotstring.expansions")
	local transaction_started = Perf.trace("hotstring.expand")
	local transaction_events = 0
	local tx
	-- Cleanup remains on the original transaction wire, so a refused late
	-- publication never prevents owned key-ups or physical modifier restore.
	tx = setmetatable({ publication = publication,
		emit = function(code, value, phase, admission)
			if value == EVDEV_VALUE_DOWN and phase ~= Errors.CAPSLOCK_RESTORE_DOWN then
				require_publication(publication, true)
				if prepared then prepared.cached() end
			end
			if value == EVDEV_VALUE_DOWN and admission then admission() end
			if value == EVDEV_VALUE_DOWN and data_attempt then data_attempt(code, phase) end
			Perf.count("output.uinput_events")
			transaction_events = transaction_events + 1
			local write_started = Perf.clock()
			local accepted = native_tx.emit(code, value, phase)
			Perf.span("output.uinput_write", write_started)
			return accepted
		end,
	}, { __index = native_tx })
	tx.channel = function()
		local channel = native_tx.channel()
		return { is_open = channel.is_open,
			emit = function(code, value) return tx.emit(code, value, Errors.CLIPBOARD_PASTE_CHORD) end }
	end
	local ok, err = pcall(function()
		if prepared then prepared.cached() else require_publication(publication, false) end
		local text_modifiers = held_text_modifier_codes()
		if prepared then prepared.cached() end
		if not tx.neutralize(text_modifiers) then error(tx.error(), 0) end
		-- Ctrl, Alt and Super are released for good: the chord that asked for
		-- this text (Alt+1 on a prediction) is spent, and text typed under them
		-- would be shortcuts. A masking tap comes first, so the release is not a
		-- lone Alt tap that would move the focus to the application's menu bar.
		local shortcut_modifiers = held_shortcut_modifier_codes()
		if #shortcut_modifiers > 0 then
			must_emit(tx, EvdevCodes.KEY_F24, EVDEV_VALUE_DOWN, "modifier mask")
			must_emit(tx, EvdevCodes.KEY_F24, EVDEV_VALUE_UP, "modifier mask")
			for _, code in ipairs(shortcut_modifiers) do
				must_emit(tx, code, EVDEV_VALUE_UP, "shortcut modifier release")
			end
		end
		-- Released, never restored: the key is the terminator the user already
		-- typed, and pressing it again would type it twice. Its physical release
		-- arrives later and is a harmless duplicate for the kernel.
		for _, code in ipairs(held_forwarded_keys()) do
			must_emit(tx, code, EVDEV_VALUE_UP, "held key release")
		end
		body(tx)
	end)
	if not ok and not tx.is_failed() then tx.fail(err, "unexpected exception") end
	local result = tx.finish()
	-- The operation and its event count only: never the text.
	Perf.done("hotstring.expand", transaction_started,
		string.format("%s, %d event(s)%s", label, transaction_events, result.ok and "" or ", failed"))
	if not result.ok then result.error = private_failure(result.error, is_private) end
	-- A retained destination that went stale is a healthy refusal. inject_fields
	-- holds its first field's destination in its body (its later fields are
	-- reached through the Tabs) and passes only the prepared replacement, so the
	-- prepared batch counts as a retained destination too.
	if not result.ok and not ((publication ~= nil or prepared ~= nil) and result.cleanup_ok == true
		and result.error == Errors.PROGRAMMABLE_PUBLICATION_STALE)
		and not (result.cleanup_ok == true and result.failed_phase == CLIPBOARD_PASTE_PHASE) then
		stop_after_failure(result, label)
	end
	return result
end



-- =========================================
-- =========================================
-- ======= 4/ Public API ===================
-- =========================================
-- =========================================

--- Input queue: characters queued during an in-flight injection so they are
--- replayed in order after the injection completes. Prevents physical keystrokes
--- from interleaving with synthetic backspace+replacement events.
local _input_queue = {}
local _injecting = false

--- Called by the daemon BEFORE inject() to signal that input should be queued.
--- Resets the queue so stale characters from a prior injection cycle cannot leak in.
function M._begin_injection()
	_input_queue = {}
	_injecting = true
end

--- Called by the daemon AFTER inject() completes. Returns any queued characters
--- and clears the queue, so the daemon can replay them through the engine in
--- arrival order.
--- @return table List of characters queued during the injection.
function M._end_injection()
	_injecting = false
	local drained = _input_queue
	_input_queue = {}
	return drained
end

--- Returns true while an injection is in flight.
--- @return boolean
function M._is_injecting()
	return _injecting
end

--- Queues a single character that arrived during an in-flight injection.
--- Safe to call when not injecting (no-op).
--- @param ch string|table Character, or { char, scancode } preserving input metadata.
function M._queue_char(ch)
	if _injecting then
		_input_queue[#_input_queue + 1] = ch
	end
end

--- Re-emits a single raw evdev key event through the uinput channel.
---
--- Only meaningful in the keyboard hook's intercept mode: EVIOCGRAB suppresses
--- delivery of the grabbed device to the desktop, which makes the daemon the
--- ONLY remaining path to the application. Every physical event it consumes must
--- therefore be put back, in arrival order, or the keyboard is dead.
---
--- There is ONE channel and no fallback. A subprocess per event was the previous
--- answer, and it is not an answer: under a grab that is a fork per physical
--- keystroke on the input path, which is the measured reason the daemon could
--- not grab in the first place. Batching is not an alternative either — the hook
--- re-emits an event and THEN dispatches it, so collapsing a batch would run an
--- injection triggered by event N before the re-emit of N, reintroducing exactly
--- the interleaving the grab exists to remove.
---
--- So when the channel is absent this refuses and says so, rather than degrading
--- into the cost that made the feature impossible. The daemon checks the channel
--- before it grabs, which is what keeps this branch from ever being reached with
--- a real keyboard behind it.
---
--- @param code  integer evdev keycode (input-event-codes.h KEY_*).
--- @param value integer 0 = release, 1 = press, 2 = autorepeat.
--- @return boolean True when the event reached the wire.
function M.emit_key(code, value)
	if type(code) ~= "number" or type(value) ~= "number" then
		Logger.error(LOG, "emit_key(): invalid arguments — code=%s value=%s.",
			tostring(code), tostring(value))
		return false
	end
	if not _uinput or not _uinput.is_open() then
		Logger.error(LOG, "emit_key(%s:%s): no uinput channel — the event cannot be put back.",
			tostring(code), tostring(value))
		return false
	end
	-- The autorepeat value is passed through unchanged: under a grab this is a
	-- pass-through, and a pass-through that rewrites what it passes is not one.
	return _uinput.emit(code, value)
end

--- Writes one relative report (pointer motion or a wheel notch) on the virtual
--- device, for a mouse the navigation layer holds while it binds the wheel.
--- @param axis integer evdev REL_* code.
--- @param value integer Signed delta.
--- @return boolean True when the report and its SYN were written.
function M.emit_relative(axis, value)
	if not _uinput or not _uinput.is_open() or type(_uinput.emit_relative) ~= "function" then
		Logger.error(LOG, "emit_relative(%s:%s): no uinput channel — the report cannot be put back.",
			tostring(axis), tostring(value))
		return false
	end
	return _uinput.emit_relative(axis, value)
end

--- Retires the virtual pointer once the navigation layer gave every mouse back.
--- @return boolean released True when no pointer device remains.
function M.release_pointer()
	if not _uinput or type(_uinput.release_pointer) ~= "function" then return true end
	return _uinput.release_pointer()
end

--- Opens the non-forking uinput channel, if this system can provide one.
---
--- Called by the daemon before taking a grab. Returns false rather than raising
--- when FFI or /dev/uinput is unavailable; the daemon then exits with the reason
--- instead of grabbing a keyboard it has no way to give back.
--- @return boolean True when the non-forking channel is live.
function M.open_fast_channel()
	local ok_mod, mod = pcall(require, "platform.input.uinput_writer")
	if not ok_mod or type(mod) ~= "table" then
		Logger.error(LOG, "uinput_writer unavailable — there is no way to emit keys.")
		return false
	end
	if not mod.is_available() then
		Logger.error(LOG, "No uinput channel on this system — /dev/uinput needs the "
			.. "uinput group and the module loaded (bash install.sh --setup-perms).")
		return false
	end
	if not mod.open() then
		Logger.error(LOG, "uinput channel could not be opened — check /dev/uinput permissions.")
		return false
	end
	local Broker = require("platform.input.modifier_broker")
	if not Broker.attach(mod) then
		mod.close()
		Logger.error(LOG, "The acknowledged output channel could not be reserved.")
		return false
	end
	_uinput = mod
	Logger.success(LOG, "Non-forking uinput channel open.")
	return true
end

--- Returns the exact shared output owner installed before native input opens.
--- @return table|nil broker
function M.output_broker()
	return _uinput and require("platform.input.modifier_broker").for_channel(_uinput) or nil
end

--- Closes the non-forking channel, if one is open.
--- @return boolean acknowledged True when absent or strictly retired; false retains cleanup debt.
function M.close_fast_channel()
	-- Clipboard restoration never holds the output channel open: it is best
	-- effort, and the virtual keyboard's own retirement is the acknowledgement.
	retire_clipboard()
	if not _uinput then return true end
	local Broker = require("platform.input.modifier_broker")
	local channel, broker = _uinput, Broker.for_channel(_uinput)
	if broker then
		local acknowledged = channel.close() == true
		if not acknowledged and (not channel.is_open()) and not channel.has_output_debt() then acknowledged = true end
		if not acknowledged then
			Logger.error(LOG, "Output channel retirement remains unacknowledged.")
			return false
		end
		if _uinput ~= channel or Broker.for_channel(channel) ~= broker then return false end
		Broker.detach(channel)
	else
		if channel.close() ~= true or _uinput ~= channel then return false end
	end
	_uinput = nil
	Logger.done(LOG, "Non-forking uinput channel closed.")
	return true
end

--- Keeps a live output channel, or replaces a retired one, before the keyboard
--- hook is started again.
---
--- A capture transaction the hook retires also retires the virtual keyboard it
--- forwarded through, so a restarted hook would find a broker whose output is
--- gone. Only that channel is replaced: the clipboard owner is left alone, since
--- closing it would drop whatever the user had just copied.
--- @return boolean live True when an open channel with its broker is ready.
function M.reopen_fast_channel()
	local Broker = require("platform.input.modifier_broker")
	local channel = _uinput
	if channel then
		local broker = Broker.for_channel(channel)
		local retired = broker and type(broker.output_retired) == "function" and broker.output_retired() == true
		if channel.is_open() and broker and not retired then return true end
		local closed = channel.close() == true
			or (not channel.is_open() and not channel.has_output_debt())
		if not closed or _uinput ~= channel then
			Logger.error(LOG, "The retired output channel could not be released; the keyboard stays with the desktop.")
			return false
		end
		Broker.detach(channel)
		_uinput = nil
	end
	return M.open_fast_channel()
end

--- Test seam: injects (or clears) the uinput channel without touching /dev.
--- @param mod table|nil A module exposing is_open() and emit(code, value).
function M._set_uinput(mod)
	_uinput = mod
end

--- Installs the port answering whether the focused target needs the pause
--- between an erase and its text (true for a terminal); nil restores the
--- pause for every target.
--- @param fn function|nil fn() -> boolean.
--- @return boolean accepted
function M.set_erase_pacing(fn)
	if fn ~= nil and type(fn) ~= "function" then
		Logger.error(LOG, "set_erase_pacing(): a function or nil is required, got %s.", type(fn))
		return false
	end
	_erase_pacing = fn
	Logger.debug(LOG, "Erase pacing: %s.", fn and "terminals only" or "every target")
	return true
end

--- Installs the port answering the insertion rule of the focused application
--- (matcher/insertion_policy.lua); nil types whatever the layout can type.
--- @param fn function|nil fn() -> table|nil rule.
--- @return boolean accepted
function M.set_insertion_rule(fn)
	if fn ~= nil and type(fn) ~= "function" then
		Logger.error(LOG, "set_insertion_rule(): a function or nil is required, got %s.", type(fn))
		return false
	end
	_insertion_rule = fn
	return true
end

--- The insertion rule of this output. A failing port types as before it existed.
--- @return table|nil rule
local function insertion_rule()
	if not _insertion_rule then return nil end
	local asked, rule = pcall(_insertion_rule)
	if not asked then
		Logger.error(LOG, "The insertion rule port failed: %s; typing the text.", tostring(rule))
		return nil
	end
	return rule
end

--- The Backspaces an erase of `erase` characters needs when the focused field
--- holds `selected` characters selected after the caret. A browser's address
--- bar completes « abc » to « abc|def.com » with the suffix selected; the first
--- Backspace only clears that selection, so the trigger kept a character
--- (maintainer, 2026-12-09). Replays inline_completion_erase_vectors.json.
--- @param erase integer Characters of typed text to erase.
--- @param selected integer Characters selected in the focused field.
--- @return integer backspaces
function M.inline_completion_backspaces(erase, selected)
	if erase < 1 or selected < 1 then return erase end
	return erase + 1
end

--- The Backspaces an erase of `count` characters needs in the focused field,
--- asking the inline completion port only when there is something to erase.
--- A failing port keeps the exact count: the erase of a plain field must not
--- depend on a browser probe.
--- @param count integer Characters of typed text to erase.
--- @return integer backspaces
function M.erase_count_for_field(count)
	if count < 1 or not _inline_completion then return count end
	local asked, selected = pcall(_inline_completion)
	if not asked then
		Logger.error(LOG, "The inline completion port failed: %s; erasing the exact count.", tostring(selected))
		return count
	end
	if type(selected) ~= "number" or selected < 1 then return count end
	Logger.debug(LOG, "An inline completion of %d character(s) is selected: one more Backspace clears it.", selected)
	return M.inline_completion_backspaces(count, selected)
end

--- Installs the port answering how many characters the focused field holds
--- selected after the caret (0 outside a browser); nil erases the exact count.
--- @param fn function|nil fn() -> integer|nil.
--- @return boolean accepted
function M.set_inline_completion(fn)
	if fn ~= nil and type(fn) ~= "function" then
		Logger.error(LOG, "set_inline_completion(): a function or nil is required, got %s.", type(fn))
		return false
	end
	_inline_completion = fn
	return true
end

--- Sets the one observer told of each successful injection's typed text.
--- A second observer is refused: two owners would each believe they see all
--- output. Pass nil to clear it (tests, a stopped daemon).
--- @param fn function|nil fn(text, physical_input) called after the text was typed.
--- @param before_mutation function|nil Called before admitted synthetic mutation, even if it later fails.
--- @return boolean accepted
function M.set_output_observer(fn, before_mutation)
	if before_mutation ~= nil and (type(before_mutation) ~= "function" or fn == nil) then return false end
	if fn ~= nil and type(fn) ~= "function" then
		Logger.error(LOG, "set_output_observer(): a function or nil is required, got %s.", type(fn))
		return false
	end
	if fn ~= nil and _output_observer ~= nil and _output_observer ~= fn then
		Logger.error(LOG, "set_output_observer(): an output observer is already installed.")
		return false
	end
	_output_observer, _mutation_observer = fn, before_mutation
	return true
end

--- Tells the observer of typed text; its failure is logged, never raised into
--- an injection that already succeeded.
--- @param text string Exactly what was typed.
local function notify_output(text, is_private, physical_input)
	if not _output_observer or text == "" then return end
	local ok, err = pcall(_output_observer, text, physical_input == true)
	if not ok then Logger.error(LOG, "The output observer failed: %s.", private_failure(err, is_private)) end
end

-- The Left arrow, from the control-key names (one source for the code): the
-- tone actions re-select the text they typed with Shift+Left.
local KEY_LEFT = nil
for code, name in pairs(EvdevCodes.CONTROL_NAME_OF) do
	if name == "left" then KEY_LEFT = code end
end
if not KEY_LEFT then error("platform.input.evdev_codes names no Left arrow") end

-- Defined below; inject() plays its steps when the clipboard is refused.
local play_steps

--- Presses one key of a parsed output, or one atom of a template, whose text the
--- insertion policy handed back untouched.
--- @param tx table Output transaction.
--- @param key table A key token of send_input.parse_output, or a template atom.
--- @param publication table|nil
local function press_output_key(tx, key, publication)
	if key.paste then
		require_publication(publication, false)
		if not send_text_by_clipboard(tx, key.paste, true, nil) then error(tx.error(), 0) end
		return
	elseif key.terminator then
		require_publication(publication, false)
		send_terminator(tx, key.terminator)
		return
	elseif key.chord then
		for _, code in ipairs(key.chord.mods) do must_emit(tx, code, EVDEV_VALUE_DOWN, "template modifier down") end
		must_emit(tx, key.chord.key, EVDEV_VALUE_DOWN, "template key down")
		must_emit(tx, key.chord.key, EVDEV_VALUE_UP, "template key up")
		for index = #key.chord.mods, 1, -1 do
			must_emit(tx, key.chord.mods[index], EVDEV_VALUE_UP, "template modifier up")
		end
	else
		local code, count = KEY_LEFT, key.left
		if key.entry then code, count = key.entry.linux, key.count end
		for _ = 1, count do
			must_emit(tx, code, EVDEV_VALUE_DOWN, "output key down")
			must_emit(tx, code, EVDEV_VALUE_UP, "output key up")
		end
	end
	-- What a key does is asynchronous in most toolkits (the same reason as a
	-- field Tab): text sent at once could land before it took effect.
	sleep_ms(INTER_PHASE_DELAY_MS)
end

-- The modifier held with Enter to type a line break, by its policy name.
local BREAK_MODIFIER_CODES = {
	shift = EvdevCodes.KEY_LEFTSHIFT, alt = EvdevCodes.KEY_LEFTALT, ctrl = EvdevCodes.KEY_LEFTCTRL,
}

--- Presses the chord of one line break.
--- @param tx table Output transaction.
--- @param chord string A key of InsertionPolicy.BREAK_MODIFIERS.
local function press_line_break(tx, chord)
	local modifier = BREAK_MODIFIER_CODES[InsertionPolicy.BREAK_MODIFIERS[chord]]
	if modifier then must_emit(tx, modifier, EVDEV_VALUE_DOWN, "line break modifier down") end
	must_emit(tx, EvdevCodes.KEY_ENTER, EVDEV_VALUE_DOWN, "line break down")
	must_emit(tx, EvdevCodes.KEY_ENTER, EVDEV_VALUE_UP, "line break up")
	if modifier then must_emit(tx, modifier, EVDEV_VALUE_UP, "line break modifier up") end
	sleep_ms(INTER_PHASE_DELAY_MS)
end

--- Plays the steps of an insertion plan as one transaction: erases the trigger,
--- then types, pastes and presses in order. A paste the clipboard refuses is
--- typed in its place.
--- @param label string Diagnostic operation name.
--- @param backspace_count integer Characters to erase before the first step.
--- @param steps table Steps of InsertionPolicy.plan.
--- @param rule table The insertion rule of the focused application.
--- @param is_private boolean|nil True when the text is PII and must not be logged.
--- @param replay_terminator string|nil Exact non-consumed carrier to type last.
--- @param publication table|nil Retained full-phase and cached-key admission guards.
--- @param on_payload_attempt function|nil Called before the first key of the payload.
--- @return table result { ok, error, cleanup_ok, payload_attempted }.
play_steps = function(label, backspace_count, steps, rule, is_private, replay_terminator, publication, on_payload_attempt)
	-- Every text that may be typed is planned before the erase, the typed form of
	-- a paste included; `field_of` finds the plan of a step.
	local values, field_of = {}, {}
	local function plan_fields(list)
		for _, step in ipairs(list) do
			if step.route == InsertionPolicy.PASTE then
				plan_fields(step.typed)
			elseif step.text then
				values[#values + 1] = step.text
				field_of[step] = #values
			end
		end
	end
	plan_fields(steps)
	local owner = capture_replacement_owner()
	retire_clipboard()
	-- A count only: this log is kept for 14 days and the text may be a secret.
	Logger.trace(LOG, "%s: bc=%d, %d step(s)…", label, backspace_count, #steps)
	local checked, prepared, fields = pcall(prepare_fields, values, owner, publication)
	if not checked then
		Logger.error(LOG, "Cannot prepare the output of %s before erasure (content withheld).", label)
		return { ok = false, error = private_failure(prepared, true), failed_phase = "replacement preflight", cleanup_ok = true }
	end

	local typed, payload_attempted = {}, false
	local function play(tx, list)
		for _, step in ipairs(list) do
			if step.line_break then
				press_line_break(tx, step.line_break)
				typed[#typed + 1] = "\n"
			elseif step.key then
				press_output_key(tx, step.key, publication)
			elseif step.route == InsertionPolicy.PASTE then
				require_publication(publication, false)
				if rule.paced then sleep_ms(rule.pre_paste_ms) end
				if send_text_by_clipboard(tx, step.text, is_private, nil, true) then
					typed[#typed + 1] = step.text
				else
					play(tx, step.typed)
				end
			else
				local field = field_of[step]
				prepared.activate(field)
				if not send_text(tx, step.text, is_private, fields[field], rule.key_delay_ms) then error(tx.error(), 0) end
				fields[field].delivered = true
				typed[#typed + 1] = step.text
			end
		end
	end
	local result = run_transaction(label, function(tx)
		if backspace_count > 0 then
			local paced = erase_paced(rule)
			send_backspaces(tx, backspace_count, paced)
			erase_pause(paced)
		end
		require_publication(publication, false)
		play(tx, steps)
		if replay_terminator and replay_terminator ~= "" then
			require_publication(publication, false)
			send_terminator(tx, replay_terminator)
		end
	end, publication, prepared, function(_, phase)
		if phase == Errors.REPLACEMENT_KEY_DOWN or phase == Errors.CLIPBOARD_PASTE_CHORD then
			payload_attempted = true
			if on_payload_attempt then on_payload_attempt() end
		end
	end, is_private)
	result.payload_attempted = payload_attempted

	if result.ok then
		Logger.done(LOG, "%s: done (bc=%d).", label, backspace_count)
		notify_output(table.concat(typed) .. (replay_terminator or ""), is_private)
	end
	return result
end

--- Plays the parts of an output that may press keys. One text alone goes through
--- inject(), which prepares its clipboard before anything is erased.
--- @param label string Diagnostic operation name.
--- @param backspace_count integer
--- @param parts table Parts of InsertionPolicy.plan.
--- @param rule table The insertion rule of the focused application.
--- @param is_private boolean|nil
--- @param replay_terminator string|nil
--- @param publication table|nil
--- @return table result { ok, error, cleanup_ok }.
local function play_output(label, backspace_count, parts, rule, is_private, replay_terminator, publication)
	local steps = InsertionPolicy.plan(rule, parts)
	if #steps == 1 and steps[1].text and _insertion_rule then
		return M.inject(backspace_count, steps[1].text, is_private, replay_terminator, publication)
	end
	return play_steps(label, backspace_count, steps, rule, is_private, replay_terminator, publication)
end

--- Performs a hotstring injection: erases the trigger then types the replacement.
---
--- This is the primary entry point called by the daemon on each match.
---
--- @param backspace_count  integer  Number of Backspace keystrokes to emit.
--- @param replacement_text string   The replacement string to type.
--- @param is_private       boolean|nil True when the replacement is PII. It
---   changes nothing about what is TYPED — only about what is written to the
---   log, which the driver keeps for 14 days at a level that prints TRACE.
--- @param replay_terminator string|nil Exact non-consumed carrier to type last.
--- @param publication table|nil Retained full-phase and cached-key admission guards.
--- @param physical_input boolean|nil A consumed physical key, only without edits or private output.
--- @return table result { ok, error, cleanup_ok, payload_attempted }.
function M.inject(backspace_count, replacement_text, is_private, replay_terminator, publication, on_payload_attempt, physical_input)
	if type(backspace_count) ~= "number" or type(replacement_text) ~= "string"
			or (replay_terminator ~= nil and type(replay_terminator) ~= "string") then
		-- The TYPES, not the values. This branch is reached BECAUSE the arguments
		-- are not what was expected, so neither position can be trusted to hold a
		-- non-secret — a caller that swapped them puts the payload in the count.
		-- The types are also the whole diagnosis here: the fault is always "a
		-- string where a number goes", never a particular string.
		Logger.error(
			LOG,
			"inject(): invalid arguments — bc is %s, text is %s.",
			type(backspace_count),
			type(replacement_text)
		)
		return { ok = false, error = "invalid arguments", cleanup_ok = true }
	end

	-- A key the layout emulation types is a keystroke, never an expansion.
	local rule = physical_input ~= true and insertion_rule() or nil
	local steps = rule and InsertionPolicy.plan_text(rule, replacement_text) or nil
	local pasted = steps and #steps == 1 and steps[1].route == InsertionPolicy.PASTE
	-- A text is one step, unless it holds line breaks alone.
	if steps and steps[1] and steps[1].line_break then
		return play_steps("inject()", backspace_count, steps, rule, is_private, replay_terminator, publication, on_payload_attempt)
	end

	local owner = capture_replacement_owner()
	-- One TRACE per replacement, private or not; its DONE is "inject(): done".
	local trace_format, trace_text = "inject(): bc=%d text='%s'…", replacement_text
	if is_private then
		trace_format, trace_text = "inject(): bc=%d, private text (content withheld)…", nil
	end
	Logger.trace(LOG, trace_format, backspace_count, trace_text)
	retire_clipboard()
	local text = pasted and steps[1].text or replacement_text
	local checked, prepared = pcall(prepare_replacement, text, publication, owner, pasted)
	local ready, preparation_error = true, nil
	if checked then ready, preparation_error = pcall(prepared.prepare_clipboard) end
	if pasted and not (checked and ready) and (checked and preparation_error or prepared) ~= Errors.PROGRAMMABLE_PUBLICATION_STALE then
		-- Nothing is erased yet: another family borrows the clipboard, or it holds
		-- what could not be put back. Typed, its line breaks still never send.
		if checked then prepared.close_clipboard() end
		Logger.debug(LOG, "The clipboard cannot be borrowed; typing the replacement instead.")
		return play_steps("inject()", backspace_count, steps[1].typed, rule, is_private, replay_terminator, publication, on_payload_attempt)
	end
	if not checked then
		if is_private then Logger.error(LOG, "Cannot prepare a private replacement before erasure (content withheld).")
		else Logger.error(LOG, "Cannot deliver '%s' before erasing its trigger: %s.", replacement_text, tostring(prepared)) end
		return { ok = false, error = private_failure(prepared, is_private), failed_phase = "replacement preflight", cleanup_ok = true }
	end
	if not ready then
		prepared.close_clipboard()
		return { ok = false, error = private_failure(preparation_error, is_private),
			failed_phase = "replacement preflight", cleanup_ok = true }
	end

	local payload_attempted = false
	local ran, result = pcall(run_transaction, "inject()", function(tx)
		-- Phase 1: erase the trigger (and terminator if consumed).
		if backspace_count > 0 then
			local paced = erase_paced(rule)
			send_backspaces(tx, backspace_count, paced)
			-- A terminal processes the deletions before the text arrives.
			erase_pause(paced)
			-- Some fields paste before they have finished deleting.
			if pasted and rule.paced then sleep_ms(rule.pre_paste_ms) end
		end

		require_publication(publication, false)
		-- Phase 2: type the replacement.
		if not send_text(tx, text, is_private, prepared, rule and rule.key_delay_ms) then error(tx.error(), 0) end
		-- The terminator owns its own plan. The replacement's completed receipt
		-- no longer fences that later phase; channel/publication seals still do.
		prepared.delivered = true
		if replay_terminator and replay_terminator ~= "" then
			require_publication(publication, false)
			send_terminator(tx, replay_terminator)
		end
	end, publication, prepared, function(code, phase)
		if phase == Errors.REPLACEMENT_KEY_DOWN
			or (phase == Errors.CLIPBOARD_PASTE_CHORD and code ~= EvdevCodes.KEY_LEFTCTRL) then
			payload_attempted = true
			if type(on_payload_attempt) == "function" then on_payload_attempt() end
		end
	end, is_private, physical_input == true and backspace_count == 0 and not is_private and replay_terminator == nil)
	-- Best effort: the replacement was delivered whatever the restoration does.
	pcall(prepared.close_clipboard)
	if not ran then
		result = { ok = false, error = "output transaction raised before its cleanup receipt", failed_phase = "output transaction",
			cleanup_ok = false, native_cleanup_ok = false }
		stop_after_failure(result, "inject()")
	end

	result.payload_attempted = payload_attempted
	if result.ok then
		Logger.done(LOG, "inject(): done (bc=%d).", backspace_count)
		notify_output(replacement_text .. (replay_terminator or ""), is_private,
			physical_input == true and backspace_count == 0 and not is_private and replay_terminator == nil)
	end
	return result
end

--- Whether the session's layout types a text with key presses alone, the one
--- route that never touches the clipboard.
--- @param text string
--- @return boolean
function M.can_type_directly(text)
	return type(text) == "string" and text ~= "" and KeyboardLayout.is_ready()
		and KeyboardLayout.plan(text) ~= nil
end

--- Types a text in place of a key the keyboard hook consumed: key presses
--- only, never the clipboard. A key typing another character is a keystroke,
--- decided inside the hook and repeated at typing speed — a paste would spawn
--- the clipboard tools on each press, fill the clipboard history and wait on
--- them in the hook — and a character the layout cannot type is not typed at
--- all: nothing is sent and the caller lets the key through. Only a uinput
--- write that fails midway stops the grab, as for every injection, since a
--- keyboard the daemon holds and cannot write to must be given back.
--- @param text string
--- @return table result { ok, error, cleanup_ok }; error "untypable" when no
---   key press sequence exists, with nothing sent.
function M.type_directly(text)
	if not M.can_type_directly(text) then
		return { ok = false, error = "untypable", cleanup_ok = true }
	end
	if not (_uinput and _uinput.is_open()) then
		return { ok = false, error = "no uinput channel", cleanup_ok = true }
	end
	local result = run_transaction("type_directly()", function(tx)
		if not send_text_native(tx, text) then error(tx.error() or "the key presses were refused", 0) end
	end, nil, nil, nil, false, true)
	if result.ok then notify_output(text, false, true) end
	return result
end

--- Types several values separated by a real Tab KEYSTROKE.
---
--- WHY NOT JUST inject() WITH "\t" IN THE TEXT: the text path resolves every
--- character against the session's XKB layout, and U+0009 is a control code no
--- layout maps — so the whole replacement would fail the plan and fall through
--- to the CLIPBOARD, which pastes a literal tab character. In a form that
--- inserts whitespace instead of moving to the next field, which is the one
--- thing a multi-field expansion exists to do. macOS reached the same
--- conclusion: its personal_info expansion fires `keyStroke tab` between parts
--- rather than embedding one.
---
--- The Tab goes BETWEEN values and never after the last, so the caret ends in
--- the field the user is looking at. Windows and macOS both settled there.
--- @param backspace_count integer Characters to erase before typing.
--- @param values table Array of strings, in the order they are typed.
--- @param is_private boolean|nil True when the values are PII and must not be logged.
--- @param publication table|nil Retained text destination captured when the trigger was typed.
function M.inject_fields(backspace_count, values, is_private, publication)
	if type(backspace_count) ~= "number" or type(values) ~= "table" then
		Logger.error(LOG, "inject_fields(): invalid arguments — bc is %s, values is %s.",
			type(backspace_count), type(values))
		return { ok = false, error = "invalid arguments", cleanup_ok = true }
	end
	local snapshot = snapshot_fields(values)
	if not snapshot then
		Logger.error(LOG, "inject_fields(): expected a dense plain array of strings.")
		return { ok = false, error = "invalid field values", cleanup_ok = true }
	end
	values = snapshot
	if #values == 0 then
		Logger.error(LOG, "inject_fields(): no values — the trigger would be erased for nothing.")
		return { ok = false, error = "no values", cleanup_ok = true }
	end

	-- One value is the ordinary case and needs no Tab at all; routing it through
	-- inject() keeps a single implementation of the modifier neutralisation, the
	-- two-phase timing and the clipboard fallback.
	if #values == 1 then
		return M.inject(backspace_count, values[1], is_private, nil, publication)
	end
	local owner = capture_replacement_owner()
	retire_clipboard()

	-- One TRACE per replacement, private or not; its DONE is "inject_fields(): done".
	Logger.trace(LOG, is_private and "inject_fields(): bc=%d, %d private field(s) (content withheld)…"
		or "inject_fields(): bc=%d, %d field(s)…", backspace_count, #values)
	local checked, prepared, fields = pcall(prepare_fields, values, owner, publication)
	if not checked then
		Logger.error(LOG, "Cannot prepare %d replacement field(s) before erasure (content withheld).", #values)
		return { ok = false, error = private_failure(prepared, is_private), failed_phase = "replacement preflight", cleanup_ok = true }
	end

	local result = run_transaction("inject_fields()", function(tx)
		-- The first erase and the first value must still belong to the field the
		-- trigger was typed in; later fields are reached through the Tabs below.
		require_publication(publication, false)
		if backspace_count > 0 then
			local paced = erase_paced()
			send_backspaces(tx, backspace_count, paced)
			erase_pause(paced)
		end
		require_publication(publication, false)

		for index, value in ipairs(values) do
			if not send_text(tx, value, is_private, fields[index]) then error(tx.error(), 0) end
			fields[index].delivered = true
			if index < #values then
				prepared.activate(index + 1)
				must_emit(tx, EvdevCodes.KEY_TAB, EVDEV_VALUE_DOWN, "field Tab down")
				must_emit(tx, EvdevCodes.KEY_TAB, EVDEV_VALUE_UP, "field Tab up")
				-- The focus change a Tab causes is asynchronous in most toolkits;
				-- typing into the old field because the new one has not been given
				-- focus yet is the failure this delay buys off. Same constant the
				-- backspace phase uses, for the same reason.
				sleep_ms(INTER_PHASE_DELAY_MS)
			end
		end
	end, nil, prepared, nil, is_private)

	if result.ok then
		Logger.done(LOG, "inject_fields(): done (bc=%d, %d field(s)).", backspace_count, #values)
		notify_output(table.concat(values, "\t"), is_private)
	end
	return result
end

--- Performs a hotstring injection whose output presses keys ({Left}, {Enter}...):
--- erases the trigger, then plays the parsed tokens in order as one transaction.
--- inject() stays text-only, because a prediction or a selection holding the
--- characters "{Left}" must type them.
--- @param backspace_count integer Characters to erase before the output.
--- @param tokens table Ordered tokens of send_input.parse_output.
--- @param is_private boolean|nil True when the text is PII and must not be logged.
--- @param replay_terminator string|nil Exact non-consumed carrier to type last.
--- @param publication table|nil Retained full-phase and cached-key admission guards.
--- @return table result { ok, error, cleanup_ok }.
function M.inject_tokens(backspace_count, tokens, is_private, replay_terminator, publication)
	if type(backspace_count) ~= "number" or type(tokens) ~= "table" then
		Logger.error(LOG, "inject_tokens(): invalid arguments — bc is %s, tokens is %s.",
			type(backspace_count), type(tokens))
		return { ok = false, error = "invalid arguments", cleanup_ok = true }
	end
	local rule = insertion_rule() or InsertionPolicy.PLAIN_RULE
	return play_output("inject_tokens()", backspace_count, InsertionPolicy.parts(tokens), rule, is_private,
		replay_terminator, publication)
end

-- Code point ranges that extend the character before them instead of starting
-- a new one: combining marks, variation selectors, emoji skin tones and tag
-- characters. A caret steps over the whole cluster with one Left arrow.
local CLUSTER_EXTENDERS = {
	{ 0x0300, 0x036F }, { 0x1AB0, 0x1AFF }, { 0x1DC0, 0x1DFF }, { 0x20D0, 0x20FF },
	{ 0xFE00, 0xFE0F }, { 0xFE20, 0xFE2F }, { 0x1F3FB, 0x1F3FF }, { 0xE0020, 0xE007F },
	{ 0xE0100, 0xE01EF },
}
local ZERO_WIDTH_JOINER = 0x200D
local REGIONAL_INDICATOR_FIRST, REGIONAL_INDICATOR_LAST = 0x1F1E6, 0x1F1FF

--- Whether a code point extends the cluster before it.
--- @param code integer
--- @return boolean
local function extends_cluster(code)
	if code == ZERO_WIDTH_JOINER then return true end
	for _, range in ipairs(CLUSTER_EXTENDERS) do
		if code >= range[1] and code <= range[2] then return true end
	end
	return false
end

--- How many Left arrows move the caret back over `text`.
---
--- GTK, Qt, Chromium and Firefox move the caret by user-perceived character
--- (grapheme cluster), not by byte or UTF-16 unit: "é" is one step whether it
--- is one code point or "e" plus a combining accent, and an emoji with a skin
--- tone, a ZWJ family or a flag is one step too. Counting code points instead
--- would re-select one character too many per accent or emoji, taking text the
--- rewrite never typed. The clusters are those of the rules above, which cover
--- what a rewrite produces; "\r\n" is one step.
--- @param text string Valid UTF-8.
--- @return integer steps
function M.caret_steps(text)
	if type(text) ~= "string" then error("caret_steps expects a string, got " .. type(text)) end
	local steps, previous, regional_open, after_joiner = 0, nil, false, false
	for sequence in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
		local byte, code = sequence:byte(1), 0
		if byte < 0x80 then code = byte
		elseif byte < 0xE0 then code = (byte - 0xC0) * 0x40 + (sequence:byte(2) - 0x80)
		elseif byte < 0xF0 then
			code = ((byte - 0xE0) * 0x40 + (sequence:byte(2) - 0x80)) * 0x40 + (sequence:byte(3) - 0x80)
		else
			code = (((byte - 0xF0) * 0x40 + (sequence:byte(2) - 0x80)) * 0x40
				+ (sequence:byte(3) - 0x80)) * 0x40 + (sequence:byte(4) - 0x80)
		end
		local regional = code >= REGIONAL_INDICATOR_FIRST and code <= REGIONAL_INDICATOR_LAST
		local joins = previous ~= nil and (extends_cluster(code) or after_joiner
			or (previous == 0x0D and code == 0x0A) or (regional and regional_open))
		if not joins then steps = steps + 1 end
		-- A flag is a PAIR of regional indicators: the third starts a new flag.
		regional_open = regional and not (joins and regional_open)
		after_joiner = code == ZERO_WIDTH_JOINER
		previous = code
	end
	return steps
end

--- Reserves a selected rewrite route before preparation and native range checks.
--- @param text string Non-empty private replacement.
--- @param publication table Original action and exact field authority.
--- @return table stage Explicit preparation, payload and reselection lifetime.
function M.prepare_selected(text, publication)
	local steps = M.caret_steps(text)
	return require("hotstrings.engine.selected_output").new(text, publication, {
		channel = _uinput, current_channel = function() return _uinput end,
		run = run_transaction, native = send_text_native, sleep = sleep_ms,
		reselect = function(tx)
			must_emit(tx, EvdevCodes.KEY_LEFTSHIFT, EVDEV_VALUE_DOWN, "selection shift down")
			for _ = 1, steps do
				must_emit(tx, KEY_LEFT, EVDEV_VALUE_DOWN, "selection left down")
				must_emit(tx, KEY_LEFT, EVDEV_VALUE_UP, "selection left up")
			end
			must_emit(tx, EvdevCodes.KEY_LEFTSHIFT, EVDEV_VALUE_UP, "selection shift up")
		end,
		settle = function() sleep_ms(INTER_PHASE_DELAY_MS) end,
	})
end

--- Runs one segment of a hotstring output template as a single output
--- transaction: erases the trigger (first segment only), then performs the
--- atoms in order. Text goes through the normal replacement route (keys, or the
--- clipboard for a character no key produces), a chord presses its modifiers
--- and key on the live layout, a paste goes through the clipboard with its
--- restore, and a cursor step presses Left once per user-perceived character.
--- The text of an atom is never logged: only counts and kinds.
--- @param backspace_count integer Characters to erase before the first atom.
--- @param atoms table Ordered { text = s } | { paste = s } | { chord = { mods, key } } |
---   { left = n } | { terminator = s }.
--- @param publication table|nil Retained destination admission of the expansion.
--- @return table result { ok, error, cleanup_ok }.
function M.inject_template(backspace_count, atoms, publication)
	if type(backspace_count) ~= "number" or type(atoms) ~= "table" then
		Logger.error(LOG, "inject_template(): invalid arguments — bc is %s, atoms is %s.",
			type(backspace_count), type(atoms))
		return { ok = false, error = "invalid arguments", cleanup_ok = true }
	end
	local parts, terminator = {}, nil
	for index, atom in ipairs(atoms) do
		if atom.text then
			parts[#parts + 1] = { text = atom.text }
		elseif atom.line_break then
			parts[#parts + 1] = { line_break = true }
		elseif atom.terminator and index == #atoms then
			terminator = atom.terminator
		else
			parts[#parts + 1] = { key = atom }
		end
	end
	local rule = insertion_rule() or InsertionPolicy.PLAIN_RULE
	return play_output("inject_template()", backspace_count, parts, rule, true, terminator, publication)
end

return M
