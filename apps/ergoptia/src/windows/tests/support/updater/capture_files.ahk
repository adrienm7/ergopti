; tests/support/updater/capture_files.ahk

; ==============================================================================
; MODULE: Download File Fixture
; DESCRIPTION:
; Gives a test the real files a download is written to, in a temporary folder,
; and ends every one of them afterwards. The system may be told to describe one
; of these files differently, as if another program had changed it.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\scripted_request.ahk
#Include %A_LineFile%\..\native_rules.ahk

; A ledger counting the probes it opens and closes, whose reading of a file a
; test can change: Change(Seen, Handle, Number) with the reading's number.
class CaptureFiles_Ledger extends _UpdaterCurlCaptureLedger {
	Change := 0, Readings := 0, Opened := 0, Closed := 0

	Snapshot(Handle) {
		Seen := super.Snapshot(Handle)
		this.Readings += 1
		if IsObject(this.Change)
			this.Change.Call(Seen, Handle, this.Readings)
		return Seen
	}

	Open(Arguments*) {
		Handle := super.Open(Arguments*)
		this.Opened += Handle ? 1 : 0
		return Handle
	}

	CloseProbe(Handle) {
		this.Closed += 1
		return super.CloseProbe(Handle)
	}
}

; How Fn opened files and folders, each as "folder" or "file" and the access,
; the sharing and the disposition it asked Windows for, and each deletion as
; "delete" and the length of its request, one byte.
CaptureFiles_Openings(Fn) {
	Openings := ""
	Record(Name, Arguments) {
		; A folder is opened with "backup semantics", which a file must not ask for:
		; a folder put in its place would open too. Neither follows a link.
		static OF_FOLDER := 0x02200000, OF_FILE := 0x00200080
		if Name == "SetFileInformationByHandle" {
			Openings .= ", delete " . Arguments[9]
			return ""
		}
		if Name != "CreateFileW"
			return ""
		AssertEqual(0, Arguments[15], "no other file lends its attributes")
		Flags := Arguments[13]
		Openings .= (Openings == "" ? "" : ", ") . (Flags == OF_FOLDER ? "folder" : Flags == OF_FILE ? "file" : "flags " . Flags)
			. " " . Arguments[5] . " " . Arguments[7] . " " . Arguments[11]
		return ""
	}
	NativeRules_With(Record, Fn)
	return Openings
}

; The process that writes the files. It ends when told to, unless Ends is false;
; During runs once while it is told.
class CaptureFiles_Worker {
	Ends := true, Terminated := 0, During := 0

	terminate() {
		this.Terminated += 1
		During := this.During, this.During := 0
		if During
			During()
		return this.Ends
	}
}

; Runs Fn(Folder) in a new temporary folder, which is removed afterwards.
CaptureFiles_With(Fn) {
	global _UpdaterCurlCaptureDebt, _UpdaterCurlCaptureRetry
	static Sequence := 0
	Sequence += 1
	Folder := A_Temp . "\updater_capture_" . DllCall("GetCurrentProcessId", "UInt") . "_" . A_TickCount . "_" . Sequence
	DirCreate(Folder)
	try {
		AssertEqual(0, _UpdaterCurlCaptureDebt.Count, "an earlier test left a download behind")
		Fn.Call(Folder)
	} finally {
		for Capture in CaptureFiles_Known()
			CaptureFiles_End(Capture)
		CaptureFiles_Known(true)
		_UpdaterCurlCaptureDebt.Clear()
		if HasMethod(_UpdaterCurlCaptureRetry, "Call")
			SetTimer(_UpdaterCurlCaptureRetry, 0)
		_UpdaterCurlCaptureRetry := 0
		try DirDelete(Folder, true)
	}
}

; The ledgers of this test, so that a failed one still closes its files.
CaptureFiles_Known(Forget := false) {
	static Known := []
	if Forget
		Known := []
	return Known
}

; A ledger of Kind whose files exist in Folder.
CaptureFiles_New(Folder, Kind := CaptureFiles_Ledger) {
	Capture := Kind()
	CaptureFiles_Known().Push(Capture)
	Capture.Acquire(Folder)
	Capture.Readings := 0, Capture.Opened := 0, Capture.Closed := 0
	return Capture
}

CaptureFiles_End(Capture) {
	Handles := Capture.ProbeCloseDebt.Clone()
	if Capture.Directory is Map
		Handles.Push(Capture.Directory["handle"])
	for Name, Entry in Capture.Files
		Handles.Push(Entry["handle"])
	for Handle in Handles
		if Handle
			DllCall("kernel32\CloseHandle", "Ptr", Handle, "Int")
}
