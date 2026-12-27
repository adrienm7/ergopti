; tests/fixtures/platform_child_touchpad_registry.ahk

; ==============================================================================
; MODULE: Touchpad Registry Owner Fixture
; DESCRIPTION:
; Loads gestures/adapters/touchpad_registry.ahk over recorders for the registry
; writers, the files, the device restart, the notifier and the logger, so the
; owner's own default ports are driven and nothing on the machine can be
; written: no registry value, no file, no device.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk
#Include %A_LineFile%\..\..\..\_generated\touchpad_registry.ahk
#Include %A_LineFile%\..\..\..\gestures\adapters\touchpad_registry.ahk

global _ConfigDir := "C:\cfg\"
global _AhkSubDir := "win\"
global Files := Map()
; What the doubles answer; a scenario sets them.
global Story := Map("create", 1, "refused_values", Map(), "delete_file", true, "restart", true,
	"broken_read", false, "broken_write", false, "rival", "")
global Writes := 0
global Deletes := 0

Log(Level, Text, Args) {
	Out(Level . " " . (Args.Length ? Format(Text, Args*) : Text))
}
LoggerStart(Tag, Text, Args*) => Log("start " . Tag, Text, Args)
LoggerSuccess(Tag, Text, Args*) => Log("success", Text, Args)
LoggerInfo(Tag, Text, Args*) => Log("info", Text, Args)
LoggerError(Tag, Text, Args*) => Log("error", Text, Args)
LoggerDebug(Tag, Text, Args*) => Log("debug", Text, Args)

class SystemControl {
	CurrentUserKeyExists(SubKey) {
		Out("probe " . SubKey)
		return false
	}
}

FSStrictExists(Path) {
	global Files
	return Files.Has(Path)
}
FSReadStrict(Path) {
	global Files, Story
	if Story["broken_read"]
		throw Error("read refused")
	return Files[Path]
}
FSEnsureDirectoryStrict(Directory) => Out("directory " . Directory)
FSWriteCreateDurable(Path, Text) {
	global Files, Story
	Out("create " . Path)
	if (Story["rival"] != "")
		Files[Path] := Story["rival"]
	if (Story["create"] = 1)
		Files[Path] := Text
	return Story["create"]
}
FSWriteDurable(Path, Text) {
	global Files, Story
	if Story["broken_write"]
		return false
	Files[Path] := Text
	return true
}
FSDelete(Path) {
	global Files, Story
	Out("delete file " . Path)
	if !Story["delete_file"]
		return false
	Files.Delete(Path)
	return true
}

Reg_WriteDword(Key, Name, Value) {
	global Story, Writes
	Writes += 1
	if (Name = "ThreeFingerSlideEnabled" || Name = "ThreeFingerUp")
		Out("write " . Key . " " . Name . "=" . Value)
	return !Story["refused_values"].Has(Name)
}
Reg_DeleteValue(Key, Name) {
	global Story, Deletes
	Deletes += 1
	return !Story["refused_values"].Has(Name)
}
GestureRestartTouchpadDevice(OnDone := 0) {
	global Story
	Out("restart " . (HasMethod(OnDone, "Call") ? "with completion" : OnDone))
	return Story["restart"]
}
NotifierSend(Message, Opts) => Out("notify " . Message . " " . Opts["level"])
t(Key) => "text of " . Key
TimerArmOneShotMs(Callback, DelayMs) {
	Out("once " . DelayMs)
	Callback.Call()
}

; Writes made and values deleted since the last call.
Count() {
	global Writes, Deletes
	Out("writes " . Writes . " deletes " . Deletes)
	Writes := 0, Deletes := 0
}

Header() => TouchpadRegistryBackupHeader() . "`nkey " . TouchpadRegistryData()["key"] . "`n"

; A backup in which the first value was 5 and every other one absent.
Backup() {
	Text := Header()
	for Index, Entry in TouchpadRegistryData()["values"]
		Text .= Entry["name"] . (Index = 1 ? " dword 5`n" : " absent`n")
	return Text
}

