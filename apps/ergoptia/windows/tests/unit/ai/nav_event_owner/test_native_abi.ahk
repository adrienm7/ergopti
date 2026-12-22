; tests/unit/ai/nav_event_owner/test_native_abi.ahk

; ==============================================================================
; MODULE: LLM Navigation Owner — No-Hook Native ABI
; DESCRIPTION:
; Cohesive navigation-owner coverage included by test_llm_nav_event_owner.ahk.
; Uses the injected native port without installing a live keyboard hook.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 5/ No-hook native ABI =======
; =====================================
; =====================================

_LNEO_NativeEvent(Vk, Sc, Modifiers, Kind, Injected := 0,
		ExtraInfo := 0) {
	return Map(
		"vk", Vk, "sc", Sc, "modifiers", Modifiers,
		"kind", Kind, "injected", Injected, "extra_info", ExtraInfo)
}

_LNEO_AssertNativePassWithoutReceipt(Result, Context) {
	AssertTrue(Result is Map, Context . ": dispatch must return an ABI Map")
	AssertEqual(_LNEO_DISPOSITION_PASS, Result["disposition"],
		Context . ": rejected input must pass through")
	AssertEqual(0, Result["receipt_created"],
		Context . ": rejected input must not reserve a receipt")
}

_LNEO_RealNativeAbiRoundTripDoesNotStartHook() {
	global _LNEO_EVENT_UP
	State := _LNEO_NewNativeState()
	OwnerToken := 0xA707
	try {
		AssertTrue(_LLM_NavEventOwnerNativeStop(),
			"native ABI reset must be harmless before Start")
		Built := _LLM_Menu_BuildNavBindingPlan(
			Map("nav_modifiers", "ctrl", "val_modifiers", "alt"))
		AssertTrue(Built is Map,
			"the ABI test must use the real production plan builder")
		Plan := Built["plan"]
		AssertTrue(_LLM_Menu_AttachPlanPhysicalIdentities(Plan,
			_LNEO_ResolveUsPhysicalKey.Bind(State)),
			"the ABI test must attach deterministic US physical descriptors")
		AssertEqual(12, Plan.Length,
			"the native marshaling subject must contain every production route")

		Generation := _LLM_NavEventOwnerNativePreparePlan(Plan)
		AssertTrue(Generation is Integer && Generation > 0,
			"native plan marshaling must return a nonzero generation")
		AssertTrue(_LLM_NavEventOwnerNativeCommitPlan(Generation),
			"the exact marshaled generation must commit")
		Ticket := _LLM_NavEventOwnerNativeBeginSwap(0, OwnerToken, 7, 1)
		AssertTrue(Ticket is Integer && Ticket > 0,
			"the native owner ABI must stage a nonzero swap ticket")
		AssertTrue(_LLM_NavEventOwnerNativeCommitSwap(Ticket),
			"the staged owner must commit without starting the hook")
		AssertEqual(1, _LLM_NavEventOwnerNativeGetOwner(OwnerToken),
			"the native owner snapshot must initially expose index one")

		DigitDown := _LNEO_NativeEvent(0x37, 0x008, 0x02, 1)
		DigitDecision := _LLM_NavEventOwnerNativeTestDispatch(DigitDown)
		AssertEqual(_LNEO_DISPOSITION_SUPPRESS,
			DigitDecision["disposition"],
			"a physical Alt+7 down must be atomically suppressed")
		AssertEqual(1, DigitDecision["receipt_created"],
			"suppression must reserve its receipt before returning")
		DigitUp := _LNEO_NativeEvent(0x37, 0x008, 0x02, _LNEO_EVENT_UP)
		DigitUpDecision := _LLM_NavEventOwnerNativeTestDispatch(DigitUp)
		AssertEqual(_LNEO_DISPOSITION_SUPPRESS,
			DigitUpDecision["disposition"],
			"the matching key-up must balance a suppressed key-down")
		AssertEqual(0, DigitUpDecision["receipt_created"],
			"the balancing key-up must not create a second receipt")
		DigitReceipt := _LLM_NavEventOwnerNativePollReceipt()
		AssertEqual(DigitDecision["seq"], DigitReceipt["seq"],
			"Poll must return the exact reserved sequence")
		AssertEqual(OwnerToken, DigitReceipt["owner_token"],
			"the receipt must retain the exact native owner token")
		AssertEqual(7, DigitReceipt["target_idx"],
			"Alt+7 must marshal as one-based target seven")
		AssertEqual(7, _LLM_NavEventOwnerNativeGetOwner(OwnerToken),
			"native semantic state must advance before AHK completion")
		AssertTrue(_LLM_NavEventOwnerNativeCompleteReceipt(
			DigitReceipt["seq"], OwnerToken, 7),
			"completion must marshal sequence, token, and applied index")

		; The consuming AutoHotkey hotkey owns the cycle, and it may run before or
		; after this hook: the marshaled cycle routes are parked, so the native
		; owner passes every arrow untouched and a press never cycles twice
		; (llm-nav-cycle-windows).
		for Arrow in [[0x26, 0x148], [0x28, 0x150]] {
			for Modifiers in [0x01, 0x00] {
				_LNEO_AssertNativePassWithoutReceipt(
					_LLM_NavEventOwnerNativeTestDispatch(_LNEO_NativeEvent(
						Arrow[1], Arrow[2], Modifiers, 1)),
					"the native owner never cycles an arrow")
				_LNEO_AssertNativePassWithoutReceipt(
					_LLM_NavEventOwnerNativeTestDispatch(_LNEO_NativeEvent(
						Arrow[1], Arrow[2], Modifiers, _LNEO_EVENT_UP)),
					"arrow key-up after pass-through")
			}
		}
		AssertEqual(0, _LLM_NavEventOwnerNativePollReceipt(),
			"no arrow may queue a navigation receipt")
		AssertEqual(7, _LLM_NavEventOwnerNativeGetOwner(OwnerToken),
			"no arrow may move the native owner")

		SendLevelBase := 0xFFC3D44D
		LowDown := _LNEO_NativeEvent(0x31, 0x002, 0x02, 1, 1,
			SendLevelBase - 1)
		_LNEO_AssertNativePassWithoutReceipt(
			_LLM_NavEventOwnerNativeTestDispatch(LowDown),
			"SendLevel equal to InputLevel")
		_LNEO_AssertNativePassWithoutReceipt(
			_LLM_NavEventOwnerNativeTestDispatch(
				_LNEO_NativeEvent(0x31, 0x002, 0x02,
					_LNEO_EVENT_UP, 1, SendLevelBase - 1)),
			"keyup after fail-open SendLevel")
		AssertEqual(7, _LLM_NavEventOwnerNativeGetOwner(OwnerToken),
			"ineligible injection must leave native owner state unchanged")
		_LNEO_AssertNativePassWithoutReceipt(
			_LLM_NavEventOwnerNativeTestDispatch(
				_LNEO_NativeEvent(0x31, 0x002, 0x02, 1, 2)),
			"lower-integrity injected keydown")
		_LNEO_AssertNativePassWithoutReceipt(
			_LLM_NavEventOwnerNativeTestDispatch(
				_LNEO_NativeEvent(0x31, 0x002, 0x02,
					_LNEO_EVENT_UP, 2)),
			"lower-integrity injected keyup")
		AssertEqual(7, _LLM_NavEventOwnerNativeGetOwner(OwnerToken),
			"lower-integrity input must never navigate the native owner")

		HighDown := _LNEO_NativeEvent(0x31, 0x002, 0x02, 1, 1,
			SendLevelBase - 2)
		HighDecision := _LLM_NavEventOwnerNativeTestDispatch(HighDown)
		AssertEqual(_LNEO_DISPOSITION_SUPPRESS,
			HighDecision["disposition"],
			"SendLevel above InputLevel must be eligible")
		AssertEqual(1, HighDecision["receipt_created"],
			"eligible injected input must reserve a receipt")
		HighUp := _LNEO_NativeEvent(0x31, 0x002, 0x02,
			_LNEO_EVENT_UP, 1, SendLevelBase - 2)
		AssertEqual(_LNEO_DISPOSITION_SUPPRESS,
			_LLM_NavEventOwnerNativeTestDispatch(HighUp)["disposition"],
			"eligible injected key-up must balance suppression")
		HighReceipt := _LLM_NavEventOwnerNativePollReceipt()
		AssertEqual(1, HighReceipt["target_idx"],
			"eligible injected Alt+1 must navigate to one")
		AssertTrue(_LLM_NavEventOwnerNativeCompleteReceipt(
			HighReceipt["seq"], OwnerToken, 1))
		AssertEqual(0,
			_LLM_NavEventOwnerNativePendingForToken(OwnerToken),
			"all native receipts must be released after exact completion")
		AssertTrue(_LLM_NavEventOwnerNativeClaimOwner(OwnerToken, 1),
			"the real ABI must atomically claim exact owner index one")
		AssertEqual(0, _LLM_NavEventOwnerNativeGetOwner(OwnerToken),
			"successful native acceptance must clear the active owner")
		_LNEO_AssertNativePassWithoutReceipt(
			_LLM_NavEventOwnerNativeTestDispatch(DigitDown),
			"navigation after native acceptance claim")
		AssertEqual(0, _LLM_NavEventOwnerNativePollReceipt(),
			"duplicate polling after completion must be idempotently empty")
	} finally {
		try _LLM_NavEventOwnerNativeStop()
		finally _LLM_NavEventOwnerNativeUnload()
	}
}

