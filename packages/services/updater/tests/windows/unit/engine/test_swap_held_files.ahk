; tests/unit/updater/engine/test_swap_held_files.ahk

; ==============================================================================
; MODULE: Updater Swap With A Held File Tests
; DESCRIPTION:
; The swap worker's own installation step, run in PowerShell over a scratch folder
; while another reader holds the executable without sharing its deletion, as a
; virus scan does. And what the next start logs of it.
;
; ROOT CAUSE ENCODED:
; The replacement was tried once. Any program that was reading the executable at that
; moment ended the update: « The process cannot access the file because it is being
; used by another process ». Seen on a hosted Windows, 29 December 2026.
; ==============================================================================

#Requires AutoHotkey v2.0

; Refuses the replacement until it is released. On Windows a reader shares everything but
; the deletion, as a scan does. Linux ignores such a hold, so under Wine a folder stands
; where the old executable goes: the same instruction is refused, for another reason.
class _USHF_Obstacle {
	__New(Current) {
		this.Folder := _USHF_UnderWine() ? Current . ".bak" : "", this.Reader := 0
		if this.Folder
			DirCreate(this.Folder)
		else
			this.Reader := FileOpen(Current, "r-d")
		AssertTrue(this.Folder || IsObject(this.Reader), "setup: the executable is held")
	}

	Release() {
		if this.Folder && DirExist(this.Folder)
			DirDelete(this.Folder)
		if this.Reader
			this.Reader.Close()
		this.Folder := "", this.Reader := 0
	}
}

_USHF_UnderWine() => DllCall("GetProcAddress", "Ptr", DllCall("GetModuleHandle", "Str", "ntdll", "Ptr"),
	"AStr", "wine_get_version", "Ptr") != 0

