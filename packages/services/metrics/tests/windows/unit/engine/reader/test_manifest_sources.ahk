; tests/unit/metrics/engine/reader/test_manifest_sources.ahk

; ==============================================================================
; MODULE: Manifest Foreground and Media Tests
; DESCRIPTION:
; The two manifest parts that are not plain sums: the time of the app still in
; front, and the media keys checked by the shared schema on their way out.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk





; ===================================
; ===================================
; ======= 1/ The app in front =======
; ===================================
; ===================================

_KMS_Snapshot(Changes := unset) {
	Snapshot := Map("app", "a.exe", "day", "2026-03-04", "origin", 1000, "activity", 4000, "now", 5000, "timeout", 2000)
	if IsSet(Changes)
		for Field, Value in Changes
			Snapshot[Field] := Value
	return Snapshot
}

_KMS_SnapshotValid() {
	Valid(Changes*) => KLR_ForegroundSnapshotValid(_KMS_Snapshot(Map(Changes*)))
	AssertEqual(1, KLR_ForegroundSnapshotValid(_KMS_Snapshot()))
	AssertEqual("1 1 1 1", Valid("activity", 0) . " " . Valid("activity", 5000) . " " . Valid("origin", 5000) . " " . Valid("timeout", 1))
	for Refused in ["", Map(), _KMS_Snapshot(Map("more", 1))]
		AssertEqual(0, KLR_ForegroundSnapshotValid(Refused))
	for Field in ["app", "day"] {
		Renamed := _KMS_Snapshot(Map("other", 1)), Renamed.Delete(Field)
		AssertEqual(0, KLR_ForegroundSnapshotValid(Renamed), "a snapshot without its " . Field)
	}
	for Changes in [["app", ""], ["app", 5], ["app", "a" . Chr(0)], ["app", Chr(0) . "a"], ["day", 20260304], ["day", ""], ["day", "2026-3-04"], ["day", "2026-03-04 "],
		["origin", 0], ["origin", -1], ["origin", 5001], ["origin", "1000"], ["origin", 1000.0], ["activity", -1], ["activity", 5001], ["activity", "4000"],
		["now", "5000"], ["now", -1], ["timeout", 0], ["timeout", -1], ["timeout", "2000"]]
		AssertEqual(0, Valid(Changes*), "refused " . Changes[1] . " <" . Changes[2] . ">")
}
Test("Manifest foreground: only a whole snapshot is used (manifest-foreground-snapshot)", _KMS_SnapshotValid)

_KMS_Captured() {
	Credited(Changes, Bounds*) {
		Manifest := Map()
		KLR_AddCapturedForegroundTime(Manifest, _KMS_Snapshot(Changes), Bounds*)
		return Manifest.Count ? Manifest["2026-03-04"]["a.exe"]["app_time_ms"] : "none"
	}
	AssertEqual(4000, Credited(Map()))
	AssertEqual("none 1", Credited(Map("origin", 5000)) . " " . Credited(Map("origin", 4999)))
	AssertEqual("none 4000", Credited(Map("activity", 3000)) . " " . Credited(Map("activity", 3001)), "an idle user is not in front of an app")
	AssertEqual(4000, Credited(Map("activity", 0)), "an unknown activity is not an idle one")
	AssertEqual("4000 none 4000 none", Credited(Map(), "2026-03-04") . " " . Credited(Map(), "2026-03-05") . " " . Credited(Map(), "", "2026-03-04") . " "
		. Credited(Map(), "", "2026-03-03"))
	Manifest := Map()
	KLR_AddCapturedForegroundTime(Manifest, _KMS_Snapshot()), KLR_AddCapturedForegroundTime(Manifest, _KMS_Snapshot(Map("now", 4001)))
	AssertEqual(7001, Manifest["2026-03-04"]["a.exe"]["app_time_ms"], "the time adds to what the app has")
	KLR_AddCapturedForegroundTime("", Map())
	Message := ""
	try KLR_AddCapturedForegroundTime(Map(), Map())
	catch ValueError as Err
		Message := Err.Message
	AssertEqual("Detached foreground projection requires a complete snapshot.", Message)
}
Test("Manifest foreground: a worker credits the time it was given (manifest-foreground-captured)", _KMS_Captured)

