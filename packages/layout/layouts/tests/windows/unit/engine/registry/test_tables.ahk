; packages/layout/layouts/tests/windows/unit/engine/registry/test_tables.ahk

; ==============================================================================
; MODULE: Layout Tables Tests
; DESCRIPTION:
; Sanity tests for the data tables produced by layouts/engine/registry/altgr.ahk and
; layouts/engine/registry/shift_caps.ahk, then what a key does through the two
; dispatchers of those tables.
; ==============================================================================

; Build the tables once (idempotent — calling twice is fine), from the Ergopti
; layout tables the driver reads from the shipped .keylayout at boot.
_TestEnsureErgoptiLayout()
_BuildAltGrTables()
_BuildShiftCapsTables()




; ── Assertion helpers ──
_AssertSCsPresent(M, SCs) {
	for SC in SCs {
		AssertTrue(M.Has(SC), "missing SC: " . SC)
	}
}
_AssertEntriesHavePlainShifted(M) {
	for SC, Entry in M {
		AssertTrue(Entry.HasOwnProp("Plain"), SC . " missing Plain")
		AssertTrue(Entry.HasOwnProp("Shifted"), SC . " missing Shifted")
	}
}
_AssertEntriesAreCallable(M) {
	for SC, Entry in M {
		AssertTrue(IsObject(Entry.Plain), SC . " Plain not callable")
		AssertTrue(IsObject(Entry.Shifted), SC . " Shifted not callable")
	}
}
_AssertSimpleValuesCallable(M) {
	for SC, Cb in M {
		AssertTrue(IsObject(Cb), SC . " not callable")
	}
}
_AssertDisjoint(A, B) {
	for SC in A {
		AssertFalse(B.Has(SC), "SC " . SC . " present in both maps")
	}
}
_AssertNumpadValues(M) {
	for SC, V in M {
		AssertContains(V, "Numpad")
	}
}




; =================================
; AltGr table structural invariants
; =================================
TestLT_PlusOverridesSCs() {
	_AssertSCsPresent(ALTGR_PLUS_OVERRIDES, ["SC012", "SC013", "SC018"])
}
Test("ALTGR_PLUS_OVERRIDES: contains the three documented SCs", TestLT_PlusOverridesSCs)

TestLT_PlusOverridesShape() {
	_AssertEntriesHavePlainShifted(ALTGR_PLUS_OVERRIDES)
}
Test("ALTGR_PLUS_OVERRIDES: every entry has Plain and Shifted",
	TestLT_PlusOverridesShape)

TestLT_NumberRowSCs() {
	AssertEqual(13, ALTGR_NUMBER_ROW.Count)
	_AssertSCsPresent(ALTGR_NUMBER_ROW, ["SC029", "SC002", "SC003", "SC004",
		"SC005", "SC006", "SC007", "SC008", "SC009", "SC00A", "SC00B", "SC00C", "SC00D"])
}
Test("ALTGR_NUMBER_ROW: covers SC029 + SC002..SC00D (13 entries)",
	TestLT_NumberRowSCs)

TestLT_CtrlAltNumpadSCs() {
	AssertEqual(10, CTRL_ALT_NUMPAD.Count)
	_AssertSCsPresent(CTRL_ALT_NUMPAD, ["SC002", "SC003", "SC004", "SC005",
		"SC006", "SC007", "SC008", "SC009", "SC00A", "SC00B"])
	_AssertNumpadValues(CTRL_ALT_NUMPAD)
}
Test("CTRL_ALT_NUMPAD: covers ten digits SC002..SC00B with Numpad targets",
	TestLT_CtrlAltNumpadSCs)

TestLT_BaseRowsCovered() {
	AssertTrue(ALTGR_BASE_ROWS.Count >= 30)
	_AssertSCsPresent(ALTGR_BASE_ROWS, ["SC039", "SC010", "SC035"])
}
Test("ALTGR_BASE_ROWS: contains the Space + every alpha row SC",
	TestLT_BaseRowsCovered)

TestLT_BaseRowsCallable() {
	_AssertEntriesHavePlainShifted(ALTGR_BASE_ROWS)
	_AssertEntriesAreCallable(ALTGR_BASE_ROWS)
}
Test("ALTGR_BASE_ROWS: every entry has callable Plain and Shifted",
	TestLT_BaseRowsCallable)




; =====================================
; Shift / CapsLock table invariants
; =====================================
TestLT_ShiftedLetters() {
	AssertEqual(40, SHIFTED_LETTERS.Count)
	AssertEqual("È", SHIFTED_LETTERS["SC010"])
	AssertEqual("J", SHIFTED_LETTERS["SC02E"])
	AssertEqual("1", SHIFTED_LETTERS["SC002"])
}
Test("SHIFTED_LETTERS: covers digits and uppercase rows", TestLT_ShiftedLetters)

TestLT_ShiftSymbolsDisjoint() {
	_AssertDisjoint(SHIFT_SYMBOLS, SHIFTED_LETTERS)
}
Test("SHIFT_SYMBOLS: keys are disjoint from SHIFTED_LETTERS",
	TestLT_ShiftSymbolsDisjoint)

