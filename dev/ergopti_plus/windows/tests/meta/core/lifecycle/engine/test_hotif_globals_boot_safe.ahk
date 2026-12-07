; tests/meta/core/lifecycle/engine/test_hotif_globals_boot_safe.ahk

; ==============================================================================
; MODULE: Regression — nothing reachable from a parse-time #HotIf may read an
;         unset global (hotif-globals-boot-safe)
; DESCRIPTION:
; Compiled .exe, first launch, no extracted bundle yet. Press Tab during
; Bundle_Init's RunWait extraction and the driver never finishes booting.
;
; ROOT CAUSE ENCODED: #HotIf criteria are armed at PARSE time — every one of
; them is live before a single line of the auto-execute section has run. The
; extraction shells out through RunWait, and RunWait PUMPS MESSAGES, so any key
; pressed during those ~250 ms is dispatched through hotkey resolution and
; evaluates whichever #HotIf expressions apply. Whatever those expressions call
; therefore runs in a driver where almost nothing is initialised yet. A bare
; read of a module global there raises UnsetError inside the #HotIf evaluator,
; _DriverBootPhase is still "starting", and the error net treats that as a fatal
; boot fault.
;
; This crash shape has now been shipped twice: once through Features
; (crash_reports/2026-07-19, fixed for Features derefs only) and once through
; the LLM tooltip trio, whose sibling LLM_TooltipIsVisible was guarded while
; LLM_TooltipGetText — the one the Tab #HotIf actually calls — was not. Guarding
; the reported symbol again would leave the class open a third time, so this
; test walks EVERY parse-time #HotIf, resolves the driver functions it calls,
; and requires each module global those functions dereference to be either
; seeded in the pre-pump block or IsSet-guarded at the point of use.
;
; SCOPE: source-level, which is the only level at which "armed before the
; auto-execute section runs" is observable at all.
; ==============================================================================

#Requires AutoHotkey v2.0

; Globals whose seeding in the pre-pump block IS the fix. Anything a #HotIf
; helper reads must be here, or IsSet-guarded where it is read.
global _HGBS_PRE_PUMP_SEEDED := ["CapsWordEnabled", "LayerEnabled", "TapHold",
	"_ALTGR_KANA_FIXUP", "_DriverBootPhase", "_PersonalShortcutsRegistry", "DriverPid", "_GCM"]
global _HGBS_HOTIF_PARENTS := Map()





; ==================================================================
; ==================================================================
; ======= 1/ The pre-pump block still seeds what it promises =======
; ==================================================================
; ==================================================================

; The entry source above Bundle_Init(). Everything a parse-time #HotIf can
; reach during the first pump must be established in here.
_HGBS_EntrySource() {
	SplitPath(A_ScriptDir, , &WindowsDir)
	Src := ""
	try Src := FileRead(WindowsDir . "\ErgoptiPlus.ahk")
	return Src
}

_HGBS_PrePumpSource() {
	Src := _HGBS_EntrySource()
	if (Src == "")
		return ""
	Code := _StripFullLineComments(Src)
	BundlePos := InStr(Code, "Bundle_Init()")
	return (BundlePos > 0) ? SubStr(Code, 1, BundlePos) : ""
}

_HGBS_SeedsSurviveInThePrePumpBlock() {
	global _HGBS_PRE_PUMP_SEEDED
	PrePump := _HGBS_PrePumpSource()
	Assert(PrePump != "",
		"the entry must still call Bundle_Init() and be readable — without that boundary this whole guard silently measures nothing")

	for Name in _HGBS_PRE_PUMP_SEEDED
		Assert(RegExMatch(PrePump, "im)^global\s+" . Name . "\s*:="),
			"'" . Name . "' is read by a parse-time #HotIf helper, so it must be assigned in the pre-pump block, above Bundle_Init's message-pumping RunWait. Moving it below that call re-opens the boot crash: a key pressed during the extraction evaluates the #HotIf and reads it unset")
}





; ==============================================================
; ==============================================================
; ======= 2/ Every parse-time #HotIf helper is boot-safe =======
; ==============================================================
; ==============================================================

