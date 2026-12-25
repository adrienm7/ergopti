; tests/unit/updater/engine/test_check_interval_change.ahk

; ==============================================================================
; MODULE: Check Frequency Change Tests
; DESCRIPTION:
; The user picks how often updates are looked for: the frequency is written, the
; running schedule follows at once, and a step that fails leaves both the file
; and the schedule as they were.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\fresh_requests.ahk
#Include %A_LineFile%\..\..\..\..\support\updater\channel_change.ahk

; Runs Body(Scene) with a frequency of one day and nothing real behind it.
_UpdFrq_With(Body) {
	Fresh() {
		global UPDATER_CHECK_INTERVAL
		UPDATER_CHECK_INTERVAL := 86400
		Scene := UpdaterChannelScene()
		Scene.Play(() => Body.Call(Scene))
	}
	UpdaterRequests_Fresh(Fresh)
}





; ====================================
; ====================================
; ======= 1/ The user's choice =======
; ====================================
; ====================================

_UpdFrq_Choice(Scene) {
	global ConfigurationFile, _UpdaterAsyncActionLeases
	Written := [], Answer := 1
	Commit(Path, Context, Build, Writer, Notify) {
		Written.Push({Path: Path, Context: Context, Plan: Build.Call(), Writer: Writer, Notify: Notify,
			Leases: _UpdaterAsyncActionLeases.Count})
		return Answer
	}
	Notices := UpdaterNotices()
	Result := "unset"
	Ask(Seconds, Request := unset, Suspended := unset, Writer := 0) => UpdaterDouble_During([ConfigCommitBuilt, Commit],
		() => UpdaterLog_Of(() => Result := Updater_SetCheckInterval(Seconds, Request?, Suspended?, Notices, Writer)))
	AssertEqual("[INFO] [Updater] Background check interval set to 3600 s.`n", Ask(3600))
	AssertTrue(Result)
	AssertEqual(ConfigurationFile, Written[1].Path)
	AssertEqual("the updater check interval", Written[1].Context)
	AssertEqual(0, Written[1].Writer)
	AssertEqual(ObjPtr(Notices), ObjPtr(Written[1].Notify))
	AssertEqual(1, Written[1].Leases, "nothing else changes meanwhile")
	AssertEqual(0, _UpdaterAsyncActionLeases.Count)
	Row(List) => List.Length . " " . List[1].Section . " " . List[1].Key . " " . List[1].Value
	AssertEqual("1 updater check_interval_seconds 3600", Row(Written[1].Plan.updates))
	AssertEqual("1 updater check_interval_seconds 86400", Row(Written[1].Plan.rollback_updates))
	Answer := 0
	AssertEqual("", Ask("300", , , (Arguments*) => Arguments.Length))
	AssertFalse(Result)
	AssertEqual(300, Written[2].Plan.updates[1].Value, "a whole number written as text is that number")
	AssertEqual("Integer", Type(Written[2].Plan.updates[1].Value), "and is written as a number")
	AssertEqual(4, Written[2].Writer.Call("p", Written[2].Plan.updates))
	Answer := 1
	Ask(3600.0)
	AssertEqual(3600, Written[3].Plan.updates[1].Value)
	AssertEqual("Integer", Type(Written[3].Plan.updates[1].Value))
	Ask(3600, , true)
	AssertTrue(Result, "a setting can change during a pause")
	AssertEqual("[WARNING] [Updater] Ignoring invalid check interval '1.5' (not_integer).`n", Ask(1.5))
	AssertFalse(Result)
	AssertEqual("[WARNING] [Updater] Ignoring invalid check interval 'Map' (wrong_type).`n", Ask(Map()))
	for Seconds in ["", "5m", "-1", "1.5", -1]
		AssertContains(Ask(Seconds), "Ignoring invalid check interval '" . Seconds . "' (")
	AssertContains(Ask(3600, 0), "provenance is missing or malformed")
	AssertFalse(Result)
	AssertEqual(4, Written.Length)
	Lease := _Updater_AcquireAsyncActionLease("Install")
	AssertEqual("[WARNING] [Updater] Check-interval change refused while async admission is closed (Install).`n", Ask(3600))
	AssertFalse(Result)
	AssertEqual(1, Notices.Seen.Length)
	AssertTrue(_Updater_AsyncActionLeaseOwned(Lease))
	AssertEqual(4, Written.Length)
}
Test("Check frequency: a choice is written with the way back (check-frequency)",
	() => _UpdFrq_With(_UpdFrq_Choice))





