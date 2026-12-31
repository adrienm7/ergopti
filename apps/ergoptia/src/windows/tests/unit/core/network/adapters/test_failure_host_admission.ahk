; tests/unit/core/network/adapters/test_failure_host_admission.ahk

; ==============================================================================
; MODULE: Failure Host Admission
; DESCRIPTION:
; Pins what the Windows host of the shared network failures admits: which native
; capability makes which action available, when an action may start, and which
; report is canonical. The native ports are played, so nothing opens.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\fs\captured_log.ahk

; What the played machine offers; every field is one native port's answer.
class _FailHostMachine {
	__New() {
		this.Proxy := true
		this.LogPath := "C:\logs\today.log"
		this.LogOpener := true
		this.LogRegular := true
		this.FolderOpener := true
		this.FolderRegular := true
		this.Clock := 1234
		this.Opened := []
		this.OpenResult := true
		this.NoticeResult := true
		this.Probed := []
	}

	Ports() => Map("proxy_available", () => this.Proxy,
		"log_path", () => this.LogPath, "file_regular", (Path) => (this.Probed.Push(Path), this.LogRegular),
		"folder_regular", (Path) => (this.Probed.Push(Path), this.FolderRegular),
		"log_opener_available", () => this.LogOpener, "folder_opener_available", () => this.FolderOpener,
		"open_proxy", (Args*) => this.Open("proxy", Args*), "open_log", (Args*) => this.Open("log", Args*),
		"open_folder", (Args*) => this.Open("folder", Args*),
		"show_notice", (Key) => (this.Opened.Push("notice " . Key), this.NoticeResult), "clock", () => this.Clock)

	Open(Name, Args*) {
		this.Opened.Push(Name . (Args.Length ? " " . Args[1] : ""))
		return this.OpenResult
	}
}

_FailHost_Policy() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\core\network\data\managed_network.json", "UTF-8"))
}

; Runs Body(Machine) without the process's own contract; Start initializes one.
_FailHost_In(Body, Start := true) {
	global _ManagedNetworkWindowsContract, _ManagedNetworkWindowsPorts, _ManagedNetworkWindowsInitializing
	Saved := [_ManagedNetworkWindowsContract, _ManagedNetworkWindowsPorts, _ManagedNetworkWindowsInitializing]
	try {
		_ManagedNetworkWindowsContract := 0, _ManagedNetworkWindowsPorts := 0
		_ManagedNetworkWindowsInitializing := false
		Machine := _FailHostMachine()
		if Start
			ManagedNetworkFailureWindows_Init(_FailHost_Policy(), Machine.Ports())
		Body.Call(Machine)
	} finally {
		_ManagedNetworkWindowsContract := Saved[1], _ManagedNetworkWindowsPorts := Saved[2]
		_ManagedNetworkWindowsInitializing := Saved[3]
	}
}

_FailHost_Thrown(Fn, Args*) {
	try Fn.Call(Args*)
	catch as Err
		return Type(Err)
	return ""
}

_FailHost_Live(*) {
	return true
}

; A loop's variable is unset inside a closure of its body: these hold the value.
_FailHost_Answering(Value) => (*) => Value

; An owner that is current for its first Checks questions only.
_FailHost_CurrentFor(Checks) {
	Asked := 0
	return (*) => (Asked += 1, Asked <= Checks)
}

; The action identifiers of one list, in order.
_FailHost_Ids(Actions) {
	Text := ""
	for Action in Actions
		Text .= (A_Index > 1 ? "," : "") . Action["id"]
	return Text
}





; =================================
; =================================
; ======= 1/ Initialization =======
; =================================
; =================================