; A leading AND guard prevents every later operand from running while Features
; is absent. Admit that cold path only against its actual, unique publication
; after the pump and both dependencies; no function-name exemption is involved.
_HGBS_FeaturesPublishAfterDependencies(Entry, Driver) {
	Entry := _HGBS_CodeOnly(Entry)
	Publication := "im)^global\s+Features\s*:=\s*ManifestBuildFeaturesMap\(\)\s*$"
	PublishPos := RegExMatch(Entry, Publication)
	if !PublishPos
		return false
	Driver := _HGBS_CodeOnly(Driver)
	for Source in [Entry, Driver] {
		Count := 0
		for Line in StrSplit(Source, "`n", "`r")
			if RegExMatch(Line, "i)^\s*global\s+Features\s*:=")
				Count++
		if Count != 1
			return false
	}
	Pump := RegExMatch(Entry, "m)^Bundle_Init\(\)\s*$")
	Json := RegExMatch(Entry, "im)^#Include\s+core/text/engine/json\.ahk\s*$")
	Policy := RegExMatch(Entry, "im)^#Include\s+\.\./_shared/settings/data/features/layout_rows_policy\.ahk\s*$")
	return Pump > 0 && Json > Pump && Policy > Json && PublishPos > Policy
}

_HGBS_ColdFeaturesDirective(Text, ProvenAbsent) {
	if !ProvenAbsent
		return false
	; OR/ternary/assignment/comma can bypass the leading guard. Stay conservative
	; rather than pretending this bounded recognizer is an expression parser.
	if RegExMatch(Text, "i)\bor\b|\|\||\?|:=|,")
		return false
	return RegExMatch(Text, "i)^\s*IsSet\s*\(\s*Features\s*\)\s*(?:&&|and\b)") > 0
}

; Names of the driver functions called from a parse-time #HotIf directive.
; Multi-line directives are covered: `#HotIf (` continues until the closing
; paren, and a scanner that only reads the directive's first line is blind to
; everything after it — that blindness is itself a recorded finding.
_HGBS_HotIfFunctions(Source := unset, ReadBody := _DriverFuncBodyOrEmpty, Entry := unset, Driver := unset) {
	Src := IsSet(Source) ? Source : _DriverSourceNoComments()
	EntrySource := IsSet(Entry) ? Entry : (IsSet(Source) ? "" : _HGBS_EntrySource())
	DriverSource := IsSet(Driver) ? Driver : _DriverSourceNoComments()
	FeaturesAbsent := _HGBS_FeaturesPublishAfterDependencies(EntrySource, DriverSource)
	return _HGBS_ScanHotIfFunctions(Src, ReadBody, FeaturesAbsent)
}

; Directive mutations share a captured publication image. Publication mutations
; obtain a fresh proof through the public probe; no cross-invocation cache exists.
_HGBS_ScanHotIfFunctions(Src, ReadBody, FeaturesAbsent) {
	global _HGBS_HOTIF_PARENTS
	; Only executable parentheses delimit directives; quoted examples are data.
	Src := _DriverMaskNonCode(&Src)
	Names := Map()
	Names.CaseSense := "Off"
	Parents := Map()
	Parents.CaseSense := "Off"
	Lines := StrSplit(Src, "`n", "`r")
	InDirective := false
	Depth := 0
	Directive := ""
	for Line in Lines {
		Text := ""
		if RegExMatch(Line, "i)^\s*#HotIf\s*(.*)$", &M) {
			Text := M[1]
			; A directive that opens more parens than it closes continues below.
			Depth := 0
			Directive := ""
			InDirective := true
		} else if (InDirective) {
			Text := Line
		} else {
			continue
		}
		Depth += StrLen(Text) - StrLen(StrReplace(Text, "("))
		Depth -= StrLen(Text) - StrLen(StrReplace(Text, ")"))
		Directive .= Text . "`n"
		if (Depth > 0)
			continue
		InDirective := false
		if _HGBS_ColdFeaturesDirective(Directive, FeaturesAbsent)
			continue

		for Fn in _HGBS_CalleesIn(Directive) {
			Names[Fn] := true
			if !Parents.Has(Fn)
				Parents[Fn] := "#HotIf"
		}
	}
	; TRANSITIVE. The reported crash went through a one-line wrapper:
	; `#HotIf LLM_Tooltip_GetText()` calls LLM_TooltipGetText(), and it is the
	; INNER function that reads the unset globals. A scan that stops at the name
	; written in the directive sees a wrapper declaring no globals at all and
	; reports the whole class clean — a false green over the exact bug. Walk the
	; call graph until it closes.
	Pending := []
	for Fn, _ in Names
		Pending.Push(Fn)
	while (Pending.Length > 0) {
		Fn := Pending.Pop()
		; A callee harvested from source can be a built-in or a method (Has, Map…),
		; so absence is expected here and must not throw — this is one of the rare
		; legitimate uses of the tolerant variant.
		Body := ReadBody.Call(Fn)
		if (Body == "")
			continue
		for Callee in _HGBS_CalleesIn(Body) {
			if Names.Has(Callee)
				continue
			Names[Callee] := true
			Parents[Callee] := Fn
			Pending.Push(Callee)
		}
	}
	_HGBS_HOTIF_PARENTS := Parents
	return Names
}