TestLT_CapsLockSymbolsDisjoint() {
	_AssertDisjoint(CAPSLOCK_SYMBOLS, SHIFTED_LETTERS)
}
Test("CAPSLOCK_SYMBOLS: keys are disjoint from SHIFTED_LETTERS",
	TestLT_CapsLockSymbolsDisjoint)

TestLT_ShiftSymbolsCallable() {
	_AssertSimpleValuesCallable(SHIFT_SYMBOLS)
}
Test("SHIFT_SYMBOLS: every entry is callable", TestLT_ShiftSymbolsCallable)

TestLT_CapsLockSymbolsCallable() {
	_AssertSimpleValuesCallable(CAPSLOCK_SYMBOLS)
}
Test("CAPSLOCK_SYMBOLS: every entry is callable", TestLT_CapsLockSymbolsCallable)





; =================================
; =================================
; ======= Table dispatchers =======
; =================================
; =================================

; The original AltGrShiftDispatch invoked ``Entry.Plain()`` directly, which
; AHK parsed as a method call and silently passed ``Entry`` as an implicit
; first argument. For BoundFuncs with all positional params bound (e.g.
; WrapTextIfSelected.Bind("X","X","X")) that overflowed and aborted the
; keystroke handler with "too many parameters passed to function"
; (commit 48369d96). The recorder below takes exactly three texts, so it
; refuses that extra argument too.
global _TLT_Seen := []
_TLT_Emit(Left, Text, Right) {
	global _TLT_Seen
	_TLT_Seen.Push(Text . (A_IsCritical ? " serialized" : " interruptible"))
}

_TLT_Joined() {
	global _TLT_Seen
	Out := ""
	for Text in _TLT_Seen
		Out .= (Out == "" ? "" : ", ") . Text
	return Out
}

; What one key of a table types, AltGr being physically down or not.
_TLT_Press(AltGrIsDown, SC) {
	global _TLT_Seen
	_TLT_Seen := []
	KS_IsDown.DefineProp("Call", { Call: (_, Key) => (Key == "SC138" && AltGrIsDown) ? 1 : 0 })
	AltGrLayerShiftHeld.DefineProp("Call", { Call: (*) => false })
	try AltGrShiftDispatch(SC, Map("SC010", { Plain: _TLT_Emit.Bind("", "a", ""), Shifted: _TLT_Emit.Bind("", "A", "") }), "hotkey")
	finally {
		KS_IsDown.DeleteProp("Call")
		AltGrLayerShiftHeld.DeleteProp("Call")
	}
	AssertFalse(A_IsCritical, "the caller's own state is given back")
	return _TLT_Joined()
}

TestLT_AltGrDispatch() {
	AssertEqual("a serialized", _TLT_Press(true, "SC010"), "a key of the table types its text in one step")
	AssertEqual("", _TLT_Press(true, "SC011"), "a key the table does not hold types nothing")
	AssertEqual("", _TLT_Press(false, "SC010"), "a prefix left latched without AltGr down types nothing")
}
Test("AltGrShiftDispatch: a key types its entry once, serialized, only with AltGr down (altgr-latch-dispatch-aborts)",
	TestLT_AltGrDispatch)

; Two keys typed fast must keep their order: a letter is always sent in one
; uninterruptible step, a symbol when its table asks for it.
TestLT_ShiftDispatch() {
	global SHIFTED_LETTERS, _TLT_Seen
	Saved := SHIFTED_LETTERS
	SHIFTED_LETTERS := Map("SC010", "Q")
	Symbols := Map("SC011", _TLT_Emit.Bind("", "&", ""))
	Held := false
	SendNewResult.DefineProp("Call", { Call: (_, Text, *) => _TLT_Emit("", Text, "") })
	GameKeys_TryHold.DefineProp("Call", { Call: (*) => Held })
	Press(SC, Serialize) {
		_TLT_Seen := []
		LayerDispatch(SC, Symbols, Serialize, "hotkey")
		AssertFalse(A_IsCritical, "the caller's own state is given back")
		return _TLT_Joined()
	}
	try {
		AssertEqual("Q serialized", Press("SC010", false))
		AssertEqual("& serialized", Press("SC011", true))
		AssertEqual("& interruptible", Press("SC011", false), "a symbol that opens a dead key waits for the next key")
		AssertEqual("", Press("SC012", true), "a key of no table types nothing")
		Held := true
		AssertEqual("", Press("SC010", false), "a letter a game holds down is not typed as well")
	} finally {
		SendNewResult.DeleteProp("Call"), GameKeys_TryHold.DeleteProp("Call")
		SHIFTED_LETTERS := Saved
	}
}
Test("LayerDispatch: each letter is sent in one uninterruptible step (emit-critical-uneven)",
	TestLT_ShiftDispatch)




; ==========================
; LayerDispatch behavior
; ==========================
TestLT_LayerDispatchLetter() {
	ResetStubRecorders()
	_LSCResetFrom([])
	; SendNewResult("È") -> SendEvent(...) -> UpdateLastSentCharacter("È")
	LayerDispatch("SC010", SHIFT_SYMBOLS)
	AssertEqual("È", _Stub_LastChars[_Stub_LastChars.Length])
}
Test("LayerDispatch: shift letter pushes the uppercase letter via SendNewResult",
	TestLT_LayerDispatchLetter)