_FailHost_BeforeInit(Machine) {
	for Fn in [ManagedNetworkFailureWindows_Contract, ManagedNetworkFailureWindows_Now,
			ManagedNetworkFailureWindows_RenderAckTimeout]
		AssertEqual("Error", _FailHost_Thrown(Fn), "nothing answers before the initialization")
	Ports := Machine.Ports()
	for Name in ["proxy_available", "log_path", "clock", "show_notice"] {
		Broken := Ports.Clone()
		Broken.Delete(Name)
		AssertEqual("TypeError", _FailHost_Thrown(ManagedNetworkFailureWindows_Init, _FailHost_Policy(), Broken), "without " . Name)
		Broken[Name] := 5
		AssertEqual("TypeError", _FailHost_Thrown(ManagedNetworkFailureWindows_Init, _FailHost_Policy(), Broken), "a broken " . Name)
	}
	; A refused initialization leaves the way free for a good one.
	Answer := ManagedNetworkFailureWindows_Init(_FailHost_Policy(), Ports)
	AssertTrue(Answer is Integer && Answer == 1, "a good one succeeds after refusals")
	AssertEqual("Error", _FailHost_Thrown(ManagedNetworkFailureWindows_Init, _FailHost_Policy(), Ports), "but only once")
	AssertEqual(5000, ManagedNetworkFailureWindows_RenderAckTimeout(), "the shared presentation limit")
}
Test("failure host: one initialization over complete ports", () => _FailHost_In(_FailHost_BeforeInit, false))

_FailHost_HalfStarted(*) {
	global _ManagedNetworkWindowsContract, _ManagedNetworkWindowsPorts
	Contract := _ManagedNetworkWindowsContract, _ManagedNetworkWindowsContract := 0
	AssertEqual("Error", _FailHost_Thrown(ManagedNetworkFailureWindows_Contract), "ports alone answer nothing")
	_ManagedNetworkWindowsContract := Contract, _ManagedNetworkWindowsPorts := 0
	AssertEqual("Error", _FailHost_Thrown(ManagedNetworkFailureWindows_Contract), "a contract alone answers nothing")
}
Test("failure host: the contract and its ports are owned together", () => _FailHost_In(_FailHost_HalfStarted))

_FailHost_Production(*) {
	Answer := ManagedNetworkFailureWindows_Init()
	AssertTrue(Answer is Integer && Answer == 1, "production needs no parameter")
	Before := A_TickCount
	Now := ManagedNetworkFailureWindows_Now()
	AssertTrue(Now >= Before && Now <= A_TickCount, "its clock is the system's")
}
Test("failure host: the production ports are complete", () => _FailHost_In(_FailHost_Production, false))

; A failure judged while the start holds the hotkeys back keeps its actions.
_FailHost_BootWindow(*) {
	ManagedNetworkFailureWindows_Init()
	Window := _BootHotkeyWindowState()
	Saved := Window.Clone()
	Window["stage"] := "idle", Window["took_suspend"] := false
	try {
		BootHotkeyWindowOpen()
		AssertTrue(_ManagedNetworkWindows_Current(_FailHost_Live), "the start's own suspension is no pause")
		BootHotkeyWindowClose()
		Suspend(true)
		AssertFalse(_ManagedNetworkWindows_Current(_FailHost_Live), "a pause of the user still refuses")
	} finally {
		Suspend(false)
		for Name, Value in Saved
			Window[Name] := Value
	}
}
Test("failure host: the start's own suspension is no pause (boot-window-failures)", () => _FailHost_In(_FailHost_BootWindow, false))

_FailHost_Timeouts() {
	Policy := (Value) => Map("presentation", Map("render_ack_timeout_ms", Value))
	for Value in [1, 2147483647]
		AssertEqual(Value, _ManagedNetworkWindows_RenderTimeout(Policy(Value)))
	for Value in [0, -1, 2147483648, "5", 1.5]
		AssertEqual("TypeError", _FailHost_Thrown(_ManagedNetworkWindows_RenderTimeout, Policy(Value)), "the limit " . Value)
	for Broken in [0, Map(), Map("presentation", 5), Map("presentation", Map())]
		AssertEqual("TypeError", _FailHost_Thrown(_ManagedNetworkWindows_RenderTimeout, Broken), "a policy without a limit")
}
Test("failure host: the presentation limit is a positive timer interval", _FailHost_Timeouts)

