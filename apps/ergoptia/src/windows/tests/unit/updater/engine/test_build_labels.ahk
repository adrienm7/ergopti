; tests/unit/updater/engine/test_build_labels.ahk

; ==============================================================================
; MODULE: Build Label Tests
; DESCRIPTION:
; What the About menu says of the running program: its version and its commit,
; the release that waits, and when an update was last looked for, on this
; computer's own clock.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\function_double.ahk





; ==============================
; ==============================
; ======= 1/ The program =======
; ==============================
; ==============================

_UpdLbl_Identity() {
	global BUNDLE_VERSION
	Identity := 0
	Read(Version, Resolve) => UpdaterDouble_During([DiagSnapshot_ResolveCommit, Resolve],
		() => UpdaterLog_Of(() => Identity := Updater_ResolveBuildIdentity(Version, "a folder", "a stamp")))
	Asked := 0
	Found(Folder, Stamp) {
		Asked := Folder . "|" . Stamp
		return Map("commit", "abc123", "source", "build")
	}
	AssertEqual("[INFO] [Updater] Build identity: release build 1.2.3, commit abc123 (source build).`n", Read("1.2.3", Found))
	AssertEqual("a folder|a stamp", Asked)
	AssertEqual("release 1.2.3 abc123", Identity["kind"] . " " . Identity["version"] . " " . Identity["commit"])
	AssertEqual("[INFO] [Updater] Build identity: local build from source, commit unknown (source unknown).`n",
		Read("local", (*) => Map("commit", "guess", "source", "unknown")))
	AssertEqual("local  ", Identity["kind"] . " " . Identity["version"] . " " . Identity["commit"])
	Broken(*) {
		throw Error("no folder")
	}
	AssertEqual("[ERROR] [Updater] Build commit resolution raised: no folder.`n"
		. "[INFO] [Updater] Build identity: release build 1.2.3, commit unknown (source unknown).`n", Read("1.2.3", Broken))
	AssertEqual("", Identity["commit"])
	Unstamped := 0
	UpdaterDouble_During([DiagSnapshot_ResolveCommit, (Arguments*) => (Unstamped := Arguments.Length, Found("", ""))],
		() => Updater_ResolveBuildIdentity("1.2.3", "a folder"))
	AssertEqual(1, Unstamped, "the program's own stamp is read")
	Saved := BUNDLE_VERSION
	try {
		BUNDLE_VERSION := "1.2.3+4"
		AssertEqual("local", Updater_CurrentVersion(), "a source run has no version")
		for Stamp in ["__BUNDLE_VERSION__", "", "+4"]
			AssertEqual("local", Updater_DisplayVersion(Stamp, false), "a build without a version: " . Stamp)
		AssertEqual("1.2.3", UpdaterDouble_During([Updater_IsLocalSource, () => false], Updater_CurrentVersion))
	} finally BUNDLE_VERSION := Saved
	AssertTrue(Updater_IsLocalSource())
}
Test("Build labels: the program knows its version and its commit (build-labels)", _UpdLbl_Identity)

_UpdLbl_Templates() {
	Fill(Template) => _Updater_FillRow(Template, Map("a", "{b}", "b", "2"))
	for Template, Expected in Map("", "", "plain", "plain", "{a}", "{b}", "{b}{b}", "22", "x{b}y{b}z", "x2y2z", "{c} {b}", "{c} 2",
		"{ b}{b", "{ b}{b")
		AssertEqual(Expected, Fill(Template), "template <" . Template . ">")
	Refusal := ""
	try Updater_VersionRowLabel("release", "", "abc")
	catch ValueError as Err
		Refusal := Err.Message
	AssertEqual("A release row needs its version", Refusal)
	AssertEqual(StrReplace(StrReplace(t("menu.about.version_release"), "{version}", "1.0.0"), "{commit}", "abc"),
		Updater_VersionRowLabel("release", "1.0.0", "abc"))
	Refusal := ""
	try Updater_VersionRowLabel("other", "1.0.0", "abc")
	catch ValueError as Err
		Refusal := Err.Message
	AssertEqual("Unknown build kind: other", Refusal)
	AssertEqual("a row", Updater_PendingVersionLabel("a row", ""))
	AssertEqual(StrReplace(StrReplace(t("menu.about.version_pending"), "{label}", "a row"), "{tag}", "v2"),
		Updater_PendingVersionLabel("a row", "v2"))
}
Test("Build labels: each value takes its own place in a row (build-labels)", _UpdLbl_Templates)





; =================================
; =================================
; ======= 2/ The last check =======
; =================================
; =================================

_UpdLbl_LastCheck() {
	Say(Key) => Key == "menu.about.date_time" ? "{year}-{month}-{day} {hour}:{minute}" : Key . " {date}"
	Row(Record) => Updater_LastCheckRowLabel(Record, (Epoch) => Epoch == 1000 ? "202601020304" : "209912312359", Say)
	for Record in [0, "", Map(), Map("last_success_at", 1000)]
		AssertEqual("menu.about.last_check_never {date}", Row(Record))
	AssertEqual("menu.about.last_check 2026-01-02 03:04", Row(Map("last_check_at", 1000, "last_success_at", 1000)))
	AssertEqual("menu.about.last_check 2026-01-02 03:04", Row(Map("last_check_at", 1000, "last_success_at", 1001)))
	AssertEqual("menu.about.last_check_failed 2026-01-02 03:04", Row(Map("last_check_at", 1000, "last_success_at", 999)))
	AssertEqual("menu.about.last_check_failed 2026-01-02 03:04", Row(Map("last_check_at", 1000)))
}
Test("Build labels: the last check is dated and says whether it answered (build-labels)", _UpdLbl_LastCheck)

; Every field of the time is this computer's, to the second.
_UpdLbl_Clock() {
	Now := DateDiff(A_NowUTC, "19700101000000", "Seconds")
	Offset := Round(DateDiff(A_Now, A_NowUTC, "Seconds") / 60)
	; The same day at another hour, minute and second.
	for Shift in [0, -3725, 7384] {
		Expected := DateAdd(DateAdd("19700101000000", Now + Shift, "Seconds"), Offset, "Minutes")
		AssertEqual(Expected, _Updater_LocalTime(Now + Shift))
	}
	Seen := ""
	Convert(Zone, Utc, Epoch) {
		AssertEqual(0, Zone, "the zone of this computer")
		AssertEqual(1000000000, Epoch)
		loop 8
			Seen .= NumGet(Utc, (A_Index - 1) * 2, "UShort") . " "
		return Utc
	}
	AssertEqual("20010909014640", UpdaterDouble_During([NativeZoneLocalFromUtc, Convert], () => _Updater_LocalTime(1000000000)))
	AssertEqual("2001 9 0 9 1 46 40 0 ", Seen)
}
Test("Build labels: a time is shown on this computer's clock (build-labels)", _UpdLbl_Clock)