TestLT_LayerDispatchSymbol() {
	ResetStubRecorders()
	_LSCResetFrom([])
	; SC029 in SHIFT_SYMBOLS calls ActivateHotstrings then SendNewResult(" €")
	LayerDispatch("SC029", SHIFT_SYMBOLS)
	AssertTrue(_Stub_LastChars.Length >= 1)
}
Test("LayerDispatch: shift symbol entry runs the configured override",
	TestLT_LayerDispatchSymbol)

TestLT_LayerDispatchUnknown() {
	ResetStubRecorders()
	LayerDispatch("SC999", SHIFT_SYMBOLS)
	AssertEqual(0, _Stub_LastChars.Length)
}
Test("LayerDispatch: unknown SC is silently ignored", TestLT_LayerDispatchUnknown)




; ==========================
; Shift-layer French typography — exact nbsp/nnbsp prefix per punctuation
; ==========================
; Regression guard for the Ergopti layout emulation (AHK only — macOS uses
; Karabiner): Shift+period must emit a full no-break space (NBSP, U+00A0)
; before ":" while Shift+comma emits a NARROW no-break space (NNBSP, U+202F)
; before ";". The two spaces are visually identical but distinct codepoints,
; and downstream hotstring case variants key off the exact prefix the layout
; emits — swapping NBSP and NNBSP silently broke matching.

; Returns the SendNewResult payload whose final character is TargetChar,
; skipping the " " / "{BackSpace}" pokes that ActivateHotstrings emits first.
_LT_RecordedSymbolFor(TargetChar) {
	global _Stub_RecordedSends
	for _, Rec in _Stub_RecordedSends {
		if (Rec.fn == "SendNewResult" && SubStr(Rec.args[1], -1) == TargetChar) {
			return Rec.args[1]
		}
	}
	return ""
}

; Hooks are installed globally by run_all.ahk, so these tests only reset the
; recorders and read back the captured SendNewResult payloads — they must NOT
; install/uninstall hooks themselves (that would tear down the shared hook for
; every later test in the process).
TestLT_ShiftPeriodEmitsNbspColon() {
	ResetHotstringRecorders()
	LayerDispatch("SC022", SHIFT_SYMBOLS)   ; Shift+period -> ":" on Ergopti
	Payload := _LT_RecordedSymbolFor(":")
	AssertEqual(Chr(0xA0) ":", Payload,
		"Shift+period emits NBSP (U+00A0) + colon per French typography")
	AssertEqual(Chr(0xA0), SubStr(Payload, 1, 1),
		"the colon prefix is a full no-break space, never the narrow NNBSP")
}
Test("SHIFT_SYMBOLS: Shift+period emits NBSP + colon (not NNBSP)",
	TestLT_ShiftPeriodEmitsNbspColon)

TestLT_ShiftCommaEmitsNnbspSemicolon() {
	ResetHotstringRecorders()
	LayerDispatch("SC02F", SHIFT_SYMBOLS)   ; Shift+comma -> semicolon on Ergopti
	Payload := _LT_RecordedSymbolFor(Chr(0x3B))
	AssertEqual(Chr(0x202F) Chr(0x3B), Payload,
		"Shift+comma emits NNBSP (U+202F) + semicolon per French typography")
	AssertEqual(Chr(0x202F), SubStr(Payload, 1, 1),
		"the semicolon prefix is the narrow no-break space, never the full NBSP")
}
Test("SHIFT_SYMBOLS: Shift+comma emits NNBSP + semicolon (not NBSP)",
	TestLT_ShiftCommaEmitsNnbspSemicolon)




; ==========================
; SHIFTED_LETTERS — spot-check key entries
; ==========================
TestLT_ShiftedLettersMiddleRow() {
	AssertEqual("A",  SHIFTED_LETTERS["SC01E"])
	AssertEqual("I",  SHIFTED_LETTERS["SC01F"])
	AssertEqual("E",  SHIFTED_LETTERS["SC020"])
	AssertEqual("U",  SHIFTED_LETTERS["SC021"])
	AssertEqual("V",  SHIFTED_LETTERS["SC023"])
	AssertEqual("S",  SHIFTED_LETTERS["SC024"])
	AssertEqual("N",  SHIFTED_LETTERS["SC025"])
	AssertEqual("T",  SHIFTED_LETTERS["SC026"])
	AssertEqual("R",  SHIFTED_LETTERS["SC027"])
	AssertEqual("Q",  SHIFTED_LETTERS["SC028"])
}
Test("SHIFTED_LETTERS: middle row letters are correct", TestLT_ShiftedLettersMiddleRow)

