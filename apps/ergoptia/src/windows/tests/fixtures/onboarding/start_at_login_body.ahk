; tests/fixtures/onboarding/start_at_login_body.ahk

; The start at login toggle runs whole in this private child, over a private
; startup folder. File ports act as the driver's; the registry, the Settings
; page, the tray menu, the notices and the log only say what they were asked.

#Include %A_LineFile%\..\..\..\..\core\text\engine\json.ahk

global UPDATER_GH_OWNER := "someone", UPDATER_GH_REPO := "product"
global _DriverStartupSmokeDir := A_ScriptDir . "\profile"
; source: whether the driver runs from its script. onList: what another program
; does to the folder just before a numbered listing. held: a deletion Windows
; accepts and finishes only later.
global _SLW := { source: 1, listed: 0, onList: Map(), held: false }

Updater_IsLocalSource() => _SLW.source
FSResolveDirectoryPath(Path) {
	if !DirExist(Path)
		throw Error("Startup working directory does not exist")
	loop files Path, "D"
		return A_LoopFileFullPath
}
FSListDirectoryStrict(Path) {
	_SLW.listed += 1
	if _SLW.onList.Has(_SLW.listed)
		_SLW.onList[_SLW.listed].Call()
	Entries := []
	loop files Path . "\*"
		Entries.Push(A_LoopFileFullPath)
	return Entries
}
FSReadBounded(Path, Limit) => FileExist(Path) ? FileRead(Path, "UTF-8") : false
FSEnsureDirectoryStrict(Path) => DirCreate(Path)
FSDelete(Path) {
	if !_SLW.held
		FileDelete(Path)
	return true
}

RegRead(Key, Name, Default) {
	_SLW_Say("read " . Key . " | " . Name)
	return Name == "Known.lnk" ? "030000000000000000000000" : Default
}
Run(Target) => _SLW_Say("opened " . Target)
RebuildTrayMenu() => _SLW_Say("menu rebuilt")
Ui_MsgBox(Text, Title, Options) => _SLW_Say("told <" . Text . "> <" . Title . "> " . Options)
NotifyStartAtLogin(Enabled, SendFn) => _SLW_Say("notified " . Enabled)
t(Key) => Key
LoggerInfo(Tag, Text, Values*) => _SLW_Say("info " . Tag . ": " . Format(Text, Values*))
LoggerError(Tag, Text, Values*) => _SLW_Say("error " . Tag . ": " . Format(Text, Values*))

_SLW_Say(Text) => FileAppend(Text . "`n", "*", "UTF-8")
_SLW_Folder() => _DriverStartupSmokeDir . "\startup_private"
_SLW_Link() => _SLW_Folder() . "\" . StartupLinkName()
_SLW_Toggle(Label) {
	Changed := ToggleStartAtLogin()
	Count := 0
	loop files _SLW_Folder() . "\*"
		Count += 1
	_SLW_Say(Label . ": changed=" . Changed . " shortcuts=" . Count . " enabled=" . StartAtLoginEnabled())
}
; The shortcut this very script would create.
_SLW_Own() => FileCreateShortcut(A_AhkPath, _SLW_Link(), A_ScriptDir, '"' . A_ScriptFullPath . '"')

_SLW_Cycle() {
	_SLW_Toggle("first")
	_SLW_Toggle("second")
}

; Another program undoes, or redoes, each change the toggle makes.
_SLW_Undone() {
	_SLW.onList[3] := () => FileDelete(_SLW_Link())
	_SLW_Toggle("removed at once")
	_SLW.listed := 0, _SLW.onList := Map(5, () => FileDelete(_SLW_Link()))
	_SLW_Toggle("removed after")
	_SLW_Own()
	_SLW.listed := 0, _SLW.onList := Map(3, _SLW_Own)
	_SLW_Toggle("restored")
	_SLW.onList := Map(), _SLW.held := true
	_SLW_Toggle("still there")
}

_SLW_Silent() => _SLW_Toggle("nothing created")

; An installed build beside the shortcut of a source checkout.
_SLW_Conflict() {
	_SLW.source := 0
	Driver := A_ScriptDir . "\checkout\windows"
	for Part in ["\windows\core\lifecycle\engine", "\_shared\updater\data", "\..\profile\startup_private"]
		DirCreate(A_ScriptDir . "\checkout" . Part)
	FileAppend("#Requires Autohotkey v2.0+`n#Include core/lifecycle/engine/bundle.ahk`n#Include updater/updater.ahk`n",
		Driver . "\" . Identifiers.App.AHK)
	FileAppend('global BUNDLE_VERSION := "__BUNDLE_VERSION__"`n', Driver . "\core\lifecycle\engine\bundle.ahk")
	FileAppend('{"github":{"owner":"someone","repo":"product"}}', A_ScriptDir . "\checkout\_shared\updater\data\defaults.json")
	_SLW_Say("available=" . StartAtLoginCommandAvailable())
	FileCreateShortcut(Driver . "\" . Identifiers.App.AHK, _SLW_Folder() . "\Mine.lnk", Driver)
	_SLW_Say("available=" . StartAtLoginCommandAvailable())
	_SLW_Toggle("conflict")
}

_SLW_Approval() {
	_SLW_Say("known=" . _StartupReadApproval("Known.lnk"))
	_SLW_Say("unknown=" . _StartupReadApproval("New.lnk") . ".")
}

; A timer's error ends the child with its reason instead of a waiting dialog.
OnError((Failure, *) => (_SLW_Say("failed " . Failure.Message), ExitApp(1)))
_SLW_Main() {
	try %"_SLW_" . A_Args[1]%()
	catch Any as Failure
		_SLW_Say("threw=" . Failure.Message . " " . Failure.What . " " . Failure.Line)
	ExitApp(0)
}

_SLW_Main()