_HGBS_PathTo(Fn) {
	global _HGBS_HOTIF_PARENTS
	Path := Fn
	Seen := Map()
	Seen.CaseSense := "Off"
	Seen[Fn] := true
	while _HGBS_HOTIF_PARENTS.Has(Fn) {
		Fn := _HGBS_HOTIF_PARENTS[Fn]
		Path := Fn . " -> " . Path
		if (Fn == "#HotIf" || Seen.Has(Fn))
			break
		Seen[Fn] := true
	}
	return Path
}

; Function names called in a snippet, minus the language constructs and the
; control-flow keywords AHK spells with parentheses.
_HGBS_CodeOnly(Text) {
	static Memo := Map()
	; Keyed by content, so the many repeated bodies and the unmutated driver are
	; scanned once; a mutant is a different key and gets its own scan.
	if Memo.Has(Text)
		return Memo[Text]
	Original := Text
	Text := _DriverMaskBlockComments(&Text)
	Out := ""
	Quote := ""
	Len := StrLen(Text)
	i := 1
	while (i <= Len) {
		if (Quote != "") {
			; Native search over the quoted run; only delimiters need a decision.
			Next := RegExMatch(Text, "[" . Chr(96) . Quote . "]", , i)
			End := Next ? Next - 1 : Len
			Out .= _HGBS_BlankKeepingLf(SubStr(Text, i, End - i + 1))
			if !Next
				break
			if (SubStr(Text, Next, 1) == Chr(96)) {
				Out .= "  "
				i := Next + 2
				continue
			}
			Quote := ""
			Out .= " "
			i := Next + 1
			continue
		}
		Next := RegExMatch(Text, "[" . Chr(34) . Chr(39) . Chr(59) . "]", , i)
		if !Next {
			Out .= SubStr(Text, i)
			break
		}
		Out .= SubStr(Text, i, Next - i)
		Ch := SubStr(Text, Next, 1)
		if (Ch == ";") {
			LineEnd := InStr(Text, "`n", , Next)
			if !LineEnd
				break
			Out .= "`n"
			i := LineEnd + 1
			continue
		}
		Quote := Ch
		Out .= " "
		i := Next + 1
	}
	Memo[Original] := Out
	return Out
}

; Blanks a quoted run: only LF survives, so line structure is unchanged.
_HGBS_BlankKeepingLf(Run) {
	return RegExReplace(Run, "[^\n]", " ")
}