Test("LLM nav event owner: real ABI round-trip never calls native Start",
	_LNEO_RealNativeAbiRoundTripDoesNotStartHook)

; The reassertion counters cross the ABI as one 48-byte struct; a field read at
; the wrong offset would report a healthy owner while it is not (todo49-hook-order).
_LNEO_HookOrderStatsCrossTheAbiExactly() {
	Counts := LLM_NavEventOwner_HookOrderStats()
	for Name in ["timer_high_resolution", "keys_seen", "injected_armed",
			"reinstalls", "reinstall_failures", "last_failure_error"]
		AssertTrue(Counts.Has(Name) && Counts[Name] is Integer,
			"hook-order stats must expose an integer " . Name)
	AssertEqual(0, Counts["reinstall_failures"],
		"a clean session must report no failed reinstall")
	AssertTrue(Counts["timer_high_resolution"] == 0 || Counts["timer_high_resolution"] == 1,
		"the timer kind is a flag")
	; A caller with another struct size is refused and nothing is written.
	Wrong := Buffer(48, 0xA5)
	NumPut("UInt", 40, Wrong, 0)
	Status := DllCall(_LLM_NavEventOwnerNativeExport("ErgoptiNav_GetHookOrderStats"),
		"Ptr", Wrong, "Int")
	AssertEqual(1, Status, "a mismatched struct size must be refused as invalid")
	AssertEqual(0xA5A5A5A5, NumGet(Wrong, 8, "UInt"),
		"a refused call must not write the counters")
}