_FailHost_Clock(Machine) {
	AssertEqual(1234, ManagedNetworkFailureWindows_Now())
	Machine.Clock := 0
	AssertEqual(0, ManagedNetworkFailureWindows_Now(), "a clock may start at zero")
	for Value in [-1, "5", 1.5] {
		Machine.Clock := Value
		AssertEqual("TypeError", _FailHost_Thrown(ManagedNetworkFailureWindows_Now), "the time " . Value)
	}
}
Test("failure host: the clock is a non-negative integer", () => _FailHost_In(_FailHost_Clock))





; ===============================
; ===============================
; ======= 2/ Capabilities =======
; ===============================
; ===============================

_FailHost_Snapshot(Machine) {
	All := _ManagedNetworkWindows_Snapshot(_FailHost_Live, (*) => true, (*) => "C:\out")
	for Name in ["owner_alive", "retry_available", "proxy_settings_available", "diagnostics_available",
			"download_folder_available", "download_folder_owned"]
		AssertEqual(1, All["capabilities"][Name], "everything is there: " . Name)
	AssertEqual("C:\logs\today.log", All["log_path"])
	AssertEqual("C:\out", All["download_folder"])
	AssertEqual("C:\logs\today.log", Machine.Probed[1], "the log itself is checked")
	AssertEqual("C:\out", Machine.Probed[2], "and the folder itself")

	None := _ManagedNetworkWindows_Snapshot(_FailHost_Live, 0, 0)
	AssertEqual(0, None["capabilities"]["retry_available"], "no retry was given")
	AssertEqual(0, None["capabilities"]["download_folder_available"], "nor a folder")
	AssertEqual("", None["download_folder"])
	for Folder in ["", 5]
		AssertEqual(0, _ManagedNetworkWindows_Snapshot(_FailHost_Live, 0, _FailHost_Answering(Folder))["capabilities"]["download_folder_owned"],
			"an owner without a folder")

	for Row in [["LogOpener", "diagnostics_available", "log_path"], ["LogRegular", "diagnostics_available", "log_path"],
			["FolderOpener", "download_folder_available", "download_folder"],
			["FolderRegular", "download_folder_owned", "download_folder"], ["Proxy", "proxy_settings_available", ""]] {
		Machine.%Row[1]% := false
		Seen := _ManagedNetworkWindows_Snapshot(_FailHost_Live, (*) => true, (*) => "C:\out")
		AssertEqual(0, Seen["capabilities"][Row[2]], "without " . Row[1])
		AssertEqual(1, Seen["capabilities"]["owner_alive"], "the owner stays")
		if Row[3] != ""
			AssertEqual("", Seen[Row[3]], "no path without " . Row[1])
		; Only true counts: a text or a number that reads as one does not.
		Machine.%Row[1]% := "1"
		AssertEqual(0, _ManagedNetworkWindows_Snapshot(_FailHost_Live, 0, (*) => "C:\out")["capabilities"][Row[2]],
			"a text for " . Row[1])
		Machine.%Row[1]% := true
	}
}
Test("failure host: each capability comes from its own native answer", () => _FailHost_In(_FailHost_Snapshot))

; Runs Fn while the driver is paused, and resumes it whatever happens.
_FailHost_During(Fn) {
	WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		Fn.Call()
	} finally Suspend(WasSuspended)
}

_FailHost_Currency(Machine) {
	AssertEqual(1, _ManagedNetworkWindows_Current(_FailHost_Live))
	for Value in [false, "true", 2, 0]
		AssertEqual(0, _ManagedNetworkWindows_Current(_FailHost_Answering(Value)), "an owner that answers " . Value)
	AssertEqual(0, _ManagedNetworkWindows_Current(0), "no owner")
	Over := _ManagedNetworkWindows_Snapshot((*) => false, (*) => true, (*) => "C:\out")
	for Name, Value in Over["capabilities"]
		AssertEqual(0, Value, "a request that is over offers no " . Name)
	AssertEqual(0, Machine.Probed.Length, "and probes nothing")
	_FailHost_During(() => AssertEqual(1, _ManagedNetworkWindows_Current(_FailHost_Live), "a pause refuses nothing by itself"))
	_FailHost_During(() => AssertEqual(1, _ManagedNetworkWindows_Snapshot(_FailHost_Live, (*) => true, 0)["capabilities"]["retry_available"],
		"nor does it take the retry away"))
	; An owner replaced while the capabilities were read gets none of them.
	Asked := 0
	Replaced := _ManagedNetworkWindows_Snapshot((*) => (Asked += 1, Asked == 1), (*) => true, (*) => "C:\out")
	for Name, Value in Replaced["capabilities"]
		AssertEqual(0, Value, "a replaced owner has no " . Name)
	AssertEqual("", Replaced["log_path"] . Replaced["download_folder"], "nor any path")
}
Test("failure host: only the current owner has capabilities, during a pause too",
	() => _FailHost_In(_FailHost_Currency))





