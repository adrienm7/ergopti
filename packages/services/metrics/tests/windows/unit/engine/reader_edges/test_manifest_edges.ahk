; tests/unit/metrics/engine/reader_edges/test_manifest_edges.ahk

; ==============================================================================
; MODULE: Manifest Edge Tests
; DESCRIPTION:
; The exact limits of the manifest: a read without bounds, every refused table
; named, the first and last credited instant of the app in front, and a shared
; media schema of another shape.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk

; What a worker's projection holds before any parent gave it a snapshot.
global _RXM_FIRST_SNAPSHOT := KLRForegroundProjection.worker_snapshot





; =======================
; =======================
; ======= 1/ Rows =======
; =======================
; =======================

_RXM_Day(Db, Day, App, Chars) {
	ReaderStore_Put(Db, "agg_app_day", "device_id", "pc", "date", Day, "app", App, "chars", Chars)
}

_RXM_NoBounds(Db, Lines) {
	; An unreadable date sorts after every real one; without a bound it is kept.
	_RXM_Day(Db, "2026-03-04", "a.exe", 1), _RXM_Day(Db, "unknown", "a.exe", 2)
	for Read in [KLR_ReadManifest, KLR_ReadManifestBase, (Store) => JsonParse(KLR_BuildManifestJson(Store))] {
		Manifest := Read(Db)
		AssertEqual("2 1 2", Manifest.Count . " " . Manifest["2026-03-04"]["a.exe"]["chars"] . " " . Manifest["unknown"]["a.exe"]["chars"],
			"a read without bounds leaves no day out")
	}
}
Test("Manifest edges: a read without bounds leaves no day out (manifest-edge-no-bounds)", ReaderStore_Run.Bind(_RXM_NoBounds))

_RXM_SameDay(Db, Lines) {
	_RXM_Day(Db, "2026-03-04", "a.exe", 1)
	ReaderStore_Put(Db, "agg_system_day", "device_id", "pc", "date", "2026-03-04", "wifi_changes", 3)
	Apps := KLR_ReadManifest(Db)["2026-03-04"]
	AssertEqual("2 1 3", Apps.Count . " " . Apps["a.exe"]["chars"] . " " . Apps["_system"]["wifi_changes"], "the machine's row joins the apps of its day")
}
Test("Manifest edges: the machine and the apps share a day (manifest-edge-same-day)", ReaderStore_Run.Bind(_RXM_SameDay))

_RXM_AllRefused(Db, Lines) {
	for Row in SQLite_Query(Db, "SELECT name FROM sqlite_schema WHERE type='table' AND (name LIKE 'agg_%' OR name='ngram_media_keys');")
		AssertTrue(SQLite_Exec(Db, "DROP TABLE " . Row["name"] . ";"))
	Named(Read) {
		KLR_BeginPartialRead()
		Read(Db)
		return KLR_DescribePartialRead(KLR_EndPartialRead())
	}
	Rows(Labels) {
		Text := ""
		for Label in StrSplit(Labels, "|")
			Text .= (A_Index > 1 ? ", " : "") . "manifest/" . Label . (Label = "media" ? "" : " rc=1")
		return Text
	}
	First := "app_day|buckets|burst|session|chars_class|errors|ergo|layouts|kc_hold|media|"
	AssertEqual(Rows(First . "titles|switches_to|system_day|hourly|hourly_min5"), Named(KLR_ReadManifest), "each table is named once, in the order it is read")
	AssertEqual(Rows(First . "switches_to|system_day|titles|hourly histograms|hourly|hourly_min5 histograms|hourly_min5"), Named(KLR_BuildManifestJson))
}
Test("Manifest edges: every refused table is named (manifest-edge-all-refused)", ReaderStore_Run.Bind(_RXM_AllRefused))

_RXM_Normalised(Db, Lines) {
	for Hour in ["09", "10", "11"]
		ReaderStore_Put(Db, "agg_app_day_hourly", "device_id", "pc", "date", "2026-03-04", "app", "a.exe", "hour", Hour, "c", 1, "e", 1, "es", 0, "em", 1,
			"e_buckets_json", Hour = "11" ? '{"5":2}' : '{"5":1}')
	Asked := ""
	Normalise(Target, Raw, Label) {
		Asked .= Raw . Label . "|"
		return KLR_MergeJsonNumberMap(Target, Raw, Label)
	}
	Series := JsonParse(KLR_EncodedTimeSeries(Db, false, "", Normalise)["2026-03-04"]["a.exe"])
	AssertEqual('{"5":1}hourly error buckets|{"5":2}hourly error buckets|', Asked, "one text is read once, whatever the hours that hold it")
	AssertEqual("1 1 2", Series["09"]["e_buckets"]["5"] . " " . Series["10"]["e_buckets"]["5"] . " " . Series["11"]["e_buckets"]["5"])
}
Test("Manifest edges: equal histograms are read once (manifest-edge-histograms)", ReaderStore_Run.Bind(_RXM_Normalised))