; Starts the script; its exit code comes in code.txt. PowerShell is searched under Wine:
; each Linux machine installs it in its own folder.
_USHF_Start(Folder) {
	if _USHF_UnderWine()
		Run('"Z:\bin\sh" -c "cd ' . StrReplace(SubStr(Folder, 3), "\", "/")
			. ' && PATH=/usr/local/bin:/usr/bin:/snap/bin pwsh -NoProfile -NonInteractive -File probe.ps1 > output.txt 2>&1"', , "Hide")
	else
		Run('"' . _Updater_PowerShellPath() . '" -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "' . Folder . '\probe.ps1"', Folder, "Hide")
}

; Runs the worker's step while the executable is held, and lets go once the worker has
; written that many refusals; 0 holds it until the worker ends.
_USHF_Install(Attempts, RetryMs, ReleasedAfter := 0) {
	global _USTX_TransactionCounter, TEST_NATIVE_SETTLE_TIMEOUT_MS
	Source := FileRead(_Updater_SwapWorkerPath(), "UTF-8")
	Functions := ""
	for Name in ["Diag", "RemoveBest", "InstallCandidate"] {
		Assert(RegExMatch(Source, "m)^function " . Name . "\(.*$", &Found), "the swap worker must define " . Name)
		Functions .= Found[0] . "`n"
	}
	Folder := (_USHF_UnderWine() ? "Z:\tmp" : A_Temp) . "\ergopti_updater_held_" . ProcessExist() . "_" . A_TickCount . "_" . ++_USTX_TransactionCounter
	Current := Folder . "\App.exe", Candidate := Folder . "\App.exe.candidate.exe", AttemptsPath := Folder . "\swap.log.attempts"
	Told() => FileExist(AttemptsPath) ? StrSplit(RTrim(FileRead(AttemptsPath, "UTF-8"), "`n"), "`n") : []
	Obstacle := 0
	DirCreate(Folder)
	try {
		FileAppend("OLD", Current, "UTF-8-RAW"), FileAppend("NEW", Candidate, "UTF-8-RAW")
		FileAppend('$ErrorActionPreference="Stop";$Here=$PSScriptRoot;$CurrentExe=[IO.Path]::Combine($Here,"App.exe");$Candidate=$CurrentExe+".candidate.exe"'
			. ';$B=$CurrentExe+".bak";$Had=$true;$DiagnosticPath=[IO.Path]::Combine($Here,"swap.log");$AttemptsPath=$DiagnosticPath+".attempts"'
			. ';$ReplaceAttempts=' . Attempts . ';$ReplaceRetryMs=' . RetryMs . "`n" . Functions
			. '$Code=0;try{InstallCandidate}catch{$Code=1}' . "`n"
			. '$End=[IO.Path]::Combine($Here,"code.txt");[IO.File]::WriteAllText($End+".tmp",[string]$Code);[IO.File]::Move($End+".tmp",$End)' . "`n",
			Folder . "\probe.ps1", "UTF-8")
		Obstacle := _USHF_Obstacle(Current)
		_USHF_Start(Folder)
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !FileExist(Folder . "\code.txt") {
			if (A_TickCount > Deadline)
				throw Error("The worker did not end. " . (FileExist(Folder . "\output.txt") ? FileRead(Folder . "\output.txt") : ""))
			if (ReleasedAfter > 0 && Told().Length >= ReleasedAfter)
				Obstacle.Release(), ReleasedAfter := 0
			Sleep(20) ; host-bound: the worker is another process, followed through the files it writes
		}
		Obstacle.Release()
		return {ExitCode: TestReadPublished(Folder . "\code.txt", "UTF-8-RAW"), Current: FileRead(Current, "UTF-8-RAW"), Candidate: FileExist(Candidate) != "",
			Bak: FileExist(Current . ".bak") ? FileRead(Current . ".bak", "UTF-8-RAW") : "", Refusals: Told(),
			Log: FileRead(Folder . "\swap.log", "UTF-8")}
	} finally {
		if Obstacle
			Obstacle.Release()
		DirDelete(Folder, true)
	}
}

_USHF_HeldThenReleased() {
	; Many attempts: the test, not the clock, decides when the reader lets go.
	Done := _USHF_Install(400, 50, 2)
	AssertEqual("0 NEW OLD", Done.ExitCode . " " . Done.Current . " " . Done.Bak, "the new executable is in place, the old one is kept aside")
	AssertTrue(Done.Refusals.Length >= 2, "each refusal is told")
	AssertTrue(RegExMatch(Done.Refusals[1], "^attempt 1 of 400: .+$"), Done.Refusals[1])
	AssertContains(Done.Log, "replace-attempt 2 of 400: ")
}
Test("updater swap: an executable held for a moment is replaced once it is free (updater-swap-held)", _USHF_HeldThenReleased)

_USHF_HeldForever() {
	Done := _USHF_Install(3, 20)
	AssertEqual("1 OLD", Done.ExitCode . " " . Done.Current, "the update fails and the old executable is untouched")
	AssertTrue(Done.Candidate, "nothing is lost: the rollback decides what to delete")
	AssertEqual(3, Done.Refusals.Length, "the attempts are bounded")
	AssertTrue(RegExMatch(Done.Refusals[3], "^attempt 3 of 3: .+$"), Done.Refusals[3])
}
Test("updater swap: an executable that is never free ends the update loudly (updater-swap-held)", _USHF_HeldForever)

_USHF_NextStartLogsThem() {
	Path := A_Temp . "\ergopti_updater_attempts_" . ProcessExist() . "_" . A_TickCount
	try {
		FileAppend("attempt 1 of 10: used by another process`nattempt 2 of 10: denied`n", Path, "UTF-8-RAW")
		Count := 0
		Log := UpdaterLog_Of(() => Count := _Updater_ReportSwapAttempts(Path))
		AssertEqual(2, Count)
		AssertContains(Log, "[WARNING] [Updater] The executable was held during the last update, attempt 1 of 10: used by another process.")
		AssertContains(Log, "attempt 2 of 10: denied.")
		AssertEqual("", FileExist(Path), "they are told once")
		AssertEqual("", UpdaterLog_Of(() => Count := _Updater_ReportSwapAttempts(Path)), "an update without a refusal says nothing")
		AssertEqual(0, Count)
		FileAppend(StrReplace(Format("{:0900}", 0), "0", "0123456789"), Path, "UTF-8-RAW")
		AssertContains(UpdaterLog_Of(() => _Updater_ReportSwapAttempts(Path)), "[ERROR] [Updater] The refusals of the last update could not be read")
		AssertEqual("", FileExist(Path), "a file that is not the worker's does not come back at each start")
	} finally try FileDelete(Path)
}
Test("updater swap: the next start logs each refusal once (updater-swap-held)", _USHF_NextStartLogsThem)
