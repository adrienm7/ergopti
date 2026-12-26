; tests/unit/core/text/toml/test_build_updated_content.ahk

; ==============================================================================
; MODULE: TOML Detached Candidate Builder Tests
; DESCRIPTION:
; Proves the onboarding candidate builder renders the exact canonical image used
; by TOML_BatchWrite while leaving the source file and parse cache unmodified.
;
; FEATURES & RATIONALE:
; 1. Build-only mode performs no filesystem publication.
; 2. The later ordinary writer produces byte-identical canonical content.
; 3. Unreadable seeds still refuse rather than rebuilding from defaults.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../test_framework.ahk
#Include ../../../../test_stubs.ahk
#Include ../../../../../core/fs/adapters/file_system.ahk
#Include ../../../../../_generated/app_dirs.ahk
#Include ../../../../../core/fs/engine/app_folders.ahk
#Include ../../../../../core/text/engine/toml/helpers.ahk





; ============================================
; ============================================
; ======= 1/ Detached Render Behaviour =======
; ============================================
; ============================================

_TBUI_NewPath() {
	static Sequence := 0
	Sequence += 1
	return A_Temp . "\ergopti-toml-build-" . A_ScriptHwnd . "-"
		. A_TickCount . "-" . Sequence . ".toml"
}

_TBUI_DetachedBuildMatchesWriter() {
	Path := _TBUI_NewPath()
	Seed := '[existing]`nkeep = "yes"`n'
	Updates := [
		{ Section: "script", Key: "locale", Value: "fr" },
		{ Section: "metrics", Key: "enabled", Value: true }
	]
	try {
		AssertTrue(FSWrite(Path, Seed))
		Candidate := TOML_BuildUpdatedContent(Path, Updates)
		AssertTrue(Candidate is Map
			&& Candidate.Has("status") && Candidate["status"] is String
			&& Candidate["status"] == "ok"
			&& Candidate.Has("kind") && Candidate["kind"] is String
			&& Candidate["kind"] == "rendered")
		AssertTrue(Candidate.Has("content")
			&& Candidate["content"] is String)
		AssertEqual(Seed, FSRead(Path),
			"build-only rendering must not publish or truncate the source")
		CandidatePath := Path . ".candidate"
		AssertTrue(FSWriteCreateDurable(CandidatePath, Candidate["content"]) == 1)
		AssertTrue(TOML_BatchWrite(Path, Updates))
		AssertEqual(_TBUI_RawHex(CandidatePath), _TBUI_RawHex(Path),
			"detached candidate bytes must equal ordinary canonical write bytes, including BOM")
	} finally {
		FSDelete(Path)
		FSDelete(Path . ".candidate")
	}
}
Test("toml candidate: detached build is byte-identical and non-mutating "
	. "(toml-build-updated-content-detached)",
	_TBUI_DetachedBuildMatchesWriter)

_TBUI_DetachedBuildBypassesStaleCache() {
	Path := _TBUI_NewPath()
	V1 := '[existing]`nold = "cached"`n'
	V2 := '[existing]`nold = "disk"`nunrelated = "keep"`n'
	try {
		AssertTrue(FSWrite(Path, V1))
		Cached := ParseTomlFile(Path)
		AssertEqual("cached", Cached["existing"]["old"])
		AssertTrue(FSWrite(Path, V2))
		Candidate := TOML_BuildUpdatedContent(Path,
			[{ Section: "script", Key: "locale", Value: "fr" }])
		AssertTrue(Candidate is Map && Candidate.Has("content"))
		AssertContains(Candidate["content"], 'old = "disk"')
		AssertContains(Candidate["content"], 'unrelated = "keep"',
			"transactional render must preserve changes made after onboarding preload")
		AssertEqual("cached", Cached["existing"]["old"],
			"fresh detached parsing must not mutate the live cache object")
		AssertFalse(Cached["existing"].Has("unrelated"),
			"a refused Reload must retain the pre-transition cache state")
	} finally FSDelete(Path)
}
Test("toml candidate: detached render fresh-reads after ownership acquisition "
	. "(toml-build-updated-content-fresh-read)",
	_TBUI_DetachedBuildBypassesStaleCache)