; ===============================
; ===============================
; ======= 2/ The schedule =======
; ===============================
; ===============================

_UpdFrq_Applied(Scene) {
	global UPDATER_CHECK_INTERVAL, _UpdaterBackgroundOwner
	_UpdaterBackgroundOwner := {}
	Menus := []
	Menu(Callback, Delay) {
		Menus.Push({Callback: Callback, Delay: Delay})
		return 1
	}
	Plan := _Updater_BuildCheckIntervalPlan(3600, Menu)
	Refusal := ""
	try Plan.publish.Call()
	catch Error as Err
		Refusal := Err.Message
	AssertEqual("Check-interval native finalization was not acknowledged", Refusal, "a schedule not applied is not in force")
	AssertEqual(86400, UPDATER_CHECK_INTERVAL)
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(Plan.compensate.Call())))
	AssertEqual("", Scene.Done, "nothing was touched yet")
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(Plan.finalize.Call())))
	AssertEqual("stop all, start", Scene.Done)
	AssertEqual(3600, UPDATER_CHECK_INTERVAL)
	AssertEqual(50, Menus[1].Delay)
	Menus[1].Callback.Call()
	AssertEqual("stop all, start, menu", Scene.Done, "the menu ticks the new frequency")
	UPDATER_CHECK_INTERVAL := 1
	AssertTrue(Plan.publish.Call())
	AssertEqual(3600, UPDATER_CHECK_INTERVAL)
	Scene.Done := ""
	AssertEqual("", UpdaterLog_Of(() => AssertTrue(Plan.compensate.Call())))
	AssertEqual("stop all, start", Scene.Done)
	AssertEqual(86400, UPDATER_CHECK_INTERVAL, "a file that refused the choice brings the old one back")
	AssertThrows(Plan.publish)
	Plan.compensate.Call()
	AssertEqual("stop all, start", Scene.Done, "once")
	State := {Finalized: true}
	AssertTrue(_Updater_PublishCheckInterval(State, 300))
	AssertTrue(State.Published)
	AssertEqual(300, UPDATER_CHECK_INTERVAL)
}
Test("Check frequency: the schedule follows the choice and its way back (check-frequency)",
	() => _UpdFrq_With(_UpdFrq_Applied))

_UpdFrq_NotApplied(Scene) {
	global UPDATER_CHECK_INTERVAL, _UpdaterBackgroundOwner
	Plan := 0
	Apply(Menu := (*) => 1) => UpdaterLog_Of(() => (Plan := _Updater_BuildCheckIntervalPlan(3600, Menu),
		AssertFalse(Plan.finalize.Call())))
	Back(Expected) => UpdaterLog_Of(() => AssertEqual(Expected, Plan.compensate.Call()))
	Scene.Stop := 0
	AssertEqual("", Apply())
	AssertEqual("stop all", Scene.Done)
	AssertEqual(86400, UPDATER_CHECK_INTERVAL)
	AssertThrows(Plan.publish)
	AssertEqual("", Back(false))
	Scene.Stop := Error("no clock")
	AssertEqual("[ERROR] [Updater] Could not retire the previous check cadence: no clock.`n", Apply())
	AssertEqual("[ERROR] [Updater] Could not retire the rejected check cadence: no clock.`n", Back(false))
	Scene.Stop := 1, Scene.Done := ""
	AssertEqual("", Back(true), "it is tried again")
	AssertEqual("stop all", Scene.Done, "no schedule ran before, so none starts")
	Scene.Start := 0
	AssertEqual("", Apply())
	AssertThrows(Plan.publish)
	AssertEqual("", Back(true))
	Scene.Start := Error("no timer")
	AssertEqual("[ERROR] [Updater] Could not arm the new check cadence: no timer.`n", Apply())
	AssertEqual("", Back(true))
	Scene.Start := 1
	_UpdaterBackgroundOwner := {}
	AssertEqual("", Apply((*) => 0), "a menu that cannot be drawn")
	AssertThrows(Plan.publish)
	AssertEqual(3600, UPDATER_CHECK_INTERVAL)
	Scene.Start := 0
	AssertEqual("", Back(false))
	AssertEqual(86400, UPDATER_CHECK_INTERVAL)
	Scene.Start := Error("no timer")
	AssertEqual("[ERROR] [Updater] Could not restore the previous check cadence: no timer.`n", Back(false))
	Scene.Start := 1
	AssertEqual("", Back(true))
}
Test("Check frequency: a schedule that does not follow is put back (check-frequency)",
	() => _UpdFrq_With(_UpdFrq_NotApplied))

