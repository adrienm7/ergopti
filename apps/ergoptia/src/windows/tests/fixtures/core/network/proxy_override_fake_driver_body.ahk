; tests/fixtures/core/network/proxy_override_fake_driver_body.ahk

; ==============================================================================
; MODULE: Proxy Override Over A Fake Driver
; DESCRIPTION:
; The proxy override setting and its menu row over a stand-in of the settings
; store, the dialogs, the timers and Windows' account sealing. Every step of the
; store can refuse, and what it is asked is recorded. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\stand_ins\references.ahk

class PoStore {
	static Trace := "", Logs := "", Declared := "", Exact := "", Snapshot := 0, Value := "", Answer := 0
	static Lease := 0, Owned := true, Sealing := true, OnValue := 0, OnLease := 0, Kept := 0, Written := true
	static Note(Text) => this.Trace .= " " . Text
	static Log(Level, Source, Text, Args*) => this.Logs .= " " . Level . " [" . Source . "] " . Format(Text, Args*)
	static Reset() {
		global _ProxyOverrideInitialized := false, _ProxyOverrideStored := "", _ProxyOverridePublished := "", _ProxyOverrideSealed := false
		global _ProxyOverrideBootSealSource := 0, ConfigurationFile := "C:\config.toml"
		global Features := Map("network", Map("proxy_override", "before"))
		this.Trace := "", this.Logs := "", this.Exact := "source", this.Snapshot := 0, this.Value := "", this.Answer := 0
		this.Lease := { Id: 1 }, this.Owned := true, this.Sealing := true, this.OnValue := 0, this.OnLease := 0, this.Written := true
	}
	; The account sealing keeps the bytes as they are.
	static Seal(Room, Result) {
		if !this.Sealing
			return 0
		Size := NumGet(Room, 0, "UInt"), this.Kept := Buffer(Size), PoCopy(this.Kept.Ptr, NumGet(Room, 8, "Ptr"), Size)
		NumPut("UInt", Size, Result), NumPut("Ptr", this.Kept.Ptr, Result, 8)
		return 1
	}
}
PoCopy(To, From, Size) {
	loop Size
		NumPut("UChar", NumGet(From, A_Index - 1, "UChar"), To, A_Index - 1)
}
; Stands for the built-in function in the whole script, the adapters included.
DllCall(Target, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	switch RegExReplace(Target, "^.*\\") {
		case "GetCurrentProcessId": return ProcessExist()
		case "CryptProtectData", "CryptUnprotectData": return PoStore.Seal(Parts[2], Parts[14])
		case "RtlMoveMemory": PoCopy(Parts[2], Parts[4], Parts[6])
	}
	return 0
}
CryptoBase64Encode(Room) {
	Text := ""
	loop Room.Size
		Text .= Format("{:02x}", NumGet(Room, A_Index - 1, "UChar"))
	return Text
}
CryptoBase64Decode(Text) {
	Room := Buffer(StrLen(Text) // 2)
	loop Room.Size
		NumPut("UChar", Integer("0x" . SubStr(Text, 2 * A_Index - 1, 2)), Room, A_Index - 1)
	return Room
}
; ---- The worker entry ----
ShellRunner_WinPsModulePath() => "modules"
ShellRunner_BuildEnvironment(Values) => Values
ShellRunner_SpawnTreeOwnedPrivate(Environment, Executable, Args, Rest*) {
	Text := ""
	for Name, Value in Environment
		Text .= Name . "=" . Value . " "
	for Item in Rest
		Text .= "<" . (Item ?? "none") . ">"
	PoStore.Note("spawns " . Executable . " " . Args.Length . " " . Text)
	return "task"
}
FileRead(Path, Options) {
	PoStore.Note("read " . Path . " " . Options)
	return PoStore.Declared
}
SetTimer(Work, Period) => PoStore.Note("timer " . Work.Name . " " . Period)
EnvSet(Name, Value?) => PoStore.Note("environment " . Name . (IsSet(Value) ? "=" . Value : " removed"))
LoggerInfo(Args*) => PoStore.Log("info", Args*)
LoggerWarn(Args*) => PoStore.Log("warning", Args*)
LoggerError(Args*) => PoStore.Log("error", Args*)
t(Key) => Key
Ui_MsgBox(Text, Title, Options) => PoStore.Note("dialog <" . Text . "> <" . Title . "> <" . Options . ">")
Ui_InputBox(Text, Title, Options, Initial) {
	PoStore.Note("asks <" . Text . "> <" . Title . "> <" . Options . "> <" . Initial . ">")
	return PoStore.Answer
}

; ---- The settings store ----
ConfigTomlBootSnapshot(Cache) => PoStore.Snapshot
ConfigTomlBootSnapshotValue(Snapshot, Section, Key, &Stored) {
	PoStore.Note("snapshot " . Section . "." . Key)
	if IsObject(PoStore.OnValue)
		PoStore.OnValue.Call()
	Stored := PoStore.Value
}
IniCacheGet(Cache, Section, Key) {
	PoStore.Note("cache " . Section . "." . Key)
	return PoStore.Value
}
FSConfigReadUtf8Exact(Path) {
	PoStore.Note("exact " . Path)
	if PoStore.Exact == "throws"
		throw Error("locked")
	return PoStore.Exact
}
PO_Args(Args*) {
	Text := ""
	for Item in Args
		Text .= (A_Index == 1 ? "" : "|") . (IsObject(Item) ? Type(Item) : Item)
	return Text
}
ConfigReportPersistenceFailure(Args*) {
	PoStore.Note("reports " . PO_Args(Args*))
	return false
}
_ConfigReportPathPersistenceFailure(Args*) {
	PoStore.Note("reports " . PO_Args(Args*))
	return false
}
PO_Row(Updates) => Updates.Length . " " . Updates[1].Section . "." . Updates[1].Key . "=" . Updates[1].Value
ConfigCommitUpdates(Path, Updates, Args*) {
	PoStore.Note("commits " . Path . " " . PO_Row(Updates) . " " . PO_Args(Args*))
	return PoStore.Written && Args[4].Call()
}
_ConfigWriteLeaseTryAcquire(Path, Kind) {
	PoStore.Note("lease " . Path . " " . Kind)
	if IsObject(PoStore.OnLease)
		PoStore.OnLease.Call("lease")
	return PoStore.Lease
}
_ConfigWriteLeaseRelease(Lease) => PoStore.Note("release " . Lease.Id)
_ConfigWriteLeaseOwns(Lease, Path) => PoStore.Owned && Lease == PoStore.Lease && Path == "C:\config.toml"
ConfigCommitBuilt(Path, Context, BuildFn, WriterFn, NotifyFn, Lease) {
	PoStore.Note("builds " . Path . " " . Context . " " . NotifyFn . " " . Lease.Id)
	Built := BuildFn.Call()
	if !IsObject(Built) {
		PoStore.Note("nothing built <" . Built . ">")
		return false
	}
	if IsObject(PoStore.OnLease)
		PoStore.OnLease.Call("write")
	if WriterFn.Call(Path, Built.updates) != true {
		PoStore.Note("not written")
		return false
	}
	if IsObject(PoStore.OnLease)
		PoStore.OnLease.Call("publish")
	return Built.publish.Call()
}
TOML_ConfigBatchWrite(Path, Updates, Removed, AdmitFn, Content, Present) {
	PoStore.Note("writes " . Path . " " . PO_Row(Updates) . " " . Removed.Length . " admitted " . AdmitFn.Call() . " over " . Content . " " . Present)
	return PoStore.Written
}

#Include ..\..\..\..\core\text\engine\json.ahk
#Include ..\..\..\..\core\network\adapters\proxy_override.ahk
#Include ..\..\..\..\core\network\proxy_override.ahk

global _SharedDir := "shared"
PO_State() {
	Source := _ProxyOverrideBootSealSource
	return "stored=" . _ProxyOverrideStored . " published=" . _ProxyOverridePublished . " sealed=" . _ProxyOverrideSealed . " source="
		. (IsObject(Source) ? Source.Path . "," . StrReplace(Source.Content, Chr(0xFEFF), "BOM ") . "," . Source.Present . "," . Source.Stored : Source)
		. " config=" . Features["network"]["proxy_override"]
}
PO_With(Label, Work) {
	try Answer := "<" . Work.Call() . ">"
	catch as Err
		Answer := Type(Err) . ": " . Err.Message
	FileAppend(Label . ": " . Answer . " " . PO_State() . " trace=" . LTrim(PoStore.Trace) . " log=" . LTrim(PoStore.Logs) . "`n", A_Args[1], "UTF-8-RAW")
	PoStore.Reset()
}





; ==================================
; ==================================
; ======= 1/ The declaration =======
; ==================================
; ==================================

PO_Declare(Fields*) {
	global _ProxyOverrideDeclaration := 0
	Values := Map("schema_version", "1", "storage_key", '"network.proxy_override"', "default", '""', "direct", '"direct"')
	loop Fields.Length // 2
		Values[Fields[2 * A_Index - 1]] := Fields[2 * A_Index]
	Text := ""
	for Name, Value in Values
		if Value != ""
			Text .= (Text == "" ? "" : ",") . '"' . Name . '":' . Value
	PoStore.Declared := "{" . Text . "}"
}
PO_Declared() {
	Text := ""
	for Name, Value in ProxyOverride_Declaration()
		Text .= Name . "=" . Value . " "
	return Text . (ProxyOverride_Declaration() == ProxyOverride_Declaration())
}
Features := Map("network", Map("proxy_override", "before"))
PO_Declare()
PO_With("first moments", () => _ProxyOverrideInitialized . ProxyOverride_Current()["mode"])
PO_With("declaration", PO_Declared)
for Fields in [["schema_version", ""], ["schema_version", "2"], ["default", ""], ["default", '"x"'], ["default", "0"], ["storage_key", ""], ["storage_key", '"network"'],
		["storage_key", '"network.a.b"'], ["storage_key", '"1.b"'], ["storage_key", "5"], ["direct", ""], ["direct", '""'], ["direct", '"Direct"'], ["direct", "5"]] {
	PO_Declare(Fields*)
	PO_With("declaration with " . Fields[1] . " <" . Fields[2] . ">", ProxyOverride_Declaration)
}
PO_Declare(), PoStore.Declared := "[]"
PO_With("declaration of a list", ProxyOverride_Declaration)
PO_Declare(), ProxyOverride_Declaration(), PoStore.Reset()





; =======================
; =======================
; ======= 2/ Boot =======
; =======================
; =======================

PO_Relay := "http://user:key@h:80", PO_Envelope := ProxyOverride_Seal(PO_Relay)
PO_Boot(Value, Snapshot := 0, Exact := "source") {
	PoStore.Value := Value, PoStore.Snapshot := Snapshot, PoStore.Exact := Exact
	return ProxyOverride_Init(0)
}
PO_Snapshot(Present := true) => { Present: Present, Source: Present ? "source" : "" }
PO_With("sealed form", () => PO_Envelope)
PO_With("boot from the cache", () => PO_Boot("direct"))
PO_With("boot without a value", () => PO_Boot("_"))
PO_With("boot refused", () => PO_Boot("h:80"))
PO_With("boot twice", () => (PO_Boot("direct"), PO_Boot("direct")))
PO_With("boot from the snapshot", () => PO_Boot(PO_Relay, PO_Snapshot()))
PO_With("boot from a snapshot with a mark", () => PO_Boot(PO_Relay, PO_Snapshot(), Chr(0xFEFF) . "source"))
PO_With("boot from another text", () => PO_Boot(PO_Relay, PO_Snapshot(), "Source"))
PO_With("boot from a locked file", () => PO_Boot(PO_Relay, PO_Snapshot(), "throws"))
PO_With("boot without a file", () => PO_Boot("_", PO_Snapshot(false)))
PO_With("boot from an envelope", () => PO_Boot(PO_Envelope, PO_Snapshot()))
PO_With("boot from a padded value", () => PO_Boot(" DIRECT ", PO_Snapshot()))
PO_MoveConfiguration() {
	global ConfigurationFile := "C:\CONFIG.toml"
}
PO_With("boot from a moved file", () => (PoStore.OnValue := PO_MoveConfiguration, PO_Boot("direct", PO_Snapshot())))





; ==========================
; ==========================
; ======= 3/ The row =======
; ==========================
; ==========================

PO_Typed(Value, Result := "OK", Written := true) {
	ProxyOverride_Publish("direct"), PoStore.Answer := { Result: Result, Value: Value }, PoStore.Written := Written
	return ProxyOverride_Command()
}
PO_Withdraw(Shape) {
	global Features := Shape
}
PO_With("row", () => PO_Typed(" http://h:80 "))
PO_With("row with credentials", () => PO_Typed(PO_Relay))
PO_With("row emptied", () => PO_Typed(""))
PO_With("row cancelled", () => PO_Typed("", "Cancel"))
PO_With("prompt cancelled", () => (PoStore.Answer := { Result: "Cancel", Value: "h" }, _ProxyOverride_Prompt("Title", "Text", "Initial")))
PO_With("row refused", () => PO_Typed("h:80"))
PO_With("row not written", () => PO_Typed("direct", , false))
PO_With("row not sealed", () => (PoStore.Sealing := false, PO_Typed(PO_Relay)))
PO_With("credentials that cannot be sealed", () => (PoStore.Sealing := false, ProxyOverride_Seal(PO_Relay)))
PO_With("store of a value nobody can use", () => _ProxyOverride_Store("h:80"))
for Shape in [0, Map(), Map("network", 0), Map("network", Map()), Map("network", Map("proxy_override", 5))] {
	PO_Withdraw(Shape)
	Ready := _ProxyOverride_FeatureTargetReady("network", "proxy_override"), Answer := _ProxyOverride_Store("direct"), Trace := PoStore.Trace
	PoStore.Reset(), PoStore.Trace := Trace
	PO_With("store without a feature " . A_Index, () => Ready . Answer)
}
PO_WithdrawnPublication() {
	Publication := _ProxyOverride_PreparePublication("direct")
	PO_Withdraw(Map())
	try _ProxyOverride_PublishStored(Publication, "network", "proxy_override")
	finally PO_Withdraw(Map("network", Map("proxy_override", "before")))
}
PO_With("publication without its feature", PO_WithdrawnPublication)
PO_With("worker", () => (ProxyOverride_Publish("direct"), ProxyOverride_SpawnWorker("shell", ["a", "b"])))
PO_With("envelope of another account", () => (PoStore.Sealing := false, ProxyOverride_Unseal(PO_Envelope)))
PO_With("refusal said", ProxyOverride_SayStoredRefused)





; ==============================
; ==============================
; ======= 4/ The sealing =======
; ==============================
; ==============================

PO_Seal(Value := unset, Prepare := 0) {
	PO_Boot(Value ?? PO_Relay, PO_Snapshot())
	PoStore.Trace := "", PoStore.Logs := ""
	if IsObject(Prepare)
		Prepare.Call()
	return ProxyOverride_SealStoredAtStart()
}
; Loses the source at one step of the commit.
PO_LoseAt(Step) {
	PoStore.OnLease := (Reached) => Reached == Step ? (PoStore.Owned := false) : 0
}
PO_Replace(Name, Value) {
	global _ProxyOverrideBootSealSource, _ProxyOverrideStored, _ProxyOverrideSealed, ConfigurationFile
	%Name% := Value
}
PO_With("sealing planned", () => ProxyOverride_ScheduleSealAtStart())
PO_With("sealing", () => PO_Seal())
PO_With("sealing twice", () => PO_Seal() . ProxyOverride_SealStoredAtStart())
PO_With("sealing direct", () => PO_Seal("direct"))
PO_With("sealing without credentials", () => PO_Seal("http://h:80"))
PO_With("sealing a refused value", () => PO_Seal("h:80"))
PO_With("sealing an envelope", () => PO_Seal(PO_Envelope))
PO_With("sealing without a source", () => PO_Seal(, () => PO_Replace("_ProxyOverrideBootSealSource", 0)))
PO_With("sealing another choice", () => PO_Seal(, () => PO_Replace("_ProxyOverrideStored", "HTTP://user:key@h:80")))
PO_With("sealing in another file", () => PO_Seal(, () => PO_Replace("ConfigurationFile", "C:\CONFIG.toml")))
PO_With("sealing without a lease", () => PO_Seal(, () => PoStore.Lease := 0))
PO_With("sealing lost at once", () => PO_Seal(, () => PoStore.Owned := false))
PO_With("sealing lost before the write", () => PO_Seal(, () => PO_LoseAt("write")))
PO_With("sealing lost before the publication", () => PO_Seal(, () => PO_LoseAt("publish")))
PO_With("sealing without its feature", () => PO_Seal(, () => PoStore.OnLease := (Step) => PO_Withdraw(Map("network", Map("proxy_override", 5)))))
PO_With("sealing not written", () => PO_Seal(, () => PoStore.Written := false))
PO_With("sealing without Windows", () => PO_Seal(, () => PoStore.Sealing := false))
ExitApp(0)
