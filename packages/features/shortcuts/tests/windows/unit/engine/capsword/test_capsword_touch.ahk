; tests/unit/shortcuts/engine/capsword/test_capsword_touch.ahk

; ==============================================================================
; MODULE: Tests — CapsWord Touch and the Raw Input Hub
; DESCRIPTION:
; A finger that lands on the touchpad ends CapsWord, with the gestures feature
; off: until 2026-12-23 Windows only saw a click, the wheel or a cursor that
; moved, so a light touch or a three-finger swipe left CapsWord on. Drives the
; hub and capsword_touch.ahk on synthetic digitizer reports, with the
; registration, the device reading and the clock injected.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; A hub and a clock under test control: the registrations are recorded, every
; device is of the Usage the test gives it and reports through one reader.
class _CWT_Harness {
	__New() {
		this.registered := []
		this.now := 1000
		this.usages := Map(1, CapsWordTouch.TOUCH_PAD, 2, CapsWordTouch.TOUCH_SCREEN, 3, CapsWordTouch.PEN)
		this.reader := _TPH_Reader()
		this.saved := [RawInputHub.RegisterFn, RawInputHub.UsageFn, CapsWordTouch.LearnFn, CapsWordTouch.NowFn]
		RawInputHub.RegisterFn := ObjBindMethod(this, "Register")
		RawInputHub.UsageFn := (Device) => this.usages.Get(Device, 0)
		CapsWordTouch.LearnFn := (Device, Usage) => CapsWordTouchDevice(Usage, _TPH_PadCaps(5), this.reader)
		CapsWordTouch.NowFn := () => this.now
	}

	Register(Page, Usage, Flags, Hwnd) {
		this.registered.Push(Usage . (Hwnd ? "+" : "-"))
	}

	; One report: the fingers as [link, id, x, y, tip, confident].
	Report(Device, Fingers*) {
		this.reader.Load(Fingers.Length, Fingers*)
		RawInputHub.Deliver({device: Device, ptr: 0, size: 1, count: 1})
	}

	Close() {
		_CWAO_Reset()
		RawInputHub.Removed(1), RawInputHub.Removed(2), RawInputHub.Removed(3)
		CapsWordTouch.Forget(1), CapsWordTouch.Forget(2), CapsWordTouch.Forget(3)
		RawInputHub.RegisterFn := this.saved[1], RawInputHub.UsageFn := this.saved[2]
		CapsWordTouch.LearnFn := this.saved[3], CapsWordTouch.NowFn := this.saved[4]
	}
}

_CWT_With(Body) {
	H := _CWT_Harness()
	try Body(H)
	finally H.Close()
}

_CWT_Arm(Gesture := 1) => _CWAO_ArmWith([], Map("gesture", Gesture))





; ===================================
; ===================================
; ======= 2/ A finger that lands ====
; ===================================
; ===================================

_CWT_LightTouch() {
	_CWT_With(Body)
	Body(H) {
		global _CWAO_Ended
		for Fingers in [1, 2, 3, 4] {
			_CWT_Arm()
			H.now += 1000
			AssertTrue(CapsWordEnabled, "control: CapsWord is on")
			Down := []
			Loop Fingers
				Down.Push([A_Index, A_Index, 100 * A_Index, 50, true, true])
			H.Report(1, Down*)
			AssertFalse(CapsWordEnabled, Fingers . " finger(s) that land end CapsWord")
			AssertEqual("gesture", _CWAO_Ended[1]["kind"], "as the gesture kind")
			H.Report(1)
			AssertEqual(1, _CWAO_Ended.Length, "once")
		}
	}
}
Test("capsword touch: a finger that lands on the touchpad ends CapsWord, gestures off (capsword-light-touch)",
	_CWT_LightTouch)

_CWT_RestingFinger() {
	_CWT_With(Body)
	Body(H) {
		_CWT_Arm()
		Finger := [1, 7, 100, 50, true, true]
		H.now += 8
		H.Report(1, Finger)
		H.now += 1000
		H.Report(1, Finger)
		AssertTrue(CapsWordEnabled, "a finger that already rested when CapsWord started keeps it")
		H.Report(1, Finger, [2, 8, 900, 50, true, false])
		AssertTrue(CapsWordEnabled, "a contact the touchpad names a palm keeps it")
		H.Report(1, Finger, [2, 9, 900, 50, true, true])
		AssertFalse(CapsWordEnabled, "a second finger that lands ends it")
	}
}
Test("capsword touch: a resting finger and a palm keep CapsWord, a new finger ends it (capsword-resting-finger)",
	_CWT_RestingFinger)

