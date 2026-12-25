; tests/unit/settings/engine/transition/test_journal_schema.ahk

; ==============================================================================
; MODULE: Config Transition Journal Schema Boundaries
; DESCRIPTION:
; What the journal accepts as a path, an identifier, a record and a stored
; frame: every refusal keeps a damaged or foreign journal from steering a
; recovery, and every boundary value stays accepted.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Builders =======
; ===========================
; ===========================

; A valid two-file record: a rewritten config and the locator itself.
_TJS_Record() {
	Hash := _CTT_Hash("old")
	return Map(
		"version", CONFIG_TRANSITION_WAL_VERSION,
		"phase", "prepared",
		"tx_id", "tjs",
		"locator", "C:\stable\paths.toml",
		"targets", [
			_TJS_Target("D:\config\config.toml", 1, Hash, 1, Hash),
			_TJS_Target("C:\stable\paths.toml", 1, Hash, 0, "-")])
}

_TJS_Target(Path, OldPresent, OldHash, NewPresent, NewHash) {
	return Map("path", Path, "old_present", OldPresent, "old_hash", OldHash,
		"new_present", NewPresent, "new_hash", NewHash)
}

_TJS_Accepts(Record) {
	return _ConfigTransitionSerialize(Record, "C:\stable\paths.toml") is String
}





; =============================================
; =============================================
; ======= 2/ Paths, Identifiers, Hashes =======
; =============================================
; =============================================

_TJS_AcceptedPaths() {
	Long := "C:\" . _CTT_Repeat("a", 255)
	for Given, Expected in Map(
		"C:/config/a.toml", "C:\config\a.toml",
		"z:\A b\c.toml", "z:\A b\c.toml",
		"\\server\share\c.toml", "\\server\share\c.toml",
		"C:\CONSOLE\COM0.toml", "C:\CONSOLE\COM0.toml",
		"C:\LPT0\nulls", "C:\LPT0\nulls",
		"C:\.hidden", "C:\.hidden",
		Long, Long) {
		AssertEqual(Expected, _ConfigTransitionNormalizePath(Given), Given)
	}
	Widest := "C:"
	Loop 127
		Widest .= "\" . _CTT_Repeat("b", 255)
	Widest .= "\" . _CTT_Repeat("c", 32767 - StrLen(Widest) - 1)
	AssertEqual(32767, StrLen(Widest))
	AssertEqual(Widest, _ConfigTransitionNormalizePath(Widest))
	AssertEqual(0, _ConfigTransitionNormalizePath(Widest . "c"),
		"one character past the path budget is refused")
}
Test("config journal schema: legal Windows paths are normalised (journal-paths-accepted)",
	_TJS_AcceptedPaths)

_TJS_RefusedPaths() {
	Refused := ["", "relative\a.toml", "C:a.toml", "1:\a.toml", "\a.toml",
		" C:\a.toml", "C:\a.toml ", "C:\a\", "C:\a" . Chr(31) . "b",
		"C:\a" . Chr(34), "C:\a<", "C:\a>", "C:\a|", "C:\a*", "C:\a?",
		"C:\a:stream", "\\server\share:x\a", "\\server\share", "\\server",
		"C:\", "C:\a\\b", "C:\a\.\b", "C:\a\..\b", "C:\a.\b", "C:\a \b",
		"C:\" . _CTT_Repeat("a", 256), "C:\CON", "C:\prn.txt", "C:\x\Aux.toml",
		"C:\NUL", "C:\com1.log", "C:\LPT9"]
	for Path in Refused
		AssertEqual(0, _ConfigTransitionNormalizePath(Path), "'" . Path . "'")
	AssertEqual(0, _ConfigTransitionNormalizePath(5), "a number is not a path")
	AssertEqual("c:\config\a.toml",
		_ConfigTransitionPathKey("C:/Config/A.toml"))
	AssertEqual(0, ConfigTransitionWalPath("relative.toml"))
	AssertEqual("C:\s\paths.toml.config-transition.wal",
		ConfigTransitionWalPath("C:/s/paths.toml"))
}
Test("config journal schema: unsafe paths are refused (journal-paths-refused)",
	_TJS_RefusedPaths)