Test("LLM nav event owner: hook-order stats cross the ABI exactly (todo49-hook-order)",
	_LNEO_HookOrderStatsCrossTheAbiExactly)

; The press ledger crosses the ABI as one 24-byte struct, and the driver reads it
; from #HotIf criteria (todo91-ledger-abi). No owner runs here: it holds nothing.
_LNEO_KeyPressCrossesTheAbiExactly() {
	for _, Sc in [0x138, 0x02A, 0x01D] {
		Press := LLM_NavEventOwner_KeyPress(Sc)
		AssertEqual(0, Press.flags, "a stopped owner holds no key")
		AssertEqual(0, Press.sequence, "a stopped owner numbers no press")
	}
	Wrong := Buffer(24, 0xA5)
	NumPut("UInt", 16, Wrong, 0)
	Status := DllCall(_LLM_NavEventOwnerNativeExport("ErgoptiNav_QueryKeyPress"),
		"UShort", 0x138, "Ptr", Wrong, "Int")
	AssertEqual(1, Status, "a mismatched struct size must be refused as invalid")
	AssertEqual(0xA5A5A5A5, NumGet(Wrong, 4, "UInt"), "a refused call must not write the key")
	NumPut("UInt", 24, Wrong, 0)
	Status := DllCall(_LLM_NavEventOwnerNativeExport("ErgoptiNav_QueryKeyPress"),
		"UShort", 0x200, "Ptr", Wrong, "Int")
	AssertEqual(1, Status, "a scan code beyond the extended range must be refused")
	Health := LLM_NavEventOwner_KeyLedgerHealth()
	AssertEqual(0, Health["desktop_watch"], "a stopped owner watches no desktop")
	AssertTrue(Health["resets"] >= 0, "the reset count crosses the ABI")
}

Test("LLM nav event owner: the press ledger crosses the ABI exactly (todo91-ledger-abi)",
	_LNEO_KeyPressCrossesTheAbiExactly)

