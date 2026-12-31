; tests/unit/core/network/refusals/test_failure_host_openers.ahk

; ==============================================================================
; MODULE: Failure Host Openers
; DESCRIPTION:
; What the network failure host opens in production, which files and folders it
; accepts, and the words of each refusal. The programs, the registry and the
; attributes are a stand-in (failure_host_fake_windows_body.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

_FailOpen_Child() {
	Log := "attributes windows\System32\notepad.exe attributes C:\today.log", Proxy := " registry HKCR\ms-settings URL Protocol"
	Folder := " attributes windows\explorer.exe attributes C:\out", Seen := Log . Proxy, NoLog := "attributes windows\System32\notepad.exe" . Proxy . " attributes windows\explorer.exe"
	NoOwner := "Error: Windows managed network failure actions have no initialization owner", Twice := "Error: Windows managed network failure actions were initialized twice"
	Expected := ["before", NoOwner, "clock before", NoOwner, "actions before", NoOwner,
		"policy without a limit", "TypeError: The managed failure rendering deadline must be a positive signed 32-bit integer",
		"port missing", "TypeError: Windows managed network failure native port is missing: proxy_available",
		"meanwhile", Twice, "production", "<1>", "twice", Twice, "limit", "<5000>",
		"offered", "<download_folder,diagnostics+proxy_settings,diagnostics> | " . Seen . Folder . " " . Seen . Folder, "offered while paused", "<download_folder,diagnostics+proxy_settings,diagnostics> | " . Seen . Folder . " " . Seen . Folder,
		"offered without settings", "<diagnostics+diagnostics> | " . Seen . " " . Seen, "offered without a log", "<+proxy_settings> | " . NoLog . " " . NoLog,
		"settings opened", "<1> | " . Seen . " run ms-settings:network-proxy",
		"log opened", "<1> | " . Seen . ' run "windows\System32\notepad.exe" "C:\today.log"',
		"folder opened", "<1> | " . Seen . Folder . ' run "windows\explorer.exe" "C:\out"',
		"notice", "<1> | warning [ManagedDownload] The shared failure renderer is unavailable; showing the current cause in a native notice."
			. " dialog <network.failure.proxy> <download_window.window_title> <Icon!>"]
	Expected.Push("address opened", "<1> | run https://h/a",
		"address nothing opens", "<0> | run https://broken/ error [ExternalUrl] Failed to open a validated external HTTP URL.",
		"address refused", "<0> | warning [ExternalUrl] Refusing external URL: only absolute HTTP and HTTPS URLs are allowed.")
	; A file, then a folder: neither a link nor a path without attributes.
	for Row in [["A", "10"], ["", "00"], ["D", "01"], ["L", "00"], ["AL", "00"], ["DL", "00"]]
		Expected.Push("attributes <" . Row[1] . ">", "<" . Row[2] . "> | attributes C:\x attributes C:\x")
	Expected.Push("absent", "<00> | attributes C:\y attributes C:\y", "relative", "<00>")
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\network\failure_host_fake_windows_body.ahk"))
}
Test("failure host openers: production offers and opens what this Windows has (failure-host-openers)", _FailOpen_Child)

_FailOpen_Message(Fn, Args*) {
	try Fn.Call(Args*)
	catch as Err
		return Err.Message
	return ""
}

_FailOpen_Words(Machine) {
	Machine.Clock := -1
	AssertEqual("The managed failure clock must be a nonnegative native monotonic integer", _FailOpen_Message(ManagedNetworkFailureWindows_Now))
	Json := ManagedNetworkFailureWindows_ReportJson, Invalid := "The managed failure page report is invalid"
	for Report in [0, Map(), Map("actions", 5)]
		AssertEqual(Invalid, _FailOpen_Message(Json, Report), "no report, case " . A_Index)
	for Name in ["cause", "message_key", "evidence"] {
		Report := _FailHost_Report(), Report.Delete(Name)
		AssertEqual("The managed failure page report has no canonical " . Name, _FailOpen_Message(Json, Report))
	}
	for Action in [5, Map("id", "a"), Map("label_key", "a")] {
		Report := _FailHost_Report(), Report["actions"] := [Action]
		AssertEqual("The managed failure page action is invalid", _FailOpen_Message(Json, Report), "a broken action, case " . A_Index)
	}
	AssertEqual("The managed failure locale is invalid", _FailOpen_Message(_FailHost_LocaleOf, "[1]"))
}
Test("failure host openers: a refused report says which part is not canonical (failure-host-openers)", () => _FailHost_In(_FailOpen_Words))

_FailOpen_Capabilities(Machine) {
	Names := "diagnostics_available=0 download_folder_available=0 download_folder_owned=0 owner_alive=0 proxy_settings_available=0 retry_available=0 "
	Read(Snapshot) {
		Text := ""
		for Name, Value in Snapshot["capabilities"]
			Text .= Name . "=" . Value . " "
		return Text . Snapshot["log_path"] . Snapshot["download_folder"]
	}
	Whole := _ManagedNetworkWindows_Snapshot(_FailHost_Live, (*) => 0, (*) => "C:\out")
	AssertEqual(StrReplace(Names, "=0", "=1") . "C:\logs\today.logC:\out", Read(Whole), "every capability, by its name in the policy")
	AssertEqual(Names, Read(_ManagedNetworkWindows_Snapshot((*) => false, (*) => 0, (*) => "C:\out")), "none for a former owner")
	Machine.FolderRegular := false
	Probed := Machine.Probed.Length
	_ManagedNetworkWindows_Snapshot(_FailHost_Live, 0, (*) => "")
	AssertEqual(Probed + 1, Machine.Probed.Length, "an owner without a folder has only its log looked at")
	; A receipt whose fields the policy does not know says nothing.
	Http := CurlAsyncRequest(), Http.ManagedTransport := true, Http.NativeReceipt := Map("private_url", "http://user:secret@h")
	AssertEqual("unknown", ManagedNetworkFailureWindows_FromTransport(Http, _FailHost_Live)["cause"], "no answer and no known field")
	Http.Status := 200
	AssertEqual(0, ManagedNetworkFailureWindows_FromTransport(Http, _FailHost_Live), "an answered request")
	Http.NativeReceipt := Map("backend", "curl", "stage", "proxy_connect", "failure_provenance", "verified", "proxy_connect_status", 407)
	AssertEqual("proxy", ManagedNetworkFailureWindows_FromTransport(Http, _FailHost_Live)["cause"], "a known failure counts whatever the answer")
}
Test("failure host openers: a former owner keeps no capability (failure-host-openers)", () => _FailHost_In(_FailOpen_Capabilities))

; Looking the ports up runs their owner's code, which may initialize meanwhile.
class _FailOpenPorts extends Map {
	Has(Name) {
		if this.Said == ""
			this.Said := "asked", this.Said := _FailOpen_Message(ManagedNetworkFailureWindows_Init, _FailHost_Policy(), Map())
		return super.Has(Name)
	}
}
_FailOpen_Edges(Machine) {
	Ports := _FailOpenPorts()
	for Name, Port in Machine.Ports()
		Ports[Name] := Port
	Ports.Said := "", Policy := _FailHost_Policy()
	Policy["actions"]["later"] := Map("label_key", "a.b", "requires", ["owner_alive"]), Policy["causes"]["proxy"]["actions"].Push("later")
	AssertEqual(1, ManagedNetworkFailureWindows_Init(Policy, Ports))
	AssertEqual("Windows managed network failure actions were initialized twice", Ports.Said, "an initialization inside another")
	Answer := ManagedNetworkFailureWindows_PerformAction("proxy", "later", _FailHost_Live)
	AssertTrue(Answer is Integer && Answer == 0, "an action this driver does not know starts nothing")
	Http := CurlAsyncRequest(), Http.ManagedTransport := true
	Answer := ManagedNetworkFailureWindows_FromTransport(Http, (*) => _ReqEx_Raise())
	AssertTrue(Answer is Integer && Answer == 0, "an owner that throws gets no report")
}
Test("failure host openers: what comes in the middle of a call starts nothing (failure-host-openers)", () => _FailHost_In(_FailOpen_Edges, false))
