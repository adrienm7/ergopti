; tests/unit/updater/engine/test_last_check_vectors.ahk

; ==============================================================================
; MODULE: About Last-Check Row Vectors
; DESCRIPTION:
; Replays _shared/updater/data/last_check_vectors.json against the AHK ports:
; the row that says when the automatic check last ran, and the release named on
; the version row. The Lua drivers replay the same file.
; ==============================================================================

#Requires AutoHotkey v2.0

_TLC_Vectors() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\updater\data\last_check_vectors.json", "UTF-8"))
}

_TLC_Stamp(Time, *) {
	return Format("{:04}{:02}{:02}{:02}{:02}00", Time["year"], Time["month"], Time["day"], Time["hour"], Time["min"])
}

_TLC_LastCheck() {
	Data := _TLC_Vectors(), Templates := Data["templates"]
	AssertTrue(Data["last_check"].Length >= 4, "the shared vectors must load")
	for Vector in Data["last_check"]
		AssertEqual(Vector["expected"], Updater_LastCheckRowLabel(Vector["record"],
			_TLC_Stamp.Bind(Vector.Get("time", 0)), Templates.Get.Bind(Templates)), Vector["id"])
	AssertEqual("N", Updater_LastCheckRowLabel(0, _TLC_Stamp, Templates.Get.Bind(Templates)), "an unreadable record")
}
Test("updater: the About row says when the automatic check last ran (last-check-row)", _TLC_LastCheck)

_TLC_Pending() {
	Data := _TLC_Vectors(), Templates := Data["templates"]
	for Vector in Data["pending"]
		AssertEqual(Vector["expected"], Updater_PendingVersionLabel(Vector["label"], Vector["tag"],
			Templates.Get.Bind(Templates)), Vector["id"])
}
Test("updater: the version row names the release a check found (version-row-pending)", _TLC_Pending)

; The time shown is this PC's, seasonal offset of that day included.
_TLC_LocalTime() {
	Now := DateDiff(A_NowUTC, "19700101000000", "Seconds")
	AssertTrue(Abs(DateDiff(_Updater_LocalTime(Now), A_Now, "Seconds")) <= 2, "the current time reads as the clock does")
}
Test("updater: the last check is shown on this PC's clock (last-check-local-time)", _TLC_LocalTime)