; The session record is written once the owner stopped and unhooked its watch: it
; must not read that as a watch that failed to arm, a warning on every healthy exit.
_LNEO_StoppedOwnerDoesNotBlameTheDesktopWatch() {
	Logged := []
	LoggerSetTestSink((Line) => Logged.Push(Line))
	try _LLM_NavEventOwnerLogHookOrder()
	finally LoggerClearTestSink()
	for Line in Logged
		AssertFalse(InStr(Line, "desktop_watch=0"), "a stopped owner warns of no desktop watch: " . Line)
	Logged := []
	LoggerSetTestSink((Line) => Logged.Push(Line))
	try _LLM_NavEventOwnerLogDesktopWatch()
	finally LoggerClearTestSink()
	Joined := ""
	for Line in Logged
		Joined .= Line . "`n"
	AssertContains(Joined, "desktop_watch=0", "a running owner without its watch does warn")
}

Test("LLM nav event owner: a stopped owner reports no missing desktop watch (ledger-desktop-watch)",
	_LNEO_StoppedOwnerDoesNotBlameTheDesktopWatch)

; Empty val_modifiers is the shared default: a bare digit N while a prediction
; owner is committed must be suppressed (never typed) and target slot N, while
; a modified digit or a digit beyond the shown slots stays application input.
_LNEO_RealNativeAbiBareDigitValidation() {
	global _LNEO_EVENT_UP
	State := _LNEO_NewNativeState()
	OwnerToken := 0xB0D1
	try {
		AssertTrue(_LLM_NavEventOwnerNativeStop(),
			"native ABI reset must be harmless before Start")
		Built := _LLM_Menu_BuildNavBindingPlan(
			Map("nav_modifiers", "", "val_modifiers", ""))
		AssertTrue(Built is Map,
			"empty validation modifiers must build a navigation plan")
		AssertEqual("", Built["val_prefix"],
			"empty validation modifiers must bind bare digits")
		Plan := Built["plan"]
		AssertEqual("2", Plan[4]["spec"],
			"the second jump route must be the bare digit 2")
		AssertEqual(2, Plan[4]["jump_idx"])
		AssertEqual("0", Plan[12]["spec"],
			"digit 0 must select the tenth slot")
		AssertTrue(_LLM_Menu_AttachPlanPhysicalIdentities(Plan,
			_LNEO_ResolveUsPhysicalKey.Bind(State)),
			"the ABI test must attach deterministic US physical descriptors")

		Generation := _LLM_NavEventOwnerNativePreparePlan(Plan)
		AssertTrue(Generation is Integer && Generation > 0,
			"the native owner must accept a bare-digit plan")
		AssertTrue(_LLM_NavEventOwnerNativeCommitPlan(Generation))
		Ticket := _LLM_NavEventOwnerNativeBeginSwap(0, OwnerToken, 3, 1)
		AssertTrue(Ticket is Integer && Ticket > 0)
		AssertTrue(_LLM_NavEventOwnerNativeCommitSwap(Ticket))

		_LNEO_AssertNativePassWithoutReceipt(
			_LLM_NavEventOwnerNativeTestDispatch(
				_LNEO_NativeEvent(0x32, 0x003, 0x02, 1)),
			"Alt+2 is not the bare-digit validation chord")
		_LNEO_AssertNativePassWithoutReceipt(
			_LLM_NavEventOwnerNativeTestDispatch(
				_LNEO_NativeEvent(0x32, 0x003, 0x02, _LNEO_EVENT_UP)),
			"Alt+2 key-up after pass-through")
		_LNEO_AssertNativePassWithoutReceipt(
			_LLM_NavEventOwnerNativeTestDispatch(
				_LNEO_NativeEvent(0x35, 0x006, 0x00, 1)),
			"digit 5 beyond three shown slots")
		_LNEO_AssertNativePassWithoutReceipt(
			_LLM_NavEventOwnerNativeTestDispatch(
				_LNEO_NativeEvent(0x35, 0x006, 0x00, _LNEO_EVENT_UP)),
			"digit 5 key-up after pass-through")

		DigitDecision := _LLM_NavEventOwnerNativeTestDispatch(
			_LNEO_NativeEvent(0x32, 0x003, 0x00, 1))
		AssertEqual(_LNEO_DISPOSITION_SUPPRESS,
			DigitDecision["disposition"],
			"a bare 2 must never reach the application while predictions show")
		AssertEqual(1, DigitDecision["receipt_created"])
		AssertEqual(_LNEO_DISPOSITION_SUPPRESS,
			_LLM_NavEventOwnerNativeTestDispatch(
				_LNEO_NativeEvent(0x32, 0x003, 0x00, _LNEO_EVENT_UP))["disposition"],
			"the bare digit key-up must balance its suppressed key-down")
		DigitReceipt := _LLM_NavEventOwnerNativePollReceipt()
		AssertEqual(DigitDecision["seq"], DigitReceipt["seq"])
		AssertEqual(2, DigitReceipt["target_idx"],
			"a bare 2 must target prediction two")
		AssertTrue(_LLM_NavEventOwnerNativeCompleteReceipt(
			DigitReceipt["seq"], OwnerToken, 2))
	} finally {
		try _LLM_NavEventOwnerNativeStop()
		finally _LLM_NavEventOwnerNativeUnload()
	}
}

