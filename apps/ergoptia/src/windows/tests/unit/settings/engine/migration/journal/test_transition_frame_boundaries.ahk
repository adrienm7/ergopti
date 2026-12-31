; tests/unit/settings/engine/migration/journal/test_transition_frame_boundaries.ahk

; ==============================================================================
; MODULE: Config Transition Frame Boundaries
; DESCRIPTION:
; The exact limits of the journal's paths, codec, records and stored frames:
; what is still accepted, what is refused, and what a refusal hands back.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

_TFB_Locator() {
	return "C:\stable\paths.toml"
}

; Count created files with the shortest paths, none of them the locator.
_TFB_Record(Count) {
	Record := Map("version", CONFIG_TRANSITION_WAL_VERSION, "phase", "prepared",
		"tx_id", "tfb", "locator", _TFB_Locator(), "targets", [])
	Loop Count
		Record["targets"].Push(_TJS_Target("D:\" . A_Index, 0, "-", 1, _CTT_Repeat("a", 64)))
	return Record
}





; ================================
; ================================
; ======= 1/ Paths and ids =======
; ================================
; ================================

_TFB_PathEdges() {
	AssertEqual("\\s\share\c.toml", _ConfigTransitionNormalizePath("\\s\share\c.toml"),
		"a server name of one letter is legal")
	for Path in ["C:\:a.toml", "relative\deeper\a.toml", "C:\", "C:\a.toml ", " C:\a.toml",
		"C:\.", "C:\..", "C:\a" . Chr(9)]
		AssertEqual(0, _ConfigTransitionNormalizePath(Path), "'" . Path . "'")
	for Value in [Map(), [], 5, ""]
		AssertEqual(0, _ConfigTransitionNormalizePath(Value), Type(Value) . " is not a path")
	AssertEqual(0, ConfigTransitionWalPath(Map()), "no journal beside something that is no path")
}
Test("config journal boundaries: paths one character from legal (journal-path-edges)",
	_TFB_PathEdges)

_TFB_IdsCountUp() {
	Numbers := []
	Loop 2 {
		AssertTrue(RegExMatch(_ConfigTransitionNewId(),
			"^\d{14}_[0-9a-f]+_[0-9a-f]+_([0-9a-f]+)$", &Found))
		Numbers.Push(Integer("0x" . Found[1]))
	}
	AssertEqual(Numbers[1] + 1, Numbers[2],
		"two transitions of the same tick are told apart by a counter")
}
Test("config journal boundaries: minted identifiers count up (journal-id-counter)",
	_TFB_IdsCountUp)

; The counter belongs to one process, so only a fresh one shows where it starts.
_TFB_FirstIdOfAProcess() {
	global _DriverDir
	Root := TestLongTemp() . "\driver_test_transition_id_" . A_TickCount
	DirCreate(Root)
	try {
		Script := Root . "\subject.ahk", Output := Root . "\out.txt"
		FileAppend('#Requires AutoHotkey v2.0`n#Include ' . _DriverDir
			. '\settings\engine\migration\transition.ahk`n'
			. 'FileAppend(_ConfigTransitionNewId(), "*")`nExitApp(0)`n', Script, "UTF-8")
		RunWait(A_ComSpec . ' /c ""' . A_AhkPath . '" /ErrorStdOut=UTF-8 "' . Script
			. '" > "' . Output . '" 2>&1"', , "Hide")
		Said := FileRead(Output, "UTF-8")
		AssertTrue(RegExMatch(Said, "^\d{14}_[0-9a-f]+_[0-9a-f]+_1$"), "the first transition is number 1: " . Said)
	} finally DirDelete(Root, true)
}
Test("config journal boundaries: a process numbers its transitions from one (journal-id-first)",
	_TFB_FirstIdOfAProcess)

_TFB_ArtifactNames() {
	Base := "D:\c\a.toml.ergopti-transition-tx"
	Paths := _ConfigTransitionArtifactPaths("D:\c\a.toml", "tx")
	AssertEqual(Base . ".old", Paths["old"])
	AssertEqual(Base . ".new", Paths["new"])
	AssertEqual("W.tx.applying.stage", _ConfigTransitionWalStagePath("W", "tx", "applying"))
}
Test("config journal boundaries: backups and stages are named by their side (journal-artifact-names)",
	_TFB_ArtifactNames)

_TFB_DecodedText(Expected, Ok, Hex) {
	Decoded := _ConfigTransitionDecodeHex(Hex)
	AssertEqual(2, Decoded.Count, "'" . Hex . "'")
	AssertEqual(Ok, Decoded["ok"], "'" . Hex . "'")
	AssertEqual(Expected, Decoded["value"], "'" . Hex . "'")
}

_TFB_HexAnswers() {
	_TFB_DecodedText("", 1, "")
	_TFB_DecodedText("AB", 1, "4142")
	for Bad in ["4", "4g", "zz", "FF"]
		_TFB_DecodedText("", 0, Bad)
	; A decoder that raises must refuse the field, never end the boot
	Broken(*) {
		throw Error("decoder broke")
	}
	StrGet.DefineProp("Call", {Call: Broken})
	try Decoded := _ConfigTransitionDecodeHex("41")
	finally StrGet.DeleteProp("Call")
	AssertEqual(2, Decoded.Count)
	AssertEqual(0, Decoded["ok"])
	AssertEqual("", Decoded["value"])
}
Test("config journal boundaries: a refused field decodes to nothing (journal-hex-answers)",
	_TFB_HexAnswers)

_TFB_HashMustBeText() {
	AssertFalse(_ConfigTransitionPresenceHashIsValid(1, Map()))
	AssertFalse(_ConfigTransitionPresenceHashIsValid(0, Map()))
}
Test("config journal boundaries: a hash that is no text is refused (journal-hash-type)",
	_TFB_HashMustBeText)

_TFB_HashAdapterAnswers() {
	Good := _CTT_Repeat("a", 64)
	for Answer in ["", "short", StrUpper(Good), Good . "a", 5, Map()] {
		Said := Answer, Digest := "kept", Detail := ""
		AssertEqual(0, _ConfigTransitionPortHash(Map("hash", (*) => Said), "text", &Digest, &Detail), "answer " . A_Index)
		AssertEqual("kept", Digest, "a refused digest is never handed over")
		AssertEqual("Hash adapter did not return canonical SHA-256.", Detail)
	}
	AssertEqual(1, _ConfigTransitionPortHash(Map("hash", (*) => Good), "text", &Digest, &Detail))
	AssertEqual(Good, Digest)
}
Test("config journal boundaries: only a canonical digest is taken from the hash adapter (journal-hash-adapter)",
	_TFB_HashAdapterAnswers)





; ==========================
; ==========================
; ======= 2/ Records =======
; ==========================
; ==========================

_TFB_TargetBudget() {
	AssertEqual(601, CONFIG_TRANSITION_MAX_TARGETS,
		"64 KiB over the 109 bytes of the shortest target")
	Record := _TFB_Record(601)
	AssertTrue(_ConfigTransitionRecordIsValid(Record, _TFB_Locator()), "the last legal count")
	Record["targets"].Push(_TJS_Target("D:\602", 0, "-", 1, _CTT_Repeat("a", 64)))
	AssertFalse(_ConfigTransitionRecordIsValid(Record, _TFB_Locator()), "one more")
	Specs := []
	Loop 601
		Specs.Push(Map("path", "D:\" . A_Index, "new_present", 0, "new_content", ""))
	Port := _CTT_Port(_CTT_NewStore())
	Built := _ConfigTransitionBuildPreparedRecord(_TFB_Locator(), Specs, Port, "tfb")
	AssertEqual("ok|record_built|", _TCV_Say(Built))
	AssertEqual(601, Built["record"]["targets"].Length)
	Specs.Push(Map("path", "D:\602", "new_present", 0, "new_content", ""))
	Refused := _ConfigTransitionBuildPreparedRecord(_TFB_Locator(), Specs, Port, "tfb")
	AssertEqual("fatal|target_count_invalid|", _TCV_Say(Refused))
}
Test("config journal boundaries: 601 files are the most one journal names (journal-target-budget)",
	_TFB_TargetBudget)

_TFB_StageNameTooLong() {
	; The live journal's own name still fits a component; its staged phases do not
	Locator := "C:\stable\" . _CTT_Repeat("n", 225)
	Record := _TFB_Record(1)
	Record["locator"] := Locator
	AssertTrue(ConfigTransitionWalPath(Locator) is String)
	AssertEqual(0, _ConfigTransitionRecordIsValid(Record, Locator))
	AssertEqual(0, _ConfigTransitionSerialize(Record, Locator))
}
Test("config journal boundaries: a journal whose stages cannot be named is refused (journal-stage-length)",
	_TFB_StageNameTooLong)

_TFB_TargetNamedLikeALaterBackup() {
	Record := _TFB_Record(1)
	Record["targets"].InsertAt(1, _TJS_Target(
		_ConfigTransitionArtifactPaths("D:\1", "tfb")["old"], 0, "-", 1, _CTT_Repeat("a", 64)))
	AssertFalse(_ConfigTransitionRecordIsValid(Record, _TFB_Locator()),
		"the backup of the second file would overwrite the first")
}
Test("config journal boundaries: a file may not own a later file's backup name (journal-backup-alias)",
	_TFB_TargetNamedLikeALaterBackup)





; =========================
; =========================
; ======= 3/ Frames =======
; =========================
; =========================

_TFB_RoundTrip(Count) {
	Frame := _ConfigTransitionSerialize(_TFB_Record(Count), _TFB_Locator())
	Parsed := _ConfigTransitionParse(Frame, _TFB_Locator())
	AssertTrue(Parsed is Map, Count . " targets parse")
	AssertEqual(Count, Parsed["targets"].Length)
	AssertEqual("D:\" . Count, Parsed["targets"][Count]["path"])
}

_TFB_LongCatalogue() {
	_TFB_RoundTrip(9)
	_TFB_RoundTrip(120)
}
Test("config journal boundaries: a journal of 120 files is read back whole (journal-long)",
	_TFB_LongCatalogue)

_TFB_ExactFields() {
	Good := _ConfigTransitionSerialize(_TFB_Record(1), _TFB_Locator())
	AssertTrue(_ConfigTransitionParse(Good, _TFB_Locator()) is Map)
	for Field in ["path", "old_present", "old_hash", "new_present", "new_hash"] {
		Damaged := StrReplace(Good, "`ntarget.1." . Field, "`nxtarget.1." . Field)
		AssertTrue(Damaged !== Good, Field)
		AssertEqual(0, _ConfigTransitionParse(Damaged, _TFB_Locator()),
			"text before the field name: " . Field)
	}
	AssertEqual(0, _ConfigTransitionParse(Good . "`r", _TFB_Locator()),
		"a carriage return is never part of a frame")
	AssertEqual(0, _ConfigTransitionParse(Good, "C:\elsewhere\paths.toml"), "a whole frame of another locator")
	for Value in [Map(), [], 0, ""]
		AssertEqual(0, _ConfigTransitionParse(Value, _TFB_Locator()), Type(Value))
}
Test("config journal boundaries: a frame has no room for one more character (journal-exact-fields)",
	_TFB_ExactFields)

_TFB_ByteBudget() {
	Frame := _ConfigTransitionSerialize(_TJS_FrameOfSize(65536), _TFB_Locator())
	AssertEqual(65536, StrLen(Frame))
	AssertTrue(_ConfigTransitionParse(Frame, _TFB_Locator()) is Map, "exactly 64 KiB")
	Longer := StrReplace(Frame, "`ntx_id=a", "`ntx_id=aa")
	AssertEqual(65537, StrLen(Longer))
	AssertEqual(0, _ConfigTransitionParse(Longer, _TFB_Locator()), "one byte more is refused")
	AssertEqual(0, _ConfigTransitionSerialize(_TJS_FrameOfSize(65537), _TFB_Locator()),
		"and is never written")
}
Test("config journal boundaries: 64 KiB is the last readable frame (journal-read-budget)",
	_TFB_ByteBudget)