_TJS_IdentifiersAndHashes() {
	AssertTrue(_ConfigTransitionTxIdIsValid(_CTT_Repeat("a", 64)))
	AssertTrue(_ConfigTransitionTxIdIsValid("A-z_0"))
	for Bad in [_CTT_Repeat("a", 65), "", "a b", "a.b", "a\b", 7]
		AssertFalse(_ConfigTransitionTxIdIsValid(Bad), "'" . Bad . "'")
	Hash := _CTT_Repeat("a", 64)
	AssertTrue(_ConfigTransitionPresenceHashIsValid(1, Hash))
	AssertTrue(_ConfigTransitionPresenceHashIsValid(0, "-"))
	for Pair in [[1, "-"], [0, Hash], [2, Hash], ["1", Hash], [1, _CTT_Repeat("a", 63)],
		[1, _CTT_Repeat("a", 65)], [1, _CTT_Repeat("g", 64)], [0, 0]]
		AssertFalse(_ConfigTransitionPresenceHashIsValid(Pair[1], Pair[2]),
			Pair[1] . " / " . Pair[2])
	for Phase in ["prepared", "applying", "committed_new", "committed_old"]
		AssertTrue(_ConfigTransitionPhaseIsValid(Phase), Phase)
	AssertFalse(_ConfigTransitionPhaseIsValid("committed"))
	AssertFalse(_ConfigTransitionPhaseIsValid(1))
}
Test("config journal schema: identifier, hash and phase grammar (journal-grammar)",
	_TJS_IdentifiersAndHashes)

_TJS_HexCodec() {
	AssertEqual("41C3A9E282AC", _ConfigTransitionEncodeHex("A" . Chr(233) . Chr(8364)))
	AssertEqual("", _ConfigTransitionEncodeHex(""))
	AssertEqual(0, _ConfigTransitionEncodeHex(12))
	Decoded := _ConfigTransitionDecodeHex("41C3A9E282AC")
	AssertEqual(1, Decoded["ok"])
	AssertEqual("A" . Chr(233) . Chr(8364), Decoded["value"])
	AssertEqual(1, _ConfigTransitionDecodeHex("")["ok"])
	for Bad in ["4", "414", "c3a9", "4G", "FF", "4100", 41]
		AssertEqual(0, _ConfigTransitionDecodeHex(Bad)["ok"], "'" . Bad . "'")
}
Test("config journal schema: paths travel as canonical UTF-8 hex (journal-hex)",
	_TJS_HexCodec)





; ================================
; ================================
; ======= 3/ Record Schema =======
; ================================
; ================================

_TJS_RecordRefusals() {
	AssertTrue(_TJS_Accepts(_TJS_Record()), "the baseline record is legal")
	Upper := _TJS_Record(), Upper["locator"] := "C:\STABLE\paths.toml"
	AssertTrue(_TJS_Accepts(Upper), "the locator compares without case")
	for Key, Value in Map("version", 3, "phase", "other", "tx_id", "a b",
		"locator", "C:/stable/paths.toml", "targets", Map()) {
		Record := _TJS_Record(), Record[Key] := Value
		AssertFalse(_TJS_Accepts(Record), Key)
	}
	for Key, Value in Map("version", "2", "targets", [], "locator",
		"C:\other\paths.toml") {
		Record := _TJS_Record(), Record[Key] := Value
		AssertFalse(_TJS_Accepts(Record), Key)
	}
	Extra := _TJS_Record(), Extra["note"] := 1
	AssertFalse(_TJS_Accepts(Extra), "an unknown field is refused")
	Renamed := _TJS_Record(), Renamed.Delete("tx_id"), Renamed["txid"] := "tjs"
	AssertFalse(_TJS_Accepts(Renamed), "a misspelt field is refused")
	AssertFalse(_ConfigTransitionRecordIsValid([], "C:\stable\paths.toml"))
	AssertFalse(_ConfigTransitionRecordIsValid(_TJS_Record(), "relative.toml"))
}
Test("config journal schema: a record with a drifted field is refused (journal-record)",
	_TJS_RecordRefusals)