_TBUI_OrdinaryWriteBypassesStaleCache() {
	Path := _TBUI_NewPath()
	V1 := '[existing]`nold = "cached"`n'
	V2 := '[existing]`nold = "disk"`nunrelated = "keep"`n'
	try {
		AssertTrue(FSWrite(Path, V1))
		Cached := ParseTomlFile(Path)
		AssertEqual("cached", Cached["existing"]["old"])
		AssertTrue(FSWrite(Path, V2))
		AssertTrue(TOML_BatchWrite(Path,
			[{ Section: "script", Key: "locale", Value: "fr" }]))
		Published := FSRead(Path)
		AssertContains(Published, 'old = "disk"',
			"ordinary writes must not resurrect values from a warmed cache")
		AssertContains(Published, 'unrelated = "keep"',
			"ordinary writes must preserve external edits made after cache warmup")
		AssertContains(Published, 'locale = "fr"',
			"the requested update must still be published")
	} finally FSDelete(Path)
}
Test("toml writer: ordinary write fresh-reads after cache warmup "
	. "(toml-batchwrite-fresh-read)",
	_TBUI_OrdinaryWriteBypassesStaleCache)

_TBUI_CandidateCarriesExactOldAuthority() {
	Path := _TBUI_NewPath()
	try {
		Seed := Chr(0xFEFF) . "[existing]`nvalue = 1`n"
		AssertTrue(FSWriteCreateDurable(Path, Seed) == 1)
		Candidate := TOML_BuildUpdatedContent(Path,
			[{ Section: "script", Key: "locale", Value: "fr" }])
		AssertTrue(Candidate["source_present"] == 1)
		AssertEqual(Seed, Candidate["source_content"],
			"candidate authority must carry exact source bytes including BOM")
	} finally FSDelete(Path)
}
Test("toml candidate: detached result carries exact optimistic old authority "
	. "(toml-build-updated-content-old-authority)",
	_TBUI_CandidateCarriesExactOldAuthority)

_TBUI_RenderFailureReturnsTypedError() {
	for _, InvalidResult in [false,
		Map("status", "ok", "kind", "rendered", "content", 7),
		Map("status", "error", "kind", "upstream_failed", "content", "")] {
		Threw := false
		try Candidate := _TOML_FinalizeBuildResult(InvalidResult, 1, "old bytes")
		catch {
			Threw := true
			Candidate := 0
		}
		AssertFalse(Threw,
			"a rejected render must return a typed result instead of indexing false")
		AssertTrue(Candidate is Map
			&& Candidate.Has("status") && Candidate["status"] == "error"
			&& Candidate.Has("kind") && Candidate["kind"] == "render_failed",
			"the failure branch after the guarded success block must remain reachable")
	}
}
Test("toml candidate: invalid renderer result returns a typed failure "
	. "(toml-build-updated-content-render-failure)",
	_TBUI_RenderFailureReturnsTypedError)

; The flat writer shares the Lua codec's house spacing: five blank lines before
; a top-level header, three before a nested one (toml-header-spacing).
_TBUI_HeaderSpacing() {
	Path := _TBUI_NewPath()
	Updates := [{ Section: "alpha", Key: "x", Value: 1 },
		{ Section: "alpha.beta", Key: "y", Value: 2 },
		{ Section: "alpha.beta.gamma", Key: "z", Value: 3 },
		{ Section: "omega", Key: "w", Value: 4 }]
	Gap5 := "`n`n`n`n`n`n"
	Gap3 := "`n`n`n`n"
	Expected := Chr(0xFEFF) . "[alpha]`nx = 1" . Gap3 . "[alpha.beta]`ny = 2" . Gap3
		. "[alpha.beta.gamma]`nz = 3" . Gap5 . "[omega]`nw = 4`n"
	try {
		Candidate := TOML_BuildUpdatedContent(Path, Updates)
		AssertEqual("ok", Candidate["status"])
		AssertEqual(Expected, Candidate["content"],
			"a nested header follows three blank lines and a top-level header five")
		AssertTrue(TOML_BatchWrite(Path, Updates))
		AssertEqual(Expected, FSReadUtf8Exact(Path), "publication keeps the same spacing")
	} finally {
		FSDelete(Path)
	}
}
Test("toml writer: nested headers follow three blank lines (toml-header-spacing)", _TBUI_HeaderSpacing)