Backups() {
	global Files, Story
	Path := TouchpadRegistryBackupPath()
	Out("path " . Path)
	Out("ensure " . TouchpadRegistryEnsureBackup())
	Out("absent " . (Files[Path] == Header() . _AllAbsent()))
	Out("ensure " . TouchpadRegistryEnsureBackup())
	; A rival creates the file between the probe and the create.
	Files := Map(), Story["create"] := 0, Story["rival"] := Backup()
	Out("ensure " . TouchpadRegistryEnsureBackup())
	Files := Map(), Story["rival"] := "garbage"
	Out("ensure " . TouchpadRegistryEnsureBackup())
	Files := Map(), Story["rival"] := ""
	Out("ensure " . TouchpadRegistryEnsureBackup(, , , "D:\kept\backup.txt"))
	Story["create"] := 1
	Out("ensure " . TouchpadRegistryEnsureBackup((*) => _Raise("key refused")))
}
_AllAbsent() {
	Text := ""
	for Entry in TouchpadRegistryData()["values"]
		Text .= Entry["name"] . " absent`n"
	return Text
}
_Raise(Message) {
	throw Error(Message)
}

Apply() {
	global Story, Files
	Out("apply " . TouchpadRegistryApply())
	Count()
	Story["refused_values"] := Map("ThreeFingerUp", 1, "FourFingerUp", 1)
	Out("apply " . TouchpadRegistryApply())
	Count()
	Files := Map(TouchpadRegistryBackupPath(), "garbage")
	Out("apply " . TouchpadRegistryApply())
	Count()
}

Restore() {
	global Story, Files
	Path := TouchpadRegistryBackupPath()
	Done := (Ok) => 0
	Out("restore " . TouchpadRegistryRestore(Done))
	Count()
	Files[Path] := Backup()
	Out("restore " . TouchpadRegistryRestore(0, "no seams"))
	Count()
	Out("kept " . Files.Has(Path))
	Files[Path] := Backup()
	Story["refused_values"] := Map("ThreeFingerSlideEnabled", 1, "ThreeFingerUp", 1)
	Out("restore " . TouchpadRegistryRestore(0, Map("backup_path", "")))
	Count()
	Out("kept " . Files.Has(Path))
	Files := Map()
	Out("restore " . TouchpadRegistryRestore())
	Count()
	Story["refused_values"] := Map(), Story["delete_file"] := false
	Files[Path] := Backup()
	Out("restore " . TouchpadRegistryRestore())
	Count()
	Story["delete_file"] := true, Story["restart"] := false
	Out("restore " . TouchpadRegistryRestore())
	Count()
	Story["broken_read"] := true
	Files[Path] := Backup()
	Out("restore " . TouchpadRegistryRestore())
	Count()
}

Clears() {
	Out("result " . TouchpadRegistryClearToSystem(() => "restored"))
	Out("result " . TouchpadRegistryClearToSystem(() => "factory_defaults"))
	Out("result " . TouchpadRegistryClearToSystem(() => "failed"))
	try TouchpadRegistryClearToSystem("restore")
	catch Error as Err
		Out(Type(Err) . " " . Err.Message)
	try TouchpadRegistryClearToSystem(() => "other")
	catch Error as Err
		Out(Type(Err) . " " . Err.Message)
	for Options in ["options", Map()] {
		try TouchpadRegistryClearFromScope(Options)
		catch Error as Err
			Out(Type(Err) . " names the port " . (InStr(Err.Message, "requires its touchpad_restore port") > 0))
	}
	Out("scope " . TouchpadRegistryClearFromScope(Map("touchpad_restore", () => "restored")))
	Out("scope " . TouchpadRegistryClearFromScope(Map("touchpad_restore", () => "factory_defaults",
		"touchpad_notify", (Message, Opts) => Out("own notice " . Message))))
}

; The values of the private key file, the header lines apart.
Private(Path) {
	global Files
	Lines := StrSplit(RTrim(Files[Path], "`n"), "`n")
	Out(Lines[1])
	Out(Lines[2])
	Out("values " . (Lines.Length - 2))
	for Line in Lines {
		if InStr(Line, "ThreeFingerSlideEnabled ") || InStr(Line, "Extra")
			Out(Line)
	}
}

