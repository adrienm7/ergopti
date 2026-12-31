; apps/ergoptia/src/windows/tests/meta/settings/persistence/test_toggle_category_all_features_atomic.ahk

; ==============================================================================
; MODULE: Live Rebuild Stays Interruptible Meta Test
; DESCRIPTION:
; RebuildHotstringsLive does ~1.3 s of registration plus a recursive scan of the
; personal files and extensions. A caller that holds Critical across it starves
; the keyboard hook past LowLevelHooksTimeout, and Windows then silently DROPS
; physical keystrokes (F-01, audit 2026-07-20). F33 removed Critical from its
; body; only a scan of every caller can see one wrapping the call from outside.
;
; That a category switch is published in one uninterruptible step (F39) is
; checked by running it, in unit/settings/engine/persistence/test_master_gates.
; ==============================================================================

#Requires AutoHotkey v2.0




; ==========================================================
; ==========================================================
; ======= 1/ No caller holds Critical across the rebuild ====
; ==========================================================
; ==========================================================

; Root cause of F-01: F33 removed Critical from RebuildHotstringsLive, but the
; guarantee is TRANSITIVE — any caller that holds Critical across the call
; restores the freeze just as effectively. A test scoped to the callee's body
; cannot see that, so it has to be asserted at the call sites.
;
; This guard used to enumerate the callers BY NAME, and that list rotted exactly
; the way the bug it guards against does. It listed three names, one of which
; (ToggleAllHotstrings) never called RebuildHotstringsLive at all, while three
; real call sites added since — the two hotstring delay prompts and the config
; window's republish — were never added. It policed 2 of 5 sites and certified
; the other 3 without looking, and its `if (Body == "") continue` skip meant a
; simple rename silently downgraded an assertion to a no-op. Nothing in the TAP
; output distinguished "checked and clean" from "not checked".
;
; So the call-site set is now DERIVED from driver source: every non-definition
; `RebuildHotstringsLive()` occurrence is attributed to its enclosing top-level
; function, and every one of those functions is checked. A sibling added
; tomorrow enrols itself.


; Every top-level (column-0) function definition in Src, as {name, pos}, in
; source order. Control-flow keywords are excluded so a column-0 `if (…) {` in
; an auto-execute section cannot be mistaken for a function.
_TCAF_TopLevelDefs(Src) {
	static Keywords := Map("if", true, "while", true, "loop", true, "for", true,
		"switch", true, "catch", true, "else", true, "try", true, "return", true)
	Defs := []
	Pos := 1
	while (RegExMatch(Src, "m)^([A-Za-z_][A-Za-z0-9_]*)\([^\r\n]*\)\s*\{", &M, Pos)) {
		if !Keywords.Has(StrLower(M[1]))
			Defs.Push({ name: M[1], pos: M.Pos })
		Pos := M.Pos + M.Len
	}
	return Defs
}

; The name of the top-level function that encloses the given source position:
; the last definition that starts before it.
_TCAF_OwnerOf(Defs, CallPos) {
	Owner := ""
	for _, D in Defs {
		if (D.pos > CallPos)
			break
		Owner := D.name
	}
	return Owner
}

; Names of every top-level function that calls RebuildHotstringsLive(), plus the
; number of call sites found, derived from driver source. Source is injectable
; so a fixture can prove the scanner accepts whitespace, multiline arguments,
; and a parameterized definition without accidentally enrolling the definition.
_TCAF_RebuildCallers(Source := unset) {
	Src := IsSet(Source) ? Source : _DriverSourceNoComments()
	Defs := _TCAF_TopLevelDefs(Src)
	Definition := _DriverFindFunctionDefinition(&Src, "RebuildHotstringsLive")
	Assert(IsObject(Definition),
		"RebuildHotstringsLive must have a resolvable definition before its callers can be audited")
	Owners := Map()
	Sites := 0
	Pos := 1
	while RegExMatch(Src, "\bRebuildHotstringsLive\s*\(", &Call, Pos) {
		CallPos := Call.Pos
		Pos := Call.Pos + Call.Len
		; The same token starts the definition. Its balanced signature may contain
		; parameters and line breaks, so compare against the canonical definition
		; scanner instead of guessing from the next four characters.
		if (CallPos == Definition.Idx)
			continue
		Sites += 1
		Owner := _TCAF_OwnerOf(Defs, CallPos)
		Assert(Owner != "",
			"a RebuildHotstringsLive() call site could not be attributed to an enclosing function — the scan is broken and would certify the Critical bound without checking it")
		Owners[Owner] := true
	}
	return { owners: Owners, sites: Sites }
}

_TCAF_CallerScannerCoversCurrentCallSyntax() {
	Fixture := "RebuildHotstringsLive(Worker := 0) {`n}`n"
	Fixture .= "PlainCaller() {`n`tRebuildHotstringsLive()`n}`n"
	Fixture .= "InjectedCaller() {`n`tRebuildHotstringsLive (`n`t`tWorker)`n}`n"
	Scan := _TCAF_RebuildCallers(Fixture)
	AssertEqual(2, Scan.sites,
		"the caller scanner must enroll both zero-argument and multiline/injected calls while excluding the parameterized definition")
	Assert(Scan.owners.Has("PlainCaller") and Scan.owners.Has("InjectedCaller"),
		"every syntactic call variant must still be attributed to its enclosing top-level caller")
}
Test("config_io: RebuildHotstringsLive caller scan covers current call syntax (F-01)",
	_TCAF_CallerScannerCoversCurrentCallSyntax)

_TCAF_NoCallerHoldsCriticalAcrossRebuild() {
	Scan := _TCAF_RebuildCallers()

	; A scan that matches nothing must not be able to pass. Do not pin today's
	; caller count: removing a legitimate caller is not a regression. The fixture
	; above guards the parser, while this assertion proves production still has a
	; non-empty class to inspect.
	Assert(Scan.sites > 0 and Scan.owners.Count > 0,
		"the caller scan found no RebuildHotstringsLive call sites — it must fail closed rather than certify an empty class")

	for Fn, _ in Scan.owners {
		Body := _DriverFuncBody(Fn)
		; Hard assert, never a skip: a rename that makes the body unresolvable must
		; fail loudly rather than quietly stop checking this caller.
		Assert(Body != "",
			Fn . " calls RebuildHotstringsLive() but its body could not be resolved — the guard would silently stop checking it")

		RebuildPos := RegExMatch(Body, "\bRebuildHotstringsLive\s*\(")
		Assert(RebuildPos > 0,
			Fn . " was attributed a RebuildHotstringsLive() call site but its resolved body does not contain one — the attribution is wrong and the check is meaningless")

		AcqPos := InStr(Body, 'Critical("On")')
		if (AcqPos == 0 or AcqPos > RebuildPos)
			continue
		RelPos := InStr(Body, "Critical(_")
		Assert(RelPos > 0 and RelPos < RebuildPos,
			Fn . " acquires Critical before RebuildHotstringsLive() and must release it first — that call re-runs RegisterAllHotstrings (~1.3 s) plus a recursive personal-hotstrings and extensions rescan, and holding Critical across it starves the LL keyboard hook past LowLevelHooksTimeout, so Windows silently drops physical keystrokes")
	}
}
Test("config_io: no caller holds Critical across RebuildHotstringsLive (F-01)", _TCAF_NoCallerHoldsCriticalAcrossRebuild)