_CWT_ScreenAndPen() {
	_CWT_With(Body)
	Body(H) {
		_CWT_Arm()
		H.now += 1000
		H.Report(2, [1, 1, 100, 50, false, false])
		AssertTrue(CapsWordEnabled, "a lifted contact is no touch")
		H.Report(2, [1, 1, 100, 50, true, false])
		AssertFalse(CapsWordEnabled, "a touch screen that names no palm still ends CapsWord")
		_CWT_Arm()
		H.now += 1000
		H.Report(3, [1, 1, 100, 50, false])
		AssertTrue(CapsWordEnabled, "a pen that hovers keeps CapsWord")
		H.Report(3, [1, 1, 100, 50, true])
		AssertFalse(CapsWordEnabled, "a pen that touches ends it")
	}
}
Test("capsword touch: a touch screen and a pen end CapsWord (capsword-light-touch)", _CWT_ScreenAndPen)

_CWT_OnlyWhileOn() {
	_CWT_With(Body)
	Body(H) {
		_CWT_Arm(0)
		AssertEqual(0, H.registered.Length, "unchecked, no device is read")
		H.now += 1000
		H.Report(1, [1, 1, 100, 50, true, true])
		AssertTrue(CapsWordEnabled, "unchecked, a touch keeps CapsWord")
		_CWT_Arm()
		AssertEqual("5+,4+,2+", _CWAOP_Join(H.registered), "touchpad, touch screen and pen are read while CapsWord is on")
		_CWAO_Reset()
		AssertEqual("5+,4+,2+,5-,4-,2-", _CWAOP_Join(H.registered), "and released with it")
	}
}
Test("capsword touch: the digitizers are read only while CapsWord is on (capsword-touch-idle)", _CWT_OnlyWhileOn)





; ==============================
; ==============================
; ======= 3/ One owner =========
; ==============================
; ==============================

; The gestures read the same touchpad: whichever stops first, the other goes on.
_CWT_SharedTouchpad() {
	_CWT_With(Body)
	Body(H) {
		Seen := []
		RawInputHub.Subscribe(CapsWordTouch.TOUCH_PAD, _CWT_Harness, (Payload) => Seen.Push(Payload.device), (Handle) => 0)
		try {
			_CWT_Arm()
			AssertEqual("5+,4+,2+", _CWAOP_Join(H.registered), "the touchpad is registered once for two readers")
			H.now += 1000
			H.Report(1, [1, 1, 100, 50, true, true])
			AssertFalse(CapsWordEnabled, "CapsWord hears the touch")
			H.Report(1)
			AssertEqual(2, Seen.Length, "the other reader hears every report, after CapsWord stopped too")
			AssertEqual("5+,4+,2+,4-,2-", _CWAOP_Join(H.registered), "the touchpad stays registered for it")
			H.Report(2, [1, 1, 100, 50, true, true])
			AssertEqual(2, Seen.Length, "a touch screen's report is not a touchpad's")
			AssertThrows(() => RawInputHub.Subscribe(CapsWordTouch.TOUCH_PAD, _CWT_Harness, (*) => 0, (*) => 0),
				"a reader subscribes once")
		} finally RawInputHub.Unsubscribe(CapsWordTouch.TOUCH_PAD, _CWT_Harness)
		AssertEqual("5-", H.registered[H.registered.Length], "the last reader releases it")
	}
}
Test("raw input hub: two readers share one touchpad registration (raw-input-hub)", _CWT_SharedTouchpad)

; A device Windows refuses leaves the other listeners of CapsWord in place.
_CWT_RefusedRegistration() {
	_CWT_With(Body)
	Body(H) {
		RawInputHub.RegisterFn := (*) => _CWT_Refuse()
		_CWT_Arm()
		AssertTrue(CapsWordEnabled && CapsWordAutoOff.Armed is Map, "CapsWord still starts")
		AssertTrue(CapsWordAutoOff.Subscriptions.Length >= 2, "with its key listeners")
	}
}
_CWT_Refuse() {
	throw OSError(5, -1, "RegisterRawInputDevices")
}
Test("raw input hub: a refused registration keeps the rest of CapsWord (raw-input-hub)", _CWT_RefusedRegistration)