TestLT_ShiftedLettersBottomRow() {
	AssertEqual("Ê",  SHIFTED_LETTERS["SC056"])
	AssertEqual("É",  SHIFTED_LETTERS["SC02C"])
	AssertEqual("À",  SHIFTED_LETTERS["SC02D"])
	AssertEqual("J",  SHIFTED_LETTERS["SC02E"])
	AssertEqual("K",  SHIFTED_LETTERS["SC030"])
	AssertEqual("M",  SHIFTED_LETTERS["SC031"])
	AssertEqual("D",  SHIFTED_LETTERS["SC032"])
	AssertEqual("L",  SHIFTED_LETTERS["SC033"])
	AssertEqual("P",  SHIFTED_LETTERS["SC034"])
}
Test("SHIFTED_LETTERS: bottom row letters are correct", TestLT_ShiftedLettersBottomRow)

TestLT_ShiftedLettersTopRow() {
	AssertEqual("È",  SHIFTED_LETTERS["SC010"])
	AssertEqual("Y",  SHIFTED_LETTERS["SC011"])
	AssertEqual("O",  SHIFTED_LETTERS["SC012"])
	AssertEqual("W",  SHIFTED_LETTERS["SC013"])
	AssertEqual("B",  SHIFTED_LETTERS["SC014"])
	AssertEqual("F",  SHIFTED_LETTERS["SC015"])
	AssertEqual("G",  SHIFTED_LETTERS["SC016"])
	AssertEqual("H",  SHIFTED_LETTERS["SC017"])
	AssertEqual("C",  SHIFTED_LETTERS["SC018"])
	AssertEqual("X",  SHIFTED_LETTERS["SC019"])
	AssertEqual("Z",  SHIFTED_LETTERS["SC01A"])
}
Test("SHIFTED_LETTERS: top row letters are correct", TestLT_ShiftedLettersTopRow)

TestLT_ShiftedLettersDigits() {
	AssertEqual("1", SHIFTED_LETTERS["SC002"])
	AssertEqual("2", SHIFTED_LETTERS["SC003"])
	AssertEqual("9", SHIFTED_LETTERS["SC00A"])
	AssertEqual("0", SHIFTED_LETTERS["SC00B"])
}
Test("SHIFTED_LETTERS: digit entries contain the correct digits",
	TestLT_ShiftedLettersDigits)




; ==========================
; AltGr number row — value spot-checks
; ==========================
TestLT_AltGrEuroKey() {
	; SC029 (tilde key) → € plain, DeadKey(Currency) shifted
	AssertTrue(ALTGR_NUMBER_ROW.Has("SC029"))
	Entry := ALTGR_NUMBER_ROW["SC029"]
	AssertTrue(IsObject(Entry.Plain))
	AssertTrue(IsObject(Entry.Shifted))
}
Test("ALTGR_NUMBER_ROW: SC029 (euro/currency) entry is present and callable",
	TestLT_AltGrEuroKey)

TestLT_DeadKeyOutputs() {
	Umlaut := Map(" ", "¨", "a", "ä")
	Joined(Texts) {
		Out := ""
		for Text in Texts
			Out .= "[" . Text . "]"
		return Out
	}
	AssertEqual("[ä]", Joined(DeadKeyOutputs(Umlaut, "a")), "a key it combines with")
	AssertEqual("[¨][q]", Joined(DeadKeyOutputs(Umlaut, "q")), "another key keeps the dead key's own character, first")
	AssertEqual("[¨]", Joined(DeadKeyOutputs(Umlaut, " ")), "Space types it alone")
	AssertEqual("[q]", Joined(DeadKeyOutputs(Map("a", "ä"), "q")), "a dead key without a character of its own")
}
Test("dead key: a key it does not combine with is typed after its own character (deadkey-unmapped-absorbs-base-char)",
	TestLT_DeadKeyOutputs)

TestLT_AltGrSuperscriptRow() {
	for SC in ["SC002", "SC003", "SC004", "SC005", "SC006",
	              "SC007", "SC008", "SC009", "SC00A", "SC00B"] {
		AssertTrue(ALTGR_NUMBER_ROW.Has(SC), "missing SC: " . SC)
		Entry := ALTGR_NUMBER_ROW[SC]
		AssertTrue(IsObject(Entry.Plain),   SC . " Plain not callable")
		AssertTrue(IsObject(Entry.Shifted), SC . " Shifted not callable")
	}
}
Test("ALTGR_NUMBER_ROW: SC002..SC00B all have callable Plain and Shifted",
	TestLT_AltGrSuperscriptRow)

TestLT_AltGrDegreeKey() {
	AssertTrue(ALTGR_NUMBER_ROW.Has("SC00D"))
}
Test("ALTGR_NUMBER_ROW: SC00D (degree sign) is present", TestLT_AltGrDegreeKey)




; ==========================
; CtrlAltDispatch — no crash per entry
; ==========================
TestLT_CtrlAltDispatchAllEntries() {
	ResetHotstringRecorders()
	for Combo in CTRL_ALT_NUMPAD {
		try {
			CtrlAltDispatch(Combo, "fake-hotkey-name")
		} catch as e {
			throw Error("CtrlAltDispatch crashed on " . Combo . ": " . e.Message)
		}
	}
}
Test("CtrlAltDispatch: no entry crashes when dispatched", TestLT_CtrlAltDispatchAllEntries)