_KMS_Live(Db, Lines) {
	Idle := KLWatchConst.SESSION_TIMEOUT_MS
	Credited(App, Entered, Tick, Now, Bounds*) {
		KLHook.prev_app := App, KLHook.app_entered_at := Entered, KLHook.last_tick := Tick
		Manifest := Map()
		KLR_AddLiveForegroundTime(Manifest, Bounds.Length ? Bounds[1] : "", Bounds.Length > 1 ? Bounds[2] : "", Now)
		if !Manifest.Count
			return "none"
		for , Apps in Manifest
			for Name, Cell in Apps
				return Name . " " . Cell["app_time_ms"]
	}
	KLWatch.is_session_active := false, KLWatch.last_authorized_tick := 1
	AssertEqual("a.exe 4000", Credited("a.exe", 1000, 4000, 5000))
	AssertEqual("none none none", Credited("", 1000, 4000, 5000) . " " . Credited("a.exe", 0, 4000, 5000) . " " . Credited("a.exe", 5000, 4000, 5000))
	AssertEqual("a.exe 1", Credited("a.exe", 4999, 4000, 5000))
	Now := Idle + 100000
	AssertEqual("none", Credited("a.exe", 1000, 100000, Now), "an idle user is not in front of an app")
	AssertEqual("a.exe " . Now - 1000, Credited("a.exe", 1000, 100001, Now))
	AssertEqual("a.exe " . Now - 1000, Credited("a.exe", 1000, 0, Now), "without a session the last key is unknown")
	KLWatch.is_session_active := true
	AssertEqual("none", Credited("a.exe", 1000, 0, Now), "in a session its own clock tells")
	KLWatch.last_authorized_tick := 100001
	AssertEqual("a.exe " . Now - 1000, Credited("a.exe", 1000, 0, Now))
	AssertEqual("a.exe 4000", Credited("a.exe", 1000, 4000, 5000, "2020-01-01", "2999-01-01"))
	AssertEqual("none none", Credited("a.exe", 1000, 4000, 5000, "2999-01-01") . " " . Credited("a.exe", 1000, 4000, 5000, "", "2020-01-01"))
	KLR_AddLiveForegroundTime("", "", "", 5000)
	KLHook.app_entered_at := A_TickCount - 5000, KLHook.last_tick := A_TickCount
	Manifest := Map()
	KLR_AddLiveForegroundTime(Manifest)
	AssertEqual(1, Manifest.Count, "without a given instant it is now")
	KLRForegroundProjection.worker_snapshot := _KMS_Snapshot()
	Manifest := Map()
	KLR_AddLiveForegroundTime(Manifest, "2026-03-04", "2026-03-04", 9)
	AssertEqual(4000, Manifest["2026-03-04"]["a.exe"]["app_time_ms"], "a worker uses its snapshot, not its own hooks")
	Manifest := Map()
	KLR_AddLiveForegroundTime(Manifest, "2026-03-05")
	KLR_AddLiveForegroundTime(Manifest, "", "2026-03-03")
	AssertEqual(0, Manifest.Count)
}
Test("Manifest foreground: the app in front is credited until the user goes idle (manifest-foreground-live)", ReaderStore_Run.Bind(_KMS_Live))





; =============================
; =============================
; ======= 2/ Media keys =======
; =============================
; =============================

_KMS_Media(Db) {
	for Device, Factor in Map("pc", 1, "mac", 100) {
		ReaderStore_Put(Db, "ngram_media_keys", "device_id", Device, "date", "2026-03-04", "app", "a.exe", "media_id", "media.play_pause", "c", Factor)
		ReaderStore_Put(Db, "agg_app_day_media_hold", "device_id", Device, "date", "2026-03-04", "app", "a.exe", "media_id", "media.next_track",
			"sum_ms", 9 * Factor, "count", 3 * Factor, "max_ms", 4 * Factor, "tap_count", Factor, "hold_count", 2 * Factor)
	}
	ReaderStore_Put(Db, "ngram_media_keys", "device_id", "pc", "date", "2026-03-05", "app", "b.exe", "media_id", "media.next_track", "c", 5)
}

; The temporary tables a check left in the store.
_KMS_LeftOver(Db) => SQLite_Query(Db, "SELECT name FROM sqlite_temp_master WHERE type='table';").Length

_KMS_MediaCells(Db, Lines) {
	_KMS_Media(Db)
	loop 2 {
		Cell := KLR_ReadManifest(Db)["2026-03-04"]["a.exe"]
		AssertEqual("{media.play_pause:101} {media.next_track:{hold:202 m:400 n:303 s:909 tap:101}} 0", _WKB_Text(Cell["media_keys"]) . " "
			. _WKB_Text(Cell["media_hold"]) . " " . _KMS_LeftOver(Db), "each read cleans up after itself")
	}
	AssertEqual("{media.next_track:5}", _WKB_Text(KLR_ReadManifest(Db)["2026-03-05"]["b.exe"]["media_keys"]))
	AssertEqual(1, KLR__MediaProjectionRows(Db, " WHERE date='2026-03-05'")["keys"].Length)
	AssertEqual(0, KLR__MediaProjectionRows(Db, " WHERE date='2026-03-05'")["holds"].Length)
}
Test("Manifest media: the devices of a media key are added (manifest-media)", ReaderStore_Run.Bind(_KMS_MediaCells))

; The temporary tables a media read makes, in the order it removes them.
_KMS_CheckTables(Db) {
	Names := []
	KLR__MediaProjectionRows(Db, "", Watch)
	Watch(Database, Sql) {
		if RegExMatch(Sql, "^DROP TABLE IF EXISTS temp\.(\w+);$", &Found)
			Names.Push(Found[1])
		return SQLite_Exec(Database, Sql)
	}
	AssertEqual(2, Names.Length, "one table for the presses and one for the holds")
	return Names
}

