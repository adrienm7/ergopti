; tests/unit/updater/engine/test_background_check.ahk

; ==============================================================================
; MODULE: Background Check Tests
; DESCRIPTION:
; The check nobody asked for: what it remembers between two starts, what it
; says in the log, and the one balloon a new release gets. It must never ask
; twice at once, never speak during a pause and never repeat an announcement.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/scripted_request.ahk

; Runs Fn(Store, Clock, Seen) on an isolated check record; Seen holds the
; balloons shown and the tray redraws asked for.
_TBGC_With(Fn, Record := Map("seed", "7f3a9c21e5b04d68"), Doubles := []) {
	global UPDATER_LATEST_RELEASE, UPDATER_LAST_NOTIFIED_TAG, _UpdaterBalloon
	Had := IsSet(UPDATER_LATEST_RELEASE), Latest := Had ? UPDATER_LATEST_RELEASE : ""
	Tag := UPDATER_LAST_NOTIFIED_TAG, Balloon := _UpdaterBalloon
	Requests := _UpdaterTest_SaveRequestState()
	Seen := {Balloons: [], Menus: 0, Shows: true}
	Show(Text, Options) => (Seen.Balloons.Push({Text: Text, Title: Options["title"], Sound: Options["sound"]}), Seen.Shows)
	Body(Store, Clock) {
		All := [[NotifierSend, Show], [_Updater_ScheduleMenuRebuildForRequest, (*) => Seen.Menus += 1],
			[_Updater_InstalledChannel, () => "main"]]
		All.Push(Doubles*)
		UpdaterDoubles_With(All, () => Fn(Store, Clock, Seen))
	}
	try {
		_UpdaterTest_ResetRequestState()
		UPDATER_LATEST_RELEASE := "", UPDATER_LAST_NOTIFIED_TAG := "", _UpdaterBalloon := {Owned: false, ShowPending: false}
		_UCSch_With(Record, 1700000000, 1699990000, 86400, Body)
	} finally {
		_UpdaterTest_RestoreRequestState(Requests)
		UPDATER_LATEST_RELEASE := Had ? Latest : unset
		UPDATER_LAST_NOTIFIED_TAG := Tag, _UpdaterBalloon := Balloon
	}
}

_TBGC_Request() => _Updater_NewRequestContext("background", false, "main")





; =============================
; =============================
; ======= 1/ The record =======
; =============================
; =============================

_TBGC_Record() {
	_TBGC_With(Fresh, "")
	Fresh(Store, Clock, Seen) {
		global _UpdaterCheckState
		Log := UpdaterLog_Of(_Updater_CheckState)
		AssertEqual("[DEBUG] [Updater] Update-check record loaded (last check never, failures 0).`n", Log)
		AssertTrue(RegExMatch(_UCSch_Record(Store)["seed"], "^[0-9a-f]{16}$"))
		AssertEqual("", UpdaterLog_Of(_Updater_CheckState), "the record is read once")
		First := _UCSch_Record(Store)["seed"]
		_UpdaterCheckState := 0, Store.Values.Clear()
		_Updater_CheckState()
		AssertTrue(First != _UCSch_Record(Store)["seed"], "each install spreads its checks its own way")
		Drawn(Bound) {
			_UpdaterCheckState := 0, Store.Values.Clear()
			UpdaterDoubles_With([[Random, (Bounds*) => Bounds[Bound]]], _Updater_CheckState)
			return _UCSch_Record(Store)["seed"]
		}
		AssertEqual("0000000000000000 7fffffff7fffffff", Drawn(1) . " " . Drawn(2), "the widest range of seeds")
	}
	_TBGC_With(Stored, Map("seed", "s", "last_check_at", "noon", "failures", 2, "last_notified_tag", "v1.5.0"))
	Stored(Store, Clock, Seen) {
		global UPDATER_LAST_NOTIFIED_TAG
		Log := UpdaterLog_Of(_Updater_CheckState)
		AssertContains(Log, "[WARNING] [Updater] Dropped the invalid 'last_check_at' of the stored update-check record.`n")
		AssertContains(Log, "(last check never, failures 2)")
		AssertEqual("v1.5.0", UPDATER_LAST_NOTIFIED_TAG)
		AssertEqual(0, Store.Writes, "reading changes nothing")
	}
}
Test("updater background: the check record is read once and cleaned", _TBGC_Record)

