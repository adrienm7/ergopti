; tests/fixtures/core/ui/adapter_edges_body.ahk

; ==============================================================================
; MODULE: Small Adapters At Their Edges
; DESCRIPTION:
; Asks the small adapters of the windows what they answer before anything was
; done, when Windows says yes and writes nothing, and when somebody comes back in
; the middle of their work. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

; Windows writes nothing at all in what it is given.
DllCall(Name, Parts*) {
	Name := RegExReplace(Name, ".*\\")
	return Story.Ask(Name, Name == "CoCreateGuid" ? 0 : 1)
}
SetTimer(Work, Period := "", Priority := 0) => (Timers.Push(Work), Story.Ask("timer", 1, Period))
CaretGetPos(&X, &Y) => Story.Ask("caret", 1, A_CoordModeCaret)
TooltipShow(Items, Seconds) => Story.Ask("tooltip", 1, Items.Length . "," . Seconds)
TooltipHide() => Story.Ask("no tooltip", 1)
; Two screens, the second the main one; the windows of the machine by their title.
class Desk {
	static Windows := Map()
}
WinExist(Title) => Story.Ask("find", Desk.Windows.Has(Title), Title)
WinGetPos(&X?, &Y?, &W?, &H?, Title := "") => (Place := Desk.Windows.Get(Title, [0, 0, 300, 60]), X := Place[1], Y := Place[2], W := Place[3], H := Place[4])
MonitorGetCount() => 2
MonitorGetPrimary() => 2
MonitorGet(Index, &L, &T, &R, &B) => (L := 1000 * (Index - 1), T := 0, R := 1000 * Index, B := 600)
MonitorGetWorkArea(Index, &L, &T, &R, &B) => (Story.Say("room " . Index), MonitorGet(Index, &L, &T, &R, &B))
WinSetRegion(Shape, Window) => Story.Say("region " . Shape)
A11ySystem_ScreenReaderOn() => false
global UI_BG_HEX := "BG", UI_TEXT_HEX := "TEXT", UI_FONT_NAME := "Font", UI_FONT_SIZE_MAIN := 10, UI_PAD_X := 6, UI_PAD_Y := 4, UI_CORNER_RADIUS := 200, UI_SCREEN_MARGIN := 100, TOOLTIP_POSITION_WARM_PERIOD_MS := 9
class Pane {
	__New(Options, Title) => (this.DefineProp("Hwnd", {value: 5}), Story.Say("new " . Options))
	SetFont(Rest*) => 0
	Add(Rest*) => 0
	AddText(Rest*) => 0
	AddButton(Rest*) => {OnEvent: (*) => 0}
	OnEvent(Rest*) => 0
	Show(Options := "") => Story.Say("show<" . Options . ">")
	Destroy() => 0
}
Gui.DefineProp("Call", {call: (Self, Options := "", Title := "") => Pane(Options, Title)})
WindowTitle(Text) => Text
Gui_SetFont(Window, Style) => 0
WMPresentWindow(Window) => 0
; The files of the browser profiles: what is there, by the path below the temporary folder.
class Disk {
	static Held := Map()
}
Short(Path) => StrReplace(Path, A_Temp . "\", "")
FileExist(Path) => Disk.Held.Get(Short(Path), "")
DirExist(Path) => FileExist(Path)
FileRead(Path, Encoding) => Story.Ask("read", "ergopti-profile-retired-v1")
; Whether Windows says that a receipt or a profile is a link to somewhere else.
global Linked := false
InStr(Text, Part) => Linked && Part == "L" ? 1 : RegExMatch(Text, "\Q" . Part)
FileDelete(Path) => (Story.Say("unlink"), Disk.Held.Delete(Short(Path)))
DirDelete(Path, Whole) => (Story.Say("remove"), Disk.Held.Delete(Short(Path)))
Timers := []
#Include ..\..\..\..\core\ui\adapters\tooltip_renderer.ahk
#Include ..\..\..\..\core\ui\adapters\native_folder_picker.ahk
#Include ..\..\..\..\core\ui\adapters\notice_banner.ahk
#Include ..\..\..\..\core\ui\adapters\choice_question.ahk
#Include ..\..\..\..\core\ui\adapters\webview_profiles.ahk

Said(Value) => IsObject(Value) ? Type(Value) : Value == "" ? "-" : Value

; How many real pixels this process gives to one of 96 to the inch.
Story.One("scale", () => A_ScreenDPI / 96)

; The tooltip, before anything was shown, and a caret Windows cannot place.
Story.One("tooltip of a new driver", () => TooltipRIsVisible())
Story.One("caret nowhere", () => (CoordMode("Caret", "Client"), TooltipRHasNativeCaret()))
Story.One("refinement in the past", () => (TooltipRScheduleRefinement(Said, -5), "asked"))

; The folder dialog: a window whose owner Windows does not name, a root it does not find.
Native := _Ui_FolderNative
Story.One("window of nobody", () => Native.MatchesWindow(5, 0, 1))
Story.One("window of nobody, asked for the first process", () => Native.MatchesWindow(5, 1, 1))
Story.One("root not found", () => (Found := 99, Status := Native.ParseRoot("C:\", &Found), Status . " " . Found))
Story.One("path not written", () => Said(Native.PathFromPidl(44)))

; A notice: its text before the first, no window named although one has the number 1,
; and a window that begins above and left of its screen.
Noticed(Rest*) => (Notice := NoticeBanner(), Notice.Show(Rest*), Notice.Text)
Story.One("notice nobody wrote", () => Said(NoticeBanner().Text))
Desk.Windows := Map("ahk_id 1", [100, 100, 50, 50], "ahk_id 7", [-80, -80, 200, 200])
Story.One("notice for no window", () => Noticed("hello"))
Story.One("notice for a window half out", () => Noticed("hello", 7))

; A question whose owner is no window of this program.
Story.One("question of a stranger", () => (ChoiceQuestion_Ask("Title", "Text", "Yes", "No", Said, {Hwnd: 77}), "asked"))

; A profile whose receipt is there already, and a cleaning asked again while it reads.
Named() {
	global _WebView_ProfileOwners := Map()
	Text := "ergopti_page_" . ProcessExist() . "_"
	Disk.Held := Map(Text . ".retired", "A")
	try return Said(WebView_NewProfilePath("ergopti_page_"))
	catch as Err
		return "raised " . Err.Message
}
DllCall.DefineProp("Call", {call: Answering})
Answering(Self, Name, Parts*) {
	if Name == "GetCurrentProcessId"
		return ProcessExist()
	; An identity without a letter, which ends at once.
	if Name ~= "StringFromGUID2$"
		NumPut("UShort", 0, Parts[4])
	return Func.Prototype.Call.Call(Self, Name, Parts*)
}
Story.One("profile whose receipt is there", Named)
Cleaned(Again) {
	global _WebView_ProfileOwners := Map(), Timers := []
	Disk.Held := Map("p", "D", "p.retired", "A"), Path := A_Temp . "\p"
	Owner := Map("path", Path, "exited", true, "retired", true, "subscription", 0, "pid", 0, "attempts", 0, "queued", false)
	_WebView_ProfileOwners[Path] := Owner
	Story.Said := Map("read1", () => (Again(Owner), "ergopti-profile-retired-v1"))
	_WebView_CleanupProfile(Owner)
	return Owner["attempts"] . " failed, " . _WebView_ProfileOwners.Count . " kept, " . Timers.Length . " waiting"
}
Story.One("profile cleaned again meanwhile", Cleaned.Bind(_WebView_CleanupProfile))
Story.One("profile asked again meanwhile", Cleaned.Bind(_WebView_QueueProfileCleanup))

; What is never deleted: a folder on the word of another program, and what a link points to.
Deleted(Attributes) => (Disk.Held := Map("p", Attributes, "p.retired", "A"), _WebView_DeleteRetiredProfile(A_Temp . "\p"), "deleted")
Story.One("profile deleted", Deleted.Bind("D")), Story.One("profile receipted by another", Deleted.Bind("D"), Map("read1", "other")), Story.One("profile that is a link", Deleted.Bind("DL"))
Swept(Link) {
	global Linked, _WebView_ProfileOwners := Map()
	Name := "ergopti_edge_" . ProcessExist() . "_9_01234567-89ab-cdef-0123-456789abcdef.retired"
	Receipt := A_Temp . "\" . Name, Disk.Held := Map(Name, "A")
	FileOpen(Receipt, "w").Close()
	Linked := Link
	try WebView_SweepStaleProfiles("ergopti_edge_" . ProcessExist() . "_")
	finally {
		Linked := false
		; The built-in deletion is replaced above.
		ComObject("Scripting.FileSystemObject").DeleteFile(Receipt)
	}
	return Disk.Held.Count . " kept"
}
Story.One("receipt swept", Swept.Bind(false)), Story.One("receipt that is a link", Swept.Bind(true))
ExitApp(0)
