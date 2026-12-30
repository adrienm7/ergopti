; tests/unit/shortcuts/engine/sequences/test_sequences_runtime_capture.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Capture (Windows)
; DESCRIPTION:
; The keys typed while a sequence waits: which step each one is under the held
; modifiers, which are swallowed and which reach the application.
; ==============================================================================

#Requires AutoHotkey v2.0

_SQRC_Down(Capture, VK, SC) => _ShortcutSequencesOnCaptureDown(Capture, VK, SC)
_SQRC_Up(Capture, VK, SC) => _ShortcutSequencesOnCaptureUp(Capture, VK, SC)

_SQRC_Held() {
	_SQRW_With(Map(), Map(), Body)
	Body(World) {
		for Name, Expected in Map("Ctrl", "ctrl", "LAlt", "alt", "LWin", "win", "RWin", "win", "Shift", "shift") {
			World["down"].Clear()
			World["down"][Name] := true
			Mods := _ShortcutSequencesHeldModifiers()
			AssertEqual(1, Mods.Length, Name)
			AssertEqual(Expected, Mods[1], Name)
		}
		World["down"].Clear()
		World["down"]["RAlt"] := true
		AssertEqual(0, _ShortcutSequencesHeldModifiers().Length, "Right Alt is AltGr, never Alt")
	}
}
Test("shortcut sequences: the held modifiers are those the applications see (sequences-capture)", _SQRC_Held)

_SQRC_Steps() {
	_SQRW_With(Map(), Map(), Body)
	Body(World) {
		AssertEqual("k", _ShortcutSequencesStepOf(0x4B, 0x25))
		AssertEqual("", _ShortcutSequencesStepOf(0x74, 0x3F), "F5 is no step")
		AssertEqual("space", _ShortcutSequencesStepOf(0x20, 0x39))
		AssertEqual("enter", _ShortcutSequencesStepOf(0x0D, 0x1C))
		AssertEqual("capslock", _ShortcutSequencesStepOf(0x14, 0x3A))
		World["down"]["Ctrl"] := true
		AssertEqual("primary_k", _ShortcutSequencesStepOf(0x4B, 0x25))
		AssertEqual("escape", _ShortcutSequencesStepOf(0x1B, 0x01), "Escape cancels under any modifier")
		AssertEqual("", _ShortcutSequencesStepOf(0x74, 0x3F))
		World["down"]["Shift"] := true
		AssertEqual("primary_shift_k", _ShortcutSequencesStepOf(0x4B, 0x25))
	}
}
Test("shortcut sequences: a key is a step under the modifiers held (sequences-capture)", _SQRC_Steps)

_SQRC_Capture() {
	_SQRW_With(Map("seq-primary_k-s-s", "none_such"), Map("next_key_timeout_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_k", A_TickCount))
		Capture := Runtime["capture"]
		AssertTrue(Capture.InProgress)
		AssertFalse(Capture.VisibleText, "the captured keys are kept from the application")
		AssertEqual(1, Capture.MinSendLevel, "the driver's own keys are not captured")
		AssertTrue(Capture.OnKeyDown == _ShortcutSequencesOnCaptureDown)
		AssertTrue(Capture.OnKeyUp == _ShortcutSequencesOnCaptureUp)
		Runtime["held"]["mark"] := true
		_ShortcutSequencesStartCapture(Runtime)
		AssertTrue(Runtime["capture"] == Capture, "a capture already running is kept")
		AssertTrue(Runtime["held"].Has("mark"))
		Runtime["held"].Delete("mark")
		for Key in [[0xA0, 0x2A], [0xA5, 0x138]]
			_SQRC_Down(Capture, Key*)
		AssertEqual("", _SQRD_Sent(World), "a modifier is left alone")
		AssertEqual(0, Runtime["held"].Count)
		_SQRC_Down(Capture, 0x74, 0x3F)
		AssertEqual("{vk74sc3f}|", _SQRD_Sent(World), "a key no step carries is given back")
		AssertTrue(Runtime["engine"].Waiting(), "and does not end the sequence")
		_SQRC_Up(Capture, 0x74, 0x3F)
		AssertEqual(0, Runtime["held"].Count)
		World["sent"].Length := 0
		Log := UpdaterLog_Of(() => (_SQRC_Down(Capture, 0x53, 0x1F), _SQRC_Down(Capture, 0x53, 0x1F)))
		AssertEqual("", _SQRD_Sent(World), "a step of the sequence and its repeat are swallowed")
		AssertEqual(0, _SQRW_Fired(Log, "none_such"), "a held key is no second step")
		_SQRC_Up(Capture, 0x53, 0x1F)
		Log := UpdaterLog_Of(() => _SQRC_Down(Capture, 0x53, 0x1F))
		AssertEqual(1, _SQRW_Fired(Log, "none_such"))
		AssertEqual("", _SQRD_Sent(World))
		AssertEqual("", Runtime["capture"])
		AssertFalse(Capture.InProgress)
	}
}
Test("shortcut sequences: the next keys are captured until the sequence ends (sequences-capture)", _SQRC_Capture)

