; tests/fixtures/metrics/capture/device_identity_body.ahk

; ==============================================================================
; MODULE: Device Identity Child
; DESCRIPTION:
; Which computer the metrics belong to: the identity already written for this one,
; or a new one, and never a guess. Folders, files and the registry are recorded
; doubles.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include capture_doubles.ahk
#Include ../../../../metrics/engine/capture/device.ahk

; The version a new identity is written with.
global LEDGER_VERSION := 9

; The documents by path; a text stands for one that cannot be decoded.
global Documents := Map()

Reg_Read(Key, Name, Default) => Called("registry", Key, Name, Default)
WallClockTimestamp(Separator) => "now" . Separator . "123"
FSEnsureDirectoryStrict(Path) => Called("folder", Path)
FSListDirectoryStrict(Path, FoldersOnly) => (Called("list", Path, FoldersOnly), ByName(Documents, Path))
FileRead(Path, Encoding) => (Called("read", Encoding), Documents.Has(StrReplace(Path, "\device.json")) ? Path : Refuse())
JsonParse(Text) => Documents[StrReplace(Text, "\device.json")] is String ? Refuse() : Documents[StrReplace(Text, "\device.json")]
KL_JsonEncode(Value) => "encoded " . Value["name"]
KL_WriteAtomic(Path, Content) => Called("write", Path, Content)
DllCall(Name, Args*) => Called(Name, Args[1], Args[2] is Buffer ? Args[2].Size : Args[2], Args[3])

; The native double above also takes the harness's own timer away
SetTimer(() => ExitApp(3), -EnvGet("ERGOPTI_TEST_SETTLE_MS"))

ByName(Items, Folder) {
	Names := []
	for Name in Items
		if SubStr(Name, 1, StrLen(Folder)) == Folder
			Names.Push(Name)
	return Names
}

Reset() {
	Documents.Clear()
	Child.answers["registry"] := "HOST", Child.answers["ole32\CoCreateGuid"] := 0
}

global GUID_A := "0a1b2c3d-1111-2222-3333-0123456789ab", GUID_B := "0a1b2c3d-1111-2222-3333-0123456789ac"

; What is said of the folder: the identity, or the refusal and where.
Resolve(Folder := "root") {
	try return KL_ResolveDevice(Folder)
	catch Error as Failure
		return Failure.Message . " | " . Failure.Extra
}

Case_Host() {
	Same("HOST", KL_HostSignature())
	Same("registry HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Cryptography MachineGuid ", Calls())
	Child.answers["registry"] := ""
	Same("fallback:" . A_ComputerName, KL_HostSignature())
}

Case_Guid() {
	Fill(Result, Guid) {
		loop 16
			NumPut("UChar", A_Index * 16 + A_Index - 1, Guid, A_Index - 1)
		return Result
	}
	Same("43322110-6554-8776-98a9-bacbdcedfe0f", KL_UuidV4(Fill.Bind(0)))
	Same("00000000-0000-0000-0000-000000000000", KL_UuidV4())
	Same("ole32\CoCreateGuid Ptr 16 Int", Calls())
	Answered(Result, *) => Result
	Small(Guid) {
		NumPut("UInt", 0x1, "UShort", 0x2, "UShort", 0x3, Guid)
		loop 8
			NumPut("UChar", A_Index, Guid, A_Index + 7)
		return 0
	}
	Same("00000001-0002-0003-0102-030405060708", KL_UuidV4(Small))
	for Row in [[1, "GUID creation failed (HRESULT 0x00000001)."], [-2147467259, "GUID creation failed (HRESULT 0x80004005)."],
		["0", "GUID creation must return an integer HRESULT."]] {
		Message := ""
		try KL_UuidV4(Answered.Bind(Row[1]))
		catch Error as Failure
			Message := Failure.Message
		Same(Row[2], Message)
	}
}