_TBUI_UnchangedBooleanLiterals() {
	Path := _TBUI_NewPath()
	Seed := '[existing]`non = true # enabled`nyes = true # affirmative`noff = false`nzero = 0`none = 1`n'
	; This handwritten complete image pins source order/comments and the new
	; section's canonical separation, independently of the production renderer.
	Expected := Chr(0xFEFF) . '[existing]`non = true # enabled`nyes = true # affirmative`noff = false`nzero = 0`none = 1`n`n`n`n`n`n[script]`nlocale = "fr"`n'
	Updates := [{ Section: "script", Key: "locale", Value: "fr" }]
	try {
		AssertTrue(FSWrite(Path, Seed))
		Cached := ParseTomlFile(Path)
		AssertTrue(Cached["existing"]["on"] is Integer)
		AssertEqual(1, Cached["existing"]["on"])
		AssertThrows(() => _ParseTomlFileImpl(Path, true, false, Seed, true),
			"writer mode must refuse reading native-value cache entries")
		AssertThrows(() => _ParseTomlFileImpl(Path, false, true, Seed, true),
			"writer mode must refuse publishing sentinels into the reader cache")
		Candidate := TOML_BuildUpdatedContent(Path, Updates)
		AssertEqual("ok", Candidate["status"])
		AssertEqual(Seed, FSRead(Path), "building must not publish")
		AssertTrue(TOML_BatchWrite(Path, Updates))
		for Content in [Candidate["content"], FSReadUtf8Exact(Path)] {
			AssertEqual(Expected, Content, "both candidate and publication preserve the complete unowned source image")
			for Key, Literal in Map("on", "true # enabled", "yes", "true # affirmative", "off", "false", "zero", "0", "one", "1")
				AssertTrue(RegExMatch(Content, "m)^" . Key . " = " . Literal . "$"),
					"unrelated updates must retain the literal type and original comment of " . Key)
			Typed := TOML_ParseDocument(Content)
			for Key, Value in Map("on", 1, "yes", 1, "off", 0) {
				AssertTrue(Typed["existing"][Key] is TOML_Bool, "the real document reader distinguishes Boolean " . Key . " from numbers")
				AssertEqual(Value, Typed["existing"][Key].Value)
			}
			for Key, Value in Map("zero", 0, "one", 1) {
				AssertTrue(Typed["existing"][Key] is Integer, "numeric " . Key . " must not acquire Boolean intent")
				AssertEqual(Value, Typed["existing"][Key])
			}
			AssertEqual("fr", Typed["script"]["locale"], "the actual requested update is present beside the retained source")
		}
		AssertTrue(Cached["existing"]["on"] is Integer,
			"writer-only Boolean intent must never leak into the reader cache")
		Fresh := TOML_ParseFreshFile(Path)
		AssertTrue(Fresh["existing"]["off"] is Integer)
		AssertEqual(0, Fresh["existing"]["off"])
		AssertTrue(TOML_BatchWrite(Path, [
			{ Section: "existing", Key: "on", Value: 1 },
			{ Section: "existing", Key: "off", Delete: 1 }
		]))
		Published := FSRead(Path)
		AssertTrue(RegExMatch(Published, "m)^on = 1 # enabled$"),
			"an explicit numeric replacement must override preserved Boolean intent")
		AssertFalse(RegExMatch(Published, "m)^off ="),
			"a deleted Boolean must not be resurrected")
	} finally FSDelete(Path)
}
Test("toml writer: unrelated updates preserve scalar Boolean literals "
	. "(toml-write-preserve-boolean-literals)", _TBUI_UnchangedBooleanLiterals)

_TBUI_RawHex(Path) {
	FH := FileOpen(Path, "r", "UTF-8-RAW")
	if !IsObject(FH)
		return false
	try {
		ByteCount := FH.Length
		FH.Pos := 0
		Raw := Buffer(ByteCount > 0 ? ByteCount : 1, 0)
		if ByteCount > 0 && FH.RawRead(Raw, ByteCount) != ByteCount
			return false
		Hex := ""
		loop ByteCount
			Hex .= Format("{:02x}", NumGet(Raw, A_Index - 1, "UChar"))
		return Hex
	} finally FH.Close()
}





; Ordinary updates own exactly their declared assignment rows. The independent
; shared corpus retains handwritten foreign bytes instead of serializer output.
_TBUI_ForeignSourceVector(Vector) {
	Path := _TBUI_NewPath(), Source := Chr(0xFEFF) . Vector["source"]
	Updates := []
	for Row in Vector["updates"] {
		Update := { Section: Row["section"], Key: Row["key"] }
		if Row["kind"] == "delete" {
			AssertEqual(true, Row["delete"])
			Update.Delete := 1
		} else {
			AssertTrue(Row["kind"] == "boolean" || Row["kind"] == "integer")
			Update.Value := Row["kind"] == "boolean" ? TOML_Bool(Row["value"]) : Row["value"]
		}
		Updates.Push(Update)
	}
	try {
		AssertTrue(FSWriteCreateDurable(Path, Source) == 1)
		Candidate := TOML_BuildUpdatedContent(Path, Updates)
		AssertEqual("ok", Candidate["status"], "the source-retaining candidate must be admitted")
		if Vector.Has("lua_admission") {
			AssertEqual("refused_unaddressable", Vector["lua_admission"],
				"the shared corpus declares the distinct existing Lua refusal boundary")
			AssertTrue(Vector.Has("lua_refusal"))
		}
		if Vector.Has("windows_canonical")
			AssertEqual(Chr(0xFEFF) . Vector["windows_canonical"], Candidate["content"],
				"a fully owned source without foreign comments keeps the canonical serializer contract")
		AssertTrue(FSUtf8ExactMatches(Path, Source), "detached preparation owns no source writes")
		AssertTrue(TOML_BatchWrite(Path, Updates), "the real ordinary writer must acknowledge publication")
		AssertTrue(FSUtf8ExactMatches(Path, Candidate["content"]),
			"detached and ordinary modes must publish the same qualified bytes")
		for Raw in Vector["retained"] {
			AssertContains(Candidate["content"], Raw,
				"unowned records retain the independent handwritten source bytes")
			AssertContains(FSReadUtf8Exact(Path), Raw,
				"publication preserves those same foreign physical records")
		}
		Document := TOML_ParseDocument(Candidate["content"])
		for Expected in Vector["owned"] {
			AssertTrue(Expected["kind"] == "boolean" || Expected["kind"] == "integer")
			Value := Expected["kind"] == "boolean" ? TOML_Bool(Expected["value"]) : Expected["value"]
			AssertTrue(TOML_SameValue(Document[Expected["section"]][Expected["key"]], Value),
				"the complete candidate must contain the independently requested owned value")
		}
	} finally FSDelete(Path)
}