; ==========================
; ==========================
; ======= 3/ Actions =======
; ==========================
; ==========================

_FailHost_Actions(Machine) {
	Folder := (*) => "C:\out", Retry := (*) => true
	AssertEqual("retry,download_folder,diagnostics",
		_FailHost_Ids(ManagedNetworkFailureWindows_CurrentActions("disk", _FailHost_Live, Retry, Folder)))
	AssertEqual("retry,proxy_settings,diagnostics",
		_FailHost_Ids(ManagedNetworkFailureWindows_CurrentActions("proxy", _FailHost_Live, Retry, Folder)))
	AssertEqual("proxy_settings,diagnostics",
		_FailHost_Ids(ManagedNetworkFailureWindows_CurrentActions("proxy", _FailHost_Live)), "without a retry")

	Perform := ManagedNetworkFailureWindows_PerformAction
	AssertEqual(1, Perform("proxy", "proxy_settings", _FailHost_Live))
	AssertEqual(1, Perform("disk", "diagnostics", _FailHost_Live))
	AssertEqual(1, Perform("disk", "download_folder", _FailHost_Live, 0, Folder))
	AssertEqual(3, Machine.Opened.Length)
	AssertEqual("proxy", Machine.Opened[1])
	AssertEqual("log C:\logs\today.log", Machine.Opened[2])
	AssertEqual("folder C:\out", Machine.Opened[3])
	Retried := 0
	AssertEqual(1, Perform("proxy", "retry", _FailHost_Live, (*) => (Retried += 1, true)))
	AssertEqual(1, Retried)
	AssertEqual(0, Perform("proxy", "retry", _FailHost_Live, (*) => "started"), "only true starts a retry")

	for Row in [["timeout", "proxy_settings"], ["proxy", "download_folder"], ["proxy", "other"], ["proxy", ""]]
		AssertEqual(0, Perform(Row[1], Row[2], _FailHost_Live, 0, Folder), "not an action of " . Row[1] . ": " . Row[2])
	Machine.OpenResult := 0
	AssertEqual(0, Perform("proxy", "proxy_settings", _FailHost_Live), "an opener that refuses")
	AssertEqual(4, Machine.Opened.Length, "nothing else opened")
}
Test("failure host: an action opens its own target when its cause offers it", () => _FailHost_In(_FailHost_Actions))

_FailHost_LateReplacement(Machine) {
	; The owner is asked twice for the snapshot, once before the action and once at
	; its start; one that is replaced at either point opens nothing.
	for Last in [2, 3] {
		AssertEqual(0, ManagedNetworkFailureWindows_PerformAction("proxy", "proxy_settings", _FailHost_CurrentFor(Last)),
			"replaced after " . Last . " checks")
	}
	AssertEqual(0, Machine.Opened.Length, "nothing opened")
}
Test("failure host: an owner replaced before the start opens nothing", () => _FailHost_In(_FailHost_LateReplacement))