_HGBS_CalleesIn(Text) {
	static Skip := Map("isset", true, "not", true, "and", true, "or", true,
		"if", true, "while", true, "for", true, "return", true, "loop", true,
		"catch", true, "switch", true, "case", true, "critical", true)
	Text := _HGBS_CodeOnly(Text)
	Found := []
	Pos := 1
	; A method call such as Object.Has() is not a call to a same-named driver
	; function. Treating it as one makes the graph jump between unrelated APIs.
	while (FoundPos := RegExMatch(Text, "(?<![.\w])([A-Za-z_]\w*)\s*\(", &C, Pos)) {
		Pos := FoundPos + C.Len
		; A one-line `try Callee()` contains an early-boot UnsetError by language
		; contract; descending into it reports a crash that cannot escape #HotIf.
		Prefix := SubStr(Text, Max(1, FoundPos - 12), Min(12, FoundPos - 1))
		if RegExMatch(Prefix, "i)\btry\s*$")
			continue
		if Skip.Has(StrLower(C[1]))
			continue
		Found.Push(C[1])
	}
	return Found
}

; Every global a function dereferences without an IsSet guard on that same
; global. A `global a, b` declaration line only imports names; what matters is
; whether each is READ bare afterwards.
_HGBS_UnguardedGlobalsOf(Body) {
	; Prose and literals cannot protect an unset read in the executable body.
	Body := _HGBS_CodeOnly(Body)
	Unguarded := []
	Declared := []
	for Line in StrSplit(Body, "`n", "`r") {
		if RegExMatch(Line, "i)^\s*global\s+([^\r\n:=]+)$", &G) {
			for Name in StrSplit(G[1], ",", " `t")
				if (Name != "")
					Declared.Push(Name)
		}
	}
	for Name in Declared {
		; This structural check recognizes free calls, not control-flow dominance.
		if RegExMatch(Body, "i)(?<![.\w])IsSet\s*\(\s*" . Name . "\s*\)")
			continue
		Unguarded.Push(Name)
	}
	return Unguarded
}

; The class guard. A helper reachable from a parse-time #HotIf may read a global
; only if that global is seeded before the first pump, or if it checks IsSet.
_HGBS_EveryHotIfHelperIsBootSafe() {
	global _HGBS_PRE_PUMP_SEEDED
	Fns := _HGBS_ColdFeaturesGuardControls()

	Count := 0
	for _, _ in Fns
		Count++
	Assert(Count >= 5,
		"the scan must reach the real parse-time #HotIf directives (found only " . Count . " helper(s)) — a scan that matches nothing cannot fail")

	for Fn, _ in Fns {
		; Not a driver function (a built-in, or defined in a file outside the
		; scanned tree) — nothing to assert, so the tolerant variant is required
		; here rather than the throwing one.
		Body := _DriverFuncBodyOrEmpty(Fn)
		if (Body == "")
			continue
		for Name in _HGBS_UnguardedGlobalsOf(Body) {
			Seeded := false
			for S in _HGBS_PRE_PUMP_SEEDED
				if (S = Name)
					Seeded := true
			Assert(Seeded,
				"'" . Fn . "' is reachable from a parse-time #HotIf via " . _HGBS_PathTo(Fn)
				. " and reads the global '" . Name . "' without an IsSet guard, while that global is not seeded in the pre-pump block. A key pressed during Bundle_Init's extraction evaluates that #HotIf before the assignment runs, raises UnsetError inside the evaluator, and kills the boot. Either IsSet-guard the read or seed the global above Bundle_Init()")
		}
	}
}