Isolated() {
	global _DriverStartupSmokeDir, Files
	Out("path <" . TouchpadRegistryPrivatePath() . ">")
	Out("skips " . TouchpadRegistrySkipsDeviceRestart())
	_DriverStartupSmokeDir := ""
	Out("path <" . TouchpadRegistryPrivatePath() . ">")
	_DriverStartupSmokeDir := "C:\smoke"
	Path := TouchpadRegistryPrivatePath()
	Out("path <" . Path . ">")
	Out("skips " . TouchpadRegistrySkipsDeviceRestart())
	Out("skips " . TouchpadRegistrySkipsDeviceRestart((Ok) => Out("done " . Ok)))
	Ports := _TouchpadRegistryIsolate(Map("write", Reg_WriteDword, "delete_value", Reg_DeleteValue,
		"snapshot", TouchpadRegistrySnapshot, "restart", GestureRestartTouchpadDevice))
	Out("ports " . Ports.Count)
	try _TouchpadRegistryIsolate(Map("format_disk", 1))
	catch Error as Err
		Out(Type(Err) . " " . Err.Message)
	Key := TouchpadRegistryData()["key"]
	Out("read " . Ports["snapshot"].Call(Key, ["ThreeFingerSlideEnabled"]).Count)
	Out("delete " . Ports["delete_value"].Call(Key, "ThreeFingerUp"))
	Out("write " . Ports["write"].Call(Key, "ThreeFingerSlideEnabled", "3"))
	Out("write " . Ports["write"].Call(Key, "Extra", 4294967295))
	Private(Path)
	Snapshot := Ports["snapshot"].Call(Key, ["threefingerslideenabled", "Missing"])
	Out("read " . Snapshot.Count . " " . Snapshot["threefingerslideenabled"]["type"]
		. " " . Snapshot["threefingerslideenabled"]["value"])
	Out("delete " . Ports["delete_value"].Call(Key, "EXTRA"))
	Out("delete " . Ports["delete_value"].Call(Key, "Extra"))
	Private(Path)
	; Another key, an unreadable file and a refused write.
	Out("write " . Ports["write"].Call("HKEY_CURRENT_USER\Other", "Extra", 1))
	Out("delete " . Ports["delete_value"].Call("HKEY_CURRENT_USER\Other", "Extra"))
	try Ports["snapshot"].Call("HKEY_CURRENT_USER\Other", ["Extra"])
	catch Error as Err
		Out(Type(Err) . " " . Err.Message)
	Story["broken_write"] := true
	Out("write " . Ports["write"].Call(Key, "Extra", 1))
	Out("delete " . Ports["delete_value"].Call(Key, "ThreeFingerSlideEnabled"))
	Story["broken_write"] := false
	Good := TouchpadRegistryPrivateHeader() . "`nkey " . Key . "`n"
	for Text in ["", TouchpadRegistryPrivateHeader(), "other header`nkey " . Key,
		TouchpadRegistryPrivateHeader() . "`nkey other", Good . "A dword", Good . "A dword 1 2",
		Good . "A word 1", Good . "A dword x", Good . "A dword 12345678901", Good . "A dword 4294967296"] {
		Files[Path] := Text
		try Ports["snapshot"].Call(Key, ["A"])
		catch Error as Err
			Out(Type(Err) . " " . Err.Message)
	}
	; Windows line ends and several values are read.
	Files[Path] := StrReplace(Good . "A dword 4294967295`nB dword 0`n", "`n", "`r`n")
	Read := Ports["snapshot"].Call(Key, ["A", "B"])
	Out("read " . Read["A"]["value"] . " " . Read["B"]["value"])
	; Every write of an isolated clear goes to the private key, and says so.
	Files := Map()
	Out("---")
	Out("apply " . TouchpadRegistryApply())
	Out("restore " . TouchpadRegistryRestore())
	Count()
}

ChildMain(Map("backups", Backups, "apply", Apply, "restore", Restore, "clears", Clears, "isolated", Isolated))