; ==========================
; AltGr dispatch — Shift variant of each entry
; ==========================
TestLT_AltGrDispatchShiftedBaseRows() {
	; Temporarily swap GetKeyState-like logic by calling AltGrShiftDispatch with
	; shift=true. We just verify no crash — the stub absorbs all sends.
	ResetStubRecorders()
	for SC, Entry in ALTGR_BASE_ROWS {
		try {
			; AltGrShiftDispatch picks the entry through AltGrLayerShiftHeld
			; (test_altgr_layer_shift_from_hold.ahk covers that choice).
			; We explicitly exercise Shifted by calling the callable directly.
			Cb := Entry.Shifted
			Cb()
		} catch as e {
			throw Error("Entry.Shifted() crashed on " . SC . ": " . e.Message)
		}
	}
}
Test("ALTGR_BASE_ROWS: every Shifted callable runs without crashing",
	TestLT_AltGrDispatchShiftedBaseRows)

TestLT_AltGrDispatchPlainBaseRows() {
	ResetStubRecorders()
	for SC, Entry in ALTGR_BASE_ROWS {
		try {
			Cb := Entry.Plain
			Cb()
		} catch as e {
			throw Error("Entry.Plain() crashed on " . SC . ": " . e.Message)
		}
	}
}
Test("ALTGR_BASE_ROWS: every Plain callable runs without crashing",
	TestLT_AltGrDispatchPlainBaseRows)

TestLT_AltGrNumberRowPlainNocrash() {
	ResetStubRecorders()
	for SC, Entry in ALTGR_NUMBER_ROW {
		try {
			Cb := Entry.Plain
			Cb()
		} catch as e {
			throw Error("ALTGR_NUMBER_ROW Plain crashed on " . SC . ": " . e.Message)
		}
	}
}
Test("ALTGR_NUMBER_ROW: every Plain callable runs without crashing",
	TestLT_AltGrNumberRowPlainNocrash)

TestLT_AltGrNumberRowShiftedNocrash() {
	ResetStubRecorders()
	for SC, Entry in ALTGR_NUMBER_ROW {
		try {
			Cb := Entry.Shifted
			Cb()
		} catch as e {
			throw Error("ALTGR_NUMBER_ROW Shifted crashed on " . SC . ": " . e.Message)
		}
	}
}
Test("ALTGR_NUMBER_ROW: every Shifted callable runs without crashing",
	TestLT_AltGrNumberRowShiftedNocrash)




; ==========================
; SHIFT_SYMBOLS and CAPSLOCK_SYMBOLS — each callable runs
; ==========================
TestLT_ShiftSymbolsAllRun() {
	ResetStubRecorders()
	for SC, Cb in SHIFT_SYMBOLS {
		try {
			F := Cb
			F()
		} catch as e {
			throw Error("SHIFT_SYMBOLS crashed on " . SC . ": " . e.Message)
		}
	}
}
Test("SHIFT_SYMBOLS: every entry runs without crashing", TestLT_ShiftSymbolsAllRun)

TestLT_CapsLockSymbolsAllRun() {
	ResetStubRecorders()
	for SC, Cb in CAPSLOCK_SYMBOLS {
		try {
			F := Cb
			F()
		} catch as e {
			throw Error("CAPSLOCK_SYMBOLS crashed on " . SC . ": " . e.Message)
		}
	}
}
Test("CAPSLOCK_SYMBOLS: every entry runs without crashing", TestLT_CapsLockSymbolsAllRun)





; ==========================================================================
; ==========================================================================
; ======= Regression: AltGr number-row must not require ergopti_base =======
; ==========================================================================
; ==========================================================================

