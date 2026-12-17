; tests/unit/metrics/engine/reader/test_klr_cache_save_cadence.ahk

; ==============================================================================
; MODULE: Reader Cache Save Cadence Tests
; DESCRIPTION: Save timing must avoid redundant copies without delaying recovery.
; ==============================================================================

#Requires AutoHotkey v2.0

_KLRCSC_SaveCadence(Mode) {
	_KLRDC_EnsureSharedDir()
	_KLRDC_Reset()
	Locked := 0
	Stored := 0
	try {
		_KLRDC_WriteLedger(_KLRDC_Header() . _KLRDC_TypingBatch(1,
			"2026-01-01 10:00:00.000", "2026-01-01", "fixture.exe", ["a"]))
		_KLRDC_BuildAsWorker()
		Path := KLR_CachePath(_KLRDC_Root())
		OldOffset := _KLRDC_StoredOffset()
		_KLRDC_AppendLedger(_KLRDC_TypingBatch(2,
			"2026-01-01 10:00:03.000", "2026-01-01", "fixture.exe", ["b"]))
		Db := _KLRDC_BuildAsWorker()
		AssertFalse(KLRCache.readonly, "the tail must produce a private writable candidate")
		AssertEqual(2, SQLite_Query(Db, "SELECT SUM(chars) AS n FROM agg_app_day;")[1]["n"])
		AssertEqual(OldOffset, _KLRDC_StoredOffset(), "the recent disk image must still precede the candidate")
		Stamp := Mode = "recent" ? A_Now : Mode = "future" ? DateAdd(A_Now, 3600, "Seconds")
			: Mode = "invalid" ? "invalid" : DateAdd(A_Now, -KLR_CACHE_MIN_SAVE_INTERVAL_S - 60, "Seconds")
		KLRCache.saved_at := Stamp
		Before := KLR_LedgerSnapshot(Path)
		if Mode = "refused" {
			Locked := FileOpen(Path, "r-wd")
			AssertTrue(IsObject(Locked))
		}
		Diagnostic := _KLRDC_Root() . "cadence.log"
		Saved := KLR_CacheSaveIfOwned(_KLRDC_Root(), Diagnostic)
		if Mode = "recent" || Mode = "refused" {
			AssertFalse(Saved)
			AssertEqual(Stamp, KLRCache.saved_at, "a skipped or failed save must not renew the cadence")
			AssertTrue(KLR_LedgerSnapshotIsSame(Before, KLR_LedgerSnapshot(Path)))
			if Mode = "refused" {
				AssertContains(FileRead(Diagnostic, "UTF-8"), "KLR cache save failed: atomic publish")
				Locked.Close()
				Locked := 0
			}
			AssertEqual(OldOffset, _KLRDC_StoredOffset())
			if Mode = "recent"
				return
			AssertTrue(KLR_CacheSaveIfOwned(_KLRDC_Root(), Diagnostic),
				"an expired save must retry immediately after native replacement refusal clears")
		} else {
			AssertTrue(Saved, "expired, future and invalid timestamps must permit a fresh image")
		}
		AssertTrue(KLRCache.saved_at != Stamp, "only a successful save must renew the timestamp")
		AssertTrue(DateDiff(A_Now, KLRCache.saved_at, "Seconds") >= 0)
		AssertEqual(FileGetSize(_KLRDC_LedgerPath()), _KLRDC_StoredOffset())
		Stored := SQLite_Open(Path, SQLiteConst.OPEN_RO)
		AssertTrue(Stored != 0)
		AssertEqual(2, SQLite_Query(Stored, "SELECT SUM(chars) AS n FROM agg_app_day;")[1]["n"])
		SQLite_Close(Stored)
		Stored := 0
		Published := KLR_LedgerSnapshot(Path)
		AssertFalse(KLR_CacheSaveIfOwned(_KLRDC_Root(), Diagnostic),
			"a successful retry must restore the normal copy throttle")
		AssertTrue(KLR_LedgerSnapshotIsSame(Published, KLR_LedgerSnapshot(Path)))
	} finally {
		SQLite_Close(Stored)
		if IsObject(Locked)
			Locked.Close()
		_KLRDC_Cleanup()
	}
}
for Mode in ["recent", "expired", "future", "invalid", "refused"]
	Test("KLR cache cadence: " . Mode . " timestamp and publication (klr-cache-save-cadence)",
		_KLRDC_CheckTeardown.Bind(_KLRCSC_SaveCadence.Bind(Mode)))


; Field log of 2026-12-17: every idle warm-up worker attached the 1.1 GB reader
; image, applied a few kilobytes of ledger and saved the whole image again (48 s,
; working set 0.4 -> 1.0 GB), because a 5 min cadence is shorter than the time
; between warm-ups. The cadence is an hour now, and only a large unsaved tail
; saves sooner (klr-cache-save-cadence-hour).
_KLRCSC_SaveDueRule() {
	Now := A_Now
	HalfHour := DateAdd(Now, -1800, "Seconds")
	AssertFalse(KLR_CacheSaveDue(HalfHour, Now, 5637),
		"an image saved 30 min ago with a few KB of new ledger is not rewritten")
	AssertTrue(KLR_CacheSaveDue(HalfHour, Now, KLR_CACHE_MAX_UNSAVED_BYTES),
		"a large unsaved tail saves before the interval")
	AssertTrue(KLR_CacheSaveDue(DateAdd(Now, -KLR_CACHE_MIN_SAVE_INTERVAL_S, "Seconds"), Now, 0),
		"an image as old as the interval is saved")
	AssertTrue(KLR_CacheSaveDue("", Now, 0), "a never-saved image is saved")
	AssertTrue(KLR_CacheSaveDue("invalid", Now, 0), "an unreadable stamp is saved")
	AssertTrue(KLR_CacheSaveDue(DateAdd(Now, 3600, "Seconds"), Now, 0), "a future stamp is saved")
	AssertTrue(KLR_CACHE_MIN_SAVE_INTERVAL_S >= 3600,
		"the cadence must outlast the idle warm-up interval, or every warm-up rewrites the image")
	AssertEqual(600, KLR_CacheUnsavedBytes(Map("a", 1000, "b", 50), Map("a", 400, "b", 50, "c", 9)))
	AssertEqual(30, KLR_CacheUnsavedBytes(Map("new", 30), Map()), "a ledger the image never saw counts whole")
	AssertEqual(0, KLR_CacheUnsavedBytes(Map("a", 10), Map("a", 20)), "a smaller offset adds nothing")
}

Test("KLR cache cadence: an hour, or a large unsaved tail (klr-cache-save-cadence-hour)", _KLRCSC_SaveDueRule)
