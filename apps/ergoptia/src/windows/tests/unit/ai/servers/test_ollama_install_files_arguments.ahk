; tests/unit/ai/servers/test_ollama_install_files_arguments.ahk

; ==============================================================================
; MODULE: Ollama File Port Argument Tests
; DESCRIPTION:
; Proves the exact argument list the managed Ollama file port hands to its two
; helpers, each value it refuses, and the slots of the bridge that spawns them.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ Arguments =======
; ============================
; ============================

_NFP_HelperArguments() {
	Request := Map()
	Expected := ["-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "RemoteSigned",
		"-File", "C:\owned\files.ps1", "-Action", "publish"]
	for Name in ["ArchivePath", "AssetId", "CataloguePath", "CatalogueSha256", "CreationWalIdentity", "CreationWalSha256",
			"ManagedRoot", "ManifestSha256", "MaxEntries", "MaxExpandedBytes", "ReadyFileIdentity", "ReadyImageSha256",
			"RootIdentity", "RuntimeTicket", "StageIdentity", "TicketId"] {
		Request[Name] := A_Index * 10
		Expected.Push("-" . Name, String(A_Index * 10))
	}
	Port := OllamaInstallFilesPort(_NFP_Options())
	Arguments := Port._Arguments("publish", Request)
	_NFP_AssertList(Expected, Arguments, "helper arguments")
	AssertEqual("String", Type(Arguments[11]), "a number is handed over as text")
	for Name in ["Model", "ReleaseHost", "Action", ""] {
		Stranger := Map(Name, "x")
		Err := _NFP_Caught(() => Port._Arguments("publish", Stranger), "argument " . Name)
		_NFP_AssertError(Err, "ValueError", "Unknown native file argument.", Name, "argument " . Name)
		AssertEqual("OllamaInstallFilesPort.Prototype._Arguments", Err.What)
	}
}
Test("Ollama file port arguments: the helper takes its sixteen fields and no other", _NFP_HelperArguments)

_NFP_Digest(Character) {
	return StrReplace(Format("{:064}", 0), "0", Character)
}

_NFP_Download() {
	return Map("ManagedRoot", "C:\owned\root", "CataloguePath", "C:\owned\release.json",
		"CatalogueSha256", _NFP_Digest("a"), "AssetId", "windows-amd64", "ReleaseHost", "github.example",
		"TicketId", "0123456789abcdef0123456789abcdef", "ManagedHelperPath", "C:\owned\files.ps1",
		"ManagedHelperSha256", _NFP_Digest("b"), "AcquisitionHelperPath", "C:\owned\acquire.ps1",
		"AcquisitionHelperSha256", _NFP_Digest("c"), "VendorDirectory", "C:\owned\vendor", "VendorSha256", _NFP_Digest("d"),
		"ProxyPolicyPath", "C:\owned\proxy.json", "ProxyPolicySha256", _NFP_Digest("e"),
		"UpdaterDefaultsPath", "C:\owned\defaults.json", "UpdaterDefaultsSha256", _NFP_Digest("f"),
		"ConnectTimeoutMs", 2000, "DeadlineMs", 30000, "StartedTick", 987654321, "ProgressIntervalMs", 500)
}

_NFP_DownloadArguments() {
	Rig := _NFP_Rig()
	AssertEqual(true, Rig.Run("download", _NFP_Download()))
	_NFP_AssertList(["-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "RemoteSigned",
		"-File", "C:\owned\download.ps1", "-Action", "download",
		"-AcquisitionHelperPath", "C:\owned\acquire.ps1", "-AcquisitionHelperSha256", _NFP_Digest("c"),
		"-AssetId", "windows-amd64", "-CataloguePath", "C:\owned\release.json", "-CatalogueSha256", _NFP_Digest("a"),
		"-ConnectTimeoutMs", "2000", "-DeadlineMs", "30000",
		"-ManagedHelperPath", "C:\owned\files.ps1", "-ManagedHelperSha256", _NFP_Digest("b"),
		"-ManagedRoot", "C:\owned\root", "-ProgressIntervalMs", "500",
		"-ProxyPolicyPath", "C:\owned\proxy.json", "-ProxyPolicySha256", _NFP_Digest("e"),
		"-ReleaseHost", "github.example", "-StartedTick", "987654321", "-TicketId", "0123456789abcdef0123456789abcdef",
		"-UpdaterDefaultsPath", "C:\owned\defaults.json", "-UpdaterDefaultsSha256", _NFP_Digest("f"),
		"-VendorDirectory", "C:\owned\vendor", "-VendorSha256", _NFP_Digest("d")], Rig.Arguments, "download arguments")
	Port := Rig.Port
	for Row in [["AssetId", "windows-arm64"], ["ReleaseHost", "a.b"], ["ReleaseHost", "my-host1.example-2.org"],
			["ConnectTimeoutMs", 1], ["DeadlineMs", 1], ["StartedTick", 1], ["ProgressIntervalMs", 1],
			["ConnectTimeoutMs", 2147483647], ["DeadlineMs", 2147483647], ["ProgressIntervalMs", 2147483647],
			["StartedTick", 2147483648], ["ManagedRoot", "z:\root"]] {
		Request := _NFP_Download()
		Request[Row[1]] := Row[2]
		AssertEqual(49, Port._Arguments("download", Request).Length, Row[1] . " admits " . Row[2])
	}
}
Test("Ollama file port arguments: a download forwards its twenty fields and admits their bounds", _NFP_DownloadArguments)