; Source-scan the registration block in layout_altgr.ahk to ensure the HotIf
; condition for ALTGR_NUMBER_ROW does not require ergopti_base. When that
; requirement existed, AltGr+digit (superscripts, subscripts, euro) were silently
; disabled for users who had Ergopti AltGr on but Ergopti base emulation off.
; Native delegate calls count only inside the actual declared registrar, whose
; defaults remain the native Hotkey/HotIf and whose ports are never rebound.
; @param Source {String} Optional immutable source image for causal refusal tests.
; @return {String} Nonempty actual registration body with declared native ports.
_LT_NativeAltGrRegistrationBody(Source := unset) {
	Body := IsSet(Source) ? _DriverFunctionBodyCache((*) => Source).Get("RegisterAltGrLayer") : _DriverFuncBody("RegisterAltGrLayer")
	Assert(Body != "", "the actual AltGr registration producer must remain present")
	Signature := "^RegisterAltGrLayer\(HotkeyFn := Hotkey, HotIfFn := HotIf, DispatchFn := AltGrShiftDispatch, RealAltGrFn := IsRealAltGrPress\)\s*\{"
	Assert(RegExMatch(Body, Signature, &Declared), "only the declared native registration and physical-state defaults authorize delegate scans")
	Code := _DriverMaskNonCode(&Body)
	; Exclude only the already-admitted default declaration; every executable
	; body position must preserve the exact native port, including nested writes.
	BodyCode := SubStr(Code, Declared.Len + 1)
	for Port in ["HotkeyFn", "HotIfFn", "DispatchFn", "RealAltGrFn"] {
		; A closed native-port vocabulary rejects every other executable use,
		; including foreach/catch bindings, aliases and property mutation.
		At := 1
		NativePortUses := 0
		Method := Port == "DispatchFn" ? "Bind" : "Call"
		while (At := RegExMatch(BodyCode, "i)\b" . Port . "\b", &Use, At)) {
			Absolute := Declared.Len + Use.Pos
			GuardStart := Absolute - StrLen("HasMethod(")
			GuardText := 'HasMethod(' . Port . ', "Call")'
			NativeGuard := GuardStart > 1 && SubStr(Code, GuardStart - 1, 1) == "!"
				&& SubStr(Body, GuardStart, StrLen(GuardText)) == GuardText
				&& InStr(SubStr(Code, GuardStart), "HasMethod(") == 1
			Before := RTrim(SubStr(BodyCode, 1, Use.Pos - 1), " `t`r`n")
			Previous := Before == "" ? "" : SubStr(Before, StrLen(Before), 1)
			NativeCall := Previous != "." && Previous != "&"
				&& RegExMatch(SubStr(BodyCode, Use.Pos), "^" . Port . "\." . Method . "\(")
			if NativeCall
				NativePortUses += 1
			Assert(NativeGuard || NativeCall, "only actual native guard arguments and invoked methods may use a declared port: " . Port)
			At := Use.Pos + Use.Len
		}
		Assert(NativePortUses >= 2, "each native port must retain multiple executable native invocations: " . Port)
		Guard := InStr(Body, 'HasMethod(' . Port . ', "Call")')
		Assert(Guard > 0 && InStr(SubStr(Code, Guard), "HasMethod(") == 1,
			"each native-default delegate retains its actual callable guard: " . Port)
	}
	for Table in ["ALTGR_PLUS_OVERRIDES", "ALTGR_NUMBER_ROW", "ALTGR_BASE_ROWS"] {
		Pattern := 's)for SC in ' . Table . '\s*\{\s*HotkeyFn\.Call\("SC138 & " \. SC, DispatchFn\.Bind\(SC, ' . Table . '\), "I2"\)'
		Assert(RegExMatch(Body, Pattern, &Registration) && _LT_NativeDelegateIsCode(Body, Registration, "for SC in " . Table),
			"every original AltGr table retains its own executable native-default registration: " . Table)
	}
	Pattern := 's)for SC, Combo in CTRL_ALT_NUMPAD\s*\{\s*HotkeyFn\.Call\("\^!" \. SC, CtrlAltDispatch\.Bind\(Combo\), "I2"\)'
	Assert(RegExMatch(Body, Pattern, &Registration) && _LT_NativeDelegateIsCode(Body, Registration, "for SC, Combo in CTRL_ALT_NUMPAD"),
		"the original Ctrl+Alt table retains its executable native-default registration")
	return Body
}

; Match positions share the framework's UTF-16-preserving code mask. A comment
; or quoted fake call can never count as an executable delegate registration.
; @param Body {String} Actual function source.
; @param Match {RegExMatchInfo} Exact source match.
; @param Prefix {String} The one admitted native delegate's call prefix.
; @return {Boolean}
_LT_NativeDelegateIsCode(Body, Match, Prefix) {
	Code := _DriverMaskNonCode(&Body)
	return InStr(LTrim(SubStr(Code, Match.Pos, Match.Len), " `t"), Prefix) == 1
}