_TBUI_RegisterForeignSourceVectors() {
	global _SharedDir
	Fixture := JsonParse(FileRead(_SharedDir . "\tests\corpus\config_source_preservation\vectors.json", "UTF-8"))
	for Vector in Fixture["cases"]
		Test("toml-foreign-source " . Vector["id"], _TBUI_ForeignSourceVector.Bind(Vector))
}
_TBUI_RegisterForeignSourceVectors()

_TBUI_OwnedLastWinsRetainsForeignSource() {
	Source := '# unowned source anchor`n[settings]`nknown = 0`nfuture = "keep" # retained`n'
	Updates := [
		{ Section: "settings", Key: "known", Value: 1 },
		{ Section: "settings", Key: "known", Delete: 1 },
		{ Section: "settings", Key: "known", Value: 2 },
		{ Section: "missing", Key: "absent", Delete: 1 }
	]
	Path := _TBUI_NewPath()
	try {
		AssertTrue(FSWriteCreateDurable(Path, Chr(0xFEFF) . Source) == 1)
		Candidate := TOML_BuildUpdatedContent(Path, Updates)
		AssertEqual("ok", Candidate["status"])
		AssertContains(Candidate["content"], "known = 2`n", "the last explicit row keeps its existing ownership")
		AssertContains(Candidate["content"], '# unowned source anchor`n')
		AssertContains(Candidate["content"], 'future = "keep" # retained`n')
		AssertFalse(InStr(Candidate["content"], "[missing]"), "an absent neutral deletion owns no new header")
		AssertTrue(TOML_BatchWrite(Path, Updates))
		AssertTrue(FSUtf8ExactMatches(Path, Candidate["content"]))
	} finally FSDelete(Path)
}
Test("toml physical ownership preserves last-wins and absent deletion semantics", _TBUI_OwnedLastWinsRetainsForeignSource)

_TBCS_Run(Mode) {
	Root := A_Temp . "\ergopti_toml_stage_collision_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1, 999999)
	Created := false
	try {
		Creation := FSCreateDirectoryExclusiveStrict(Root)
		Created := (Creation is Integer) && Creation == 1
		AssertTrue(Created)
		SplitPath(A_LineFile, , &TestDirectory)
		Harness := FSResolveDirectoryPath(TestDirectory . "\..\..\..\..\fixtures\settings") . "\toml_stage_collision.ahk"
		AssertTrue(FSStrictExists(Harness), "the isolated native config writer owner must exist")
		Q := Chr(34)
		Command := Q . A_AhkPath . Q . " /ErrorStdOut " . Q . Harness . Q
			. " " . Q . Mode . Q . " " . Q . Root . Q
		ExitCode := RunWait(Command, A_ScriptDir, "Hide")
		ReceiptPath := Root . "\receipt.txt"
		if FSStrictExists(ReceiptPath)
			_TestPrint("# toml-stage-collision " . StrReplace(FSReadUtf8Exact(ReceiptPath), "`n", " | "))
		AssertEqual(0, ExitCode, "the first real ordinary write must respect stage ownership: " . Mode)
	} finally {
		if Created
			DirDelete(Root, true)
	}
}
Test("TOML ordinary stage: foreign first-sequence stage survives (toml-stage-collision)", _TBCS_Run.Bind("collision"))
Test("TOML ordinary stage: uncollided native write acknowledges (toml-stage-collision)", _TBCS_Run.Bind("control"))





; ===================================
; ===================================
; ======= 2/ Direct-run Entry =======
; ===================================
; ===================================

if A_LineFile = A_ScriptFullPath
	RunTests()