_NFP_DownloadRefused(Request, Class, Message, Named, Label) {
	Rig := _NFP_Rig()
	AssertEqual(false, Rig.Run("download", Request), Label . " is refused")
	_NFP_AssertDispatchError(Rig, Class, Message, Named, Label)
	AssertEqual("authorize physical", Rig.Order(), Label . " builds nothing")
	if Named != ""
		AssertEqual("OllamaInstallFilesPort.Prototype._Arguments", Rig.Errors[1]["error"].What, Label . " is refused by the argument check")
}

_NFP_DownloadInventory() {
	for Name in _NFP_Download() {
		Request := _NFP_Download()
		Request.Delete(Name)
		_NFP_DownloadRefused(Request, "ValueError", "Download requires its complete captured argument inventory.", "", "without " . Name)
		Request["Foreign"] := "C:\owned\unexpected"
		_NFP_DownloadRefused(Request, "ValueError", "Unknown native download argument.", "Foreign", "a stranger instead of " . Name)
	}
	Request := _NFP_Download()
	Request["Foreign"] := "C:\owned\unexpected"
	_NFP_DownloadRefused(Request, "ValueError", "Download requires its complete captured argument inventory.", "", "one field too many")
	Request := _NFP_Download()
	Request.Delete("TicketId")
	Request["ticketid"] := "0123456789abcdef0123456789abcdef"
	_NFP_DownloadRefused(Request, "ValueError", "Unknown native download argument.", "ticketid", "another spelling")
	for Value in ["", "relative.ps1", "\\server\download.ps1"] {
		Rig := _NFP_Rig(Map("download_helper", Value))
		AssertEqual(false, Rig.Run("download", _NFP_Download()))
		_NFP_AssertDispatchError(Rig, "ValueError", "Download requires its explicit captured helper.", , "helper " . A_Index)
	}
	Rig := _NFP_Rig()
	Rig.Port.Options.Delete("download_helper")
	AssertEqual(false, Rig.Run("download", _NFP_Download()))
	_NFP_AssertDispatchError(Rig, "ValueError", "Download requires its explicit captured helper.", , "no helper")
}
Test("Ollama file port arguments: a download needs exactly its own fields and helper", _NFP_DownloadInventory)