Test("LLM nav event owner: bare-digit validation suppresses and targets slot N",
	_LNEO_RealNativeAbiBareDigitValidation)





; ================================================
; ================================================
; ======= 6/ Export lookup of typing paths =======
; ================================================
; ================================================

; The median time of Lookup over Count calls, in microseconds.
_LNEO_LookupMedianUs(Lookup, Count := 41) {
	Times := ""
	loop Count {
		Started := PerfClockTicks()
		Lookup.Call()
		Times .= (PerfClockTicks() - Started) / PerfClockFrequency() * 1000000 . "`n"
	}
	return StrSplit(Sort(RTrim(Times, "`n"), "N"), "`n")[Ceil(Count / 2)] + 0
}

; Hiding a tooltip asks for two exports at every word boundary, and the loader
; re-proves its whole image each time: about 280 us a lookup on a PC.
Test("nav owner: a typing-path export is proved once and never outlives its image (nav-typing-export)", () => (
	_LNEO_TypingExportFollowsTheIssuedImage()
))
_LNEO_TypingExportFollowsTheIssuedImage() {
	global _LLM_NavEventOwnerModule, _LLM_NavEventOwnerExports
	Name := "ErgoptiNav_PollReceipt"
	Proved := _LLM_NavEventOwnerNativeExport(Name)
	AssertTrue(Proved is Integer && Proved > 0, "the loader must issue the real export")
	AssertEqual(Proved, _LLM_NavEventOwnerNativeTypingExport(Name), "the first lookup serves the loader's address")
	AssertEqual(Proved, _LLM_NavEventOwnerNativeTypingExport(Name), "a repeated lookup serves the same address")
	Module := _LLM_NavEventOwnerModule
	Exports := _LLM_NavEventOwnerExports
	Refused := Map("module", false, "table", false, "address", false)
	PreviousCritical := Critical("On")
	try {
		_LLM_NavEventOwnerModule := 0
		try _LLM_NavEventOwnerNativeTypingExport(Name)
		catch
			Refused["module"] := true
		_LLM_NavEventOwnerModule := Module
		_LLM_NavEventOwnerExports := Exports.Clone()
		try _LLM_NavEventOwnerNativeTypingExport(Name)
		catch
			Refused["table"] := true
		_LLM_NavEventOwnerExports := Exports
		AssertEqual(Proved, _LLM_NavEventOwnerNativeTypingExport(Name), "the issued image is served again")
		Exports[Name] := Proved + 1
		try _LLM_NavEventOwnerNativeTypingExport(Name)
		catch
			Refused["address"] := true
	} finally {
		_LLM_NavEventOwnerModule := Module
		_LLM_NavEventOwnerExports := Exports
		Exports[Name] := Proved
		Critical(PreviousCritical)
	}
	for Change, Seen in Refused
		AssertTrue(Seen, "a changed " . Change . " must go back to the loader, which refuses it")
	AssertEqual(Proved, _LLM_NavEventOwnerNativeTypingExport(Name), "the restored image is served again")
	Full := _LNEO_LookupMedianUs(() => _LLM_NavEventOwnerNativeExport(Name))
	Typing := _LNEO_LookupMedianUs(() => _LLM_NavEventOwnerNativeTypingExport(Name))
	; Both are measured here, so the ratio does not depend on the machine: the
	; proof is about fifty times the comparison.
	AssertTrue(Typing * 4 < Full,
		Format("a proved lookup must not enter the loader again ({1:.1f} us against {2:.1f} us)", Typing, Full))
}