_TBGC_Storage() {
	_TBGC_With(Check)
	Check(Store, Clock, Seen) {
		global _UpdaterCheckState
		Raises(*) {
			throw Error("no registry")
		}
		Read := Store.Port["read_exact"], Write := Store.Port["write"]
		Store.Port["read_exact"] := Raises
		AssertEqual("", _Updater_CheckState(), "a record that cannot be read is not invented")
		AssertEqual("", Updater_CheckHealth())
		_Updater_RecordBackgroundCheck(true, _TBGC_Request())
		_Updater_RecordNotifiedTag("v2.0.0")
		AssertEqual(0, Store.Writes, "and never overwritten")
		Store.Port["read_exact"] := Read
		Store.Port["write"] := Raises
		Log := UpdaterLog_Of(() => _Updater_RecordNotifiedTag("v2.0.0"))
		AssertContains(Log, "[ERROR] [Updater] The update-check record write raised: no registry.`n")
		AssertContains(Log, "[ERROR] [Updater] Could not save the update-check record; ")
		AssertEqual("v2.0.0", _UpdaterCheckState["last_notified_tag"], "this session still remembers it")
		Store.Port["write"] := (*) => false
		AssertContains(UpdaterLog_Of(() => _Updater_RecordNotifiedTag("v2.0.1")), "Could not save the update-check record; ")
		Store.Port["write"] := Write
		AssertEqual("", UpdaterLog_Of(() => _Updater_RecordNotifiedTag("v2.0.2")))
	}
}
Test("updater background: a record that cannot be saved is reported and kept in memory", _TBGC_Storage)

; Writing can yield: an offer told meanwhile must not change the record being written.
_TBGC_WriteInTheMiddle() {
	_TBGC_With(Check)
	Check(Store, Clock, Seen) {
		global _UpdaterCheckState
		Written := []
		Write(Key, State) {
			if !Written.Length {
				Written.Push(""), _Updater_RecordNotifiedTag("v2.0.1")
				Written[1] := State["last_notified_tag"]
			} else
				Written.Push(State["last_notified_tag"])
			return true
		}
		UpdaterDoubles_With([[_Updater_CheckStateWrite, Write]], () => _Updater_RecordNotifiedTag("v2.0.0"))
		AssertEqual("v2.0.0", Written[1], "the first record is written as it was")
		AssertEqual("v2.0.1", Written[2])
		AssertEqual("v2.0.1", _UpdaterCheckState["last_notified_tag"], "the last offer is the one remembered")
	}
}
Test("updater background: a record being written is not changed by the next offer", _TBGC_WriteInTheMiddle)

; Without the suite's store, the real storage port is the one used.
_TBGC_RealPort() {
	global _UpdaterCheckStateStore, _UpdaterClockFn
	SavedStore := _UpdaterCheckStateStore, SavedClock := _UpdaterClockFn
	Calls := []
	try {
		_UpdaterCheckStateStore := 0
		UpdaterDoubles_With([[ST_ReadExact, (Key) => (Calls.Push(Key), {Ok: true, Value: "kept"})],
			[ST_Set, (Key, Value) => (Calls.Push(Key . "=" . Value), true)]], Use)
		Use() {
			AssertEqual("kept", _Updater_CheckStateRead("k").Value)
			AssertEqual(true, _Updater_CheckStateWrite("k", "v"))
		}
		AssertEqual("k", Calls[1]), AssertEqual("k=v", Calls[2])
		_UpdaterClockFn := 0
		Now := _Updater_EpochNow()
		AssertTrue(Abs(Now - DateDiff(A_NowUTC, "19700101", "Seconds")) <= 1, "the clock counts seconds since 1970, in UTC")
	} finally
		_UpdaterCheckStateStore := SavedStore, _UpdaterClockFn := SavedClock
}
Test("updater background: the driver keeps its record in its own storage", _TBGC_RealPort)