_HGBS_ColdFeaturesGuardControls() {
	Entry := _HGBS_EntrySource()
	Driver := _DriverSourceNoComments()
	Assert(Entry != "" && Driver != "", "cold-path proof requires the actual entry and whole driver")
	FeaturesAbsent := _HGBS_FeaturesPublishAfterDependencies(Entry, Driver)
	Assert(FeaturesAbsent,
		"the unique Features publication follows Bundle and the JSON/policy owners")
	Directives := []
	for Line in StrSplit(Driver, "`n", "`r")
		if RegExMatch(Line, "^#HotIf\s+.*LayoutRowIsEmulatedHotkey\(")
			Directives.Push(Line)
	AssertEqual(3, Directives.Length, "all three actual control/zoom contexts must participate")
	for Directive in Directives {
		Cold := _HGBS_ScanHotIfFunctions(Directive, _DriverFuncBodyOrEmpty, FeaturesAbsent)
		AssertFalse(Cold.Has("LayoutRowIsEmulatedHotkey"), "the real AND prefix short-circuits before row lookup")
		Multiline := StrReplace(Directive, "IsSet(Features) and ", "IsSet(Features) and (`n") . "`n)"
		Cold := _HGBS_ScanHotIfFunctions(Multiline, _DriverFuncBodyOrEmpty, FeaturesAbsent)
		AssertFalse(Cold.Has("LayoutRowIsEmulatedHotkey"), "the entire multiline AND expression must preserve dominance")
		for Mutant in [StrReplace(Directive, "IsSet(Features) and ", ""),
			StrReplace(Directive, "IsSet(Features) and ", "IsSet(Features) or "),
			StrReplace(Directive, "IsSet(Features) and ", "IsSet(OtherState) and "),
			StrReplace(Directive, "IsSet(Features) and ", "BeforeGuard() and IsSet(Features) and "),
			Directive . ", JsonParse(Probe)", Directive . " or (`nJsonParse(Probe)`n)"] {
			Assert(StrCompare(Directive, Mutant, true) != 0, "each guard mutant must alter the actual directive")
			Reachable := _HGBS_ScanHotIfFunctions(Mutant, _DriverFuncBodyOrEmpty, FeaturesAbsent)
			Assert(Reachable.Has("LayoutRowIsEmulatedHotkey") && Reachable.Has("JsonParse"),
				"an absent, foreign, reversed or OR guard must restore the real transitive JSON path")
		}
	}
	Publication := "global Features := ManifestBuildFeaturesMap()"
	for Mutant in [StrReplace(Entry, Publication, ""),
		Publication . "`n" . StrReplace(Entry, Publication, ""), Entry . "`n" . Publication,
		StrReplace(Entry, "#Include core/text/engine/json.ahk", ""),
		StrReplace(Entry, "#Include ../_shared/settings/data/features/layout_rows_policy.ahk", "")] {
		Assert(StrCompare(Entry, Mutant, true) != 0, "each owner mutant must alter the actual entry")
		AssertFalse(_HGBS_FeaturesPublishAfterDependencies(Mutant, Mutant),
			"missing, early, duplicate or dependency-free publication cannot justify cold pruning")
		Reachable := _HGBS_HotIfFunctions(Directives[1], _DriverFuncBodyOrEmpty, Mutant, Mutant)
		Assert(Reachable.Has("JsonParse"), "unproven initialization must retain the actual cold call graph")
	}
	AssertFalse(_HGBS_FeaturesPublishAfterDependencies(Entry, Driver . "`nglobal Features := Map()"),
		"a publication in another driver file must also invalidate absence")
	; Restore the actual whole-driver graph after every adversarial probe, using
	; the same immutable Driver image whose publication was proven above.
	return _HGBS_ScanHotIfFunctions(Driver, _DriverFuncBodyOrEmpty, FeaturesAbsent)
}

_HGBS_FunctionScannerIgnoresLiteralBraces() {
	Body := _DriverFuncBody("LLM_TooltipGetText")
	AssertContains(Body, "_LLM_TooltipGetCurrentPresentation()",
		"the positive-control tooltip body must be extracted")
	; LLM_TooltipGetSlots is the next definition in the same file.
	Assert(InStr(Body, "LLM_TooltipGetSlots") = 0,
		"a brace in a string or comment must not make function extraction absorb the next definition")
}

_HGBS_CalleeScannerIgnoresNonCodeAndMethods() {
	Snippet := 'RealCall()`nobj.MethodCall()`n"StringCall()" ' . Chr(59)
		. ' CommentCall()`ntry ContainedCall()`n /*`n BlockCall()`n */'
	Calls := _HGBS_CalleesIn(Snippet)
	AssertEqual(1, Calls.Length,
		"the call graph must ignore method-name collisions, strings, and comments")
	AssertEqual("RealCall", Calls[1])
}


