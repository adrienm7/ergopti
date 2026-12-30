; tests/unit/core/network/refusals/test_request_over_failing_windows.ahk

; ==============================================================================
; MODULE: Request Transport Over A Failing Windows
; DESCRIPTION:
; What the request transport and the system proxy reader ask Windows, and what
; each refusal leaves, over a stand-in of Windows, its timers and its worker
; children (http_client_fake_windows_body.ahk). Every text Windows allocates is
; given back once, a refused step is named, and nothing it started is left alone.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Scenarios as lines of the report: label, answer, what is asked, what is logged.
_HFW_Rows(Rows*) {
	Lines := []
	for Row in Rows
		Lines.Push(Row[1], Row[2] . " trace=" . Row[3] . " log=" . (Row.Length > 3 ? Row[4] : ""))
	return Lines
}

; Every text Windows allocates for the settings is given back once.
_HFW_Settings() {
	return _HFW_Rows(["settings whole", "<1|http://pac/é|relay:80|<local>>", "read 32 free 1 free 2 free 3"],
		["settings proxy only", "<0||relay:80|>", "read 32 free 1"],
		["settings never saved", "<0|||>", "read 32"],
		["settings refused", "OSError: 5 what=SystemProxy_ReadIEConfig extra=WinHttpGetIEProxyConfigForCurrentUser", "read 32"])
}

; Windows is asked to refuse invalid UTF-8 (8) and writes nowhere.
_HFW_StrictText() {
	return _HFW_Rows(["strict text", "<1>", "65001,8,text,7,0,0"], ["broken text", "<0>", "65001,8,text,7,0,0"])
}

; The refusal opens one dialog and is logged.
_HFW_Curl() {
	Looks := "version of windows\System32\curl.exe version of windows\System32\curl.exe dialog "
	Required := "error [HttpClient] curl 8.4.0 or later is required, found "
	return _HFW_Rows(["curl check planned", "<1>", "timer HTTP_CheckCurlAtStart -1"],
		["old curl", "<0>", Looks . "<startup.curl_too_old windows\System32\curl.exe 7.55.1.0 8.4.0> <startup.curl_title {1} {2} {3}> <Icon!>",
			Required . "'7.55.1.0'."],
		["missing curl", "<0>", Looks . "<startup.curl_missing windows\System32\curl.exe  8.4.0> <startup.curl_title {1} {2} {3}> <Icon!>",
			"warning [HttpClient] Could not read the version of curl: no such file. " . Required . "''."])
}

; A step that fails ends the request and its child.
_HFW_Dispatch() {
	Staged := "timer BoundFunc -700 folder write request.json"
	Child := Staged . " private[|modules] powershell policy -File vendor\ergopti_managed_http_worker.ps1 -InputPath folder\request.json <object> <0> <0> <8192> <1> <0>"
	return _HFW_Rows(["request sent", "<sent 1 aborted 0 completed 0 refused 0>", Child . " timer BoundFunc -1"],
		["request with one millisecond", "<sent 1 aborted 0 completed 0 refused 0>", StrReplace(Child, "-700", "-1") . " timer BoundFunc -1"],
		["request without time", "<sent 1 aborted 1 completed 1 refused 0>", ""],
		["request unstaged", "<sent 1 aborted 1 completed 1 refused 1>", Staged . " timer BoundFunc 0"],
		["request not started", "<sent 1 aborted 1 completed 1 refused 1>", Child . " timer BoundFunc 0 end child"],
		["request ended by the sweep", "<0 sent 0 aborted 1 completed 0 refused 0>", ""])
}