_FailHost_Notice(Machine) {
	Answers := []
	Lines := CoreCapturedLog(() => Answers.Push(ManagedNetworkFailureWindows_ShowNotice("network.failure.proxy", _FailHost_Live)))
	AssertEqual(1, Answers[1])
	AssertEqual("notice network.failure.proxy", Machine.Opened[1])
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [ManagedDownload]", "native notice"), "the missing page is logged")
	Machine.NoticeResult := "shown"
	AssertEqual(0, ManagedNetworkFailureWindows_ShowNotice("network.failure.proxy", _FailHost_Live), "only true is shown")
	Lines := CoreCapturedLog(() => Answers.Push(ManagedNetworkFailureWindows_ShowNotice("network.failure.proxy", (*) => false)))
	AssertEqual(0, Answers[2], "nothing for a request that is over")
	AssertEqual(0, Lines.Length, "nor in the log")
	AssertEqual(2, Machine.Opened.Length)
	Asked := 0
	AssertEqual(0, ManagedNetworkFailureWindows_ShowNotice("network.failure.proxy", (*) => (Asked += 1, Asked == 1)),
		"an owner replaced meanwhile")
	AssertEqual(2, Machine.Opened.Length, "sees no notice")
}
Test("failure host: a notice is shown to the current owner only", () => _FailHost_In(_FailHost_Notice))

_FailHost_ProductionNotice() {
	Told := [], Saved := TestMsgBoxResponder()
	try {
		TestMsgBoxResponder((Args*) => (Told.Push(Args), ""))
		AssertEqual(1, _ManagedNetworkWindows_NativeNotice("network.failure.proxy"))
	} finally
		TestMsgBoxResponder(Saved)
	AssertEqual(1, Told.Length, "one dialog")
	AssertEqual(t("network.failure.proxy"), Told[1][1], "in the user's language")
	AssertContains(Told[1][2], t("download_window.window_title"))
	AssertEqual("Icon!", Told[1][3])
}
Test("failure host: the production notice names its cause", _FailHost_ProductionNotice)





; ==========================
; ==========================
; ======= 4/ Reports =======
; ==========================
; ==========================

_FailHost_Report(Cause := "proxy", Key := "network.failure.proxy", Evidence := "proxy_connect_authentication", Kind := "offline") {
	return Map("cause", Cause, "message_key", Key, "evidence", Evidence, "kind", Kind,
		"actions", [Map("id", "retry", "label_key", "a.b", "path", "C:\private")], "url", "http://private")
}

_FailHost_Canonical(*) {
	AssertEqual(1, ManagedNetworkFailureWindows_CanonicalReport(_FailHost_Report()))
	for Evidence in ["insufficient_evidence", "invalid_receipt"]
		AssertEqual(1, ManagedNetworkFailureWindows_CanonicalReport(_FailHost_Report("unknown", "network.failure.unknown", Evidence)),
			"the default cause without a rule: " . Evidence)
	for Row in [["proxy", "network.failure.disk", "proxy_connect_authentication"], ["proxy", "network.failure.proxy", "curl_timeout"],
			["proxy", "network.failure.proxy", "insufficient_evidence"], ["unknown", "network.failure.unknown", "curl_timeout"],
			["other", "network.failure.proxy", "proxy_connect_authentication"], ["PROXY", "network.failure.proxy", "proxy_connect_authentication"],
			["proxy", "network.failure.proxy", ""], ["proxy", "Network.failure.proxy", "proxy_connect_authentication"]] {
		Answer := ManagedNetworkFailureWindows_CanonicalReport(_FailHost_Report(Row[1], Row[2], Row[3]))
		AssertTrue(Answer is Integer && Answer == 0, "a contradictory report, case " . A_Index)
	}
	NoActions := _FailHost_Report(), NoActions["actions"] := 0
	for Report in [0, Map(), NoActions]
		AssertEqual(0, ManagedNetworkFailureWindows_CanonicalReport(Report), "no report, case " . A_Index)
}
Test("failure host: a report is canonical when its cause, key and evidence agree", () => _FailHost_In(_FailHost_Canonical))