_TJS_TargetRefusals() {
	Hash := _CTT_Hash("x")
	Wal := "C:\stable\paths.toml.config-transition.wal"
	Stage := Wal . ".tjs.applying.stage"
	Sibling := "D:\config\config.toml.ergopti-transition-tjs.publish-new"
	Bad := [
		_TJS_Target("D:/config/b.toml", 0, "-", 1, Hash),
		_TJS_Target("D:\config\b.toml", 1, "-", 1, Hash),
		_TJS_Target("D:\config\b.toml", 0, "-", 1, "-"),
		_TJS_Target("D:\CONFIG\CONFIG.toml", 0, "-", 1, Hash),
		_TJS_Target(Wal, 0, "-", 1, Hash),
		_TJS_Target(Stage, 0, "-", 1, Hash),
		_TJS_Target(Stage . ".tmp", 0, "-", 1, Hash),
		_TJS_Target(Sibling, 0, "-", 1, Hash),
		_TJS_Target(Sibling . ".tmp", 0, "-", 1, Hash),
		_TJS_Target("D:\config\" . _CTT_Repeat("n", 230), 0, "-", 1, Hash),
		Map("path", "D:\config\b.toml"),
		"D:\config\b.toml"]
	Extra := _TJS_Target("D:\config\b.toml", 0, "-", 1, Hash)
	Extra["note"] := 1
	Bad.Push(Extra)
	Renamed := _TJS_Target("D:\config\b.toml", 0, "-", 1, Hash)
	Renamed.Delete("new_hash"), Renamed["hash"] := Hash
	Bad.Push(Renamed)
	for Index, Second in Bad {
		Record := _TJS_Record()
		Record["targets"] := [Record["targets"][1], Second]
		AssertFalse(_TJS_Accepts(Record), "second target " . Index)
	}
	Record := _TJS_Record()
	Record["targets"] := [Record["targets"][2], Record["targets"][1]]
	AssertFalse(_TJS_Accepts(Record), "the locator may only be published last")
}
Test("config journal schema: a target may not alias any owned file (journal-targets)",
	_TJS_TargetRefusals)

_TJS_LegacyTargetBudget() {
	Hash := _CTT_Hash("x")
	Record := _TJS_Record()
	Record["version"] := CONFIG_TRANSITION_LEGACY_WAL_VERSION
	Record["targets"] := []
	Loop 8
		Record["targets"].Push(_TJS_Target("D:\c\f" . A_Index, 0, "-", 1, Hash))
	AssertTrue(_TJS_Accepts(Record), "eight targets fit a first-version frame")
	Frame := _ConfigTransitionSerialize(Record, "C:\stable\paths.toml")
	AssertEqual(8, _ConfigTransitionParse(Frame, "C:\stable\paths.toml")["targets"].Length)
	Record["targets"].Push(_TJS_Target("D:\c\f9", 0, "-", 1, Hash))
	AssertFalse(_TJS_Accepts(Record), "nine do not")
	Record["version"] := CONFIG_TRANSITION_WAL_VERSION
	AssertTrue(_TJS_Accepts(Record), "the current version has no such limit")
}
Test("config journal schema: the first version keeps its eight targets (journal-legacy)",
	_TJS_LegacyTargetBudget)





; ===============================
; ===============================
; ======= 4/ Stored Frame =======
; ===============================
; ===============================

_TJS_FrameIsExact() {
	Hash := _CTT_Hash("old")
	Expected := "ERGOPTI_CONFIG_TRANSITION_WAL`nversion=2`nphase=prepared`ntx_id=tjs"
		. "`nlocator=433A5C737461626C655C70617468732E746F6D6C`ntarget_count=2"
		. "`ntarget.1.path=443A5C636F6E6669675C636F6E6669672E746F6D6C"
		. "`ntarget.1.old_present=1`ntarget.1.old_hash=" . Hash
		. "`ntarget.1.new_present=1`ntarget.1.new_hash=" . Hash
		. "`ntarget.2.path=433A5C737461626C655C70617468732E746F6D6C"
		. "`ntarget.2.old_present=1`ntarget.2.old_hash=" . Hash
		. "`ntarget.2.new_present=0`ntarget.2.new_hash=-"
	AssertEqual(Expected,
		_ConfigTransitionSerialize(_TJS_Record(), "C:\stable\paths.toml"))
	Parsed := _ConfigTransitionParse(Expected, "C:\stable\paths.toml")
	AssertEqual("prepared", Parsed["phase"])
	AssertEqual("tjs", Parsed["tx_id"])
	AssertEqual("C:\stable\paths.toml", Parsed["locator"])
	AssertEqual(1, Parsed["targets"][2]["old_present"])
	AssertEqual(0, Parsed["targets"][2]["new_present"])
	AssertEqual("-", Parsed["targets"][2]["new_hash"])
}
Test("config journal schema: the frame on disk is byte exact (journal-frame)",
	_TJS_FrameIsExact)

_TJS_DamagedFrames() {
	Locator := "C:\stable\paths.toml"
	Good := _ConfigTransitionSerialize(_TJS_Record(), Locator)
	Damage := [
		["ERGOPTI_CONFIG_TRANSITION_WAL", "OTHER_WAL"],
		["version=2", "version=02"],
		["phase=prepared", "phase="],
		["tx_id=tjs", "tx_id=" . _CTT_Repeat("a", 65)],
		["tx_id=tjs", "tx_id=t.s"],
		["locator=43", "locator=zz"],
		["locator=43", "locator=FF"],
		["target_count=2", "target_count=1"],
		["target_count=2", "target_count=3"],
		["target_count=2", "target_count=0"],
		["target.2.path=43", "target.2.path=FF"],
		["target.2.path", "target.3.path"],
		["target.1.old_present=1", "target.1.old_present=2"],
		["target.1.old_hash=", "target.1.old_hash=x"],
		["target.1.new_present=1", "target.1.new_present=01"],
		["target.2.new_hash=-", "target.2.new_hash=--"]]
	for Edit in Damage {
		Damaged := StrReplace(Good, Edit[1], Edit[2], true, , 1)
		AssertTrue(Damaged != Good, "the edit " . Edit[2] . " applies")
		AssertEqual(0, _ConfigTransitionParse(Damaged, Locator), Edit[2])
	}
	AssertEqual(0, _ConfigTransitionParse(StrReplace(Good, "`n", "`r`n"), Locator))
	AssertEqual(0, _ConfigTransitionParse(Good . "`n", Locator))
	AssertEqual(0, _ConfigTransitionParse("", Locator))
	AssertEqual(0, _ConfigTransitionParse(0, Locator))
}
Test("config journal schema: a damaged frame never parses (journal-damaged)",
	_TJS_DamagedFrames)

; A frame of exactly the byte budget, built by tuning one path and the id.
_TJS_FrameOfSize(Wanted) {
	global CONFIG_TRANSITION_MAX_WAL_BYTES
	Hash := _CTT_Hash("x")
	Tail := ""
	Loop 10
		Tail .= "\" . _CTT_Repeat("d", 200)
	Record := _TJS_Record()
	Record["targets"] := []
	Record["tx_id"] := "a"
	Loop 14
		Record["targets"].Push(_TJS_Target("D:" . Tail . "\f" . A_Index,
			0, "-", 1, Hash))
	Frame := _ConfigTransitionSerialize(Record, "C:\stable\paths.toml")
	Missing := Wanted - StrLen(Frame)
	; One path character costs two bytes, one identifier character one
	Record["tx_id"] := _CTT_Repeat("a", 1 + Mod(Missing, 2))
	Missing := (Missing - Mod(Missing, 2)) // 2
	Pad := Record["targets"][1]["path"]
	while Missing > 0 {
		Step := Min(Missing, 200)
		if Step > 1
			Pad .= "\" . _CTT_Repeat("e", Step - 1)
		else
			Pad .= "e"
		Missing -= Step
	}
	Record["targets"][1]["path"] := Pad
	return Record
}

_TJS_ByteBudgetBoundary() {
	Locator := "C:\stable\paths.toml"
	Record := _TJS_FrameOfSize(CONFIG_TRANSITION_MAX_WAL_BYTES)
	Frame := _ConfigTransitionSerialize(Record, Locator)
	AssertTrue(Frame is String, "a frame of exactly 64 KiB is written")
	AssertEqual(65536, StrLen(Frame))
	AssertEqual(14, _ConfigTransitionParse(Frame, Locator)["targets"].Length)
	Record["tx_id"] .= "a"
	AssertFalse(_ConfigTransitionSerialize(Record, Locator) is String,
		"one byte more is not")
}
Test("config journal schema: 64 KiB is the last writable frame (journal-budget)",
	_TJS_ByteBudgetBoundary)