_TBGC_Rows() {
	Failed := Map("seed", "s", "last_check_at", 1699999000, "last_success_at", 1699000000, "failures", 3)
	_TBGC_With(Check, Failed)
	Check(Store, Clock, Seen) {
		AssertEqual(Updater_LastCheckRowLabel(_Updater_CheckState()), Updater_MenuLastCheckLabel())
		AssertEqual("1 1699000000", Updater_CheckHealth().Stale . " " . Updater_CheckHealth().LastSuccessAt)
	}
}
Test("updater background: the About row and the check window read the same record", _TBGC_Rows)

_TBGC_Decision() {
	_TBGC_With(Off, Map("seed", "s", "last_check_at", 1699999000))
	Off(Store, Clock, Seen) {
		global UPDATER_CHECK_INTERVAL
		UPDATER_CHECK_INTERVAL := 0
		Never := _Updater_ScheduleDecision()
		AssertEqual("0 300000 300000 never", Never.Due . " " . Never.WaitMs . " " . Never.ReevaluateMs . " " . Never.DueAt . Never.Reason)
		UPDATER_CHECK_INTERVAL := 60
		Clock.Now := 1700000000
		Due := _Updater_ScheduleDecision()
		AssertEqual("1 1000 300000", Due.Due . " " . Due.WaitMs . " " . Due.ReevaluateMs, "a due check waits a second at least")
		Store.Port["read_exact"] := (*) => {Ok: false}
		global _UpdaterCheckState := 0
		Unread := _Updater_ScheduleDecision()
		AssertEqual("0 300000 300000 ", Unread.Due . " " . Unread.WaitMs . " " . Unread.ReevaluateMs . " " . Unread.DueAt)
	}
}
Test("updater background: a check is due once, a second ahead at least", _TBGC_Decision)





; ==============================
; ==============================
; ======= 2/ The answers =======
; ==============================
; ==============================

_TBGC_Answers() {
	_TBGC_With(Check)
	Check(Store, Clock, Seen) {
		global UPDATER_NO_CHANNEL_RELEASE, UPDATER_LATEST_RELEASE
		Answer(Json, CheckOnly := false, Terminal := 0) => UpdaterLog_Of(
			() => _Updater_HandleBackgroundResult(Json, "1.0.0", _TBGC_Request(), Terminal, CheckOnly))
		Recorded(Outcome, Failures) => "[INFO] [Updater] Background check recorded: " . Outcome . " (consecutive failures: " . Failures . ").`n"
		Lead := "[INFO] [Updater] Background check result: "
		_Updater_CheckState()
		AssertEqual(Lead . "network unreachable.`n" . Recorded("failure", 1), Answer("", true))
		AssertEqual(Lead . "no release on channel main yet (current 1.0.0).`n" . Recorded("success", 0), Answer(UPDATER_NO_CHANNEL_RELEASE))
		AssertEqual("[WARNING] [Updater] Background check result: the release response carried no tag (current 1.0.0).`n"
			. Recorded("failure", 1), Answer('{"name":"x"}'))
		AssertEqual(Recorded("success", 0) . Lead . "up to date (current 1.0.0, latest v1.0.0, channel main).`n", Answer('{"tag_name":"v1.0.0"}'))
		AssertEqual("[DEBUG] [Updater] Background check cancelled (test end).`n", Answer("", , _Updater_NewAsyncCancellation("test end")))
		AssertEqual(0, Seen.Balloons.Length + Seen.Menus)
		AssertFalse(IsObject(UPDATER_LATEST_RELEASE))
		Request := _TBGC_Request()
		global _UpdaterPauseGeneration += 1
		Writes := Store.Writes
		Log := UpdaterLog_Of(() => _Updater_HandleBackgroundResult('{"tag_name":"v2.0.0"}', "1.0.0", Request))
		AssertFalse(InStr(Log, "Background check"), "it is not even read: " . Log)
		Feeds := 0
		UpdaterDoubles_With([[_Updater_FetchFeedJsonAsync, (*) => Feeds += 1]], () => _Updater_HandleBackgroundResult("", "1.0.0", Request))
		AssertEqual(0, Feeds, "and asks for nothing more")
		AssertEqual(Writes, Store.Writes, "an answer from before a pause is dropped")
		AssertEqual(0, Seen.Balloons.Length)
	}
}
Test("updater background: each answer is recorded and named in the log", _TBGC_Answers)

