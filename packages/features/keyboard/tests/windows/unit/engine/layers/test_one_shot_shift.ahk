; tests/unit/keyboard/engine/layers/test_one_shot_shift.ahk

; ==============================================================================
; MODULE: One-Shot Shift
; DESCRIPTION:
; The next character is capitalized, once; a control key, a time limit, a pause
; or a cancellation spends it without a Shift, and nothing stays armed. Setups
; and traces: fixtures/keyboard/key_file_world.ahk and key_world_one_shot.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

global _OSS_HOOK := "hook(L2 T2 E C,every_character) own({BackSpace}{Enter}{Delete}{Escape}{Tab},ES) "
global _OSS_ARMED := "table " . _OSS_HOOK . "start(one-shot-shift,alone) "
global _OSS_READ := _OSS_ARMED . "wait stop "
global _OSS_WATCHED := "kana:1 table " . _OSS_HOOK . "watch(SC138,vkDF) start(one-shot-shift,alone) wait "

_OSS_Expect(Cases) => KeyFileExpect("OneShotShiftRestart", Cases, "key_world_one_shot.ahk")
_OSS_Case(Name, Setup, Trace) => [Name, Setup, "one_shot", RTrim(Trace)]

_OSS_Types() => _OSS_Expect([
	_OSS_Case("a letter", "got=text/a", _OSS_READ . "send(A)"),
	_OSS_Case("no time limit", "got=text/a;limit=0", StrReplace(_OSS_READ, "L2 T2", "L2") . "send(A)"),
	_OSS_Case("a character with its own result", "got=text/.", _OSS_READ . "flush send(_:)"),
	_OSS_Case("the magic key", "got=text/M", _OSS_READ . "flush send(magic)"),
	_OSS_Case("canceled before a letter", "got=text/a;at=wait#1>press cancel", _OSS_ARMED . "wait cancel stop send(a)"),
	_OSS_Case("canceled before a special character", "got=text/.;at=wait#1>press cancel", _OSS_ARMED . "wait cancel stop send(.)"),
	_OSS_Case("canceled before it is armed", "got=text/a;at=start(one-shot-shift,alone)#1>press cancel",
		_OSS_ARMED . "cancel wait stop send(a)"),
	_OSS_Case("nothing in time", "got=timeout;ended=Timeout", _OSS_READ),
	_OSS_Case("half a character", "got=invalid;reason=incomplete-scalar", _OSS_READ . "logged_warning"),
	_OSS_Case("Enter", "got=control/Enter", _OSS_READ . "send({Enter},keys,unrecorded)"),
	_OSS_Case("Tab under every modifier", "got=control/Tab;mods=<^>!+#", _OSS_READ . "send(^!+#{Tab},keys,unrecorded)"),
	_OSS_Case("Tab under Alt", "got=control/Tab;mods=<!", _OSS_READ . "send(!{Tab},keys,unrecorded)"),
	_OSS_Case("a thread already uninterruptible stays so", "got=text/a;on=critical", _OSS_READ . "send(A)")
])
Test("one-shot shift: the next key is typed as it should be, once (keyboard-windows)", _OSS_Types)

; A cleanup or a pause can land in any wait of the driver: whatever the step, the
; key it had taken is never typed into what comes next.
_OSS_Stops() {
	Cases := [
		_OSS_Case("it cannot start", "deny=start", _OSS_ARMED),
		_OSS_Case("its capture is taken away as it starts", "deny=owned", _OSS_ARMED . "stop"),
		["a refused start arms nothing", "deny=owned", "cancel,one_shot,armed?", "cancel " . _OSS_ARMED . "stop idle"],
		_OSS_Case("half a character read after a cleanup", "got=invalid;reason=incomplete-scalar;at=wait#1>retire", _OSS_READ),
		_OSS_Case("its capture does not end cleanly", "deny=stop", _OSS_READ)]
	Steps := [["table", "table", ""], ["start(one-shot-shift,alone)", _OSS_ARMED . "stop", ""], ["wait", _OSS_READ, ""],
		["read", _OSS_READ, ""], ["result", _OSS_READ, ""], ["flush", _OSS_READ . "flush", "got=text/.;"],
		["read", _OSS_READ, "got=control/Enter;"]]
	for Step in Steps
		for What in ["retire", "suspend"]
			Cases.Push(_OSS_Case(What . " at " . Step[1], Step[3] . "at=" . Step[1] . "#1>" . What, Step[2]))
	Cases.Push(_OSS_Case("suspend at once", "at=owner#1>suspend", "nothing"),
		_OSS_Case("retire at once", "at=owner#1>retire", "table"))
	_OSS_Expect(Cases)
}
Test("one-shot shift: a cleanup or a pause at any step types nothing (keyboard-windows)", _OSS_Stops)