; The child is looked at again until its deadline.
_HFW_Admissions() {
	Stop := "timer BoundFunc 0 timer BoundFunc 0 end child"
	Waiting := "<sent 1 aborted 0 completed 0 refused 0 published 0>", Refused := "<sent 1 aborted 1 completed 1 refused 1 published 1>"
	return _HFW_Rows(["admission not there", Waiting, "timer BoundFunc -50 " . Stop],
		["admission near the end", Waiting, "timer BoundFunc -20 " . Stop],
		["admission", "<sent 1 aborted 0 completed 0 refused 0 published 1>", "write transport.pending " . Stop],
		["admission unstaged", Refused, "write transport.pending " . Stop],
		["admission unpublished", Refused, "write transport.pending " . Stop],
		["deadline", "<sent 1 aborted 1 completed 1 refused 0>", "timer BoundFunc -300 " . Stop],
		["deadline of one millisecond", "<sent 1 aborted 1 completed 1 refused 0>", "timer BoundFunc -1 " . Stop])
}

; A child or a file that resists keeps its request until one retry succeeds.
_HFW_Debts() {
	Refused := "warning [HttpClient] Curl child termination was refused; retaining the exact request for retry."
	NoRetry := " error [HttpClient] Could not schedule deferred curl termination retry: no timer left."
	NoCleanup := "error [HttpClient] Could not schedule deferred curl artifact cleanup: no timer left."
	return _HFW_Rows(["child that lives", "<11 left 00 sent 0 aborted 1 completed 1 refused 0>",
			"timer _HTTP_CurlRetryDeferredAborts -50 then", Refused],
		["child that lives without a timer", "<00 left 10 sent 0 aborted 0 completed 0 refused 0>", "then", Refused . NoRetry . NoRetry],
		["file in use", "<11 left 00 sent 0 aborted 0 completed 0 refused 0>", "timer _HTTP_CurlRetryDeferredCleanup -50 then",
			"info [HttpClient] Deferred curl artifact cleanup completed."],
		["file in use without a timer", "<00 left 01 sent 0 aborted 0 completed 0 refused 0>", "then", NoCleanup . " " . NoCleanup],
		["deletion that breaks", "<0110>", "timer _HTTP_CurlRetryDeferredCleanup -50", "warning [HttpClient] Deferring curl artifact cleanup until the temporary file lock"
			. " is released. info [HttpClient] Deferred curl artifact cleanup completed."])
}

; A request whose owner gives it up, at each of the questions it is asked: before the
; child starts nothing is left on the disk, after it the child is ended and nothing is published.
_HFW_Lost() {
	Rows := [], Ended := "sent 1 aborted 1 completed 1 refused 0 published ", Open := "sent 1 aborted 0 completed 0 refused 0 published 0 receipt 0"
	for Answer in [" folder 0 " . Ended . "0 receipt 0", "0 folder 0 " . Open, "0 folder 0 " . Open, "0 folder 0 " . Ended . "0 receipt 0", "1 folder 1 " . Open,
			"1 folder 1 " . Ended . "0 receipt 0", "1 folder 1 " . Ended . "0 receipt 0",
			"1 folder 1 sent 1 aborted 1 completed 1 refused 1 published 1 receipt 0", "1 folder 1 " . Ended . "1 receipt 0"]
		Rows.Push(["lost at " . A_Index, "<" . Answer . ">", ""])
	Deferred := "warning [HttpClient] Deferring curl artifact cleanup until the temporary file lock is released. info [HttpClient] Deferred curl artifact cleanup completed."
	Stop := "timer BoundFunc 0 timer BoundFunc 0 end child", Clean := "<sent 1 aborted 1 completed 1 refused 0 pending 0 0>"
	; A request given up is no refusal of this machine.
	Rows.Push(["lost for good at 8", "<1 folder 1 " . Ended . "1 receipt 0>", ""], ["child that outlives its request", "<sent 1 aborted 1 completed 1 refused 0>", "",
		"warning [HttpClient] Curl child termination was refused; retaining the exact request for retry."],
		["admission released", "<sent 1 aborted 0 completed 0 refused 0>", "timer BoundFunc 0 end child"],
		["admission with one millisecond", "<sent 1 aborted 0 completed 0 refused 0 published 0>", "timer BoundFunc -1 " . Stop],
		["private file kept", Clean, Stop . " timer _HTTP_CurlRetryDeferredCleanup -50", Deferred],
		["private folder that breaks", Clean, Stop . " timer _HTTP_CurlRetryDeferredCleanup -50", Deferred], ["sweep", "<1100>", ""])
	return _HFW_Rows(Rows*)
}