; The API is blocked: the public feed is asked for the same channel.
_TBGC_Feed() {
	Asked := []
	_TBGC_With(Check, , [[_Updater_FetchFeedJsonAsync, (Channel, Request, OnJson) => Asked.Push([Channel, Request, OnJson])]])
	Check(Store, Clock, Seen) {
		Request := _TBGC_Request()
		Log := UpdaterLog_Of(() => _Updater_HandleBackgroundResult("", "1.0.0", Request))
		AssertEqual("[INFO] [Updater] Background check: the GitHub API gave no list; reading the public Atom feed.`n", Log)
		AssertEqual("main", Asked[1][1])
		AssertTrue(Asked[1][2] == Request)
		Log := UpdaterLog_Of(() => Asked[1][3].Call('{"tag_name":"v2.0.0"}', Request))
		AssertContains(Log, "[INFO] [Updater] New release available (public feed, check only): v2.0.0 (current: 1.0.0).`n")
		AssertEqual(1, Seen.Balloons.Length)
		AssertEqual(Format(t("updater.tray_new_version_body"), "v2.0.0") . " " . t("update_check.check_only"), Seen.Balloons[1].Text)
		AssertEqual("v2.0.0", _UCSch_Record(Store)["last_notified_tag"])
		AssertEqual(1, Asked.Length, "the feed is asked once")
	}
}
Test("updater background: a blocked API is answered by the public feed", _TBGC_Feed)





; ==============================
; ==============================
; ======= 3/ The balloon =======
; ==============================
; ==============================

_TBGC_JSON := '{"tag_name":"v2.0.0","body":"notes","html_url":"h","published_at":"p","prerelease":true}'

_TBGC_Announces() {
	_TBGC_With(Check)
	Check(Store, Clock, Seen) {
		global UPDATER_LATEST_RELEASE, _UpdaterBalloon, UPDATER_LAST_NOTIFIED_TAG
		Tell := () => UpdaterLog_Of(() => _Updater_HandleBackgroundResult(_TBGC_JSON, "1.0.0", _TBGC_Request()))
		Log := Tell()
		AssertContains(Log, "[INFO] [Updater] New release available: v2.0.0 (current: 1.0.0).`n")
		AssertEqual(1, Seen.Balloons.Length)
		AssertEqual(Format(t("updater.tray_new_version_body"), "v2.0.0"), Seen.Balloons[1].Text)
		AssertEqual(t("updater.tray_new_version_title"), Seen.Balloons[1].Title)
		AssertEqual(true, Seen.Balloons[1].Sound)
		AssertTrue(_UpdaterBalloon.Owned && _UpdaterBalloon.ShowPending, "a click on it opens the offer")
		AssertEqual(1, Seen.Menus, "the tray's row names the new version")
		Known := UPDATER_LATEST_RELEASE
		AssertEqual("v2.0.0 notes h p 1", Known.Tag . " " . Known.Body . " " . Known.HtmlUrl . " " . Known.PublishedAt . " " . Known.Prerelease)
		AssertEqual(_TBGC_JSON, Known.RawJson)
		AssertEqual("v2.0.0", _UCSch_Record(Store)["last_notified_tag"])
		AssertContains(Tell(), "[INFO] [Updater] Background check result: v2.0.0 available, already notified.`n")
		AssertEqual(1, Seen.Balloons.Length)
		OnFeed := UpdaterLog_Of(() => _Updater_HandleBackgroundResult(_TBGC_JSON, "1.0.0", _TBGC_Request(), 0, true))
		AssertContains(OnFeed, "[INFO] [Updater] Background check result: v2.0.0 available, already notified.`n")
	}
}
Test("updater background: a new release is announced once, with its row in the tray", _TBGC_Announces)