_OSS_Restarts() => _OSS_Expect([
	["nothing waits", "", "restart", "refused"],
	["a second tap", "at=wait#1>press one_shot", "one_shot", _OSS_ARMED . "wait table " . _OSS_HOOK . "limit(2) stop send(A)"],
	["a one-shot that waits", "limit=1500;at=wait#1>press restart", "one_shot",
		StrReplace(_OSS_ARMED, "T2", "T1.5") . "wait limit(1.5) restarted stop send(A)"],
	["a one-shot without a limit", "limit=0;at=wait#1>press restart", "one_shot",
		StrReplace(_OSS_ARMED, "L2 T2", "L2") . "wait refused stop send(A)"],
	["a canceled one-shot", "at=wait#1>press cancel;at=wait#1>press restart", "one_shot", _OSS_ARMED . "wait cancel refused stop send(a)"],
	["a one-shot under a pause", "at=wait#1>suspend;at=wait#1>press restart", "one_shot", _OSS_ARMED . "wait refused stop"],
	["a one-shot already spent", "", "one_shot,restart", _OSS_READ . "send(A) refused"],
	["a thread already uninterruptible stays so", "on=critical", "restart", "refused"]
])
Test("one-shot shift: a second tap gives a waiting one its whole time limit again (keyboard-windows)", _OSS_Restarts)

; A Kana layout's AltGr is not a modifier for AutoHotkey: the capture watches it.
_OSS_Kana() {
	Enter := _OSS_WATCHED . "settle stop unwatch replay(SC138,vkDF) "
	_OSS_Expect([
		_OSS_Case("before the layout is known", "", _OSS_READ . "send(A)"),
		["another layout", "", "no_kana,one_shot", "kana:0 " . _OSS_READ . "send(A)"],
		["a letter", "", "kana,one_shot", _OSS_WATCHED . "settle stop unwatch send(A)"],
		["a full capture", "ended=Max", "kana,one_shot", _OSS_WATCHED . "settle stop unwatch send(A)"],
		["nothing in time", "got=timeout;ended=Timeout", "kana,one_shot", _OSS_WATCHED . "stop unwatch"],
		["AltGr cannot be watched", "deny=watch", "kana,one_shot", "kana:1 table " . _OSS_HOOK . "watch(SC138,vkDF)"],
		["AltGr does not settle", "deny=settle", "kana,one_shot", _OSS_WATCHED . "settle stop unwatch"],
		["Enter under a held AltGr", "got=control/Enter", "kana,one_shot", Enter . "send({Enter},keys,unrecorded)"],
		["Enter after AltGr went up", "got=control/Enter;on=lifted", "kana,one_shot",
			Enter . "down(vkDF) send({Enter},keys,unrecorded) up(vkDF)"],
		["AltGr does not go down again", "got=control/Enter;on=lifted;deny=down", "kana,one_shot", Enter . "down(vkDF) up(vkDF)"],
		["AltGr cannot be given back", "got=control/Enter;deny=replay", "kana,one_shot", RTrim(Enter)],
		["a cleanup as Enter is read", "got=control/Enter;at=read#1>retire", "kana,one_shot", _OSS_WATCHED . "settle stop unwatch"],
		["a pause as Enter is read", "got=control/Enter;at=read#1>suspend", "kana,one_shot", _OSS_WATCHED . "settle stop unwatch"],
		["a cleanup before Enter", "got=control/Enter;at=replay(SC138,vkDF)#1>retire", "kana,one_shot", RTrim(Enter)],
		["a pause before Enter", "got=control/Enter;at=replay(SC138,vkDF)#1>suspend", "kana,one_shot", RTrim(Enter)]])
}
Test("one-shot shift: a Kana AltGr held for a control key is held again for it (keyboard-windows)", _OSS_Kana)

; The light follows what the user asked for, twice, not the toggle's own state.
_OSS_CapsLock() {
	KeyFileExpect("OneShotShiftRestart", [["two presses", "", "caps,caps,caps", "caps_word_off light(on) caps_word_off light(off) caps_word_off light(on)"]],
		"key_world_one_shot_caps_word.ahk")
	_OSS_Expect([["without Caps Word loaded", "", "caps,caps", "light(on) light(off)"]])
}
Test("caps lock: each press flips what the user asked for and ends Caps Word (keyboard-windows)", _OSS_CapsLock)