; What a lookup asks to start its child, and the lines it logs.
class _HfwLookup {
	static Input := "folder write output.tmp", Kept := " <object> <0> <0> <65536>", Held := "<1 answers 1 resolved 0 http://p:80>"
	static Shell := " tree windows\System32\WindowsPowerShell\v1.0\powershell.exe -NoLogo -NoProfile -NonInteractive "
	static Command := "&_{$ErrorActionPreference='Stop';try{$w=[System.Net.WebRequest]::GetSystemWebProxy();"
		. "foreach($u_in_[IO.File]::ReadAllLines($args[0],[Text.Encoding]::UTF8)){$p=$w.GetProxy([Uri]$u);"
		. "if($p.AbsoluteUri_-eq_([Uri]$u).AbsoluteUri){[Console]::Out.WriteLine('DIRECT')}else{[Console]::Out.WriteLine($p.AbsoluteUri)}}}"
		. "catch{[Console]::Error.WriteLine('System_proxy_resolution_failed.');exit_1}}_'quoted_folder\output.tmp'"
	static Child := this.Input . this.Shell . "-Command " . this.Command . this.Kept
	static Started := "start [HttpClient] Resolving the Windows PAC proxy for 1 destination(s)…"
	static Failed := " done [HttpClient] Windows PAC proxy resolution failed (exit -1); using the static proxy settings."
	static Resists := " error [HttpClient] The exact PAC resolver has not acknowledged retirement."
}

; A lookup that starts, or cannot.
_HFW_Lookups() {
	L := _HfwLookup
	return _HFW_Rows(["lookup started", "<1 answers 0>", L.Child . " timer BoundFunc -10000", L.Started],
		["lookup of one millisecond", "<1 answers 0>", L.Child . " timer BoundFunc -1", L.Started],
		["lookup unstaged", L.Held, L.Input, L.Started . L.Failed], ["lookup not started", L.Held, L.Child, L.Started . L.Failed],
		["lookup whose input is in use", L.Held, L.Child . " timer BoundFunc -50", L.Started . L.Failed],
		["strict lookup", "<1 answers 0>", L.Input . L.Shell . "policy -File vendor\ergopti_system_proxy_worker.ps1 -InputPath folder\output.tmp"
			. L.Kept . " timer BoundFunc within ten seconds", L.Started])
}

; A lookup past its deadline: its child is ended before anyone is answered, and each trouble is said once.
_HFW_LateLookups() {
	L := _HfwLookup, Late := L.Child . " timer BoundFunc -10000 end child", Again := " timer BoundFunc -50 end child"
	return _HFW_Rows(["lookup late", L.Held, Late, L.Started . L.Failed],
		["lookup that lives", L.Held, Late . Again, L.Started . L.Resists . L.Failed],
		["lookup that lives long", L.Held, Late . Again . Again, L.Started . L.Resists . L.Failed],
		["lookup whose end breaks", L.Held, Late . Again, L.Started . " error [HttpClient] The exact PAC resolver termination failed." . L.Resists . L.Failed],
		["lookup whose folder breaks", "<0>", L.Child . " timer BoundFunc -50 timer BoundFunc -50",
			L.Started . L.Failed . " error [HttpClient] System proxy input cleanup was refused."])
}

_HFW_Whole() {
	Expected := []
	for Part in [_HFW_Settings, _HFW_StrictText, _HFW_Curl, _HFW_Dispatch, _HFW_Admissions, _HFW_Debts, _HFW_Lost, _HFW_Lookups, _HFW_LateLookups]
		Expected.Push(Part.Call()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\network\http_client_fake_windows_body.ahk", ProcessExist()))
}
Test("request transport: whatever Windows refuses is named, given back and left behind by nobody (request-failing-windows)", _HFW_Whole)