; A balloon the system refuses is offered again at the next check.
_TBGC_BalloonRefused() {
	_TBGC_With(Check)
	Check(Store, Clock, Seen) {
		global UPDATER_LAST_NOTIFIED_TAG
		for Feed in [false, true] {
			Seen.Shows := false, Count := Seen.Balloons.Length
			Tell := (CheckOnly) => UpdaterLog_Of(() => _Updater_HandleBackgroundResult(_TBGC_JSON, "1.0.0", _TBGC_Request(), 0, CheckOnly))
			AssertContains(Tell(Feed), "[ERROR] [Updater] Could not surface "
				. (Feed ? "the check-only update notification" : "background update notification") . ": The notifier did not show the release balloon.")
			AssertEqual("", UPDATER_LAST_NOTIFIED_TAG)
			AssertEqual(!Feed, _UpdaterBalloon.Owned ? true : false, "a balloon without an offer is nobody's click")
			AssertFalse(_UCSch_Record(Store).Has("last_notified_tag") && _UCSch_Record(Store)["last_notified_tag"] != "")
			Seen.Shows := true
			Tell(Feed)
			AssertEqual(Count + 2, Seen.Balloons.Length, "the next check announces it")
			AssertEqual("v2.0.0", UPDATER_LAST_NOTIFIED_TAG)
			UPDATER_LAST_NOTIFIED_TAG := "", _Updater_RecordNotifiedTag("")
		}
	}
}
Test("updater background: a balloon that was not shown is announced again", _TBGC_BalloonRefused)

; A pause that begins while the announcement is being prepared.
_TBGC_PausedMeanwhile() {
	global _UpdaterPauseGeneration
	Pause := (*) => _UpdaterPauseGeneration += 1
	_TBGC_With(Check, , [[_Updater_ScheduleMenuRebuildForRequest, Pause]])
	Check(Store, Clock, Seen) {
		global UPDATER_LAST_NOTIFIED_TAG, UPDATER_LATEST_RELEASE
		_Updater_HandleBackgroundResult(_TBGC_JSON, "1.0.0", _TBGC_Request())
		AssertEqual(0, Seen.Balloons.Length, "a paused driver shows no balloon")
		AssertEqual("", UPDATER_LAST_NOTIFIED_TAG, "and announces the release later")
		UPDATER_LATEST_RELEASE := ""
		UpdaterDoubles_With([[_Updater_ParsePrerelease, (*) => Pause()]], () => _Updater_HandleBackgroundResult(_TBGC_JSON, "1.0.0", _TBGC_Request()))
		AssertFalse(IsObject(UPDATER_LATEST_RELEASE), "nor offers it in the tray")
		Reserved := UpdaterDoubles_With([[LoggerInfo, Pause]], () => _Updater_AnnounceCheckOnlyRelease("v2.0.0", "1.0.0", _TBGC_Request(), (Text) => Seen.Balloons.Push(Text)))
		AssertEqual(0, Seen.Balloons.Length)
		_Updater_AnnounceCheckOnlyRelease("v2.0.0", "1.0.0", _TBGC_Request(), (Text) => Seen.Balloons.Push(Text))
		AssertEqual(1, Seen.Balloons.Length, "a dropped announcement does not hold the next one back")
		Request := _TBGC_Request(), Writes := Store.Writes
		UpdaterDoubles_With([[_Updater_EpochNow, (*) => (Pause(), 1700000000)]], () => _Updater_RecordBackgroundCheck(true, Request))
		AssertEqual(Writes, Store.Writes, "a check overtaken by a pause is not recorded")
	}
}
Test("updater background: a pause during the announcement keeps it for later", _TBGC_PausedMeanwhile)