; The character-level definition the native code scanner must keep matching.
_HGBS_CodeOnlyOracle(Text) {
	Text := _DriverMaskBlockComments(&Text)
	Out := "", Quote := "", i := 1
	while (i <= StrLen(Text)) {
		Ch := SubStr(Text, i, 1)
		if (Quote != "") {
			if (Ch == Chr(96)) {
				Out .= "  "
				i += 2
				continue
			}
			if (Ch == Quote)
				Quote := ""
			Out .= (Ch == "`n") ? "`n" : " "
		} else if (Ch == Chr(34) or Ch == Chr(39)) {
			Quote := Ch
			Out .= " "
		} else if (Ch == Chr(59)) {
			LineEnd := InStr(Text, "`n", , i)
			if !LineEnd
				break
			Out .= "`n"
			i := LineEnd + 1
			continue
		} else {
			Out .= Ch
		}
		i++
	}
	return Out
}

_HGBS_CodeOnlyMatchesItsDefinition() {
	Q := Chr(34), A := Chr(39), B := Chr(96), C := Chr(59)
	for Sample in ["", "plain", Q . "x" . Q . " y", A . "it" . Q . "s" . A . "z",
		Q . "a" . B . Q . "b" . Q . "c", Q . "line`nnext" . Q . "d", Q . "open", Q . "tail" . B,
		"code " . C . " note`nnext", "code " . C . " last", C . Q . "`nafter", "a`r`n" . Q . "b`r`nc" . Q]
		AssertEqual(_HGBS_CodeOnlyOracle(Sample), _HGBS_CodeOnly(Sample), "code scanner sample " . A_Index)
	Entry := _HGBS_EntrySource()
	Assert(Entry != "", "the differential must cover the actual entry source")
	Assert(_HGBS_CodeOnlyOracle(Entry) == _HGBS_CodeOnly(Entry), "the native scanner must equal its definition on the entry")
}
Test("meta hotif-globals-boot-safe: native code scanner equals its definition (meta-source-memo)",
	_HGBS_CodeOnlyMatchesItsDefinition)

Test("meta hotif-globals-boot-safe: the pre-pump block still seeds what it promises",
	_HGBS_SeedsSurviveInThePrePumpBlock)
Test("meta hotif-globals-boot-safe: every parse-time #HotIf helper is boot-safe",
	_HGBS_EveryHotIfHelperIsBootSafe)
Test("meta hotif-globals-boot-safe: function scan stops at the real closing brace",
	_HGBS_FunctionScannerIgnoresLiteralBraces)
Test("meta hotif-globals-boot-safe: call scan follows executable free functions only",
	_HGBS_CalleeScannerIgnoresNonCodeAndMethods)

_HGBS_GlobalGuardUsesExecutableCall(Statement, Expected) {
	Body := "Probe() {`n global GhostState`n" . Statement . "`n}"
	Found := _HGBS_UnguardedGlobalsOf(Body)
	AssertEqual(Expected, Found.Length, "only an executable free IsSet call may guard a global")
	if Expected
		AssertEqual("GhostState", Found[1])
}
for Spec in [
	["block comment", " /*`n IsSet(GhostState)`n */`n return GhostState", 1],
	["single-line block", " /* IsSet(GhostState) */`n return GhostState", 1],
	["middle block terminator", " /*`n disabled */ IsSet(GhostState)`n */`n return GhostState", 1],
	["code after block", " /* ignored`n */ if !IsSet(GhostState)`n  return`n return GhostState", 0],
	["comment", " " . Chr(59) . " IsSet(GhostState)`n return GhostState", 1],
	["inline comment", " return GhostState " . Chr(59) . " IsSet(GhostState)", 1],
	["string", ' return GhostState . "IsSet(GhostState)"', 1],
	["method", " return Object.IsSet(GhostState) && GhostState", 1],
	["suffix", " return FakeIsSet(GhostState) && GhostState", 1],
	["actual guard", " if !IsSet(GhostState)`n  return`n return GhostState", 0],
	["spaced guard", " if !isset( GhostState )`n  return`n return GhostState", 0]
]
	Test("meta boot globals: " . Spec[1] . " guard classification (hotif-global-guard-code)",
		_HGBS_GlobalGuardUsesExecutableCall.Bind(Spec[2], Spec[3]))