_FailHost_Keys(*) {
	AssertEqual("network.failure.proxy", ManagedNetworkFailureWindows_MessageKey(_FailHost_Report()))
	AssertEqual("offline", ManagedNetworkFailureWindows_Kind(_FailHost_Report()))
	for Report in [0, Map(), _FailHost_Report("other"), _FailHost_Report("proxy", "network.failure.disk")] {
		AssertEqual("", ManagedNetworkFailureWindows_MessageKey(Report), "no text, case " . A_Index)
		AssertEqual("", ManagedNetworkFailureWindows_Kind(Report), "no kind, case " . A_Index)
	}
	for Kind in ["error", "OFFLINE", "", 0]
		AssertEqual("", ManagedNetworkFailureWindows_Kind(_FailHost_Report(, , , Kind)), "another kind: " . Kind)
	NoKind := _FailHost_Report(), NoKind.Delete("kind")
	AssertEqual("", ManagedNetworkFailureWindows_Kind(NoKind), "no kind at all")
}
Test("failure host: a message and a kind come from canonical reports only", () => _FailHost_In(_FailHost_Keys))

_FailHost_KeysWithoutContract(*) {
	AssertEqual("", ManagedNetworkFailureWindows_MessageKey(_FailHost_Report()))
	AssertEqual(0, ManagedNetworkFailureWindows_CanonicalReport(_FailHost_Report()))
}
Test("failure host: no report is canonical before the initialization",
	() => _FailHost_In(_FailHost_KeysWithoutContract, false))

_FailHost_Json() {
	Report := _FailHost_Report()
	Report["actions"].Push(Map("id", "diag", "label_key", 'c"d'))
	AssertEqual('{"cause":"proxy","message_key":"network.failure.proxy","evidence":"proxy_connect_authentication",'
		. '"actions":[{"id":"retry","label_key":"a.b"},{"id":"diag","label_key":"c\"d"}]}',
		ManagedNetworkFailureWindows_ReportJson(Report), "the page's fields, and nothing private")
	Report["actions"] := []
	AssertContains(ManagedNetworkFailureWindows_ReportJson(Report), '"actions":[]')
	for Change in [["cause", 5], ["message_key", 0], ["evidence", []], ["actions", 0], ["actions", [5]],
			["actions", [Map("id", "a")]], ["actions", [Map("label_key", "a")]], ["actions", [Map("id", 1, "label_key", "a")]]] {
		Broken := _FailHost_Report()
		Broken[Change[1]] := Change[2]
		AssertEqual("TypeError", _FailHost_Thrown(ManagedNetworkFailureWindows_ReportJson, Broken), "a broken " . Change[1])
	}
	AssertEqual("TypeError", _FailHost_Thrown(ManagedNetworkFailureWindows_ReportJson, 0))
}
Test("failure host: a page receives the canonical fields only", _FailHost_Json)

_FailHost_Transport(*) {
	Failed := CurlAsyncRequest()
	Failed.ManagedTransport := true
	Failed.NativeReceipt := Map("backend", "curl", "stage", "proxy_connect", "failure_provenance", "verified",
		"proxy_connect_status", 407, "private_url", "http://user:secret@h")
	Report := ManagedNetworkFailureWindows_FromTransport(Failed, _FailHost_Live)
	AssertEqual("proxy", Report["cause"])
	AssertEqual("network.failure.proxy", Report["message_key"])
	AssertEqual("proxy_connect_authentication", Report["evidence"])
	AssertEqual("offline", Report["kind"])
	AssertEqual(5, Report.Count, "nothing of the native receipt")
	AssertEqual("proxy_settings,diagnostics", _FailHost_Ids(Report["actions"]))

	Failed.NativeReceipt := Map()
	AssertEqual("unknown", ManagedNetworkFailureWindows_FromTransport(Failed, _FailHost_Live)["cause"], "no receipt and no answer")
	Failed.NativeReceipt := 5
	AssertEqual("unknown", ManagedNetworkFailureWindows_FromTransport(Failed, _FailHost_Live)["cause"], "a receipt that is none")
	Failed.Status := 500
	Answer := ManagedNetworkFailureWindows_FromTransport(Failed, _FailHost_Live)
	AssertTrue(Answer is Integer && Answer == 0, "a server's own answer is no transport failure")
	Failed.Status := 0
	AssertEqual(0, ManagedNetworkFailureWindows_FromTransport(Failed, (*) => false), "a request nobody owns")
	AssertEqual(0, ManagedNetworkFailureWindows_FromTransport(Failed, 0), "nor without an owner to ask")
	Failed.ManagedTransport := false
	AssertEqual(0, ManagedNetworkFailureWindows_FromTransport(Failed, _FailHost_Live), "a request that never left")
	AssertEqual(0, ManagedNetworkFailureWindows_FromTransport({ManagedTransport: true}, _FailHost_Live), "another object")
}
Test("failure host: a transport failure becomes a safe report", () => _FailHost_In(_FailHost_Transport))