_TBGC_TrayMessages() {
	Registered := []
	UpdaterDoubles_With([[OnMessage, (Number, Function, Threads := 1) => Registered.Push([Number, Function, Threads])]], Register)
	Register() {
		Log := UpdaterLog_Of(Updater_InitTrayNotifyHandler)
		AssertContains(Log, "[DEBUG] [Updater] Tray notification click and wake handlers registered.`n")
		Updater_ShutdownTrayNotifyHandler()
	}
	Wanted := [[0x404, _Updater_OnTrayMsg, 1], [0x218, _Updater_OnPowerBroadcast, 1], [0x404, _Updater_OnTrayMsg, 0], [0x218, _Updater_OnPowerBroadcast, 0]]
	AssertEqual(Wanted.Length, Registered.Length)
	for Index, Entry in Wanted
		for Part in [1, 2, 3]
			AssertTrue(Entry[Part] == Registered[Index][Part], "handler " . Index . ", part " . Part)
	Clicks := 0
	_Updater_ReleaseBalloon()
	UpdaterDoubles_With([[Updater_ShowAvailableUpdate, (*) => Clicks += 1]], Click)
	Click() {
		Log := UpdaterLog_Of(() => AssertEqual("", _Updater_OnTrayMsg(0, 0x405, 0x404, 0)))
		AssertEqual("[DEBUG] [Updater] Balloon click ignored: the balloon is not the updater's offer.`n", Log)
		_Updater_ClaimBalloon()
		AssertEqual("", _Updater_OnTrayMsg(0, 0x402, 0x404, 0), "the tray icon keeps its own handling")
		AssertEqual(0, Clicks)
		_Updater_OnTrayMsg(0, 0x202, 0x404, 0)
		AssertEqual(0, Clicks, "a click on the icon is no click on the balloon")
		AssertEqual("", _Updater_OnTrayMsg(0, 0x405, 0x404, 0))
		AssertEqual(1, Clicks)
		_Updater_ClaimBalloon()
		loop 2
			_Updater_OnTrayMsg(0, 0x402, 0x404, 0)
		_Updater_OnTrayMsg(0, 0x405, 0x404, 0)
		AssertEqual(1, Clicks, "another balloon has replaced the updater's")
	}
}
Test("updater background: the tray messages are followed until the driver exits", _TBGC_TrayMessages)

; Waking the computer looks at the schedule again, outside the message itself.
_TBGC_Wake() {
	Woken := 0, Armed := []
	UpdaterDoubles_With([[_Updater_ReevaluateAfterWake, (*) => Woken += 1]], Wake)
	Wake() {
		_Updater_OnPowerBroadcast(0x12, 0, 0x218, 0)
		AssertEqual(0, Woken, "the message returns at once")
		UpdaterWait_Until(() => Woken == 1, "a wake looks at the schedule")
	}
	UpdaterDoubles_With([[SetTimer, (Fn, Period) => Armed.Push([Fn, Period])]], Broadcast)
	Broadcast() {
		for Event in [0x12, 0x7, 0x4, 0xA]
			_Updater_OnPowerBroadcast(Event, 0, 0x218, 0)
	}
	AssertEqual(2, Armed.Length, "a wake, whoever caused it; never a sleep or a change of battery")
	AssertTrue(Armed[1][1] == _Updater_ReevaluateAfterWake)
	AssertEqual(-1, Armed[1][2], "once for each wake")
}
Test("updater background: a wake looks at the schedule again", _TBGC_Wake)