_SQRC_PassThrough() {
	_SQRW_With(Map("seq-primary_k-s", "none_such"), Map("next_key_timeout_ms", 60000), Body)
	Body(World) {
		Runtime := World["runtime"]
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_k", A_TickCount))
		Capture := Runtime["capture"]
		World["down"]["Ctrl"] := true
		_SQRC_Down({}, 0x53, 0x1F)
		AssertEqual("^{vk53sc1f}|", _SQRD_Sent(World), "a key of a replaced capture is given back under its modifiers")
		AssertTrue(Runtime["engine"].Waiting(), "it is no step")
		_SQRW_Paused(() => _SQRC_Down(Capture, 0x53, 0x1F))
		AssertEqual("^{vk53sc1f}|^{vk53sc1f}|", _SQRD_Sent(World), "so is a key typed while paused")
		_ShortcutSequencesApply(Runtime, Runtime["engine"].Press("primary_k", A_TickCount))
		Capture := Runtime["capture"]
		AssertEqual(0, Runtime["held"].Count)
		World["sent"].Length := 0
		World["down"].Clear(), World["down"]["LAlt"] := true
		_SQRC_Down(Capture, 0x74, 0x3F)
		AssertEqual("{Blind}{" . A_MenuMaskKey . "}|!{vk74sc3f}|", _SQRD_Sent(World), "a lone Alt opens no menu")
		ShortcutSequencesStop()
		World["sent"].Length := 0
		World["down"].Clear()
		_SQRC_Down(Capture, 0x53, 0x1F)
		_SQRC_Up(Capture, 0x53, 0x1F)
		AssertEqual("{vk53sc1f}|", _SQRD_Sent(World), "a key that outlives the runtime still arrives")
	}
}
Test("shortcut sequences: a key that is no step reaches the application (sequences-capture)", _SQRC_PassThrough)

; A first chord whose key is up is forgotten at once. A key still down cannot be
; simulated: injected events never change the physical state KS_IsUp reads.
_SQRC_Release() {
	_SQRW_With(Map("double-primary_k", "none_such"), Map(), Body)
	Body(World) {
		Runtime := World["runtime"]
		for Step in ["primary_k", "secondary_k"] {
			Runtime["held_steps"][Step] := true
			_ShortcutSequencesWatchRelease(Step)
			AssertFalse(Runtime["held_steps"].Has(Step), "forgotten: " . Step)
		}
		_ShortcutSequencesWatchRelease("primary_j")
		AssertFalse(Runtime["held_steps"].Has("primary_j"), "a step nobody holds is left alone")
	}
}
Test("shortcut sequences: a released first chord is forgotten (sequences-capture)", _SQRC_Release)
