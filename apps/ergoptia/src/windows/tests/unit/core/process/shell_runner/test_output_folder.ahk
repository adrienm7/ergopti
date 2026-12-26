; tests/unit/core/process/shell_runner/test_output_folder.ahk

; ==============================================================================
; MODULE: Output Folder Tests
; DESCRIPTION:
; What a child wrote is deleted once read: it can hold a request's headers or a
; user's text. A folder another program holds is tried again for a moment, then
; left to the next start, which cleans what former runs left and nothing else.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\support\core\scripted_processes.ahk

_SRO_Log(Fn) => StrReplace(UpdaterLog_Of(Fn), "[adapters.shell_runner] ")

; Removes a capture while Windows answers these errors (0 accepts).
; @returns {String} The answer, then what was asked.
_SRO_Remove(FileError, FolderError, Capture := 0) {
	Capture := Capture || Map("TmpFile", "C:\f\output.tmp", "CaptureDir", "C:\f\")
	Asked := ""
	Answer(Name, Code) => (Kind, Path, *) => (Asked .= " " . Name . " " . Path, A_LastError := Code, Code ? 0 : 1)
	Result := NativeCalls_With([["Kernel32\DeleteFileW", Answer("file", FileError)], ["Kernel32\RemoveDirectoryW", Answer("folder", FolderError)]],
		() => _SRO_Try(() => _SR_CaptureRemove(Capture)))
	return Result . Asked
}
_SRO_Try(Fn) {
	try
		return Fn()
	catch as Err
		return Err.Message
}

_SRO_Removal() {
	Both := " file C:\f\output.tmp folder C:\f\"
	for Gone in [0, 2, 3] {
		AssertEqual("0" . Both, _SRO_Remove(Gone, 0), "a file already gone counts as removed")
		AssertEqual("0" . Both, _SRO_Remove(0, Gone))
	}
	for Held in [32, 33]
		AssertEqual(Held . " file C:\f\output.tmp", _SRO_Remove(Held, 0), "a file another program holds")
	for Held in [32, 145]
		AssertEqual(Held . Both, _SRO_Remove(0, Held), "a folder another program holds")
	AssertEqual("DeleteFileW failed (Win32 5). file C:\f\output.tmp", _SRO_Remove(5, 0))
	AssertEqual("RemoveDirectoryW failed (Win32 5)." . Both, _SRO_Remove(0, 5))
	Capture := Map("TmpFile", "C:\f\output.tmp", "CaptureDir", "C:\f\")
	_SRO_Remove(0, 32, Capture)
	AssertEqual("0 folder C:\f\", _SRO_Remove(5, 0, Capture), "a file removed is not looked for again")
	AssertEqual("0 folder C:\f\", _SRO_Remove(5, 0, Map("TmpFile", "", "CaptureDir", "C:\f\")))
	AssertEqual("0 file C:\f\output.tmp", _SRO_Remove(0, 5, Map("TmpFile", "C:\f\output.tmp")))
	AssertEqual("0 file C:\f\output.tmp", _SRO_Remove(0, 5, Map("TmpFile", "C:\f\output.tmp", "CaptureDir", "")))
}
Test("output folder: what another program holds is told apart from a refusal", _SRO_Removal)

_SRO_Settling() {
	Claim := Map("TmpFile", "C:\f\output.tmp", "CaptureDir", "C:\f\")
	Say(Expected, Refusal, Now) => _SRO_Log(() => AssertEqual(Expected, _SR_CaptureSettle(Claim, Refusal, "Task 7", Now)))
	AssertEqual("", Say("done", 0, 1000))
	AssertEqual("[DEBUG] Task 7 capture is held by another process (Win32 32); retrying its removal for up to 5000 ms.`n", Say("retry", 32, 1000))
	AssertEqual("", Say("retry", 33, 5999))
	AssertEqual("[WARNING] Task 7 capture 'C:\f\' is still held by another process after 5000 ms (Win32 33); the next start's sweep removes it.`n",
		Say("abandoned", 33, 6000))
	AssertEqual("[DEBUG] Task 7 capture removed 200 ms after another process first held it (Win32 32).`n", Say("done", 0, 1200))
	Claim := Map("TmpFile", "C:\f\output.tmp")
	Say("retry", 32, 1000)
	AssertContains(Say("abandoned", 32, 9000), "capture 'C:\f\output.tmp' is still held")
	Claim := Map("TmpFile", "x")
	Before := A_TickCount
	_SR_CaptureSettle(Claim, 32, "Task 7")
	AssertTrue(Claim["CaptureLockSince"] >= Before, "the time is the present one unless it is given")
}
Test("output folder: a held folder is tried for five seconds, then left", _SRO_Settling)

; Ends a task whose folder is refused with Code, then lets it go.
_SRO_Held(World) {
	Refusal := 32
	NativeCalls_With([["Kernel32\RemoveDirectoryW", (Args*) => (Refusal ? (A_LastError := Refusal, 0) : NativeCalls_Real("Kernel32\RemoveDirectoryW", Args*))]],
		() => _SRO_HeldCase(World, (Code) => Refusal := Code))
}
_SRO_HeldCase(World, Refuse) {
	Results := []
	Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", [], (Code, *) => Results.Push(Code))
	Handle.start()
	World.Exited := true, World.Active := 0
	AssertContains(_SRO_Log(_SR_TreePoll), "[DEBUG] Tree-owned task ")
	AssertEqual("1 1", Results.Length . " " . World.Held(), "the result does not wait for the folder")
	_SR_TreePoll()
	AssertEqual("100", World.Periods(_SR_TreePoll), "the runner goes on trying")
	AssertEqual(1, World.Held())
	Refuse(0)
	AssertContains(_SRO_Log(_SR_TreePoll), "capture removed ")
	AssertEqual("0 1", World.Held() . " " . Results.Length)
	AssertEqual("100 0", World.Periods(_SR_TreePoll))
	Refuse(5)
	Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", [])
	Handle.start()
	World.Exited := true, World.Active := 0
	AssertContains(_SRO_Log(_SR_TreePoll), " output deletion failed: RemoveDirectoryW failed (Win32 5).")
	AssertEqual(0, World.Held(), "a folder Windows refuses is not insisted on")
	Refuse(32)
	Handle := ShellRunner_SpawnTreeOwned("C:\tools\worker.exe", [])
	Handle.start()
	World.Exited := true, World.Active := 0
	Log := _SRO_Log(() => UpdaterDoubles_With([[_SR_TreeEnsurePoller, (*) => _SRM_Raise("no timer")]], _SR_TreePoll))
	AssertContains(Log, " capture retry timer failed: no timer")
	Refuse(0)
	_SR_TreePoll()
	Refuse(32)
	Direct := ShellRunner_Spawn("C:\tools\worker.exe", [], (Code, *) => Results.Push(Code))
	Direct.start()
	World.Exited := true
	AssertContains(_SRO_Log(_SR_Poll), "[DEBUG] Legacy task ")
	AssertEqual("1 2", World.Held() . " " . Results.Length)
	AssertEqual(false, ShellRunner_Spawn("C:\tools\worker.exe", []).start(), "no other direct task starts meanwhile")
	Refuse(5)
	AssertContains(_SRO_Log(_SR_Poll), " retains capture cleanup debt: RemoveDirectoryW failed (Win32 5).")
	AssertEqual("", _SRO_Log(_SR_Poll), "said once")
	Refuse(0)
	_SR_Poll()
	AssertEqual("0 2", World.Held() . " " . Results.Length)
}
Test("output folder: a result does not wait for its folder", () => ScriptedProcesses_With(_SRO_Held))





; ==================================
; ==================================
; ======= 2/ The former runs =======
; ==================================
; ==================================

; Runs Body in an empty folder, removed afterwards.
_SRO_WithRoot(Body) {
	Root := A_Temp . "\output_folder_test_" . DllCall("GetCurrentProcessId", "UInt") . "_" . A_TickCount
	DirCreate(Root)
	try
		Body.Call(Root)
	finally
		DirDelete(Root, true)
}

_SRO_Sweep(Root) {
	Own := DllCall("GetCurrentProcessId", "UInt")
	Make(Name, Files*) {
		DirCreate(Root . "\" . Name)
		for File in Files
			FileAppend("secret", Root . "\" . Name . "\" . File)
	}
	Dead := 4000000001
	Kept := ["ergopti_sr_capture_" . Own . "_1", "ergopti_sr_capture_" . Dead, "ergopti_sr_capture_" . Dead . "_0", "ergopti_sr_capture_0" . Dead . "_1",
		"my_ergopti_sr_capture_" . Dead . "_1", "ergopti_sr_capture_" . Dead . "_1x", "ergopti_sr_capture_9000000000_1"]
	for Name in Kept
		Make(Name, "output.tmp")
	Make("ergopti_sr_capture_" . Dead . "_1", "output.tmp", "transport.json")
	Make("ergopti_sr_capture_" . Dead . "_22")
	Alive := 4000000002
	Make("ergopti_sr_capture_" . Alive . "_1", "output.tmp")
	Sweep() => UpdaterDoubles_With([[ProcessExist, (Id) => Id == Alive ? Id : 0]], () => Counted := _SR_CaptureSweepStale(Root, Own))
	Counted := 0
	AssertEqual("[INFO] Removed 2 capture folder(s) that exited processes left in '" . Root . "'.`n", _SRO_Log(Sweep))
	AssertEqual("2 0", Counted["removed"] . " " . Counted["kept"])
	for Name in Kept
		AssertTrue(FileExist(Root . "\" . Name . "\output.tmp") != "", Name . " is not a former run's")
	AssertTrue(FileExist(Root . "\ergopti_sr_capture_" . Alive . "_1\output.tmp") != "", "its program still runs")
	AssertEqual("", DirExist(Root . "\ergopti_sr_capture_" . Dead . "_1"), "with everything it held")
	AssertEqual("", _SRO_Log(Sweep), "nothing left to say")
	AssertEqual("0 0", Counted["removed"] . " " . Counted["kept"])
	Make("ergopti_sr_capture_" . Dead . "_3", "output.tmp"), Make("ergopti_sr_capture_" . Dead . "_4", "output.tmp")
	First := "", Answers := [32, "raised"]
	Refuse(Capture) {
		First := First || RegExReplace(Capture["CaptureDir"], "^.+\\([^\\]+)\\$", "$1")
		Answer := Answers.RemoveAt(1)
		return Answer is String ? _SRM_Raise(Answer) : Answer
	}
	Log := _SRO_Log(() => UpdaterDoubles_With([[_SR_CaptureRemove, Refuse]], Sweep))
	AssertEqual("[WARNING] 2 stale capture folder(s) could not be removed (" . First . ": Win32 32); the next start retries.`n", Log)
	AssertEqual("0 2", Counted["removed"] . " " . Counted["kept"])
	; A link is removed, never emptied: what it leads to is somebody else's.
	Emptied := 0
	UpdaterDoubles_With([[InStr, (Text, Part, *) => Part == "L"], [_SR_CaptureSweepMembers, (*) => Emptied += 1], [_SR_CaptureRemove, (*) => 32]],
		() => _SR_CaptureSweepStale(Root, Own))
	AssertEqual(0, Emptied)
	First := "", Answers := ["raised", 0]
	Log := _SRO_Log(() => UpdaterDoubles_With([[_SR_CaptureRemove, Refuse]], Sweep))
	AssertContains(Log, "[INFO] Removed 1 capture folder(s)")
	AssertContains(Log, "[WARNING] 1 stale capture folder(s) could not be removed (" . First . ": raised); the next start retries.")
	Log := _SRO_Log(() => UpdaterDoubles_With([[RegExMatch, (*) => _SRM_Raise("no reading")]], Sweep))
	AssertEqual("[WARNING] 1 stale capture folder(s) could not be removed (enumeration failed: no reading); the next start retries.`n", Log)
	AssertEqual("0 1", Counted["removed"] . " " . Counted["kept"])
}
Test("output folder: a start removes what ended runs left, and nothing else", () => _SRO_WithRoot(_SRO_Sweep))
