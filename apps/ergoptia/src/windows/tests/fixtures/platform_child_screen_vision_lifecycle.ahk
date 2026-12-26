; tests/fixtures/platform_child_screen_vision_lifecycle.ahk

; ==============================================================================
; MODULE: Screen Vision Lifecycle Fixture
; DESCRIPTION:
; Lifecycle scenarios of platform/system/vision/screen_vision.ahk over the stubbed
; worker of screen_vision.ahk. A scenario writes nothing when every check holds.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_screen_vision.ahk
#Include %A_LineFile%\..\platform_child_screen_vision_worker.ahk

_SVL_AssertUnavailable(Reason := "capture_unavailable") {
	AssertEqual("failed", ScreenVisionOwner.state)
	AssertFalse(ScreenVisionOwner.ready["ok"])
	AssertEqual(Reason, ScreenVisionOwner.ready["reason"])
}

_SVL_SpawnsTheWorkerOnce() {
	global _VendorDir
	_SVL_Reset()
	try {
		ScreenVisionOwner.counter := 9
		AssertTrue(ScreenVisionInit())
		Pid := DllCall("GetCurrentProcessId")
		Queue := _SVL_Root() . Pid
		AssertEqual(Queue, ScreenVisionOwner.queue, "one queue per process")
		AssertEqual(Queue, ScreenVisionCacheDir())
		AssertTrue(InStr(DirExist(Queue), "D") > 0)
		AssertEqual("starting", ScreenVisionOwner.state)
		AssertEqual(0, ScreenVisionOwner.counter)
		AssertTrue(ScreenVisionOwner.polling)
		AssertEqual(25, PollPeriod)
		AssertEqual(1, _SVL_Worker.spawned.Length)
		Spawned := _SVL_Worker.spawned[1]
		AssertEqual("C:\ps\powershell.exe", Spawned.executable)
		Script := Spawned.args[3]
		AssertTrue(RegExMatch(Script, "\\[a-z]+_screen_vision_worker\.ps1$") > 0, "the worker script: " . Script)
		AssertEqual(_VendorDir . "\", SubStr(Script, 1, StrLen(_VendorDir) + 1), "from the vendor folder")
		Expected := ["-NoProfile", "-File", Script, "-QueueDir", Queue, "-ParentPid", String(Pid), "-PollMs", "25"]
		AssertEqual(Expected.Length, Spawned.args.Length)
		for Index, Arg in Expected
			AssertEqual(Arg, Spawned.args[Index], "argument " . Index)
		Library := _ScreenVisionWorkerFiles()[2]
		AssertTrue(RegExMatch(Library, "\\[a-z]+_screen_vision\.dll$") > 0, "the matcher library: " . Library)
	} finally _SVL_Finish()
}

_SVL_EveryRefusedStartIsUnavailable() {
	Raising(*) {
		throw Error("no powershell")
	}
	Refusals := [(*) => 0, (*) => { start: (*) => false }, (*) => { start: (*) => 2 }, Raising]
	try {
		for Spawn in Refusals {
			_SVL_Reset(Spawn)
			AssertFalse(ScreenVisionInit(), "a refused start " . A_Index)
			_SVL_AssertUnavailable()
			AssertEqual(0, ScreenVisionOwner.handle)
			AssertFalse(ScreenVisionOwner.polling)
		}
	} finally _SVL_Finish()
}

_SVL_AMissingVendorFileRefuses() {
	global _VendorDir
	Saved := _VendorDir
	Folder := A_Temp . "\screen-vision-vendor-" . A_TickCount
	DirCreate(Folder)
	try {
		Names := []
		for Path in _ScreenVisionWorkerFiles()
			Names.Push(RegExReplace(Path, ".*\\"))
		for Present in ["", Names*] {
			if Present != ""
				FileAppend("x", Folder . "\" . Present)
			_SVL_Reset()
			_VendorDir := Folder
			AssertFalse(ScreenVisionInit(), "one file is not enough: " . Present)
			_SVL_AssertUnavailable()
			AssertEqual(0, _SVL_Worker.spawned.Length)
			Availability := ScreenVisionAvailability()
			AssertEqual("capture_unavailable", Availability["ocr"]["reason"])
			Answers := []
			ScreenVisionImport("a.png", "b.png", (Answer, Reason) => Answers.Push([Answer, Reason]))
			AssertEqual(1, Answers.Length, "a failed service answers at once")
			AssertEqual(0, Answers[1][1])
			AssertEqual("capture_unavailable", Answers[1][2])
			if Present != ""
				FileDelete(Folder . "\" . Present)
		}
	} finally {
		_VendorDir := Saved
		_SVL_Finish()
		DirDelete(Folder, true)
	}
}

_SVL_QueueFolderIsFreshOrRefused() {
	Base := AppDirsWindowsCacheBaseEnv()
	Saved := EnvGet(Base)
	Blocker := A_Temp . "\screen-vision-blocker-" . A_TickCount
	_SVL_Reset()
	try {
		Queue := _SVL_Root() . DllCall("GetCurrentProcessId")
		DirCreate(Queue)
		FileAppend("old", Queue . "\00000001.res.json")
		AssertTrue(ScreenVisionInit())
		AssertFalse(FileExist(Queue . "\00000001.res.json") != "", "an earlier answer is not left to be read")
		_SVL_Reset()
		FileAppend("a file, not a folder", Blocker)
		EnvSet(Base, Blocker)
		AssertFalse(ScreenVisionInit())
		_SVL_AssertUnavailable()
		AssertEqual(0, _SVL_Worker.spawned.Length)
	} finally {
		EnvSet(Base, Saved)
		_SVL_Finish()
		if FileExist(Blocker)
			FileDelete(Blocker)
	}
}

_SVL_ReadinessDecidesTheState() {
	_SVL_Reset()
	try {
		ScreenVisionInit()
		_ScreenVisionPoll()
		AssertEqual("starting", ScreenVisionOwner.state, "no ready.json yet, within the start timeout")
		AssertTrue(ScreenVisionOwner.polling)
		Pending := ScreenVisionAvailability()
		AssertFalse(Pending["capture"]["ok"])
		AssertEqual("capture_unavailable", Pending["capture"]["reason"])
		_SVL_Ready('{"ok":true,"capture":{"ok":true},"ocr":{"ok":false,"reason":"ocr_language_missing"}}')
		AssertEqual("ready", ScreenVisionOwner.state)
		Ready := ScreenVisionAvailability()
		AssertEqual(3, Ready.Count)
		AssertTrue(Ready["capture"]["ok"])
		AssertTrue(Ready["region"]["ok"])
		AssertEqual("ocr_language_missing", Ready["ocr"]["reason"])
		_SVL_Reset()
		ScreenVisionInit()
		Answers := []
		ScreenVisionImport("a.png", "b.png", (Answer, Reason) => Answers.Push(Reason))
		_SVL_Ready('{"ok":false,"reason":"graphics_capture_missing"}')
		_SVL_AssertUnavailable("graphics_capture_missing")
		AssertEqual(1, Answers.Length, "a waiting call hears why")
		AssertEqual("graphics_capture_missing", Answers[1])
		AssertEqual("graphics_capture_missing", ScreenVisionAvailability()["region"]["reason"])
		AssertFalse(ScreenVisionOwner.polling)
		AssertEqual(0, PollPeriod, "no poller for an idle worker")
	} finally _SVL_Finish()
}

_SVL_AStartPastItsTimeoutFails() {
	_SVL_Reset()
	try {
		ScreenVisionInit()
		ScreenVisionOwner.started := A_TickCount - TimingsGet("screen_vision", "worker_start_timeout_ms") - 1
		Answers := []
		ScreenVisionImport("a.png", "b.png", (Answer, Reason) => Answers.Push(Reason))
		_ScreenVisionPoll()
		_SVL_AssertUnavailable()
		AssertEqual(1, _SVL_Worker.terminated, "the late worker is told to end")
		AssertEqual(1, Answers.Length)
		AssertEqual("capture_unavailable", Answers[1])
		AssertFalse(ScreenVisionOwner.polling)
	} finally _SVL_Finish()
}

_SVL_AnExitedWorkerFailsEveryCall() {
	_SVL_Reset()
	try {
		ScreenVisionInit()
		Answers := []
		Raising(*) {
			throw Error("caller broke")
		}
		ScreenVisionImport("a.png", "b.png", Raising)
		ScreenVisionImport("c.png", "d.png", (Answer, Reason) => Answers.Push(Reason))
		Done := _SVL_Worker.spawned[1].done
		Logged := _SVL_Logged(() => Done.Call(3, "stdout"))
		AssertTrue(InStr(Logged, "exited (3)") > 0, Logged)
		AssertTrue(InStr(Logged, "caller broke") > 0, "a raising callback is logged")
		_SVL_AssertUnavailable()
		AssertEqual(0, ScreenVisionOwner.handle)
		AssertEqual(1, Answers.Length, "the other calls are still answered")
		AssertEqual("capture_unavailable", Answers[1])
		; A reason the worker gave before dying is the one kept.
		ScreenVisionOwner.ready := Map("ok", false, "reason", "graphics_capture_missing")
		Done.Call(1)
		AssertEqual("graphics_capture_missing", ScreenVisionOwner.ready["reason"])
		ScreenVisionOwner.ready := Map("ok", true)
		Done.Call(1)
		AssertEqual("capture_unavailable", ScreenVisionOwner.ready["reason"])
		ScreenVisionStop()
		AssertEqual("", _SVL_Logged(() => Done.Call(0)), "an exit after the stop says nothing")
		AssertEqual("stopped", ScreenVisionOwner.state)
	} finally _SVL_Finish()
}

_SVL_StopRetiresTheWorkerAndItsQueue() {
	_SVL_Reset()
	try {
		ScreenVisionInit()
		Queue := ScreenVisionOwner.queue
		ScreenVisionStop()
		AssertEqual(1, _SVL_Worker.terminated)
		AssertTrue(_SVL_Worker.stopSeen, "the stop file is there when the child is retired")
		AssertEqual("stopped", ScreenVisionOwner.state)
		AssertEqual(0, ScreenVisionOwner.handle)
		AssertEqual(0, ScreenVisionOwner.ready)
		AssertFalse(DirExist(Queue) != "")
		ScreenVisionStop()
		AssertEqual(1, _SVL_Worker.terminated, "a second stop does nothing")
		AssertThrows(() => ScreenVisionCacheDir())
		AssertThrows(() => ScreenVisionAvailability())
		AssertThrows(() => ScreenVisionImport("a", "b", (*) => 0))
		ScreenVisionInit()
		Held := FileOpen(ScreenVisionOwner.queue . "\held.bin", "w -rwd")
		Logged := _SVL_Logged(() => ScreenVisionStop())
		Held.Close()
		AssertTrue(InStr(Logged, "could not be removed") > 0, "a held file is said, not fatal: " . Logged)
		AssertEqual("stopped", ScreenVisionOwner.state)
	} finally _SVL_Finish()
}

_SVL_SweepRemovesDeadQueuesOnly() {
	Root := A_Temp . "\screen-vision-sweep-" . A_TickCount . "\"
	try {
		AssertEqual("", _SVL_Logged(() => _ScreenVisionSweepStaleQueues(Root)), "no cache yet")
		Live := Root . DllCall("GetCurrentProcessId")
		for Folder in [Live, Root . "4294967", Root . "4294963", Root . "12a", Root . "a12"]
			DirCreate(Folder)
		Logged := _SVL_Logged(() => _ScreenVisionSweepStaleQueues(Root))
		AssertTrue(InStr(Logged, "Removed 2 stale queue folder(s)") > 0, Logged)
		for Folder in [Live, Root . "12a", Root . "a12"]
			AssertTrue(DirExist(Folder) != "", "kept: " . Folder)
		AssertFalse(DirExist(Root . "4294967") != "")
		AssertEqual("", _SVL_Logged(() => _ScreenVisionSweepStaleQueues(Root)), "nothing removed, nothing said")
		DirCreate(Root . "4294967")
		Held := FileOpen(Root . "4294967\held.bin", "w -rwd")
		Logged := _SVL_Logged(() => _ScreenVisionSweepStaleQueues(Root))
		Held.Close()
		AssertTrue(InStr(Logged, "stale queue folder could not be removed") > 0, Logged)
		AssertEqual(0, InStr(Logged, "Removed ", true))
	} finally try DirDelete(Root, true)
}

_SVL_RetentionKeepsTheNewestCaptures() {
	_SVL_Reset()
	try {
		ScreenVisionInit()
		Queue := ScreenVisionOwner.queue
		Keep := TimingsGet("screen_vision", "capture_keep_requests")
		Names := ["capture-4.png", "capture-5.png", "capture-6.png", "capture-x.png", "capture-3.png.bak",
			"other-1.png"]
		for Name in Names
			FileAppend("p", Queue . "\" . Name)
		_ScreenVisionPruneCaptures(Queue . "\template.png")
		AssertTrue(FileExist(Queue . "\capture-4.png") != "", "a caller's image prunes nothing")
		_ScreenVisionPruneCaptures(Queue . "\capture-" . (5 + Keep) . ".png")
		for Name in ["capture-4.png", "capture-5.png"]
			AssertFalse(FileExist(Queue . "\" . Name) != "", "past the window: " . Name)
		for Name in ["capture-6.png", "capture-x.png", "capture-3.png.bak", "other-1.png"]
			AssertTrue(FileExist(Queue . "\" . Name) != "", "kept: " . Name)
		Held := FileOpen(Queue . "\capture-1.png", "w -rwd")
		Logged := _SVL_Logged(() => _ScreenVisionPruneCaptures(Queue . "\capture-" . (6 + Keep) . ".png"))
		Held.Close()
		AssertTrue(InStr(Logged, "stale capture could not be removed") > 0, Logged)
		AssertFalse(FileExist(Queue . "\capture-6.png") != "", "the others are still removed")
	} finally _SVL_Finish()
}

ChildMain(Map("1", _SVL_SpawnsTheWorkerOnce,
	"2", _SVL_EveryRefusedStartIsUnavailable,
	"3", _SVL_AMissingVendorFileRefuses,
	"4", _SVL_QueueFolderIsFreshOrRefused,
	"5", _SVL_ReadinessDecidesTheState,
	"6", _SVL_AStartPastItsTimeoutFails,
	"7", _SVL_AnExitedWorkerFailsEveryCall,
	"8", _SVL_StopRetiresTheWorkerAndItsQueue,
	"9", _SVL_SweepRemovesDeadQueuesOnly,
	"10", _SVL_RetentionKeepsTheNewestCaptures))
