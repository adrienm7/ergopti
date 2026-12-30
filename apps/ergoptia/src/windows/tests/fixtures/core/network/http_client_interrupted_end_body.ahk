; tests/fixtures/core/network/http_client_interrupted_end_body.ahk

; ==============================================================================
; MODULE: A Request Whose End Is Interrupted
; DESCRIPTION:
; Ends one request over a played child, and gives it up from another thread at each
; point where the end lets other threads in. A timer that is due runs as soon as an
; uninterruptible section is over; the stand-in of Critical runs it there each time.
; The answer's headers are too long and its files are in use, so whoever reads the
; answer leaves a line in the log. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off

class EndOs {
	static Logs := "", Due := 0, Before := 0, Uninterruptible := 0, Folder := A_Temp . "\http_interrupted_end_" . ProcessExist() . "\"
	; Work runs at the Nth end of an uninterruptible section from now on.
	static Plan(Before, Work) => (this.Before := Before, this.Due := Work)
	static LetIn() {
		if !this.Due || --this.Before > 0
			return
		Work := this.Due, this.Due := 0
		Work.Call()
	}
}
; Stands for the built-in function in the whole script, the adapters included. The
; built-in reads an empty argument as "On".
Critical(Setting := "On") {
	Previous := EndOs.Uninterruptible
	EndOs.Uninterruptible := (Setting = "On" || Setting = "") ? 16 : Setting = "Off" ? 0 : Setting
	if Previous && !EndOs.Uninterruptible
		EndOs.LetIn()
	return Previous
}
SetTimer(*) => 0
LoggerWarn(Source, Text, *) => EndOs.Logs .= " warning " . Text
LoggerError(Source, Text, *) => EndOs.Logs .= " error " . Text
LoggerInfo(*) => 0
FSWrite(Path, Text) => (FileAppend(Text, Path, "UTF-8-RAW"), true)
; The files of the answer are in use: a virus scanner reads them.
FSDelete(Path) => !FileExist(Path)
_SR_AcquireCaptureDirectory() => (DirCreate(EndOs.Folder), EndOs.Folder)
_SR_CaptureRemove(*) => 0
ShellRunner_WinPsPath() => "powershell"
ShellRunner_WinPsArgs(Args*) => Args

#Include ..\..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\..\core\text\engine\json.ahk
#Include ..\..\..\..\core\network\adapters\http_client.ahk

global _VendorDir := "vendor", _SharedDir := "shared", HTTP_CURL_MAX_HEADER_BYTES := 10

HIE_End(Label, Step) {
	Publications := 0, Ended := 0
	Request := CurlAsyncRequest(Map("before_response_publish", (*) => Publications += 1,
		"spawn", (Executable, Args, OnDone, *) => (Ended := OnDone, { start: (*) => true, terminate: (*) => true })))
	Request.Open("GET", "http://nowhere.invalid/"), Request.Send()
	FileAppend("HTTP/1.1 200 OK`r`n`r`n", Request.HeaderPath, "UTF-8-RAW")
	EndOs.Logs := "", EndOs.Plan(Step, Step ? () => Request.Abort() : 0)
	Ended.Call(1, "", "")
	FileAppend(Label . ": aborted " . Request.Aborted . " completed " . Request.Completed . " status " . Request.Status
		. " publications " . Publications . " log" . EndOs.Logs . "`n", A_Args[1], "UTF-8-RAW")
	FileDelete(Request.HeaderPath), DirDelete(EndOs.Folder, true)
}
HIE_End("never interrupted", 0)
loop 3
	HIE_End("interrupted at " . A_Index, A_Index)
ExitApp(0)