Case_Names() {
	Same("now.123", KL_NowTimestamp())
	Same(FormatTime(, "yyyy-MM-dd"), KL_Today())
	Same("a\metrics a\metrics a/metrics", KL_MetricsDirFor("a") . " " . KL_MetricsDirFor("a\") . " " . KL_MetricsDirFor("a/"))
	for Bad in ["", 5] {
		Message := ""
		try KL_MetricsDirFor(Bad)
		catch ValueError as Failure
			Message := Failure.Message
		Same("KL_MetricsDirFor requires a configuration folder.", Message)
	}
	KL_WriteDeviceJson(Map("name", "pc"))
	Same("write device.json encoded pc", Calls())
}

Case_NewDevice() {
	Device := Resolve()
	Same("folder root\by_device\, registry HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Cryptography MachineGuid , list root\by_device\ 1, "
		. "ole32\CoCreateGuid Ptr 16 Int", Calls())
	Same("7 00000000-0000-0000-0000-000000000000 " . A_ComputerName . " windows " . A_OSVersion . " HOST now.123 9", Device.Count . " "
		. Device["device_id"] . " " . Device["name"] . " " . Device["os"] . " " . Device["os_version"] . " " . Device["host_signature"] . " "
		. Device["created_at"] . " " . Device["schema_version"])
	for Folder in ["root\", "root/"] {
		Resolve(Folder)
		Same("folder " . Folder . "by_device\", StrSplit(Calls(), ",")[1])
	}
	Device := KL_ResolveDevice("root", () => "own", (Guid) => (NumPut("UInt", 7, Guid), 0))
	Same("own 00000007", Device["host_signature"] . " " . SubStr(Device["device_id"], 1, 8))
	Child.answers["registry"] := ""
	Same("fallback:" . A_ComputerName, Resolve()["host_signature"])
	Child.answers["registry"] := 5
	Same("Device recovery requires a non-empty host signature. | root\by_device\", Resolve())
	Message := ""
	try KL_ResolveDevice("root", () => "")
	catch Error as Failure
		Message := Failure.Message
	Same("Device recovery requires a non-empty host signature.", Message)
}

Case_KnownDevice() {
	Mine := Map("host_signature", "HOST", "device_id", GUID_A)
	Documents["root\by_device\" . GUID_A] := Mine
	Documents["root\by_device\other"] := Map("host_signature", "elsewhere")
	Same(true, Resolve() == Mine)
	Same("read UTF-8, read UTF-8", SubStr(Calls(), -22))
	Documents["root\by_device\" . GUID_B] := Map("host_signature", "HOST", "device_id", GUID_B)
	Same("Multiple device identities match this host. | root\by_device\" . GUID_B . "\device.json", Resolve())
}

Case_Refused() {
	Host := "Device identity requires a non-empty top-level host signature.", Guid := "Local device identity requires a safe GUID."
	Rows := [["broken", "Cannot decode device identity: it broke"], [[], Host], [Map(), Host], [Map("host_signature", 5), Host],
		[Map("host_signature", ""), Host], [Map("host_signature", "HOST"), Guid], [Map("host_signature", "HOST", "device_id", 5), Guid],
		[Map("host_signature", "HOST", "device_id", GUID_B), "Local device identity does not match its directory."]]
	for Bad in ["x" . GUID_A, GUID_A . "x", GUID_A . "`n", "..\x", StrReplace(GUID_A, "a", "g"), StrReplace(GUID_A, "-")]
		Rows.Push([Map("host_signature", "HOST", "device_id", Bad), Guid])
	for Row in Rows {
		Documents["root\by_device\" . GUID_A] := Row[1]
		Same(Row[2] . " | root\by_device\" . GUID_A . "\device.json", Resolve(), "document " . A_Index)
	}
	Documents["root\by_device\" . GUID_A] := Map("host_signature", "HOST", "device_id", StrUpper(GUID_A))
	Same(StrUpper(GUID_A), Resolve()["device_id"], "a name in capitals is the same folder")
	Child.answers["read"] := Refuse
	Same("Cannot read device identity: it broke | root\by_device\" . GUID_A . "\device.json", Resolve())
}

Child_RunCases(Reset, Case_Host, Case_Guid, Case_Names, Case_NewDevice, Case_KnownDevice, Case_Refused)
