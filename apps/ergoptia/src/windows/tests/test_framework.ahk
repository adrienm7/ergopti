; apps/ergoptia/src/windows/tests/test_framework.ahk

; ==============================================================================
; MODULE: Test Framework
; DESCRIPTION:
; Minimal in-process test runner for ErgoptiPlus AHK code. Provides Assert /
; AssertEqual / AssertTrue / AssertFalse helpers, a ``Test`` registration
; function and a ``RunTests`` driver that prints a TAP-like report to stdout
; and exits with code 0 on success or 1 on any failure.
;
; FEATURES & RATIONALE:
; 1. Zero-dependency: pure AHK v2, no Hotkey/Hotstring registration so the
;    process exits cleanly after RunTests returns. This is what makes the
;    runner usable from CI (GitHub Actions) where AHK would otherwise stay
;    resident waiting for hotkeys.
; 2. Single global registry keeps tests cheap to author — wrap a closure
;    in ``Test("name", () => assertion)`` and the runner discovers it.
; 3. TAP-ish output (``ok N - name`` / ``not ok N - name``) is parseable by
;    GitHub Actions matchers and humans alike.
; 4. Assertions print the offending value alongside the expectation so a
;    CI failure log immediately shows what the regression looks like.
;
; KNOWN GOTCHA — SILENT MID-FILE PARSE ABORT:
; AHK v2's parser silently stops registering top-level statements partway
; through a test file when the file's encoding is inconsistent (e.g. CRLF
; line endings appended via a shell redirect into an LF/BOM source). The runner
; then plans ``1..N`` for only the first batch of ``Test()`` calls and
; reports green — passing tests are real, missing ones are silently
; dropped. If a new test_*.ahk file shows fewer registrations than its
; ``Test(...)`` count, run the repository encoding gate; the source must be
; UTF-8 with BOM and LF-only line endings. Use a BOM-preserving editor, not
; shell append redirects, to extend test files. The v2 config-refactor
; suite (test_features_manifest.ahk) carries an ASCII-only convention
; for the same reason.
; ==============================================================================





; =============================================
; =============================================
; ======= 1/ Constants and shared state =======
; =============================================
; =============================================

; Registry of all Test() calls. Each entry is { name, callback, interactive }.
global TEST_REGISTRY := []
; Once execution owns the plan, registration and nested runners must refuse.
global _TEST_RUN_STARTED := false

; Counters updated by RunTests.
global TEST_PASS_COUNT := 0
global TEST_FAIL_COUNT := 0
; Cases that could not run on this host. Never part of the pass count.
global TEST_NOT_EXECUTED_COUNT := 0

; The marker of a not-executed TAP result. validate-ahk-suite-manifest.cjs and
; report.cjs parse the same spelling.
global TEST_NOT_EXECUTED_MARKER := " # SKIP NOT EXECUTED: "

