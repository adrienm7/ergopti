; tests/meta/suite/test_require_state_pattern.ahk

; ==============================================================================
; MODULE: Guard Pattern Enforcement Ratchet
; DESCRIPTION:
; Stateful AHK modules MUST protect their public functions with a guard check
; (conventions 5.3 / 5.8), so a call landing before init fails loudly instead of
; reading half-built state.
;
; THIS GATE WAS EFFECTIVELY VACUOUS. Measured before the rewrite: it scanned
; THREE files and reported zero violations, out of 77 that carry module-level
; state. Three scope collapses compounded:
;
;   1. The scan root was hardcoded to modules/. The tree has since been
;      reorganised and most stateful code moved out — infra/, ui/ and adapters/
;      hold the majority, and this gate had never looked at any of them.
;   2. The statefulness predicate matched only `global _x := false` and
;      `global _x := unset`, so a module holding a Map, an array, 0 or "" was
;      invisible to it.
;   3. `if A_IsSuspended` counted as a guard. A pause check says nothing about
;      whether init has run; accepting it let modules pass with no state guard
;      at all.
;
; On top of that, NINE of the twenty-one allowlist entries named files that no
; longer exist. They suppressed nothing, and hid the fact that their real
; successors were never re-triaged.
;
; WHAT THE NUMBER ACTUALLY MEANS — read this before acting on it.
;
; The count is NOT a defect count, and an earlier version of this file wrongly
; said it was. It is a DRIFT DETECTOR: the number of production files holding
; module-level mutable state that do not use the `if !_x` init-guard idiom.
;
; Spot-checking the flagged files found none of the sampled ones to be genuine
; conventions-5.8 violations. They were lazy caches (_TimingsCache,
; _ParseTomlCache, _TrayTitleCache), self-initialising flags
; (_AltGrShortcutsRegistered, _LLM_AcceptInProgress), lazily-created handles
; behind their own guards (_WebView_SharedEnv and its _Creating flag), and one
; deliberate TEST SEAM (_HotstringRegistrar, which defaults to 0 and whose
; consumers already branch on that).
;
; The underlying reason is architectural: conventions 5.8 describes the Lua /
; Hammerspoon module shape — a state table injected by M.init(), with every
; public function gated by require_state. The AHK driver is not built that way.
; It uses auto-execute globals, lazy caches and explicit handle checks, so a
; mechanical sweep adding require_state guards here would add meaningless early
; returns to functions that need none — HotPath_Now(), which runs on every
; keystroke, was among the files flagged.
;
; So this stays a ratchet, and the value is drift: a NEW module that introduces
; injected state without a guard is not in the named drift ledger and fails
; here, at which point a human decides whether it is a real violation or another
; cache. Do not "fix" the existing entries by bolting guards onto them.
;
; NEVER add a drift entry to make a change pass.
; ==============================================================================

#Requires AutoHotkey v2.0

; Modules deliberately exempt. Kept SMALL and re-verified — an entry naming a
; file that does not exist suppresses nothing and merely hides that its
; successor was never triaged. Every path below was confirmed to exist.
_REQUIRE_STATE_ALLOWLIST := Map(
	"ai/engine/api/common.ahk", true,
	"ai/engine/api_ollama/init.ahk", true,
	"ai/engine/api/remote.ahk", true,
	"ai/engine/settings/models.ahk", true,
	"ai/engine/settings/profiles.ahk", true,
	"metrics/engine/capture/hook.ahk", true,
	"tap_hold/engine/loader.ahk", true,
	"ai/engine/bridge.ahk", true,
	"menu/ui/tray_menu.ahk", true,
	"gestures/engine/actions.ahk", true,
	"ai/engine/ollama/deps_checker.ahk", true,
	"layouts/engine/layout.ahk", true,
	; _HardwareCapsLockOn — a self-initialising flag, not injected state. It is
	; seeded from the real toggle at its declaration and thereafter written only
	; by ToggleCapsLock, so there is no init to guard: a require_state early
	; return would sit in UpdateCapsLockLED, which runs on the CapsWord path.
	; It exists precisely BECAUSE the previous design had no such variable and
	; re-derived the hardware intent from GetKeyState — the bit the same function
	; writes — which made the CapsLock LED self-latching.
	"shortcuts/engine/capsword.ahk", true,
	; _ComposerCheckBusy — a re-entrancy flag, not injected state. It starts false
	; at its declaration, ComposerCheck_Run sets it for the one running check and
	; that check's terminal step clears it; there is no init for a guard to wait on.
	"layouts/ui/layout_manager/composer_check.ahk", true,
	; _ProxyOverrideDeclaration is a lazy cache of a shipped file and _ProxyOverrideStored
	; is written with the published value; a reader before boot sees "automatic", the
	; declared empty value, by design. There is no injected state for a guard to wait on.
	"core/network/adapters/proxy_override.ahk", true,
	; _LayEdWin_StudioCache — a lazy cache of the last Ergopti Studio keystats
	; projection, keyed by the keystats folder stamp. It starts empty at its
	; declaration and the editor window fills it after a complete worker read;
	; an empty cache only means the next read starts a worker.
	"layouts/ui/layout_manager/editor_window.ahk", true
)