; ==============================
; ==============================
; ======= 5/ Local paths =======
; ==============================
; ==============================

_FailHost_Paths() {
	for Path in ["C:\a", "z:\", "\\server\share\", "\\server\share\a b"]
		AssertTrue(_ManagedNetworkWindows_AbsolutePath(Path), "absolute: " . Path)
	for Path in ["a", "\a", "C:a", "C:/a", "\\server", "\\server\share", 'C:\a"b', "C:\a`nb", "C:\a`rb", "", 5]
		AssertFalse(_ManagedNetworkWindows_AbsolutePath(Path), "refused: " . Path)
	Folder := A_Temp . "\ergopti_failhost_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Folder)
	try {
		FileAppend("x", Folder . "\a.log")
		AssertEqual(1, _ManagedNetworkWindows_RegularFile(Folder . "\a.log"), "a file")
		AssertEqual(0, _ManagedNetworkWindows_RegularFile(Folder), "a folder is no file")
		AssertEqual(0, _ManagedNetworkWindows_RegularFile(Folder . "\none"), "an absent file")
		AssertEqual(1, _ManagedNetworkWindows_RegularFolder(Folder), "a folder")
		AssertEqual(0, _ManagedNetworkWindows_RegularFolder(Folder . "\a.log"), "a file is no folder")
		AssertEqual(0, _ManagedNetworkWindows_RegularFolder(Folder . "\none"), "an absent folder")
		AssertEqual(0, _ManagedNetworkWindows_RegularFile("a.log"), "a relative file")
		AssertEqual(0, _ManagedNetworkWindows_RegularFolder("."), "a relative folder")
	} finally
		DirDelete(Folder, true)
	AssertTrue(_ManagedNetworkWindows_HasStoredNul("a" . Chr(0)), "a NUL at the end")
	AssertTrue(_ManagedNetworkWindows_HasStoredNul(Chr(0) . "a"), "a NUL at the start")
	AssertFalse(_ManagedNetworkWindows_HasStoredNul("a" . Chr(0x100)), "a character whose low byte is zero")
	AssertFalse(_ManagedNetworkWindows_HasStoredNul(""), "an empty text")
}
Test("failure host: only absolute regular files and folders are openable", _FailHost_Paths)

; Runs the locale script over one locale file of the test.
_FailHost_LocaleOf(Text) {
	global _SharedDir, _I18nLocale
	Saved := [_SharedDir, _I18nLocale]
	Root := A_Temp . "\ergopti_failhost_locale_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	try {
		DirCreate(Root . "\core\i18n\data\locales")
		FileAppend(Text, Root . "\core\i18n\data\locales\xx.json", "UTF-8-RAW")
		_SharedDir := Root, _I18nLocale := "xx"
		return _ManagedNetworkWindows_LocaleScript()
	} finally {
		_SharedDir := Saved[1], _I18nLocale := Saved[2]
		DirDelete(Root, true)
	}
}

_FailHost_Locale() {
	AssertEqual('window._i18n_strings={"a":"' . Chr(0xE9) . '"};window.i18n_apply(window._i18n_strings);',
		_FailHost_LocaleOf('{"a":"' . Chr(0xE9) . '"}'), "the page receives the active locale")
	AssertEqual("TypeError", _FailHost_Thrown(_FailHost_LocaleOf, "[1]"), "a locale that is no table")
}
Test("failure host: the page's texts are the active locale", _FailHost_Locale)