; How long a test waits for a real child process or a local peer to settle by
; itself. Each such wait polls its explicit condition, so a healthy run returns
; as soon as the child does; this bound only decides when a stalled one fails.
; A hosted Windows runner ran 10 to 50 times slower than usual for minutes
; (CI run 45247903986): 330 ms PowerShell children took over 5 s and a 2.7 s
; managed request over 30 s, so short per-test literals failed healthy code.
global TEST_NATIVE_SETTLE_TIMEOUT_MS := 60000
; A generated child inherits the bound here: it loads neither this file nor a
; copy of the value, and a child started without it stops at its first wait. It
; gives up before its parent does, so the report says what the child waited for.
EnvSet("ERGOPTI_TEST_SETTLE_MS", TEST_NATIVE_SETTLE_TIMEOUT_MS // 2)

; How long a test watches that nothing arrives. The bound above does not serve
; here, as the wait always lasts to its end. On a busy host this window can miss a
; defect; it never makes one up.
global TEST_NATIVE_QUIET_MS := 500
EnvSet("ERGOPTI_TEST_QUIET_MS", TEST_NATIVE_QUIET_MS)

; Including assertion helpers does not acquire or reset a runner receipt.

; Default false when no runner pre-declares it (run_all sets true for --dry-run).
if !IsSet(_AHK_DRY_RUN)
	global _AHK_DRY_RUN := false

; Optional case-insensitive substring filter on test names (run_all sets it from
; ``--only <substr>``). Empty means "run every registered test". Lets a developer
; replay one failing test by its distinctive slug instead of the whole suite.
if !IsSet(_AHK_ONLY_FILTER)
	global _AHK_ONLY_FILTER := ""

; Optional selection flags (run_all sets them): --module=<group>,
; --list=<file>, --list-order, --files=<file>, --dump-plan=<file>, --reverse and
; --shuffle=<seed>.
; Empty or 0 means unused.
if !IsSet(_AHK_MODULE)
	global _AHK_MODULE := ""
if !IsSet(_AHK_LIST_FILE)
	global _AHK_LIST_FILE := ""
if !IsSet(_AHK_LIST_ORDER)
	global _AHK_LIST_ORDER := false
if !IsSet(_AHK_FILES_LIST)
	global _AHK_FILES_LIST := ""
if !IsSet(_AHK_DUMP_PLAN)
	global _AHK_DUMP_PLAN := ""
if !IsSet(_AHK_REVERSE)
	global _AHK_REVERSE := false
if !IsSet(_AHK_SHUFFLE)
	global _AHK_SHUFFLE := 0

; What the driver holds for the whole process (support/core/process_residue.ahk),
; registered by the principal runner alone: including assertion helpers alone must
; not create an undeclared function dependency at load time.
global TEST_RESIDUE_PROBE := 0
; Run before each test, to put back the state that no test owns.
global TEST_STATE_PUT_BACK := 0

; Desktop-affecting callbacks require an explicit runner flag even when --only
; selects them. Hidden process launch does not suppress GUI or keyboard effects.
if !IsSet(_AHK_INTERACTIVE)
	global _AHK_INTERACTIVE := false





; =============================
; =============================
; ======= 2/ Assertions =======
; =============================
; =============================

; Throw a TestFailure when ``Condition`` is falsy. The accompanying message
; describes the property being checked, for use in the CI failure log.
; Waits before a check when the run asks for it (ERGOPTI_TEST_PACE_MS), as a busy host
; does: a timer due between two steps of a test then comes due there each time.
_TestPace() {
	static Ms := Integer(EnvGet("ERGOPTI_TEST_PACE_MS") || 0)
	if Ms
		Sleep(Ms)
}

Assert(Condition, Message := "assertion failed") {
	_TestPace()
	if !Condition {
		throw Error(Message)
	}
}

; Raised by TestNotExecuted. RunTests reports the case as NOT EXECUTED: it is
; neither a pass nor a failure, and the summary lists it with its reason.
class TestNotExecutedSignal extends Error {
}

; Ends the current case before it exercises anything because this host cannot
; run it. Call it only from a capability check that has positively observed the
; missing capability; an unknown capability must let the case run.
; @param Reason {String} One line naming the missing capability and its remedy.
TestNotExecuted(Reason) {
	if !(Reason is String) || Trim(Reason) == "" || RegExMatch(Reason, "[\x00-\x1F]")
		throw ValueError("A not-executed reason must be one nonempty line.")
	throw TestNotExecutedSignal(Reason)
}

; Append a line to the results file (for CI tailing) and also to stdout when possible.
_TestAppendProgress(line) {
	_TestPrint(line)
}

; ``!==`` and not ``!=``: AHK v2's ``!=`` compares strings CASE-INSENSITIVELY, so
; AssertEqual("BTW", "btw") passed — in a suite whose whole subject is case
; propagation, hotstring triggers and layout keys, that is the one distinction it
; most needed to make. ``!==`` narrows nothing else: numbers still compare
; numerically (1 == "1", 1 == 1.0, 255 == "0xFF"), "" is still distinct from 0,
; true is still 1, and object comparison is identity either way — the ONLY
; behaviour that changes is string case, which is the behaviour we want back.
AssertEqual(Expected, Actual, Message := "values differ") {
	_TestPace()
	if (Expected !== Actual) {
		throw Error(Message . " - expected: <" . _DescribeValue(Expected)
			. ">, actual: <" . _DescribeValue(Actual) . ">")
	}
}

AssertTrue(Value, Message := "expected true") {
	Assert(Value, Message . " - actual: <" . _DescribeValue(Value) . ">")
}

AssertFalse(Value, Message := "expected false") {
	_TestPace()
	if Value {
		throw Error(Message . " - actual: <" . _DescribeValue(Value) . ">")
	}
}

; CaseSense := true for the same reason AssertEqual uses ``!==``: InStr defaults
; to a case-INSENSITIVE search, so AssertContains(output, "BTW") was satisfied by
; an output containing "btw".
AssertContains(Haystack, Needle, Message := "substring not found") {
	_TestPace()
	if !InStr(Haystack, Needle, true) {
		throw Error(Message . " — needle <" . Needle . "> not in <" . Haystack . ">")
	}
}

AssertThrows(Callback, Message := "expected exception") {
	Threw := false
	try {
		Callback()
	} catch Any {
		Threw := true
	}
	if !Threw {
		throw Error(Message)
	}
}

; Pretty-print a value for failure diagnostics. Shows the first few entries
; of Map/Array so the failure log immediately shows what the collection
; contains instead of just "Map(size=5)". Strings longer than 200 chars are
; truncated. Nested Maps/Arrays are expanded one level deep.
_DescribeValue(V, Depth := 0) {
	try {
		if (Depth > 1)
			return "{…}"
		if (V == "")
			return '""'
		if (V is Number or V is String) {
			s := V . ""
			if (StrLen(s) <= 200)
				return s
			return SubStr(s, 1, 197) . "..."
		}
		if (Type(V) == "Map") {
			parts := []
			cnt := 0
			for k, val in V {
				cnt++
				if (cnt > 6) {
					parts.Push("…")
					break
				}
				parts.Push(k . "=" . _DescribeValue(val, Depth + 1))
			}
			return "Map{" . _JoinParts(parts) . "}"
		}
		if (Type(V) == "Array") {
			parts := []
			maxItems := Min(V.Length, 6)
			for i in _Enumerate(V, maxItems) {
				parts.Push(_DescribeValue(V[i], Depth + 1))
			}
			if (V.Length > 6)
				parts.Push("…")
			return "[" . _JoinParts(parts) . "]"
		}
		return Type(V)
	} catch {
		return "?"
	}
}

; A thrown object is opaque: inspecting it could execute arbitrary getters or
; string conversion while reporting the original failure. Only primitive values
; use the existing bounded renderer; escaping controls preserves one TAP line.
_TestThrownValueDescription(Value) {
	if Value is String || Value is Number {
		Description := ""
		for Character in StrSplit(_DescribeValue(Value)) {
			if RegExMatch(Character, "[\x00-\x1F\x7F-\x9F\x{2028}\x{2029}]")
				Description .= "\x" . Format("{:02X}", Ord(Character))
			else
				Description .= Character
		}
		return Type(Value) . ": " . Description
	}
	if Value is Map
		return "Map"
	if Value is Array
		return "Array"
	return "Object"
}

_JoinParts(parts) {
	s := ""
	for i, p in parts {
		if (i > 1)
			s .= " "
		s .= p
	}
	return s
}

_Enumerate(arr, n) {
	enum := []
	Loop Min(arr.Length, n)
		enum.Push(A_Index)
	return enum
}

; Reads the ENTIRE driver source — every .ahk under the windows/ root except the
; tests/, vendor/, build/ and _generated/ trees — concatenated into one string, so
; source-introspection tests find a function regardless of which infra/ or ui/ file
; the entrypoint decomposition (the entry-point decomposition) moved it into. Function names are unique in
; the driver's global namespace, so the column-0 anchor in _DriverFuncBody still
; resolves to the single definition. Cache only after every selected file was
; read successfully; a transient read failure must not poison later tests.
; One ownership rule for source censuses and include-graph audits. Both path
; separators are accepted so generated user code never changes their scope.
; The AI-off port (ai/graph_off.ahk) redefines runtime names for the other
; include graph; the runtime's definitions are the ones these scans read, and
; test-ahk-ai-runtime-boundary.cjs owns the port.
_DriverIsProductionSource(Path) {
	Path := StrReplace(Path, "\", "/")
	return !RegExMatch(Path, "i)/(tests|vendor|build|_generated)/") && !RegExMatch(Path, "i)/ai/graph_off\.ahk$")
}

; One native census owns the production scope for source consumers. Enumeration
; failure cannot be represented by a successful empty scan.
_DriverProductionSourceCensus(Root := unset) {
	if !IsSet(Root)
		SplitPath(A_ScriptDir, , &Root)
	if !(Root is String) || Root == "" || !DirExist(Root)
		throw ValueError("The production source census requires an existing directory.")
	; Match the filesystem's full/long path before deriving relative identities.
	; Standalone framework consumers cannot depend on a loaded filesystem adapter.
	Size := DllCall("Kernel32\GetFullPathNameW", "Str", Root, "UInt", 0, "Ptr", 0, "Ptr", 0, "UInt")
	if !Size
		throw OSError()
	Full := Buffer(Size * 2)
	Written := DllCall("Kernel32\GetFullPathNameW", "Str", Root, "UInt", Size, "Ptr", Full, "Ptr", 0, "UInt")
	if !Written || Written >= Size
		throw Error("The production source root did not resolve completely.")
	Size := DllCall("Kernel32\GetLongPathNameW", "Ptr", Full, "Ptr", 0, "UInt", 0, "UInt")
	if !Size
		throw OSError()
	Long := Buffer(Size * 2)
	Written := DllCall("Kernel32\GetLongPathNameW", "Ptr", Full, "Ptr", Long, "UInt", Size, "UInt")
	if !Written || Written >= Size
		throw Error("The production source long root did not resolve completely.")
	Root := StrGet(Long)
	Paths := []
	Loop Files, RTrim(Root, "\") . "\*.ahk", "FR" {
		if _DriverIsProductionSource(A_LoopFileFullPath)
			Paths.Push(A_LoopFileFullPath)
	}
	if !Paths.Length
		throw ValueError("The production source census found no authored AHK files.")
	return { Root: Root, Paths: Paths }
}

; The generated constants a source test reads through: "ConfigLeaf.MAX_WORDS" -> "max_words".
_DriverGeneratedConstants() {
	SplitPath(A_ScriptDir, , &Root)
	Text := FileRead(Root . "\_generated\config_keys.ahk", "UTF-8")
	Table := Map()
	Owner := ""
	loop parse, Text, "`n", "`r" {
		if RegExMatch(A_LoopField, "^class (\w+) \{", &Header)
			Owner := Header[1]
		else if RegExMatch(A_LoopField, '^\s*static (\w+) := "([^"]*)"', &Entry)
			Table[Owner . "." . Entry[1]] := Entry[2]
	}
	if (Table.Count == 0)
		throw Error("_DriverGeneratedConstants: _generated\config_keys.ahk declares no constant.")
	return Table
}

; Shows the hotkeys a file creates as AutoHotkey reads a declaration: `#HotIf criterion`, then
; `name:: {` and the code of its handler. A claim about what a hotkey does then holds for its
; behavior, not for the calls that create it (platform/input/created_hotkeys.ahk).
; @param Src {String} One source file, or several.
; @returns {String} The same text, each creating function replaced, in its order, by what it creates.
_DriverHotkeysAsDeclared(Src) {
	if !InStr(Src, "CreatedHotkeys(")
		return Src
	Src := StrReplace(Src, "`r")
	Position := 1
	while RegExMatch(Src, "m)^(\w+Hotkeys)\(\) \{\n((?:(?!\}).*\n)*)\}$", &Table, Position) {
		if !InStr(Table[2], "Keys := CreatedHotkeys(") {
			Position := Table.Pos + Table.Len
			continue
		}
		Shown := _DriverHotkeysOfTable(&Src, Table[2])
		Src := StrReplace(Src, Table[0], Shown, true, &Replaced, 1)
		if Replaced != 1
			throw Error("_DriverHotkeysAsDeclared: " . Table[1] . " was read but not replaced")
		Position := 1
	}
	return Src
}

; @param Src {String} The text the handlers are taken out of.
; @param Body {String} The code of one creating function.
; @returns {String} Its hotkeys, as declarations.
_DriverHotkeysOfTable(&Src, Body) {
	Shown := "", Names := "", Level := "", Position := 1
	; One entry: a group, a list of names, a creation, or any other line.
	Entry := '\t(?:Keys := CreatedHotkeys\((?<Group>.*?)(?:, (?<Level>\d+))?\)|for Name in \[(?<Names>[^\]]*)\](?: `;.*)?|'
		. '\t?Keys\.Create\((?:"(?<Label>[^"]+)"|Name), (?<Handler>.*)\)(?<Comment> `;.*)?|(?<Other>.*))\n'
	while RegExMatch(Body, "A)" . Entry, &Part, Position) {
		Position += Part.Len
		if Part.Names != "" {
			Names := Part.Names
			continue
		}
		if Part.Handler != "" {
			Text := _DriverHotkeyDeclaration(&Src, Part.Label != "" ? '"' . Part.Label . '"' : Names, Part.Handler)
			Shown .= Text == "" ? "" : RTrim(Text, "`n") . Part.Comment . "`n"
		} else if Part.Other != ""
			Shown .= Part.Other . "`n"
		else {
			Asked := Part.Level != "" ? Part.Level : _DriverUsualHotkeyLevel()
			if Level != ""
				Shown .= "#HotIf`n"
			if Asked != Level
				Shown .= "#InputLevel " . Asked . "`n"
			Level := Asked
			Shown .= RTrim("#HotIf " . _DriverHotkeyCriterion(Part.Group)) . "`n"
		}
	}
	if Position <= StrLen(Body)
		throw Error("_DriverHotkeysOfTable: cannot read " . SubStr(Body, Position, 80))
	return Shown . "#HotIf"
}

; @returns {String} The input level a group takes when it names none, read from its class.
_DriverUsualHotkeyLevel() {
	global _DriverDir
	static Level := ""
	if Level == "" {
		if !RegExMatch(FileRead(_DriverProductionFileForClass("CreatedHotkeys", IsSet(_DriverDir) ? _DriverDir : ""), "UTF-8"), "m)^\tstatic LEVEL := (\d+)", &Usual)
			throw Error("_DriverUsualHotkeyLevel: CreatedHotkeys names no usual level")
		Level := Usual[1]
	}
	return Level
}

; @returns {String} The expression a group asks: its own, or the one its named function returns.
_DriverHotkeyCriterion(Group) {
	global _DriverDir
	if !RegExMatch(Group, "^\w+$")
		return RegExReplace(Group, "^\(ThisHotkey\) => ")
	Src := StrReplace(FileRead(_DriverProductionFileForSymbol(Group, IsSet(_DriverDir) ? _DriverDir : ""), "UTF-8"), "`r")
	if !RegExMatch(Src, "m)^" . Group . "\(\*\) \{\n\treturn (.*)\n\}$", &Answer)
		throw Error("_DriverHotkeyCriterion: " . Group . " returns no single expression")
	return Answer[1]
}

; @returns {String} One declaration; "" for the second half of a key remapped to another.
_DriverHotkeyDeclaration(&Src, Names, Handler) {
	Labels := "", Position := 1
	while RegExMatch(Names, '"([^"]+)"', &Name, Position)
		Labels .= Name[1] . "::`n", Position := Name.Pos + Name.Len
	Labels := RTrim(Labels, "`n")
	if RegExMatch(Handler, '^\(ThisHotkey\) => \(SetKeyDelay\(-1\), Send\("\{Blind\}\{(\w+) (DownR|Up)\}"\)\)$', &Remap)
		return Remap[2] == "Up" ? "" : LTrim(Labels, "*") . Remap[1]
	if RegExMatch(Handler, "^\(ThisHotkey\) => (.*)$", &Code)
		return Labels . " " . (Code[1] == "0" ? "return" : Code[1])
	if !RegExMatch(Src, "m)^\Q" . Handler . "\E\(ThisHotkey\) (\{(?: `;.*)?\n(?:(?!\}).*\n)*\})$", &Function)
		return Labels . " " . Handler . "(ThisHotkey)"
	Src := StrReplace(Src, Function[0], "", true, , 1)
	return Labels . (InStr(Labels, "`n") ? "`n" : " ") . Function[1]
}

; A pin on a literal must survive that literal moving to its generated constant,
; as tools/lib/drivers/config-key-tokens.cjs does for the Node gates: each reference reads
; as the quoted string it stands for. A name the table does not hold stays, so a
; misspelt constant still fails its pin, and one inside a string stays as written.
_DriverResolveConstants(Src) {
	Src := _DriverHotkeysAsDeclared(Src)
	; Read on the first reference: a fixture tree of its own holds no generated file.
	static Table := 0
	Out := ""
	Position := 1
	while RegExMatch(Src, "\b(?:ConfigKey|ConfigLeaf|MenuCommand)\.[A-Z][A-Z0-9_]*\b", &Found, Position) {
		if !IsObject(Table)
			Table := _DriverGeneratedConstants()
		Before := SubStr(Src, Found.Pos - 1, 1)
		Quoted := Found.Pos > 1 && (Before == '"' || Before == "'")
		Out .= SubStr(Src, Position, Found.Pos - Position)
			. (Table.Has(Found[0]) && !Quoted ? '"' . Table[Found[0]] . '"' : Found[0])
		Position := Found.Pos + Found.Len
	}
	return Out . SubStr(Src, Position)
}

_DriverSourceConcat() {
	static cache := ""
	if (cache != "")
		return cache
	Combined := ""
	for Path in _DriverProductionSourceCensus().Paths
		Combined .= "`n" . _DriverResolveConstants(FileRead(Path, "UTF-8"))
	cache := Combined
	return cache
}

; Strips every full-line ";"-comment (a line whose first non-whitespace
; character is ";") from Src, preserving all other lines verbatim. Trailing/
; inline comments (a `code ; comment` line) are left whole — full-line prose
; blocks are the common case this guards against. Single source of truth for
; every source-scan test that counts/matches tokens against driver source: a
; naive raw-substring count is fragile against explanatory comments that
; happen to contain the same token as the real code (see suspend-watchdog-
; no-prefix-keywait, where "; native Suspend() never disarms..." comments
; added by the Pattern-1 hardening campaign inflated a raw "Suspend(" count).
_StripFullLineComments(Src) {
	if Src == ""
		return ""
	; Native passes keep the line contract: CR is trimmed around every LF and the
	; text boundaries, and each surviving line ends in LF. `[^\S\n]` stops the
	; leading whitespace from spanning a line, which a bare \s would do.
	Lines := RegExReplace(Trim(Src, "`r"), "\r*\n\r*", "`n") . "`n"
	return RegExReplace(Lines, "m`n)^[^\S\n]*;[^\n]*\n", "")
}

; How a refused exit looks in Ergopti_OnShutdown source.
;
; Five meta-tests assert the ORDER of work inside a refusal branch — release the
; lease, re-arm the retries, and only then decline the exit — and each of them
; needs a marker for "and here it declines". That used to be the literal
; `return 1`, duplicated in five files, so bounding the veto behind
; _LifecycleRefuseShutdown turned five order invariants red at once for a reason
; that had nothing to do with the order they protect. One name, one edit
; (lifecycle-shutdown-veto-unbounded).
global _SHUTDOWN_REFUSAL_MARKER := "return _LifecycleRefuseShutdown("
; Count both legitimate refusal wrappers: ordinary budget admission and the
; stricter native-retirement delegate. The substring marker still identifies
; ordinary refusal branches; the count excludes unrelated or lookalike names.
global _SHUTDOWN_REFUSAL_PATTERN := "m)^\s*return\s+_LifecycleRefuse(?:Shutdown|NativeRetirement)\("

; Returns the whole driver source (see _DriverSourceConcat) with every
; full-line comment stripped. Use for source-scan invariants that count or
; match a token across the ENTIRE driver tree (not just one function body) —
; without this, an explanatory comment anywhere in infra/modules/adapters/ui
; can silently trip a naive substring count. Cached after first use.
_DriverSourceNoComments() {
	static cache := ""
	if (cache != "")
		return cache
	cache := _StripFullLineComments(_DriverSourceConcat())
	return cache
}

; Returns the body (signature through the matching closing brace, full-line
; comments stripped) of a top-level driver function, found across the whole
; driver source. THROWS when no definition exists.
;
; Failing loudly is the whole point: the helper used to return "" for a missing
; function, and `InStr("", Needle)` is 0, so every `Assert(InStr(Body, X) > 0)`
; became `Assert(0 > 0)` — red — while every "must NOT contain" assertion passed
; VACUOUSLY. A rename therefore disarmed hundreds of guarantees instead of
; reporting them. Use _DriverFuncBodyOrEmpty when the absence itself is what the
; test asserts.
_DriverFuncBody(Name) {
	Body := _DriverFuncBodyOrEmpty(Name)
	if (Body == "")
		throw Error("_DriverFuncBody: no definition of '" . Name . "()' anywhere in the driver source — it was renamed, deleted, or its file moved outside the scanned tree. Fix the test's symbol name, or use _DriverFuncBodyOrEmpty if the absence is the assertion.")
	return Body
}

; Same scan as _DriverFuncBody but returns "" instead of throwing when the
; function is absent. Reserved for the handful of tests whose assertion IS the
; absence (e.g. "this dead helper must stay deleted").
; Borrow the immutable snapshot: copying it per name dominates small-body scans.
; Mask only block comments, preserving offsets, line boundaries and literals.
; Native regex skips complete strings/line comments before considering an opener.
_DriverMaskBlockComments(&Src) {
	return _DriverMaskNonCode(&Src, true)
}

; Code-only consumers also exclude quoted data and single-line comments.
; The memo is keyed by the text itself, never by a path, so a rewritten file or
; a mutated fixture is simply a new key and no stale mask can be returned.
_DriverMaskNonCode(&Src, BlockCommentsOnly := false) {
	static Memo := [Map(), Map()], MemoChars := 0
	if BlockCommentsOnly && !InStr(Src, "/*")
		return Src
	Length := StrLen(Src)
	if Length < 1024
		return _DriverComputeNonCodeMask(&Src, BlockCommentsOnly)
	Masks := Memo[BlockCommentsOnly ? 1 : 2]
	; A mask preserves offsets; the length check refuses a key cut short by NUL.
	if Masks.Has(Src) && StrLen(Masks[Src]) == Length
		return Masks[Src]
	Mask := _DriverComputeNonCodeMask(&Src, BlockCommentsOnly)
	; Whole-tree mutants must not accumulate without limit: past the budget a
	; mask is only recomputed, which costs time but cannot change a result.
	if MemoChars + Length <= 100000000 {
		Masks[Src] := Mask
		MemoChars += Length
	}
	return Mask
}

_DriverComputeNonCodeMask(&Src, BlockCommentsOnly) {
	Quote := Chr(34)
	; Atomic runs keep large fixture literals from exhausting the PCRE stack.
	; Escaped delimiters remain separate atoms and cannot close their string.
	Pattern := "'(?:``[\s\S]|[^'``]++)*+'|" . Quote
		. "(?:``[\s\S]|[^" . Quote . "``]++)*+" . Quote
		. "|;[^`r`n]*|(?m:^[ `t]*/\*)"
	Position := 1
	CopiedThrough := 1
	Out := ""
	while RegExMatch(Src, Pattern, &Token, Position) {
		Position := Token.Pos + Token.Len
		if LTrim(Token[0], " `t") == "/*" {
			EndPos := RegExMatch(Src, "m)(?:^[ `t]*\*/|\*/[ `t]*`r?$)", &Closing, Position)
			Position := EndPos ? EndPos + Closing.Len : StrLen(Src) + 1
		} else if BlockCommentsOnly {
			continue
		}
		Out .= SubStr(Src, CopiedThrough, Token.Pos - CopiedThrough)
		Out .= _DriverBlankNonNewlines(SubStr(Src, Token.Pos, Position - Token.Pos))
		CopiedThrough := Position
	}
	return CopiedThrough == 1 ? Src : Out . SubStr(Src, CopiedThrough)
}

; PCRE replaces a supplementary character once, but source positions count its
; two UTF-16 units. Blank spans by native string length to keep aligned offsets.
_DriverBlankNonNewlines(Text) {
	static Blanks := Format("{:4096}", "")
	; Nearly every token is a short one-line string or comment.
	if StrLen(Text) <= 4096 && !InStr(Text, "`n") && !InStr(Text, "`r")
		return SubStr(Blanks, 1, StrLen(Text))
	Out := ""
	Position := 1
	while RegExMatch(Text, "[`r`n]", &Boundary, Position) {
		Width := Boundary.Pos - Position
		if Width
			Out .= Format("{:" . Width . "}", "")
		Out .= Boundary[0]
		Position := Boundary.Pos + Boundary.Len
	}
	Width := StrLen(Text) - Position + 1
	if Width
		Out .= Format("{:" . Width . "}", "")
	return Out
}

_DriverFindFunctionDefinition(&Src, Name, SearchPos := 1, CodeMasked := false) {
	if !RegExMatch(Name, "^[A-Za-z_][A-Za-z0-9_]*$")
		throw ValueError("Invalid driver function name: " . Name)
	if !SearchPos
		return 0
	if !CodeMasked {
		Masked := _DriverMaskNonCode(&Src)
		return _DriverFindFunctionDefinition(&Masked, Name, SearchPos, true)
	}
	Pattern := "im)^[ \t]*" . Name . "\("
	SourceLen := StrLen(Src)
	while RegExMatch(Src, Pattern, &Match, SearchPos) {
		SignatureOpen := InStr(Src, "(", , Match.Pos)
		Depth := 0
		Quote := ""
		Cursor := SignatureOpen
		while Cursor <= SourceLen {
			Ch := SubStr(Src, Cursor, 1)
			if (Quote != "") {
				if (Ch == Chr(96)) {
					Cursor += 2
					continue
				}
				if (Ch == Quote)
					Quote := ""
			} else if (Ch == Chr(34) or Ch == Chr(39)) {
				Quote := Ch
			} else if (Ch == ";") {
				LineEnd := InStr(Src, "`n", , Cursor)
				Cursor := LineEnd > 0 ? LineEnd : SourceLen + 1
				continue
			} else if (Ch == "(") {
				Depth += 1
			} else if (Ch == ")") {
				Depth -= 1
				if (Depth == 0)
					break
			}
			Cursor += 1
		}
		if (Depth == 0) {
			OpenPos := Cursor + 1
			while (OpenPos <= SourceLen
				and InStr(" `t`r`n", SubStr(Src, OpenPos, 1)) > 0)
				OpenPos += 1
			if (SubStr(Src, OpenPos, 1) == "{")
				return { Idx: Match.Pos, OpenPos: OpenPos }
		}
		; A column-zero call is not a definition. Continue after this exact name
		; instead of letting a multiline regex consume through a later function.
		SearchPos := Match.Pos + Max(1, StrLen(Match[0]))
	}
	return 0
}

_DriverFuncBodyOrEmpty(Name) {
	static Cache := _DriverFunctionBodyCache()
	return Cache.Get(Name)
}

; Each instance reads one immutable driver snapshot. Empty source remains
; retryable, matching the loader's first-nonempty snapshot ownership.
; The snapshot is lent by reference: passing it by value copied the whole driver
; source, tens of megabytes, for every body asked.
; @param ReadSource {Func} () => String.
; @param Extract {Func} (&Source, Name) => String.
class _DriverFunctionBodyCache {
	__New(ReadSource := _DriverSourceConcat, Extract := unset) {
		if !IsSet(Extract)
			Extract := _DriverIndexedBodyExtractor()
		if !HasMethod(ReadSource, "Call") || !HasMethod(Extract, "Call")
			throw TypeError("Driver source cache ports must be callable")
		this.ReadSource := ReadSource
		this.Extract := Extract
		this.BodyOf := 0
		this.Bodies := Map()
		this.Bodies.CaseSense := "Off"
	}

	Get(Name) {
		if this.Bodies.Has(Name)
			return this.Bodies[Name]
		if !this.BodyOf {
			Snapshot := this.ReadSource.Call()
			Source := _DriverMaskBlockComments(&Snapshot)
			Extract := this.Extract
			if Source == ""
				return Extract.Call(&Source, Name)
			this.BodyOf := (Symbol) => Extract.Call(&Source, Symbol)
		}
		BodyOf := this.BodyOf
		return this.Bodies[Name] := BodyOf(Name)
	}
}

; The owning body cache supplies one immutable nonempty source. Index candidate
; starts only: a column-zero call still needs the existing signature validator.
class _DriverIndexedBodyExtractor {
	__New() {
		this.Offsets := 0
	}

	Call(&Src, Name) {
		if Src == ""
			return _DriverExtractFunctionBody(&Src, Name)
		if !IsObject(this.Offsets) {
			Code := _DriverMaskNonCode(&Src)
			Offsets := Map()
			Offsets.CaseSense := "Off"
			Position := 1
			while RegExMatch(Code, "m)^[ \t]*([A-Za-z_][A-Za-z0-9_]*)\(", &Found, Position) {
				if !Offsets.Has(Found[1])
					Offsets[Found[1]] := Found.Pos
				Position := Found.Pos + Found.Len
			}
			; Capture and borrow one immutable code mask, without copying it per name.
			this.Find := (Symbol, Start) => _DriverFindFunctionDefinition(&Code, Symbol, Start, true)
			this.Offsets := Offsets
		}
		Definition := this.Find.Call(Name, this.Offsets.Get(Name, 0))
		return _DriverExtractDefinedBody(&Src, Definition)
	}
}

_DriverExtractFunctionBody(&Src, Name, SearchPos := 1, CommentsMasked := false) {
	if !CommentsMasked {
		Masked := _DriverMaskBlockComments(&Src)
		return _DriverExtractFunctionBody(&Masked, Name, SearchPos, true)
	}
	; Match a definition, not a same-named column-zero call. The scanner balances
	; nested parameter expressions and quoted parentheses before requiring the
	; opening brace immediately after the real outer close.
	Definition := _DriverFindFunctionDefinition(&Src, Name, SearchPos)
	return _DriverExtractDefinedBody(&Src, Definition)
}

; Definition positions come from the code mask; returned text retains literals.
_DriverExtractDefinedBody(&Src, Definition) {
	if !IsObject(Definition)
		return ""
	Idx := Definition.Idx
	OpenPos := Definition.OpenPos
	if (!OpenPos)
		return ""
	depth := 0
	i := OpenPos
	Len := StrLen(Src)
	BodyEnd := Len
	Quote := ""
	while (i <= Len) {
		ch := SubStr(Src, i, 1)
		if (Quote != "") {
			; AHK uses the backtick escape inside both quote styles. The escaped
			; byte cannot close the string or alter brace depth.
			if (ch == Chr(96)) {
				i += 2
				continue
			}
			if (ch == Quote)
				Quote := ""
		} else if (ch == Chr(34) or ch == Chr(39)) {
			Quote := ch
		} else if (ch == ";") {
			; Inline comments may document literal `{` / `}` examples. They are
			; not syntax and must not make the extracted body absorb siblings.
			LineEnd := InStr(Src, "`n", , i)
			i := LineEnd > 0 ? LineEnd : Len + 1
			continue
		} else if (ch == "{")
			depth++
		else if (ch == "}") {
			depth--
			if (depth <= 0) {
				BodyEnd := i
				break
			}
		}
		i++
	}
	Body := SubStr(Src, Idx, BodyEnd - Idx + 1)
	return _StripFullLineComments(Body)
}

; Whether a file is a test's private runner: a dot file, there for seconds while
; it runs in another process. Read, it would double whatever a scan counts.
_DriverIsPrivateRunner(FileName) => SubStr(FileName, 1, 1) == "."

; The name of a private runner. A tool that runs this suite in several Windows at
; once says who owns it: a process id then means nothing to the others
; (private-runners.cjs of the test tools).
; @param Purpose {String} What the copy is for, in lower case.
; @param Id {String} "process id_tick_random" of the test that makes it.
_TestPrivateRunnerName(Purpose, Id) {
	Owner := EnvGet("ERGOPTI_TEST_RUN_OWNER")
	return ".ergopti_" . Purpose . "_child_" . (Owner == "" ? "" : Owner . "_") . Id . ".ahk"
}

; Deletes the private runners whose test never came back to do it: its process was
; stopped, or the machine was. One whose process lives is another run's, and one
; with an owner is that tool's.
; @param Folder {String} The folder of run_all.ahk.
; @param IsAlive {Func} Whether a process id is taken.
; @returns {Array} The names deleted.
_TestPrivateRunnersSweep(Folder := A_ScriptDir, IsAlive := ProcessExist) {
	Deleted := []
	Loop Files, Folder . "\.ergopti_*_child_*.ahk", "F" {
		if RegExMatch(A_LoopFileName, "^\.ergopti_[a-z_]+_child_(\d+)_\d+_\d+\.ahk$", &Runner) && !IsAlive(Integer(Runner[1]))
			Deleted.Push(A_LoopFileName)
	}
	for Name in Deleted {
		; A run started at the same moment may delete it first.
		try FileDelete(Folder . "\" . Name)
		catch OSError {
			if FileExist(Folder . "\" . Name)
				throw
		}
	}
	return Deleted
}

; Reads every .ahk under a windows/-relative directory (recursive), concatenated
; into one string. Use for source-introspection tests that scan a specific
; module's files (e.g. "core/ui/ui/tooltip") regardless of how that module is internally
; split into sub-files. RelDir uses forward slashes.
;
; THROWS when any selected file is unreadable or the directory holds no .ahk
; file. The directory name is the one
; thing this helper hardcodes, so a rename is exactly what it must catch: a
; silent "" here turned every downstream "must NOT contain" assertion into a
; vacuous pass, while test-no-pinned-source-reads.cjs certified the caller as
; move-resilient precisely BECAUSE it used this helper.
_DriverDirConcat(RelDir) {
	SplitPath(A_ScriptDir, , &Root)   ; A_ScriptDir = windows/tests  ->  Root = windows
	Dir := Root . "\" . StrReplace(RelDir, "/", "\")
	Combined := ""
	Loop Files, Dir . "\*.ahk", "FR" {
		if !_DriverIsPrivateRunner(A_LoopFileName)
			Combined .= "`n" . _DriverResolveConstants(FileRead(A_LoopFileFullPath, "UTF-8"))
	}
	if (Combined == "")
		throw Error("_DriverDirConcat: '" . RelDir . "' holds no readable .ahk file — the directory was renamed, moved or emptied. Update the test's directory name; do not let it scan nothing.")
	return Combined
}

; Reads several windows/-relative directories with _DriverDirConcat, in order.
; The structure plan writes it when a step scatters a directory a test scans:
; the directory (while it keeps files) and the new homes of the files that left
; it, so the scan still reads every file it read before the move. Each one must
; hold a readable .ahk file, as for _DriverDirConcat.
; @param RelDirs {String*} One or more directories, forward slashes.
; @returns {String} Their sources, concatenated.
_DriverDirsConcat(RelDirs*) {
	if RelDirs.Length == 0
		throw ValueError("_DriverDirsConcat needs at least one directory.")
	Combined := ""
	for RelDir in RelDirs
		Combined .= _DriverDirConcat(RelDir)
	return Combined
}

; Reads ONE production file by its name, wherever the tree holds it, for a test
; whose claim is about that whole file (a single-file absence assertion that a
; directory-wide scan would weaken). A move between directories cannot break it;
; a rename, a missing file or a second file of that name throws, because each of
; those would otherwise leave the test scanning the wrong text or nothing.
; @param FileName {String} Base name, such as "logger.ahk".
; @returns {String} The file's content.
_DriverFileSource(FileName) {
	static ByName := 0
	if !IsObject(ByName) {
		Found := Map()
		Found.CaseSense := "Off"
		for Path in _DriverProductionSourceCensus().Paths {
			SplitPath(Path, &Name)
			Found[Name] := Found.Has(Name) ? "" : Path
		}
		ByName := Found
	}
	if !ByName.Has(FileName)
		throw Error("_DriverFileSource: no production file is named '" . FileName . "': it was renamed or deleted. Update the test.")
	if (ByName[FileName] == "")
		throw Error("_DriverFileSource: several production files are named '" . FileName . "'. Read it by a symbol it defines instead.")
	return _DriverResolveConstants(FileRead(ByName[FileName], "UTF-8"))
}

; Reads the ONE production file that defines a function, for a test whose claim
; is about that whole file when its base name is not unique in the driver (two
; layout.ahk once a structure step gave the Layout menu that name). A move or a
; rename of the file cannot break it; a second definition throws.
; @param Name {String} A function the file defines, such as "DeadKey".
; @returns {String} The file's content.
_DriverSymbolFileSource(Name) {
	return _DriverResolveConstants(FileRead(_DriverProductionFileForSymbol(Name), "UTF-8"))
}

; The ONE production file that declares a top-level class, for a source that
; holds no function to find it by (a constants class). A second declaration
; throws, like the function lookup.
; @param Name {String} The class name, such as "KeystatsConst".
; @returns {String} Absolute path of the unique declaring file.
_DriverProductionFileForClass(Name, Root := "") {
	if !(Name is String) || !RegExMatch(Name, "^[A-Za-z_][A-Za-z0-9_]*$")
		throw ValueError("Invalid production class name.")
	if Root == ""
		SplitPath(A_ScriptDir, , &Root)
	Matches := []
	Loop Files, Root . "\*.ahk", "FR" {
		if !_DriverIsProductionSource(A_LoopFileFullPath)
			continue
		Code := FileRead(A_LoopFileFullPath, "UTF-8")
		if !InStr(Code, Name)
			continue
		Pos := 1
		while Pos := RegExMatch(Code, "m)^class\s+" . Name . "\b", , Pos) {
			Matches.Push(A_LoopFileFullPath)
			Pos += 1
		}
	}
	if Matches.Length == 0
		throw Error("No production declaration for class '" . Name . "'.")
	if Matches.Length != 1
		throw Error("Multiple production declarations for class '" . Name . "': " . Matches.Length . ".")
	return Matches[1]
}

; Reads the ONE production file that declares a class (see above).
; @param Name {String} The class name.
; @returns {String} The file's content.
_DriverClassFileSource(Name) {
	return _DriverResolveConstants(FileRead(_DriverProductionFileForClass(Name), "UTF-8"))
}

; Export a callable reference for fragment tests. AHK's isolated #Warn pass
; cannot resolve a global function supplied by the runner's preceding include;
; fragment functions can declare this variable global without suppressing an
; actual missing-helper failure at runtime.
global _DriverDirConcatFn := _DriverDirConcat





; ==============================
; ==============================
; ======= 3/ Test runner =======
; ==============================
; ==============================

; Register a test. ``Callback`` must be a 0-arg callable; it receives no
; setup/teardown — tests should be self-contained.
Test(Name, Callback, Interactive := false) {
	global TEST_REGISTRY, _TEST_RUN_STARTED
	if _TEST_RUN_STARTED
		throw Error("Tests cannot be registered after execution starts.")
	; The registering file decides the module shard (see _TestShardGroup).
	TEST_REGISTRY.Push({ name: Name, callback: Callback, interactive: Interactive,
		file: Error("", -1).File })
}

; Keep excluded cases outside the execution plan, with explicit diagnostics;
; they must never contribute a fabricated successful result to the TAP footer.
; Test categories for CI: each Windows unit runner executes one category with
; --module=<name>, so a red job names the kind of test that broke. A test
; belongs to the first category whose pattern matches its registering file
; (relative to tests/, lower case); categories follow the domain folders of
; unit/ (which mirror the driver tree). There is no catch-all: a file that no
; category declares fails every --module run and the partition test, so a new
; folder must join or add a category. A category is split only when one runner
; would be far too long, and then by sub-domain with a name that says it.
; unit/test_updater.ahk, unit/updater/ and unit/test_config_scope_manifest.ahk
; keep their flat paths.
global TEST_MODULE_GROUPS := [
	; Source-scanning meta tests of the whole driver.
	["meta", "^meta/"],
	; Local LLM server panel (view preparation, discovery, panel actions).
	["llm-server-panel", "^unit/ai/servers/test_local_server_panel"],
	; Every other local and managed LLM server test: sharing, publication, Ollama.
	["llm-servers", "^unit/ai/servers/"],
	; The rest of the LLM module: prediction, menus, API clients.
	["llm", "^unit/ai/"],
	; Configuration version transitions.
	["config-transition", "^unit/settings/engine/transition/"],
	; Whole-configuration scope: global scope, recommended restore, scope manifest, menus.
	["config-scope-global", "^unit/settings/engine/scope/test_(global_config_scope|restore_recommended_no_confirm|menus|shortcuts)\.ahk$|^unit/test_config_scope_manifest\.ahk$"],
	; Per-feature configuration scope: hotstrings, tap-hold, personal files.
	["config-scope-features", "^unit/settings/engine/scope/"],
	; Configuration storage, TOML, the updater and the backup file.
	["config-updater", "^unit/settings/engine/|^unit/core/text/toml/|^unit/updater/engine/|^unit/updater/|^unit/backup/|^unit/test_updater\.ahk$"],
	; Hotstrings (with their keyboard layout expander), dynamic hotstrings, the
	; dictionary layer and shortcuts.
	["hotstrings-shortcuts", "^unit/(hotstrings|dictionary|shortcuts/engine(?!/take_note/))/"],
	; Keyboard remapping, layouts, gestures and the Take note action a gesture runs.
	["keymap-gestures", "^unit/(keyboard/engine|layouts/engine|shortcuts/engine/take_note|gestures)/"],
	; Keystats capture, storage and metrics.
	["keystats", "^unit/metrics/"],
	; User interface: menus, windows, widgets, onboarding, tooltips, healthcheck.
	["ui", "^unit/(ui|menu|ai|apps|diagnostics/ui|onboarding|widgets)/|^unit/keyboard/test_caps_word_auto_off_submenu\.ahk$"],
	; Every feature under every class of OS keyboard layout (unit/layout_matrix).
	["layout-matrix", "^unit/layout_matrix/"],
	; Adapters, platform services, shared infrastructure and the test runner.
	["core", "^unit/(adapters|platform|infra|suite|core|settings|tray|ai|apps|clipboard|diagnostics|onboarding|layouts|metrics|shortcuts|tap_hold|updater)/"]
]

; The test category of a registering test file; a file no category declares is refused.
_TestModuleOf(File) {
	global TEST_MODULE_GROUPS
	Relative := _TestFileKey(File)
	for Group in TEST_MODULE_GROUPS {
		if RegExMatch(Relative, Group[2])
			return Group[1]
	}
	throw Error("No test category declares " . Relative . "; add it to TEST_MODULE_GROUPS.")
}

; Runs the selection backwards when Reverse is set. A test that silently
; relies on state an earlier test left behind then runs before that test and
; fails, which is how --reverse finds order-dependent tests.
_SelectReversed(Tests, Reverse) {
	if !Reverse
		return Tests
	Reversed := []
	loop Tests.Length
		Reversed.Push(Tests[Tests.Length - A_Index + 1])
	return Reversed
}

; Runs the selection in the order of a seed, so an order that turns a test red
; can be replayed. The Park-Miller generator of the Lua runners (runner_files.lua).
_SelectShuffled(Tests, Seed) {
	if !Seed
		return Tests
	Shuffled := Tests.Clone()
	State := Seed
	loop Shuffled.Length - 1 {
		Index := Shuffled.Length - A_Index + 1
		State := Mod(State * 16807, 2147483647)
		Other := Mod(State, Index) + 1
		Held := Shuffled[Index], Shuffled[Index] := Shuffled[Other], Shuffled[Other] := Held
	}
	return Shuffled
}

; Keeps the tests of one module group; an empty name keeps every test.
_SelectModule(Tests, Module) {
	global TEST_MODULE_GROUPS
	if Module == ""
		return Tests
	Known := false
	for Group in TEST_MODULE_GROUPS
		Known := Known || Group[1] == Module
	if !Known
		throw ValueError("Unknown test module group: " . Module)
	Selected := []
	for Entry in Tests {
		if _TestModuleOf(Entry.file) == Module
			Selected.Push(Entry)
	}
	return Selected
}

; Keeps the tests named in a UTF-8 file (one name per line), in registry order,
; to replay an exact sequence such as the tests that ran before a failure.
_SelectListed(Tests, ListFile, InListOrder := false) {
	if ListFile == ""
		return Tests
	Wanted := Map(), Order := []
	loop parse, FileRead(ListFile, "UTF-8"), "`n", "`r" {
		if A_LoopField != "" && !Wanted.Has(A_LoopField)
			Wanted[A_LoopField] := true, Order.Push(A_LoopField)
	}
	Selected := []
	Matched := Map()
	for Entry in Tests {
		if Wanted.Has(Entry.name) {
			Selected.Push(Entry)
			if !Matched.Has(Entry.name)
				Matched[Entry.name] := []
			Matched[Entry.name].Push(Entry)
		}
	}
	Listed := []
	for Name in Order {
		if !Matched.Has(Name)
			throw ValueError("Unknown test listed for replay: " . Name)
		Listed.Push(Matched[Name]*)
	}
	return InListOrder ? Listed : Selected
}

; The path of a registering test file below windows/tests/, lowercase with
; forward slashes, the spelling --files lists use. A test a module keeps in its
; own folder has the name it would have here: packages/<group>/<module>/tests/
; windows/unit/ is unit/<module>/.
_TestFileKey(File) {
	Relative := StrLower(StrReplace(File, "\", "/"))
	if RegExMatch(Relative, "/packages/[^/]+/([^/]+)/tests/windows/unit/(.+)$", &Kept)
		return "unit/" . StrReplace(Kept[1], "-", "_") . "/" . Kept[2]
	if Position := InStr(Relative, "/windows/tests/")
		Relative := SubStr(Relative, Position + StrLen("/windows/tests/"))
	return Relative
}

; Keeps the tests registered by the files named in a UTF-8 file (one path below
; windows/tests/ per line), in registry order. verify-change runs the test files
; of the features a change touches this way. A listed file that does not exist
; is refused: a typo or a moved file must not shrink the run silently. A file
; that only registers interactive cases, or only holds helpers, selects nothing.
_SelectFiles(Tests, FilesList) {
	if FilesList == ""
		return Tests
	Wanted := Map()
	loop parse, FileRead(FilesList, "UTF-8"), "`n", "`r" {
		Line := Trim(A_LoopField, " `t`r`n" . Chr(0xFEFF))
		if Line != ""
			Wanted[_TestFileKey(Line)] := true
	}
	if Wanted.Count == 0
		throw ValueError("The --files list names no test file: " . FilesList)
	SplitPath(A_LineFile, , &TestsDir)
	; Named at run time: a child script that includes this framework alone has no list
	; of the modules' tests, and #Warn would stop it on the missing function.
	IsKept := "IsModuleTest"
	for Key in Wanted {
		if !FileExist(TestsDir . "\" . StrReplace(Key, "/", "\")) && !%IsKept%(Key)
			throw ValueError("A --files entry names no test file: " . Key)
	}
	Selected := []
	for Entry in Tests {
		if Wanted.Has(_TestFileKey(Entry.file))
			Selected.Push(Entry)
	}
	return Selected
}

; Admit every replay name against the full registry before applying optional
; intersections. Known tests outside a requested module or filter remain valid.
_SelectRunTests(Registry, Filter, Module, ListFile, AllowInteractive, Reverse, &Excluded, &UnmodularCount) {
	global _AHK_LIST_ORDER
	Listed := _SelectListed(Registry, ListFile, _AHK_LIST_ORDER)
	Selected := _SelectTests(Listed, Filter, AllowInteractive, &Excluded)
	UnmodularCount := Selected.Length
	return _SelectReversed(_SelectModule(Selected, Module), Reverse)
}

_SelectTests(Registry, Filter, AllowInteractive, &Excluded) {
	Selected := []
	Excluded := []
	for Entry in Registry {
		if !_FilterMatches(Entry.name, Filter)
			continue
		if Entry.interactive && !AllowInteractive
			Excluded.Push(Entry)
		else
			Selected.Push(Entry)
	}
	return Selected
}

; True when ``Name`` should run under the active ``--only`` filter. An empty
; filter matches every test; otherwise the match is a case-insensitive substring,
; so a distinctive slug (e.g. a trailing "(my-slug)") selects a single test.
_FilterMatches(Name, Filter) {
	return (Filter == "" || InStr(Name, Filter) > 0)
}

; Returns "file:line" for the first stack frame OUTSIDE test_framework.ahk — the
; failing test's own call site, rather than the assert helper that threw. AHK
; stack lines look like ``C:\...\test_foo.ahk (123) : [Func] <source>``. Returns
; "" when no such frame is found (the stack format varies by AHK build) so the
; caller can fall back to the raw throw location.
_TestCallSite(StackText) {
	if (StackText == "")
		return ""
	for Line in StrSplit(StackText, "`n", "`r") {
		if !RegExMatch(Line, "^\s*(.+?)\s+\((\d+)\)", &m)
			continue
		if (InStr(m[1], "test_framework.ahk") || m[1] == "")
			continue
		SplitPath(m[1], &FileName)
		return FileName . ":" . m[2]
	}
	return ""
}

; Path of the TAP results file. CI/tooling can provide a unique destination so
; parallel suites never validate another process's canonical result file.
; One receipt selection policy serves ordinary and E2E runner owners.
; @param DefaultPath Legacy destination when no explicit request is present.
; @returns {String} Exact requested path or the owner's default destination.
_TestResultsPath(DefaultPath) {
	Requested := EnvGet("ERGOPTI_AHK_RESULTS_FILE")
	return Requested != "" ? Requested : DefaultPath
}

global TEST_RESULTS_CANONICAL := _TestResultsPath(A_Temp . "\ergopti_test_results.txt")
global TEST_RESULTS_FILE := TEST_RESULTS_CANONICAL
global _TEST_RESULTS_INITIALIZED_PATH := ""


; Entry owners select their receipt before bootstrap; library includes stay inert.
; Standalone RunTests uses the same owner, preserving legacy PID publication.
_TestResultsBeginRun() {
	global TEST_RESULTS_FILE, TEST_RESULTS_CANONICAL
	; An explicit launch path owns live progress as well as terminal results.
	; Legacy ordinary runs still publish through their per-process sidecar.
	if (TEST_RESULTS_FILE = TEST_RESULTS_CANONICAL && EnvGet("ERGOPTI_AHK_RESULTS_FILE") = "") {
		TEST_RESULTS_FILE := A_Temp . "\ergopti_test_results_"
			. DllCall("GetCurrentProcessId") . ".txt"
	}
	return _TestResultsInitializeOrExit(TEST_RESULTS_FILE)
}

; Entry-point initialization precedes the main runner's general error handler.
; A failed receipt must terminate headlessly even if stderr is also refused.
_TestResultsInitializeOrExit(Path, ErrorOutputFn := unset, ExitFn := unset) {
	try {
		_TestResultsInitialize(Path)
		return true
	} catch as Failure {
		InitializationErrorCode := HasProp(Failure, "Number") ? Failure.Number : 0
		Message := "not ok 0 - FATAL TAP INITIALIZATION ERROR: " . Type(Failure)
			. "|" . InitializationErrorCode . ": " . Failure.Message . "`r`n"
		try {
			if IsSet(ErrorOutputFn)
				ErrorOutputFn.Call(Message)
			else
				FileAppend(Message, "**")
		} finally {
			if IsSet(ExitFn)
				ExitFn.Call(1)
			else
				ExitApp(1)
		}
		return false
	}
}
; A selected destination is initialized before bootstrap progress, once only.
; Keeping the same file prevents a retained CI reader from observing an old inode
; or losing its consumed bootstrap cursor when the TAP plan starts.
_TestResultsInitialize(Path, OpenFn := unset) {
	global _TEST_RESULTS_INITIALIZED_PATH
	if !(Path is String) || Path == ""
		throw TypeError("Invalid TAP receipt destination.")
	if (_TEST_RESULTS_INITIALIZED_PATH = Path)
		return
	_TestResultsWrite(Path, "", true, OpenFn?)
	_TEST_RESULTS_INITIALIZED_PATH := Path
}

; FileAppend opens exclusively in AHK v2. A string FileOpen mode shares access
; with the CI reader. Direct raw I/O checks actual completed bytes, including BOM.
_TestResultsWrite(Path, Text, Reset := false, OpenFn := unset, WriteFn := unset) {
	if !(Path is String) || Path == "" || !(Text is String)
		throw TypeError("Invalid TAP receipt destination or text.")
	Opened := IsSet(OpenFn) ? OpenFn.Call(Path, Reset ? "w" : "a", "UTF-8-RAW")
		: FileOpen(Path, Reset ? "w" : "a", "UTF-8-RAW")
	try {
		Prefix := (Reset || Opened.Length == 0) ? 3 : 0
		TextBytes := StrPut(Text, "UTF-8") - 1
		Count := Prefix + TextBytes
		Bytes := Buffer(Count + 1, 0)
		if Prefix {
			NumPut("UChar", 239, "UChar", 187, "UChar", 191, Bytes)
		}
		StrPut(Text, Bytes.Ptr + Prefix, TextBytes + 1, "UTF-8")
		Written := IsSet(WriteFn) ? WriteFn.Call(Opened, Bytes, Count)
			: _TestResultsNativeWrite(Opened, Bytes, Count)
		if !(Written is Integer) || Written != Count
			throw Error("The TAP receipt write was incomplete (" . Written . "/" . Count . " bytes).")
	} finally {
		Opened.Close()
	}
}


; File.RawWrite can buffer data and report acceptance before the native write.
; This unbuffered boundary keeps sharing failures and short writes observable.
_TestResultsNativeWrite(Opened, Bytes, Count) {
	Written := 0
	Succeeded := DllCall("Kernel32\WriteFile", "Ptr", Opened.Handle, "Ptr", Bytes,
		"UInt", Count, "UInt*", &Written, "Ptr", 0, "Int")
	NativeError := A_LastError
	if !Succeeded
		throw OSError(NativeError, "The TAP receipt native write was refused")
	return Written
}

; Persist each observation before optional console output. A refused disk write
; must stop the runner instead of publishing a successful but incomplete receipt.
_TestPrint(Line) {
	global TEST_RESULTS_FILE
	_TestResultsWrite(TEST_RESULTS_FILE, Line . "`r`n")
	try FileAppend(Line . "`r`n", "*")
}

; Resolve only the declared Integer zero default; a string zero is not an owner.
_TestPlanClassifier(ModuleOf) {
	if (ModuleOf is Integer) && ModuleOf == 0
		return _TestModuleOf
	if !HasMethod(ModuleOf, "Call")
		throw TypeError("The test plan classifier must be callable.")
	return ModuleOf
}

; Build all metadata before writing a plan so a refused owner leaves no partial file.
_TestBuildPlan(Entries, ModuleOf := 0) {
	Classifier := _TestPlanClassifier(ModuleOf)
	Plan := ""
	for Entry in Entries {
		Group := Classifier.Call(Entry.file)
		if !(Group is String) || Trim(Group) == "" || RegExMatch(Group, "[\t\r\n]")
			throw TypeError("The test plan classifier must return one nonempty field.")
		Plan .= Group . "`t" . Entry.file . "`t" . Entry.name . "`n"
	}
	return Plan
}

; Execute every registered test, print TAP-style results and exit with
; code 0 (all green) or 1 (any failure). Designed to be called from the
; bottom of ``run_all.ahk`` after every test file has been #Included.
; When --dry-run is passed on the command line, exits immediately after
; printing the plan line so the CI warning-check step stays fast.
; The optional callable classifies plan metadata only; Integer zero retains
; the canonical unit shard owner, independent of any other runner profile.
RunTests(PlanModuleOf := 0) {
	global TEST_REGISTRY, TEST_PASS_COUNT, TEST_FAIL_COUNT, _AHK_DRY_RUN, _AHK_ONLY_FILTER
	global TEST_NOT_EXECUTED_COUNT, TEST_NOT_EXECUTED_MARKER
	global TEST_RESULTS_FILE, TEST_RESULTS_CANONICAL
	global _AHK_INTERACTIVE, _AHK_MODULE, _AHK_LIST_FILE, _AHK_FILES_LIST, _AHK_DUMP_PLAN, _AHK_REVERSE, _AHK_SHUFFLE
	global _TEST_RUN_STARTED
	if _TEST_RUN_STARTED
		throw Error("The test runner has already started.")
	PlanClassifier := _TestPlanClassifier(PlanModuleOf)
    if (A_IsCritical != 0) {
        throw Error("RunTests started with A_IsCritical=" . A_IsCritical)
    }
	; Close registration before receipt I/O or selection can dispatch a callback.
	_TEST_RUN_STARTED := true
	ReplayCommand := _TestReplayCommand(A_AhkPath, A_ScriptFullPath, A_Args)
	if !IsSet(_AHK_DRY_RUN)
		_AHK_DRY_RUN := false
	if !IsSet(_AHK_ONLY_FILTER)
		_AHK_ONLY_FILTER := ""
	_TestResultsBeginRun()
	; Apply the optional --only <substr> filter. The plan line (1..N) and the run
	; loop both operate on the selected subset so a filtered run is a valid, fast
	; replay of a single failing test.
	ActiveTests := _SelectRunTests(TEST_REGISTRY, _AHK_ONLY_FILTER, _AHK_MODULE, _AHK_LIST_FILE,
		_AHK_INTERACTIVE, _AHK_REVERSE, &Excluded, &UnmodularCount)
	ActiveTests := _SelectShuffled(_SelectFiles(ActiveTests, _AHK_FILES_LIST), _AHK_SHUFFLE)
	if _AHK_DUMP_PLAN != "" {
		Plan := _TestBuildPlan(ActiveTests, PlanClassifier)
		FileAppend(Plan, _AHK_DUMP_PLAN, "UTF-8")
	}
	_TestPrint("1.." . ActiveTests.Length)
	for Entry in Excluded
		_TestPrint("# excluded (requires --interactive): " . Entry.name)
	if (_AHK_ONLY_FILTER != "")
		_TestPrint("# --only " . _AHK_ONLY_FILTER . " - " . ActiveTests.Length
			. " of " . TEST_REGISTRY.Length . " test(s) selected.")
	if (_AHK_MODULE != "")
		_TestPrint("# --module " . _AHK_MODULE . " - "
			. ActiveTests.Length . " of " . UnmodularCount . " test(s) selected.")
	if (_AHK_FILES_LIST != "")
		_TestPrint("# --files - " . ActiveTests.Length . " of " . TEST_REGISTRY.Length . " test(s) selected.")
	if _AHK_REVERSE
		_TestPrint("# --reverse - the selected tests run in reverse registry order.")
	if _AHK_SHUFFLE
		_TestPrint("# --shuffle=" . _AHK_SHUFFLE . " - the selected tests run in the order of this seed.")
	if (_AHK_DRY_RUN) {
		_TestPrint("# dry-run - skipping execution.")
		_TestResultsPublishOrExit()
		ExitApp(0)
	}
	if (ActiveTests.Length == 0) {
		_TestPrint("# no test matched --only " . _AHK_ONLY_FILTER . ".")
		_TestResultsPublishOrExit()
		ExitApp(1)
	}
	Index := 0
	NotExecuted := []
	for TestEntry in ActiveTests {
		Index += 1
		_TestPrint("RUNNING " . Index . "/" . ActiveTests.Length . " - " . TestEntry.name)
		Status := "ok"
		Detail := ""
		StartedMs := _TestClockMs()
		AuxMark := _TestLlmAuxMark()
		if TEST_STATE_PUT_BACK
			TEST_STATE_PUT_BACK.Call()
		ResidueMark := _TestResidueHeld()
		try {
			try TestEntry.callback.Call()
			finally {
				; A throwing callback must release its thread-scoped Critical state
				; before reporting failure or running any following test/timer.
				LeakedCritical := A_IsCritical != 0
				if LeakedCritical
					Critical("Off")
				DurationMs := _TestClockMs() - StartedMs
			}
			if LeakedCritical
				throw Error("Test LEAKED Critical: " . TestEntry.name)
			LeakedWorkers := _TestLlmAuxLeaked(AuxMark)
			if LeakedWorkers != ""
				throw Error("Test LEFT an LLM worker in flight (" . LeakedWorkers . "): " . TestEntry.name)
		} catch Any as e {
			if e is TestNotExecutedSignal {
				Status := "not executed"
				Detail := TEST_NOT_EXECUTED_MARKER . e.Message
			} else {
				Status := "not ok"
				if e is Error {
					; Point [file:line] at the test's own call site, not the assert helper
					; in test_framework.ahk where the throw physically happened.
					Site := ""
					try Site := _TestCallSite(e.Stack)
					if (Site == "") {
						SplitPath(e.File, &EFileName)
						Site := EFileName . ":" . e.Line
					}
					Detail := " — " . e.Message . " [" . Site . "]"
				} else
					Detail := " — callback threw " . _TestThrownValueDescription(e)
			}
		}
		; Asked of a failed test too: its failure would otherwise turn others red.
		LeftResidue := _TestResidueLeft(ResidueMark, _TestResidueHeld())
		if LeftResidue != "" {
			Status := "not ok"
			Detail .= " — Test LEFT process state behind (" . LeftResidue . ")"
		}
		if (Status == "ok") {
			TEST_PASS_COUNT += 1
		} else if (Status == "not executed") {
			TEST_NOT_EXECUTED_COUNT += 1
			NotExecuted.Push(TestEntry.name . Detail)
		} else {
			TEST_FAIL_COUNT += 1
		}
		; TAP spells a case that did not run as an ok line with a SKIP directive;
		; the marker keeps it out of every pass count.
		; A result is one line. The others of a failure, where a child says why it refused,
		; were lost, and a report of results among them was read as this run's own: the red
		; test passed and two that had passed were blamed.
		Detail := RegExReplace(Detail, "\s*[\r\n]\s*", " | ")
		_TestPrint((Status == "not executed" ? "ok" : Status) . " " . Index . " - " . TestEntry.name . Detail)
		_TestPrint("# duration_ms " . Index . " " . Format("{:.3f}", DurationMs))
		; Preserve the actual owner's supported selection, including isolated runners.
		if (Status == "not ok")
			_TestPrint("#   replay: " . ReplayCommand)
	}
	if NotExecuted.Length {
		_TestPrint("# NOT EXECUTED on this host: " . NotExecuted.Length . " case(s), none counted as passed:")
		for Line in NotExecuted
			_TestPrint("#   " . Line)
	}
	_TestPrint("# " . TEST_PASS_COUNT . " passed, " . TEST_FAIL_COUNT . " failed"
		. (TEST_NOT_EXECUTED_COUNT ? ", " . TEST_NOT_EXECUTED_COUNT . " not executed" : "") . ".")
	_TestResultsPublishOrExit()
	ExitApp(TEST_FAIL_COUNT > 0 ? 1 : 0)
}

; Build a PowerShell invocation without interpolating paths or selection values.
_TestReplayCommand(Interpreter, Entry, Arguments) {
	if !(Arguments is Array)
		throw TypeError("Runner replay arguments must be an Array.")
	if !(Interpreter is String) || Interpreter == "" || !(Entry is String) || Entry == ""
		throw TypeError("Runner replay requires an interpreter and entry path.")
	Operands := [Interpreter, Entry]
	for Argument in Arguments
		Operands.Push(Argument)
	Command := "&"
	for Operand in Operands {
		if !(Operand is String)
			throw TypeError("Runner replay operands must be strings.")
		Command .= " '" . StrReplace(Operand, "'", "''") . "'"
	}
	return Command
}

; How many scenarios hold every timer back now (TestTimersHold).
global TEST_TIMERS_HELD := 0

; Runs a wait for a timer, which timers held back would never end.
; @param Wait {Func}
TestTimersAwait(Wait) {
	global TEST_TIMERS_HELD
	Thread("NoTimers", false)
	try Wait.Call()
	finally Thread("NoTimers", TEST_TIMERS_HELD > 0)
}

; Lets every one-shot timer that is due run, even under a scenario's Critical. A
; timer armed now fires after those armed before it, so its own run says that
; theirs are done; a pause of some milliseconds only hoped so.
TestTimerTurn() {
	State := {Runs: 0}
	Mark := (*) => State.Runs += 1
	Served() {
		while State.Runs < Awaited
			Sleep(1)
	}
	Previous := Critical("Off")
	try {
		; Twice: the first turn may arm a timer of its own.
		loop 2 {
			Awaited := A_Index
			SetTimer(Mark, -1)
			TestTimersAwait(Served)
		}
	} finally Critical(Previous)
}

; What each round of TestCostRatio keeps, so that the next one meets another heap.
global TEST_COST_HEAP_STEP_BYTES := 1000
; The free place every other round offers Work, between two blocks in use: larger than the
; 32 KB the interpreter takes for a nested call. Under 512 KB, or it leaves the heap.
global TEST_COST_HEAP_HOLE_BYTES := 128 * 1024

; How many times dearer Work is than Reference, on this machine and at this
; moment. The two run in turn and only the fastest run of each counts: another
; process can slow a run down, never speed it up, so the answer depends neither on
; the load nor on the speed of the host. A test compares two costs with this
; instead of holding one against a number of milliseconds.
; Each round also leaves the heap another shape. When the free end of the heap is just
; too short for what Work allocates, the system takes a page back and gives it again at
; every call: Work then cost five times more in every round of that process. That state
; lasts 31 steps and up to 155, more than the rounds, so moving on does not always leave it:
; every other round frees a place that is not the end, where Work's memory stays.
; @param Work, Reference {Func} Called without arguments.
; @param Rounds {Integer} Runs of each.
; @returns {Float}
TestCostRatio(Work, Reference, Rounds := 30) {
	FastestWork := FastestReference := "", Kept := []
	loop Rounds {
		Kept.Push(Buffer(TEST_COST_HEAP_STEP_BYTES))
		Below := Hole := Above := 0
		if Mod(A_Index, 2) == 0 {
			Below := Buffer(TEST_COST_HEAP_HOLE_BYTES)
			Hole := Buffer(TEST_COST_HEAP_HOLE_BYTES)
			Above := Buffer(TEST_COST_HEAP_HOLE_BYTES)
			Hole := 0
		}
		for IsWork, Subject in [Reference, Work] {
			Started := _TestClockMs()
			Subject.Call()
			Taken := _TestClockMs() - Started
			if IsWork == 2
				FastestWork := FastestWork == "" ? Taken : Min(FastestWork, Taken)
			else
				FastestReference := FastestReference == "" ? Taken : Min(FastestReference, Taken)
		}
	}
	if FastestReference <= 0
		throw Error("The reference is too short for the clock: give it more work.")
	return FastestWork / FastestReference
}

; Measure callback wall time without including TAP output or error formatting.
; @returns {Float} Monotonic milliseconds from the native performance counter.
_TestClockMs() {
	static Frequency := 0
	if !Frequency {
		if !DllCall("Kernel32\QueryPerformanceFrequency", "Int64*", &Frequency)
				|| Frequency <= 0
			throw Error("Test timing frequency is unavailable.")
	}
	Counter := 0
	if !DllCall("Kernel32\QueryPerformanceCounter", "Int64*", &Counter)
		throw Error("Test performance counter is unavailable.")
	return Counter * 1000.0 / Frequency
}

; A test that starts an LLM auxiliary request (an Ollama health or tags probe,
; a pull, a server check) must retire it before it returns. A request left in
; flight keeps its native process and poll timer alive, and its completion
; runs inside whichever later test next yields: a rebuild launched from there
; reached a proof that forbids every launch, in a whole-group CI run only.
; The mark is the set of owners current before the test, not the owner counter:
; twenty isolation helpers rewind that counter to 0, and an owner the test then
; opened carried a token below the old counter, so a leak passed in suite order
; and failed only under --reverse.
; @returns {Map|Integer} Owner object pointer -> owner (held, so no address is
;   reused during the test), or 0 without the module.
_TestLlmAuxMark() {
	global _LLM_AuxOwners
	if !IsSet(_LLM_AuxOwners) || !(_LLM_AuxOwners is Map)
		return 0
	Mark := Map()
	for Kind, Owner in _LLM_AuxOwners
		if IsObject(Owner)
			Mark[ObjPtr(Owner)] := Owner
	return Mark
}

; @param {Map|Integer} Mark What _TestLlmAuxMark returned before the test.
; @returns {String} The kinds of the owners the test opened and left current,
;   comma-separated; "" when it retired every one.
_TestLlmAuxLeaked(Mark) {
	global _LLM_AuxOwners
	if !(Mark is Map) || !IsSet(_LLM_AuxOwners) || !(_LLM_AuxOwners is Map)
		return ""
	Kinds := ""
	for Kind, Owner in _LLM_AuxOwners {
		if Owner is Map && !Mark.Has(ObjPtr(Owner))
			Kinds .= (Kinds == "" ? "" : ", ") . Kind
	}
	return Kinds
}

; @returns {Map} What the driver holds now, label -> true; empty without a probe.
_TestResidueHeld() {
	global TEST_RESIDUE_PROBE
	return TEST_RESIDUE_PROBE ? TEST_RESIDUE_PROBE.Call() : Map()
}

; One owner left behind turned the tests that followed red, whichever they were:
; the red then depended on the order. The test that took it is red instead.
; @param {Map} Before What was held when the test started.
; @param {Map} After What is held now.
; @returns {String} What the test took and still holds, comma-separated.
_TestResidueLeft(Before, After) {
	Left := ""
	for Label, _ in After
		if !Before.Has(Label)
			Left .= (Left == "" ? "" : ", ") . Label
	return Left
}

; CI and local tooling read %TEMP%\ergopti_test_results.txt (fixed name).
_CopyTestResultsForCi() {
	global TEST_RESULTS_FILE, TEST_RESULTS_CANONICAL
	if (TEST_RESULTS_FILE = TEST_RESULTS_CANONICAL)
		return
	FileCopy(TEST_RESULTS_FILE, TEST_RESULTS_CANONICAL, true)
}

; A canonical publication refusal must terminate standalone runners headlessly.
_TestResultsPublishOrExit(ErrorOutputFn := unset, ExitFn := unset) {
	try {
		_CopyTestResultsForCi()
		return true
	} catch as Failure {
		Message := "not ok 0 - FATAL TAP PUBLICATION ERROR: " . Type(Failure)
			. "|" . Failure.Extra . ": " . Failure.Message . "`r`n"
		try {
			if IsSet(ErrorOutputFn)
				ErrorOutputFn.Call(Message)
			else
				FileAppend(Message, "**")
		} finally {
			if IsSet(ExitFn)
				ExitFn.Call(1)
			else
				ExitApp(1)
		}
		return false
	}
}


; ── Boot progress logging ──
; Called from run_all.ahk between large #Include batches so CI can tail
; the results file and see exactly which phase the runner is in. Writes
; to both the CI-results file (for headless monitoring) and stdout.
_LogBootProgress(msg) {
	global TEST_RESULTS_FILE
	_TestResultsWrite(TEST_RESULTS_FILE, "# [boot] " . msg . "`r`n")
	try FileAppend("# [boot] " . msg . "`r`n", "*")
}

; --- Global UI mocks ---
; Prevent tests from deadlocking or halting the CI runner on headless Windows.
Notify(Title, Text, Icon := "", Options := "") {
    return
}
TrayTip(Text, Title := "", Options := 0) {
    return
}
MsgBox(Text := "", Title := "", Options := "") {
	TestMsgBoxCount(true)
	Responder := TestMsgBoxResponder()
	return IsObject(Responder) ? Responder(Text, Title, Options) : ""
}

; A real InputBox is a native window: a test path that reached one showed it on
; the desktop and waited for a person. The stub answers Cancel, like the user
; closing it, unless a test answers in the user's place.
InputBox(Prompt := "", Title := "", Options := "", Default := "") {
	TestInputBoxCount(true)
	Responder := TestInputBoxResponder()
	return IsObject(Responder) ? Responder(Prompt, Title, Options, Default) : {Result: "Cancel", Value: ""}
}

; Lets one test answer the stubbed InputBox. Always clear it (pass "") in the
; test's finally block.
; @param {Func|String} Responder Called with (Prompt, Title, Options, Default),
;     returning {Result, Value}; "" clears.
; @returns {Func|String} The responder in force.
TestInputBoxResponder(Responder?) {
	static Current := ""
	if IsSet(Responder)
		Current := Responder
	return Current
}

; Counts the input dialogs the stub above absorbed.
; @param {Boolean} Record True to count one more dialog.
; @returns {Integer} Dialogs absorbed so far.
TestInputBoxCount(Record := false) {
	static Count := 0
	if Record
		Count += 1
	return Count
}

; Lets one test answer the stubbed MsgBox in place of the user, for code that
; acts on the reply. Always clear it (pass "") in the test's finally block.
; @param {Func|String} Responder Called with (Text, Title, Options); "" clears.
; @returns {Func|String} The responder in force.
TestMsgBoxResponder(Responder?) {
	static Current := ""
	if IsSet(Responder)
		Current := Responder
	return Current
}

; Counts the dialogs the MsgBox stub above absorbed, so a test can prove that an
; action showed none. The stub answers "" to every question, which reads as No,
; so a question in front of an action would also have stopped it.
; @param {Boolean} Record True to count one more dialog.
; @returns {Integer} Dialogs absorbed so far.
TestMsgBoxCount(Record := false) {
	static Count := 0
	if Record
		Count += 1
	return Count
}

; Resolve an exported top-level function to its unique authored source file.
; Native child fixtures use this path in their actual #Include statements,
; retaining production registration while following module moves by symbol.
; A fresh complete census refuses missing, duplicate and unreadable sources;
; no first match or cached path may hide a moved or newly duplicated export.
; Each lookup walks the tree again, but _DriverSymbolScanCount reuses what an
; unchanged file already taught: a child fixture resolves dozens of symbols per
; case, and rereading and masking the whole tree each time cost minutes per test.
; @param Name {String} Unqualified function name; AHK identity ignores case.
; @param Root {String} Driver root; the suite's windows parent by default.
; @returns {String} Absolute path of the unique production definition.
_DriverProductionFileForSymbol(Name, Root := "") {
	if !(Name is String) || !RegExMatch(Name, "^[A-Za-z_][A-Za-z0-9_]*$")
		throw ValueError("Invalid production function symbol.")
	if !(Root is String)
		throw TypeError("The production source root must be a path string.")
	if Root == ""
		SplitPath(A_ScriptDir, , &Root)
	if !InStr(FileExist(Root), "D")
		throw ValueError("The production source root must be an existing directory.", -1, Root)
	Matches := []
	Loop Files, Root . "\*.ahk", "FR" {
		Path := A_LoopFileFullPath
		if !_DriverIsProductionSource(Path)
			continue
		Stamp := A_LoopFileTimeModified . ":" . A_LoopFileSize
		Loop _DriverSymbolScanCount(Path, Stamp, A_LoopFileTimeModified, Name)
			Matches.Push(Path)
	}
	if Matches.Length == 0
		throw Error("No production definition for function '" . Name . "'.")
	if Matches.Length != 1
		throw Error("Multiple production definitions for function '" . Name . "': " . Matches.Length . ".")
	return Matches[1]
}

; How many exported definitions of Name one source file holds, remembered per
; file for as long as its modification time and size stand. Those stamps have a
; one-second grain, so a file written within the racy window is read afresh and
; not remembered: a rewrite of the same size in the same second cannot go unseen
; (the same rule as Git's racy index entries). Masking cannot add a name, so a
; raw substring miss answers zero without paying for the mask.
_DriverSymbolScanCount(Path, Stamp, Modified, Name) {
	static Entries := Map(), RacyWindowSeconds := 2
	Entry := Entries.Get(Path, 0)
	if !IsObject(Entry) || Entry.Stamp != Stamp {
		if Entries.Has(Path)
			Entries.Delete(Path)
		Counts := Map()
		Counts.CaseSense := "Off"
		Entry := {Stamp: Stamp, Source: FileRead(Path, "UTF-8"), Code: "", Counts: Counts}
		if DateDiff(A_Now, Modified, "Seconds") > RacyWindowSeconds
			Entries[Path] := Entry
	}
	if Entry.Counts.Has(Name)
		return Entry.Counts[Name]
	if !InStr(Entry.Source, Name)
		Count := 0
	else {
		if Entry.Code == "" {
			Source := Entry.Source
			Entry.Code := _DriverMaskNonCode(&Source)
		}
		Code := Entry.Code
		Count := _DriverTopLevelDefinitionCount(&Code, Name)
	}
	Entry.Counts[Name] := Count
	return Count
}

; Definition syntax comes from the existing signature scanner. Prefix brace
; depth excludes class methods and nested functions from exported global names;
; literals and comments were already masked without changing native offsets.
_DriverTopLevelDefinitionCount(&Code, Name) {
	Count := 0
	Depth := 0
	ScannedThrough := 1
	SearchFrom := 1
	; Both declaration forms share one signature validator. This view preserves
	; every native offset; only original masked code determines lexical depth.
	Syntax := StrReplace(Code, "=>", "{ ")
	while IsObject(Definition := _DriverFindFunctionDefinition(&Syntax, Name, SearchFrom, true)) {
		Prefix := SubStr(Code, ScannedThrough, Definition.Idx - ScannedThrough)
		StrReplace(Prefix, "{", , , &Opens)
		StrReplace(Prefix, "}", , , &Closes)
		Depth += Opens - Closes
		if Depth == 0
			Count += 1
		ScannedThrough := Definition.Idx
		SearchFrom := Definition.OpenPos + 1
	}
	return Count
}