; The refusal of a media read, "Type: message".
_KMS_Refusal(Db, Exec := unset) {
	try KLR__MediaProjectionRows(Db, "", Exec?)
	catch Error as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

_KMS_MediaOwnership(Db, Lines) {
	for Name in _KMS_CheckTables(Db) {
		SQLite_Exec(Db, "CREATE TEMP TABLE " . Name . "(x);")
		AssertEqual("Error: Semantic media validation owner already exists; replacement refused.", _KMS_Refusal(Db))
		AssertEqual(1, _KMS_LeftOver(Db), "a table of someone else stays")
		SQLite_Exec(Db, "DROP TABLE temp." . Name . ";")
	}
	SQLite_Exec(Db, "PRAGMA ignore_check_constraints=ON;")
	AssertEqual("Error: Semantic media validation requires native CHECK enforcement.", _KMS_Refusal(Db))
	SQLite_Exec(Db, "PRAGMA ignore_check_constraints=OFF;")
	AssertEqual("", _KMS_Refusal(Db))
}
Test("Manifest media: the check refuses a store it cannot trust (manifest-media-ownership)", ReaderStore_Run.Bind(_KMS_MediaOwnership))

_KMS_MediaRefusals(Db, Lines) {
	_KMS_Media(Db)
	; Refuses the statements that hold Needle; the others run for real.
	Failing(Needle, Answer) => (Database, Sql) => InStr(Sql, Needle) ? Answer() : SQLite_Exec(Database, Sql)
	Throwing() {
		throw Error("native refusal")
	}
	Breaking() {
		throw TypeError("a defect")
	}
	AssertEqual("KLRReadRefusal: Semantic media validation schema refused. 0", _KMS_Refusal(Db, Failing("CREATE TEMP", () => 0)) . " " . _KMS_LeftOver(Db))
	AssertEqual("KLRReadRefusal: Semantic media grouped rows refused by the shared SQL policy. 0", _KMS_Refusal(Db, Failing("INSERT", () => 0)) . " " . _KMS_LeftOver(Db))
	AssertEqual("KLRReadRefusal: native refusal 0", _KMS_Refusal(Db, Failing("INSERT", Throwing)) . " " . _KMS_LeftOver(Db))
	AssertEqual("Error: a defect 0", _KMS_Refusal(Db, Failing("INSERT", Breaking)) . " " . _KMS_LeftOver(Db), "a defect is no refused read")
	Unresolved := " Native temporary-owner cleanup remains unresolved."
	for Name in _KMS_CheckTables(Db)
		for Answer in [() => 0, Throwing] {
			AssertEqual("Error: Semantic media projection refused." . Unresolved . " 1", _KMS_Refusal(Db, Failing("EXISTS temp." . Name, Answer)) . " " . _KMS_LeftOver(Db),
				"the other table is still removed")
			SQLite_Exec(Db, "DROP TABLE temp." . Name . ";")
		}
	AssertEqual("Error: Semantic media grouped rows refused by the shared SQL policy." . Unresolved,
		_KMS_Refusal(Db, (Database, Sql) => RegExMatch(Sql, "^(INSERT|DROP)") ? 0 : SQLite_Exec(Database, Sql)))
}
Test("Manifest media: a refusal is named and leaves no table behind (manifest-media-refusals)", ReaderStore_Run.Bind(_KMS_MediaRefusals))

_KMS_MediaPolicy(Db, Lines) {
	SQLite_Exec(Db, "PRAGMA ignore_check_constraints=ON;")
	_KMS_Media(Db)
	ReaderStore_Put(Db, "ngram_media_keys", "device_id", "pc", "date", "2026-03-04", "app", "a.exe", "media_id", "media.eject", "c", 1)
	ReaderStore_Put(Db, "agg_app_day", "device_id", "pc", "date", "2026-03-04", "app", "a.exe", "chars", 7)
	SQLite_Exec(Db, "PRAGMA ignore_check_constraints=OFF;")
	AssertEqual("KLRReadRefusal: Semantic media grouped rows refused by the shared SQL policy.", _KMS_Refusal(Db), "a key outside the shared list")
	KLR_BeginPartialRead()
	Cell := KLR_ReadManifest(Db)["2026-03-04"]["a.exe"]
	AssertEqual("manifest/media 7 {} {}", KLR_DescribePartialRead(KLR_EndPartialRead()) . " " . Cell["chars"] . " " . _WKB_Text(Cell["media_keys"]) . " "
		. _WKB_Text(Cell["media_hold"]), "costs the media only")
	SQLite_Exec(Db, "DELETE FROM ngram_media_keys WHERE media_id='media.eject';")
	for Changes in ["date='2026-3-04'", "date=''", "app=''"] {
		SQLite_Exec(Db, "UPDATE ngram_media_keys SET " . Changes . " WHERE date='2026-03-05';")
		AssertEqual("KLRReadRefusal: Semantic media projection requires its captured date and application.", _KMS_Refusal(Db), Changes)
		SQLite_Exec(Db, "UPDATE ngram_media_keys SET date='2026-03-05',app='b.exe' WHERE c=5;")
	}
	AssertEqual("", _KMS_Refusal(Db))
}
Test("Manifest media: a row the shared schema refuses costs the media only (manifest-media-policy)", ReaderStore_Run.Bind(_KMS_MediaPolicy))