; Allowed files named by a function they own, so that a moved file stays allowed
; (docs: pinned-source-reads-ledger.json admits no new hardcoded path).
_REQUIRE_STATE_ALLOWED_OWNERS := [
	; _WorkflowEditorCreation — a pending-request slot, not injected state. It
	; starts 0 at its declaration, the action picker's « New workflow… » fills it
	; and the next save that adds a workflow empties it; a newer request replaces
	; it by design, so there is no init for a guard to wait on.
	"WorkflowEditorWatchCreation"
]

; Captured 2026-07-21 after excluding UPPER_SNAKE constants from the state
; predicate. See the module header: this is a drift baseline, not a defect count.
; Lowered to 25 on 2026-11-12 once a duplicate-start rejection counted as a
; guard (diagnostics/engine/field_run/field_run.ahk already rejected one).
; Named on 2026-11-22: the drift is the list in require_state_drift.txt beside
; this file, which only shrinks. A new unguarded file fails, and so does a line
; that is guarded, allowlisted or gone, where the count let one pay for the
; other. The paths live in a data file so this source does not pin them.

/**
 * Reads the admitted drift from require_state_drift.txt beside this file: one
 * driver path per line, "#" lines are comments.
 * @returns {Map} Path to true.
 */
_MetaRequireStateDrift() {
	SplitPath(A_LineFile, , &OwnDir)
	Drift := Map()
	for Line in StrSplit(FileRead(OwnDir . "\require_state_drift.txt", "UTF-8"), "`n", "`r") {
		Line := Trim(Line)
		if Line == "" || SubStr(Line, 1, 1) == "#"
			continue
		if Drift.Has(Line)
			throw Error("require_state_drift.txt lists " . Line . " twice")
		Drift[Line] := true
	}
	if !Drift.Count
		throw Error("require_state_drift.txt admits nothing; delete the file and its reader instead")
	return Drift
}

_MetaListAhkFilesGuardV2(Dir) {
	Files := []
	TempFile := A_Temp . "\meta_dir_guard_v2.txt"
	try FileDelete(TempFile)
	RunWait('cmd /c dir /b /s /a-d "' . Dir . '" > "' . TempFile . '"', , "Hide")
	try {
		Raw := FileRead(TempFile)
	} catch {
		return Files
	}
	for Line in StrSplit(Raw, "`n", "`r") {
		Line := Trim(Line)
		if (Line = "")
			continue
		Line := StrReplace(Line, "\", "/")
		if !(Line ~= "i)\.ahk$")
			continue
		if (Line ~= "i)/tests/")
			continue
		if (Line ~= "i)/vendor/") or (Line ~= "i)/_generated/")
			continue
		Files.Push(Line)
	}
	return Files
}

; Runs inside its test: scanning the tree at registration taxed every runner boot.
; Whether a stateful file guards its state: a lazy check on a private global
; (if !_X), or an owner start that rejects a duplicate initialization
; (if IsObject(_X), or if IsSet(_X) && IsObject(_X) for an owner whose stop can
; run before its top-level assignment, followed by a throw), or a use before
; initialization that fails fast on the state's type (if !(_X is Map), followed
; by a throw), as AGENTS.md asks of a stateful module.
; @param Body {String} The file's source.
; @returns {Boolean}
_MetaRequireStateHasGuard(Body) {
	return (Body ~= "i)if\s*\(!_\w") or (Body ~= "i)if\s+!_\w")
		or (Body ~= "im)^\s*if\s*\(?\s*(?:IsSet\((_\w+)\)\s*&&\s*IsObject\(\1\)|IsObject\(_\w+\))\s*\)?[ \t]*\r?\n\s*throw\b")
		or (Body ~= "im)^\s*if\s+!\(\s*_\w+\s+is\s+\w+\s*\)[ \t]*\r?\n\s*throw\b")
}