_UpdFrq_Menu(Scene) {
	Timers := [], Answer := "unset"
	Log(Timer) => UpdaterDouble_During([SetTimer, Timer],
		() => UpdaterLog_Of(() => Answer := _Updater_ScheduleCheckIntervalMenu()))
	AssertEqual("", Log((Arguments*) => Timers.Push(Arguments)))
	AssertTrue(Answer)
	AssertEqual(-TimingsGet("adapters", "updater_callback_defer_ms"), Timers[1][2])
	Timers[1][1].Call()
	AssertEqual("menu", Scene.Done)
	NoTimer(*) {
		throw Error("no timer")
	}
	AssertEqual("[ERROR] [Updater] Could not schedule the check-interval menu rebuild: no timer.`n", Log(NoTimer))
	AssertFalse(Answer)
}
Test("Check frequency: the menu is drawn again a moment later (check-frequency)",
	() => _UpdFrq_With(_UpdFrq_Menu))





; ===============================
; ===============================
; ======= 3/ At the start =======
; ===============================
; ===============================

_UpdFrq_AtStart() {
	global _IniCache, UPDATER_CHECK_INTERVAL, UPDATER_DEFAULT_INTERVAL
	SavedCache := IsSet(_IniCache) ? _IniCache : unset
	Load(Raw) {
		_IniCache := Map("updater", Map("check_interval_seconds", Raw))
		UPDATER_CHECK_INTERVAL := 1
		return UpdaterLog_Of(Updater_LoadCheckInterval)
	}
	try {
		AssertEqual("", Load(3600))
		AssertEqual(3600, UPDATER_CHECK_INTERVAL)
		AssertEqual("[WARNING] [Updater] check_interval_seconds 600 is not a frequency preset — using the nearest one, 300 s (5m).`n",
			Load(600.0))
		AssertEqual(300, UPDATER_CHECK_INTERVAL)
		for Raw in ["", "_"] {
			AssertEqual("", Load(Raw), "a value never set is the usual one")
			AssertEqual(UPDATER_DEFAULT_INTERVAL, UPDATER_CHECK_INTERVAL)
		}
		Bounds := ValueCheckEntryFor(ConfigKey.UPDATER_CHECK_INTERVAL_SECONDS)
		Ignored(Shown, Reason) => "[WARNING] [Updater] Ignoring invalid check_interval_seconds '" . Shown . "' (" . Reason . ", "
			. Bounds["min"] . " to " . Bounds["max"] . " s) — using default (" . UPDATER_DEFAULT_INTERVAL . " s).`n"
		AssertEqual(Ignored("often", "wrong_type"), Load("often"))
		AssertEqual(UPDATER_DEFAULT_INTERVAL, UPDATER_CHECK_INTERVAL)
		AssertEqual(Ignored("Map", "wrong_type"), Load(Map()))
		_IniCache := unset
		UPDATER_CHECK_INTERVAL := 1
		Updater_LoadCheckInterval()
		AssertEqual(UPDATER_DEFAULT_INTERVAL, UPDATER_CHECK_INTERVAL)
		Row(Section, Key, Typed) => {Section: Section, Key: Key, Typed: Typed}
		Snapshot := {Rows: [Row("other", "check_interval_seconds", 300), Row("updater", "channel", 1800),
			Row("updater", "check_interval_seconds", 43200), Row("updater", "check_interval_seconds", 300)]}
		UpdaterDouble_During([ConfigTomlBootSnapshot, (*) => Snapshot], () => Load(3600))
		AssertEqual(43200, UPDATER_CHECK_INTERVAL, "the file's own value wins over its copy")
	} finally _IniCache := IsSet(SavedCache) ? SavedCache : unset
}
Test("Check frequency: a start reads the written frequency or the usual one (check-frequency)",
	() => UpdaterRequests_Fresh(_UpdFrq_AtStart))