; ===================================
; ===================================
; ======= 2/ The app in front =======
; ===================================
; ===================================

_RXM_Snapshot(Changes*) {
	Snapshot := Map("app", "a.exe", "day", "2026-03-04", "origin", 1000, "activity", 4000, "now", 5000, "timeout", 2000)
	loop Changes.Length // 2
		Snapshot[Changes[A_Index * 2 - 1]] := Changes[A_Index * 2]
	return Snapshot
}

_RXM_SnapshotFields() {
	AssertEqual(0, _RXM_FIRST_SNAPSHOT, "a process that got no snapshot has none")
	AssertEqual("1 0 0", KLR_ForegroundSnapshotValid(_RXM_Snapshot("origin", 1)) . " " . KLR_ForegroundSnapshotValid(_RXM_Snapshot("day", ["2026-03-04"]))
		. " " . KLR_ForegroundSnapshotValid(_RXM_Snapshot("app", ["a.exe"])))
	for Field in ["origin", "activity", "now", "timeout"] {
		Renamed := _RXM_Snapshot("other", 1)
		Renamed.Delete(Field)
		AssertEqual(0, KLR_ForegroundSnapshotValid(Renamed), "a snapshot without its " . Field)
	}
	Manifest := Map()
	KLR_AddCapturedForegroundTime(Manifest, _RXM_Snapshot("activity", 1))
	AssertEqual(0, Manifest.Count, "a key at the very first instant is a known one")
	KLR_AddCapturedForegroundTime(Manifest, _RXM_Snapshot("day", "9999-99-99"))
	AssertEqual(1, Manifest.Count, "without bounds every day is in the range")
}
Test("Manifest edges: a snapshot is whole or refused (manifest-edge-snapshot)", _RXM_SnapshotFields)

_RXM_LiveBounds(Db, Lines) {
	Credited(Tick, Now, Bounds*) {
		KLHook.prev_app := "a.exe", KLHook.app_entered_at := 1000, KLHook.last_tick := Tick
		Manifest := Map()
		KLR_AddLiveForegroundTime(Manifest, Bounds[1], Bounds[2], Now)
		return Manifest.Count
	}
	KLWatch.is_session_active := false
	AssertEqual("0 1", Credited(1, KLWatchConst.SESSION_TIMEOUT_MS + 5000, "", "") . " " . Credited(4000, 5000, "", ""))
	; Asked again when midnight passes between the clock and the answer.
	loop {
		Today := FormatTime(, "yyyy-MM-dd")
		Before := SubStr(Today, 1, -1) . Chr(Ord(SubStr(Today, -1)) - 1), After := SubStr(Today, 1, -1) . Chr(Ord(SubStr(Today, -1)) + 1)
		Answer := Credited(4000, 5000, Today, Today) . " " . Credited(4000, 5000, "", Before) . " " . Credited(4000, 5000, After, "")
	} until Today == FormatTime(, "yyyy-MM-dd")
	AssertEqual("1 0 0", Answer, "today is in a range that starts or ends today, and in no neighbor's")
}
Test("Manifest edges: the app in front is credited today alone (manifest-edge-live-bounds)", ReaderStore_Run.Bind(_RXM_LiveBounds))





; ================================
; ================================
; ======= 3/ Shared schema =======
; ================================
; ================================

_RXM_MediaSchema(Db, Lines) {
	global _SharedDir
	Saved := _SharedDir, Folder := _FSWL_Path() . "-shared"
	Schema := FileRead(Saved . "\metrics\data\db\media_schema.sql", "UTF-8")
	Answer(Text) {
		if FileExist(Folder . "\metrics\data\db\media_schema.sql")
			FileDelete(Folder . "\metrics\data\db\media_schema.sql")
		FileAppend(Text, Folder . "\metrics\data\db\media_schema.sql", "UTF-8-RAW")
		try KLR__MediaProjectionRows(Db, "")
		catch Error as Err
			return Err.Message
		return "read"
	}
	try {
		DirCreate(Folder . "\metrics\data\db")
		_SharedDir := Folder
		AssertEqual("read", Answer(Schema))
		for Table in ["ngram_media_keys", "agg_app_day_media_hold"] {
			Declared := "CREATE TABLE IF NOT EXISTS " . Table
			for Text in [StrReplace(Schema, Declared, "CREATE TABLE " . Table), Schema . "`n" . Declared . "(x);"]
				AssertEqual("The shared semantic media schema declarations are unsupported.", Answer(Text), "one declaration of " . Table . ", no more, no less")
		}
	} finally {
		_SharedDir := Saved
		DirDelete(Folder, true)
	}
}
Test("Manifest edges: a media schema of another shape is refused (manifest-edge-media-schema)", ReaderStore_Run.Bind(_RXM_MediaSchema))