_MetaGuardRatchet() {
	global _REQUIRE_STATE_ALLOWLIST, _REQUIRE_STATE_ALLOWED_OWNERS
	Drift := _MetaRequireStateDrift()
	SplitPath(A_ScriptDir, , &_DriverRootRaw)
	DriverRoot := StrReplace(_DriverRootRaw, "\", "/") . "/"
	Allowed := _REQUIRE_STATE_ALLOWLIST.Clone()
	for Symbol in _REQUIRE_STATE_ALLOWED_OWNERS {
		Owner := StrReplace(_DriverProductionFileForSymbol(Symbol), "\", "/")
		AssertEqual(DriverRoot, SubStr(Owner, 1, StrLen(DriverRoot)), "the allowed owner must exist in the driver: " . Symbol)
		Allowed[SubStr(Owner, StrLen(DriverRoot) + 1)] := true
	}
	Violations := []
	ScannedCount := 0

	; All four trees that hold production code. modules/ alone was the original
	; blind spot: the stateful code largely lives elsewhere now.
	for SubDir in ["platform", "core", "settings", "menu", "tray", "ai", "apps", "clipboard", "diagnostics", "gestures", "hotstrings", "onboarding", "keyboard", "layouts", "metrics", "shortcuts", "tap_hold", "updater"] {
		for AbsPath in _MetaListAhkFilesGuardV2(StrReplace(DriverRoot . SubDir, "/", "\")) {
			try {
				Body := FileRead(StrReplace(AbsPath, "/", "\"))
			} catch {
				continue
			}
			NormRoot := StrReplace(DriverRoot, "\", "/")
			Rel := SubStr(StrReplace(AbsPath, "\", "/"), StrLen(NormRoot) + 1)
			if (Allowed.Has(Rel))
				continue

			; Module-level MUTABLE state. Constants are UPPER_SNAKE by
			; convention and are excluded: counting _HOTPATH_SLOW_MS or
			; _HS_RELOAD_ONLY_GROUPS as "state needing an init guard" is what
			; made the first widened count meaningless.
			; Case-SENSITIVE on purpose — note the absence of the i flag. With it,
			; [A-Z0-9_] also matches lowercase, so the lookahead swallows every
			; name, the predicate never fires, and the scan silently reports 0/0.
			IsStateful := (Body ~= "m)^global\s+_(?![A-Z0-9_]+\s*:=)\w+\s*:=")
			if (!IsStateful)
				continue
			ScannedCount++

			; A_IsSuspended is deliberately NOT accepted as a guard.
			if (!_MetaRequireStateHasGuard(Body))
				Violations.Push(Rel)
		}
	}

	; Non-vacuity floor. The original scan saw THREE files and could not
	; fail; anything in this range proves it is still reaching the whole
	; driver. Set below the current 59 so excluding a few more constants
	; from the predicate does not trip it.
	Assert(ScannedCount >= 50,
		"the guard scan must reach the whole driver (only " . ScannedCount . " files with module-level state seen) — it previously scanned 3 and was therefore incapable of failing")
	Unguarded := Map()
	for Rel in Violations {
		Unguarded[Rel] := true
		Assert(Drift.Has(Rel),
			Rel . " holds unguarded module-level state and is not in require_state_drift.txt. This is a DRIFT signal, not a proven defect: check whether it holds genuinely injected state (guard it) or is another lazy cache or flag (then it belongs in the allowlist WITH a reason). Do not add it to the drift ledger.")
	}
	for Rel in Drift
		Assert(Unguarded.Has(Rel),
			Rel . " no longer holds unguarded module-level state (guarded, allowlisted, moved or gone); remove it from require_state_drift.txt.")
}
Test("meta require_state: module-level state without an init guard does not increase", _MetaGuardRatchet)

; A duplicate-start rejection is a guard; an IsObject check that only branches is not.
_MetaRequireStateGuardShapes() {
	AssertTrue(_MetaRequireStateHasGuard('Start() {`n`tif IsObject(_Owner)`n`t`tthrow Error("started")`n}'))
	AssertTrue(_MetaRequireStateHasGuard("Get() {`n`tif (!_Cache)`n`t`t_Cache := Map()`n}"))
	AssertTrue(_MetaRequireStateHasGuard('Start() {`n`tif IsSet(_Owner) && IsObject(_Owner)`n`t`tthrow Error("started")`n}'),
		"an unset-tolerant duplicate-start rejection is the same guard")
	AssertFalse(_MetaRequireStateHasGuard('Start() {`n`tif IsSet(_Other) && IsObject(_Owner)`n`t`tthrow Error("started")`n}'),
		"the IsSet half must test the owner itself")
	AssertFalse(_MetaRequireStateHasGuard('Stop() {`n`tif IsObject(_Owner)`n`t`t_Owner := ""`n}'))
	AssertTrue(_MetaRequireStateHasGuard('Apply() {`n`tif !(_Base is Map)`n`t`tthrow Error("load first")`n}'),
		"a use before initialization that fails fast on the state's type is a guard")
	AssertFalse(_MetaRequireStateHasGuard('Apply() {`n`tif !(_Base is Map)`n`t`t_Base := Map()`n}'),
		"a type check that only branches is not")
	AssertFalse(_MetaRequireStateHasGuard("Read() {`n`treturn _Owner`n}"))
}
Test("meta require_state: a duplicate-start rejection counts as an init guard", _MetaRequireStateGuardShapes)