_LT_NativeAltGrSourceAdmissionRefusals() {
	Source := _DriverFuncBody("RegisterAltGrLayer")
	AssertContains(_LT_NativeAltGrRegistrationBody(Source), 'HotkeyFn.Call("SC138 & " . SC,')
	for Mutant in [StrReplace(Source, "RegisterAltGrLayer(", "RetiredAltGrLayer("),
		StrReplace(Source, "HotkeyFn := Hotkey", "HotkeyFn := FakeHotkey"),
		StrReplace(Source, "HotIfFn := HotIf", "HotIfFn := FakeHotIf"),
		StrReplace(Source, "DispatchFn := AltGrShiftDispatch", "DispatchFn := FakeDispatch"),
		StrReplace(Source, "RealAltGrFn := IsRealAltGrPress", "RealAltGrFn := FakePhysicalState"),
		StrReplace(Source, "    _BuildAltGrTables()", "    HotkeyFn := FakeHotkey`n    _BuildAltGrTables()"),
		StrReplace(Source, '!HasMethod(HotkeyFn, "Call") || ', ""),
		StrReplace(Source, 'HotkeyFn.Call("SC138 & " . SC, DispatchFn.Bind(SC, ALTGR_NUMBER_ROW), "I2")', ""),
		StrReplace(Source, 'HotkeyFn.Call("^!" . SC, CtrlAltDispatch.Bind(Combo), "I2")', "")] {
		AssertThrows(_LT_NativeAltGrRegistrationBody.Bind(Mutant), "a missing, forged or rebound producer cannot supply registration evidence")
	}
	for SparsePhysical in [StrReplace(Source, 'Features["layout"]["ergopti_alt_gr"] and RealAltGrFn.Call()', 'Features["layout"]["ergopti_alt_gr"] and true'),
		StrReplace(Source, "RealAltGrFn.Call()", "true")] {
		AssertThrows(_LT_NativeAltGrRegistrationBody.Bind(SparsePhysical), "one or zero physical-state invocations cannot supply native registration evidence")
	}
	for Port in ["HotkeyFn", "HotIfFn", "DispatchFn", "RealAltGrFn"] {
		for Write in ["Ignored := (" . Port . " := ((Args*) => 0))",
			"Ignored := (" . StrLower(Port) . " := ((Args*) => 0))",
			"for " . Port . " in [((Args*) => 0)] { }",
			"try {`n        Fail()`n    } catch as " . Port . " {`n    }",
			"Alias := " . Port, Port . '.DefineProp("Call", {Call: ((Args*) => 0)})',
			"OtherHasMethod(" . Port . ', "Call")', "Object.HasMethod(" . Port . ', "Call")',
			Port . ' .= "fake"', "MutatePort(&" . Port . ")", "++" . Port] {
			Mutant := StrReplace(Source, "    _BuildAltGrTables()", "    " . Write . "`n    _BuildAltGrTables()")
			AssertThrows(_LT_NativeAltGrRegistrationBody.Bind(Mutant), "unknown uses or bindings cannot replace or mutate a native port")
		}
	}
}
Test("AltGr source admission: only declared unrebound native ports provide registration evidence (altgr-native-source-admission)",
	_LT_NativeAltGrSourceAdmissionRefusals)

TestLT_AltGrNumberRowRegistrationNoErgoptiBase() {
	; The framework resolves the actual producer by symbol, preserving move safety.
	; Delegates count only after their unchanged native defaults are observed.
	Content := _LT_NativeAltGrRegistrationBody()
	; Locate the HotIf line that gates ALTGR_NUMBER_ROW registration.
	; That line should contain "ergopti_alt_gr" but must NOT contain "ergopti_base".
	; NOT "HotIf\([^)]*…": the real registration is
	;   HotIfFn.Call((*) => Features["layout"]["ergopti_alt_gr"] and RealAltGrFn.Call())
	; and [^)] stops dead at the ")" in "(*)", so that pattern matched NOTHING and
	; this guard scanned an empty result set while reporting a pass. Anchor on the
	; whole line instead — the condition is written on one line.
	Pattern := "m)^[ `t]*HotIfFn\.Call\(.*ergopti_alt_gr.*$"
	Pos := 1
	Seen := 0
	while (Pos := RegExMatch(Content, Pattern, &M, Pos)) {
		Assert(_LT_NativeDelegateIsCode(Content, M, "HotIfFn.Call("), "the AltGr criterion must be executable native-default code")
		Seen += 1
		if InStr(M[], "ergopti_base") {
			AssertFalse(true,
				"ALTGR_NUMBER_ROW HotIf condition must not require ergopti_base"
				. " (superscripts/subscripts are layout-independent). Found: " . M[])
			return
		}
		Pos += StrLen(M[])
	}
	; The loop finding nothing looks identical to the loop finding only good
	; conditions, and AssertTrue(true) could not tell them apart: a renamed HotIf
	; token would have reported this regression as fixed. The count is the
	; difference.
	Assert(Seen > 0,
		"no AltGr HotIf registration was found at all — the ergopti_alt_gr token was renamed "
		. "or the registration moved, so this guard was scanning nothing")
}
Test("ALTGR_NUMBER_ROW registration: HotIf does not require ergopti_base",
	TestLT_AltGrNumberRowRegistrationNoErgoptiBase)

; layout.ahk installs hotkeys and cannot join the headless include graph.
; Execute its unchanged definitions in an owned native child, with passive
; selection/send ports and the real ring writer, to observe the emitted suffix.
_WHR_Literal(Text) {
	return Chr(34) . StrReplace(StrReplace(Text, Chr(96), Chr(96) . Chr(96)),
		Chr(34), Chr(96) . Chr(34)) . Chr(34)
}