_NFP_DownloadValues() {
	Clock := "Download requires the admitted original clock."
	Texts := "Download source fields must be strings."
	Digest := "Download requires an exact source digest."
	Path := "Download source paths must be explicit and absolute."
	Rows := []
	for Name in ["ConnectTimeoutMs", "DeadlineMs", "StartedTick", "ProgressIntervalMs"]
		for Value in [0, -1, "500", 1.5]
			Rows.Push([Name, Value, "ValueError", Clock])
	for Name in ["ConnectTimeoutMs", "DeadlineMs", "ProgressIntervalMs"]
		Rows.Push([Name, 2147483648, "ValueError", Clock])
	for Name in ["CatalogueSha256", "ManagedHelperSha256", "AcquisitionHelperSha256", "VendorSha256", "ProxyPolicySha256",
			"UpdaterDefaultsSha256"] {
		Rows.Push([Name, 5, "TypeError", Texts])
		for Value in ["", SubStr(_NFP_Digest("a"), 2), _NFP_Digest("a") . "a", _NFP_Digest("A"), _NFP_Digest("a") . "`n", _NFP_Digest("g")]
			Rows.Push([Name, Value, "ValueError", Digest])
	}
	for Name in ["ManagedRoot", "CataloguePath", "ManagedHelperPath", "AcquisitionHelperPath", "VendorDirectory",
			"ProxyPolicyPath", "UpdaterDefaultsPath"] {
		Rows.Push([Name, 5, "TypeError", Texts])
		for Value in ["", "relative", "\\server\share", "C:\a`nb", "C:\a`rb"]
			Rows.Push([Name, Value, "ValueError", Path])
	}
	for Name in ["AssetId", "TicketId", "ReleaseHost"]
		Rows.Push([Name, 5, "TypeError", Texts])
	Ticket := "0123456789abcdef0123456789abcdef"
	for Value in ["", SubStr(Ticket, 2), Ticket . "0", StrUpper(Ticket), Ticket . "`n"]
		Rows.Push(["TicketId", Value, "ValueError", "Download requires its original ticket."])
	for Value in ["", "linux-amd64", "windows-amd64 ", "windows"]
		Rows.Push(["AssetId", Value, "ValueError", "Download requires a canonical Windows asset."])
	for Value in ["", "localhost", "https://github.example", "github.example/ollama", "GitHub.example", "-a.example", "a-.example",
			"a..example", "github.example`n", "github.example:443"]
		Rows.Push(["ReleaseHost", Value, "ValueError", "Download requires the shared release host."])
	; Only the fields that share one message name themselves.
	for Row in Rows {
		Request := _NFP_Download()
		Request[Row[1]] := Row[2]
		Unnamed := Row[3] == "ValueError" && (Row[1] == "TicketId" || Row[1] == "AssetId" || Row[1] == "ReleaseHost")
		_NFP_DownloadRefused(Request, Row[3], Row[4], Unnamed ? "" : Row[1], Row[1] . " " . Type(Row[2]) . " " . Row[2])
	}
}
Test("Ollama file port arguments: each download value is checked against its own rule", _NFP_DownloadValues)





; ===============================
; ===============================
; ======= 2/ Spawn bridge =======
; ===============================
; ===============================

_NFP_BridgeRefusals() {
	Message := "File bridge requires exact callbacks and bounded capture."
	Yes := (*) => true
	Built := 0
	Factory := (*) => Built += 1
	for Row in [["no argument list", "-File", Yes, Yes, 1], ["no completion", [], 0, Yes, 1], ["no adoption", [], Yes, 0, 1],
			["no capture", [], Yes, Yes, 0], ["a negative capture", [], Yes, Yes, -1], ["a textual capture", [], Yes, Yes, "64"]] {
		Tried := Row
		_NFP_AssertError(_NFP_Caught(() => OllamaInstallFiles_Spawn("C:\p.exe", Tried[2], Tried[3], Tried[4], Tried[5], Factory), Row[1]),
			"TypeError", Message, , Row[1])
	}
	_NFP_AssertError(_NFP_Caught(() => OllamaInstallFiles_Spawn("C:\p.exe", [], Yes, Yes, 1, 0), "no constructor"),
		"TypeError", "File bridge requires a lazy task constructor.", , "no constructor")
	AssertEqual(0, Built, "a refused bridge constructs nothing")
}
Test("Ollama file bridge: each missing callback or bound is refused", _NFP_BridgeRefusals)

_NFP_BridgeForwards() {
	Task := {}, Slots := 0, Adopted := []
	Arguments := ["-File", "C:\a.ps1"], Done := (*) => 0
	Factory(Values*) {
		Slots := Values
		return Task
	}
	Returned := OllamaInstallFiles_Spawn("C:\p.exe", Arguments, Done, (Item) => Adopted.Push(Item), 1, Factory)
	AssertTrue(Returned == Task, "the bridge returns the constructed task")
	AssertEqual(1, Adopted.Length, "the task is adopted once")
	AssertTrue(Adopted[1] == Task)
	AssertEqual(8, Slots.Length)
	AssertEqual("C:\p.exe", Slots[1])
	AssertTrue(Slots[2] == Arguments && Slots[3] == Done, "arguments and completion are the caller's own")
	AssertFalse(Slots.Has(4) || Slots.Has(5), "the chunk and fault slots stay empty")
	AssertEqual(1, Slots[6], "the smallest capture is forwarded")
	AssertEqual(true, Slots[7], "the output is captured")
	AssertEqual(true, Slots[8], "the diagnostics stay private")
}
Test("Ollama file bridge: the constructed task is adopted with its exact slots", _NFP_BridgeForwards)
