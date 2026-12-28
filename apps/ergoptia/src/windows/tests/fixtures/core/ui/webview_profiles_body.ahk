; tests/fixtures/core/ui/webview_profiles_body.ahk

; ==============================================================================
; MODULE: Private Browser Profiles
; DESCRIPTION:
; Names, watches, retires and sweeps the private profile of a browser, over
; stand-ins of the files and of Windows, with each call refused or raising in
; turn. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\references.ahk
#Include ..\stand_ins\stories.ahk

; The identity of a new profile is « {0123…} »; the process is number 44.
DllCall(Target, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	switch RegExReplace(Target, "^.*\\") {
		case "CoCreateGuid": return Story.Ask("guid", 0, Parts[2].Size)
		case "StringFromGUID2":
			if Story.Ask("encode", 1, Parts[4].Size . "," . Parts[6])
				return StrPut("{01234567-89ab-cdef-0123-456789abcdef}", Parts[4], "UTF-16")
			return 0
		case "GetCurrentProcessId": return 44
	}
	throw Error("unexpected " . Target)
}
class Disk {
	static Held := Map()
}
Forget(Path) => Disk.Held.Has(Short(Path)) ? Disk.Held.Delete(Short(Path)) : 0
Short(Path) => StrReplace(StrReplace(Path, A_Temp, "TEMP"), "01234567-89ab-cdef-0123-456789abcdef", "ID")
FileExist(Path) => Disk.Held.Get(Short(Path), "")
DirExist(Path) => FileExist(Path)
FileAppend(Text, Path, Encoding := "") {
	if Path == A_Args[1]
		return FileOpen(Path, "a", "UTF-8-RAW").Write(Text)
	Story.Ask("receipt", 1, Short(Path) . "," . Text . "," . Encoding), Disk.Held[Short(Path)] := "A"
}
FileRead(Path, Encoding) => Story.Ask("read", "ergopti-profile-retired-v1", Short(Path) . "," . Encoding)
FileDelete(Path) => (Story.Ask("unlink", 1, Short(Path)), Forget(Path))
DirDelete(Path, Whole) => (Story.Ask("remove", 1, Short(Path) . "," . Whole), Forget(Path))
SetTimer(Work, Delay) => (Story.Ask("later", 1, Delay), Timers.Push(Work))
TimingsGet(Section, Name) => Section == "adapters" && Name == "webview_profile_cleanup_ms" ? 700 : 0
Timers := []
#Include ..\..\..\..\core\ui\adapters\webview_profiles.ahk

class Environment {
	BrowserProcessExited(Fn) => (Story.Ask("subscribe", 1), this.Exited := Fn, {})
}
class Core {
	__New(Pid := 900) => (this.BrowserProcessId := Pid, this.Environment := Environment())
}
Owners() {
	Text := " owners"
	for Path, Owner in _WebView_ProfileOwners
		Text .= " " . Short(Path) . "[" . Owner["pid"] . "," . Owner["exited"] . Owner["retired"] . Owner["queued"] . Owner.Get("cleaning", 0) . "," . Owner["attempts"] . "," . IsObject(Owner["subscription"]) . Owner.Has("environment") . "]"
	return Text
}
Disked() {
	Text := " disk"
	for Path in Disk.Held
		Text .= " " . Path
	return Text
}
; Each step is a word; « tick » runs the callbacks that wait.
Profile(Names) {
	global Timers := [], _WebView_ProfileOwners := Map()
	Disk.Held := Map(), Text := "", Path := "", Browser := Core()
	for Name in StrSplit(Names, " ") {
		try switch Name {
			case "new": Path := WebView_NewProfilePath("ergopti_page_"), Disk.Held[Short(Path)] := "D", Answer := Short(Path)
			case "bad": Answer := WebView_NewProfilePath("page_")
			case "watch": WebView_WatchProfile(Path, Browser), Answer := "seen"
			case "nobody": WebView_WatchProfile(Path, Core(0)), Answer := "seen"
			case "exited": Browser.Environment.Exited.Call(0, {BrowserProcessId: 900}), Answer := "told"
			case "other": Browser.Environment.Exited.Call(0, {BrowserProcessId: 901}), Answer := "told"
			case "retire": Answer := WebView_RetireProfile(Path)
			case "confirm": Answer := WebView_ConfirmProfileExit(Path)
			case "abandon": Answer := WebView_AbandonProfile(Path)
			case "link": Disk.Held[Short(Path)] := "DL", Answer := "linked"
			case "tick":
				Waiting := Timers, Timers := [], Answer := Waiting.Length
				for Work in Waiting
					Work.Call()
		} catch as Err
			Answer := "raised " . Err.Message
		Text .= Name . "=" . Answer . " ", Story.Say("/")
	}
	return Text . "|" . Owners() . Disked()
}
Story.Each("profile", () => Profile("new watch retire exited tick"), , "^guid1$")
for Names in ["bad", "new new", "new watch watch", "new nobody", "new watch other retire", "new watch exited retire tick", "new watch exited retire retire", "new confirm tick", "new abandon abandon", "new watch abandon exited tick", "new watch exited abandon tick", "new retire watch", "new link confirm tick tick tick tick tick", "retire confirm"]
	Story.One("profile " . Names, Profile.Bind(Names))
Story.One("profile with a stale receipt", () => Profile("new confirm tick tick"), Map("read1", "other")), Story.One("profile without an identity", () => Profile("new"), Map("guid1", 5))

; The receipts left by an earlier run; only a complete name is one of ours.
Swept(Names*) {
	global _WebView_ProfileOwners := Map(A_Temp . "\ergopti_sweep_7_01234567-89ab-cdef-0123-456789abcdee", {})
	Disk.Held := Map()
	try {
		for Name in Names
			FileOpen(A_Temp . "\ergopti_sweep_" . Name . ".retired", "w").Close()
		WebView_SweepStaleProfiles("ergopti_sweep_")
		return "swept"
	} finally
		for Name in Names
			DeleteReally(A_Temp . "\ergopti_sweep_" . Name . ".retired")
}
; The built-in deletion is replaced above.
DeleteReally(Path) => ComObject("Scripting.FileSystemObject").DeleteFile(Path)
Story.One("swept", () => Swept("9_01234567-89ab-cdef-0123-456789abcdef", "0_01234567-89ab-cdef-0123-456789abcdef", "4294967296_01234567-89ab-cdef-0123-456789abcdef", "7_01234567-89ab-cdef-0123-456789abcdee", "9_x"))
Story.One("swept in vain", () => Swept("9_01234567-89ab-cdef-0123-456789abcdef"), Map("read1", "other")), Story.One("swept with another prefix", () => WebView_SweepStaleProfiles("x"))