_WHR_Script() {
	; The admitted async-selection branch needs TapHoldNewOwner, absent here, so
	; its helpers stay unreferenced at run time; unset load warnings are off.
	Code := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#Warn VarUnset, Off`n"
	Code .= '#Include ' . _DriverDir . '\core\text\engine\utils.ahk' . "`n"
	for Name in ["WrapTextIfSelected", "UpdateLastSentCharacter", "_LSCPush", "_LSCResetFrom", "GetLastSentCharacterAt"] {
		Definition := _DriverFuncBody(Name)
		Assert(Definition != "", "the native wrap fixture needs the real production definition: " . Name)
		Code .= Definition . "`n"
	}
	Code .= 'global Features := Map("shortcuts", Map("wrap_text_if_selected", true))' . "`n"
	Code .= 'global _LSC_CAP := 16, _LSC_RING := [], _LSC_CURSOR := 0, _LSC_LEN := 0' . "`n"
	Code .= 'global _WH_Output := "", _WH_Stamped := "", _WH_SendOk := true' . "`n"
	Code .= 'WrapSymbols_IsEnabled(*) => true`nGetUIASelection() => "selected"`n'
	; No saved custom pair: the rows below are the layout descriptor delimiters.
	Code .= 'WrapSymbols_CustomPairFor(*) => ""`nglobal _UIA_SelectionCache := 0`n'
	Code .= 'AppState_TouchLastSentKey(Text) {`nglobal _WH_Stamped`n_WH_Stamped := Text`n}' . "`n"
	; This existing logical suffix/ring fixture models one stable input target.
	; Real target changes are qualified by the separate native renderer probes.
	Code .= '_SendInstantCaptureTarget() => Map("hwnd", 1, "control", 2, "pid", 3)' . "`n"
	Code .= '_SendInstantTargetCurrent(Target) => Target is Map && Target["hwnd"] == 1 && Target["control"] == 2 && Target["pid"] == 3' . "`n"
	Code .= 'SendInstant(Text, Prefix := "", ExpectedTarget := unset) {`nglobal _WH_Output, _WH_SendOk`nif !_WH_SendOk`nreturn false`n_WH_Output := Text`nreturn true`n}' . "`n"
	Code .= 'SendNewResult(Text) {`nglobal _WH_Output`n_WH_Output := Text`nUpdateLastSentCharacter(Text)`n}' . "`n"
	Rows := [["(", "(", ")", ")", true], [")", "(", ")", ")", true],
		["[", "[", "]", "]", true], ["*", "*", "*", "*", true],
		[Chr(0xAB) . Chr(0xA0), Chr(0xAB) . Chr(0xA0), Chr(0xA0) . Chr(0xBB), Chr(0xBB), true],
		["[", "[", "]" . Chr(0x1F642), Chr(0x1F642), true], ["(", "(", ")", "(", false]]
	for Row in Rows {
		ExpectedText := Row[5] ? Row[2] . "selected" . Row[3] : Row[1]
		Code .= '_LSCResetFrom([])`n_WH_Output := ""`n_WH_Stamped := ""`n_WH_SendOk := ' . (Row[5] ? "true" : "false") . "`n"
		Code .= "WrapTextIfSelected(" . _WHR_Literal(Row[1]) . ", " . _WHR_Literal(Row[2]) . ", " . _WHR_Literal(Row[3]) . ")`n"
		Code .= "if _WH_Output !== " . _WHR_Literal(ExpectedText) . '`nthrow Error("wrap output mismatch at case ' . A_Index . '")`n'
		Code .= "if GetLastSentCharacterAt(-1) !== " . _WHR_Literal(Row[4]) . '`nthrow Error("wrap history mismatch at case ' . A_Index . '")`n'
		Code .= "if _WH_Stamped !== " . _WHR_Literal(Row[4]) . '`nthrow Error("wrap timestamp mismatch at case ' . A_Index . '")`n'
		Code .= 'if _LSC_LEN != 1`nthrow Error("one wrap must record exactly one final character")`n'
	}
	Code .= 'FileAppend("wrap-history-ok", "*")`nExitApp(0)`n'
	return Code
}

_WHR_Completed(State, Code, Output, ErrorText) {
	State.Code := Code
	State.Output := Output
	State.ErrorText := ErrorText
	State.Calls += 1
}

_WHR_ActualWrappingHistory() {
	Script := A_Temp . "\ergopti_wrap_history_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999) . ".ahk"
	AssertFalse(FileExist(Script), "the fixture owns a fresh native script path")
	AssertTrue(FSWriteCreateDurable(Script, Chr(0xFEFF) . _WHR_Script()) != 0)
	State := { Code: -1, Output: "", ErrorText: "", Calls: 0 }
	Handle := 0
	Primary := 0
	try {
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut", Script], _WHR_Completed.Bind(State))
		AssertTrue(Handle.start(), "the real wrapping definitions must start in their native fixture")
		Started := A_TickCount
		while State.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
			_SR_TreePoll()
			Sleep(10)
		}
		AssertEqual(1, State.Calls, "the owned native fixture must settle exactly once")
		AssertEqual(0, State.Code, "the real wrapper must preserve its visible suffix in ring and timestamps: " . State.Output)
		AssertEqual("wrap-history-ok", State.Output)
		AssertEqual("", State.ErrorText)
	} catch as Err {
		Primary := Err
	}
	Retired := false
	try Retired := !IsObject(Handle) || ((Result := Handle.terminate()) is Integer && Result == 1)
	catch as Err {
		if !IsObject(Primary)
			Primary := Err
	}
	if Retired {
		try FileDelete(Script)
		catch as Err {
			if !IsObject(Primary)
				Primary := Err
		}
	}
	if IsObject(Primary)
		throw Primary
	AssertTrue(Retired, "retain the fixture script until its exact native tree retires")
}
Test("keymap: actual selection wrapping records its final Unicode character (wrap-visible-suffix)",
	_WHR_ActualWrappingHistory)
