; tests/fixtures/core/ui/folder_choice_body.ahk

; ==============================================================================
; MODULE: Dialogs Of Windows
; DESCRIPTION:
; Chooses a folder with the dialog of Windows, whose calls come back while it is
; open, and asks the other dialogs, over a stand-in of each call. Every call is
; refused or raises in turn. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\references.ahk
#Include ..\stand_ins\stories.ahk

WindowTitle(Text) => "[" . Text . "]"
MsgBox(Text, Title, Options) => Story.Ask("message", "OK", Text . "," . Title . "," . Options)
InputBox(Prompt, Title, Options, Default) => Story.Ask("input", {Result: "OK", Value: "typed"}, Prompt . "," . Title . "," . Options . "," . Default)
FileSelect(Options, Folder, Title, Filter) => Story.Ask("file", "C:\f", Options . "," . Folder . "," . Title . "," . Filter)
WinExist(Title) => Story.Ask("find", 77, Title)
WinActivate(Hwnd) => Story.Ask("activate", 1, Hwnd)
; Handles are numbers: 900 is the dialog, 800 the owner.
class Dialog {
	static Play := 0, Lease := Map(), Info := 0, Process := 41, Thread := 42, Root := 500, Cookie := 0, Back := 0, Open := false, Stays := false
}
DllCall(Name, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	Name := RegExReplace(Name, ".*\\")
	switch Name {
		case "GetCurrentProcessId": return Story.Ask("process", 41)
		case "GetCurrentThreadId": return Story.Ask("thread", 42)
		case "CoInitializeEx": return Story.Ask("com", 0, Parts[2] . "," . Parts[4])
		case "CoUninitialize": return Story.Ask("com end", 1)
		case "IsWindow": return Story.Ask("is window", Parts[2] != 900 || Dialog.Open, Parts[2])
		case "GetPropW": return Story.Ask("lease", Dialog.Lease.Get(Parts[2], 0), Parts[2] . "," . Parts[4])
		case "SetPropW":
			Done := Story.Ask("take lease", 1, Parts[2] . "," . Parts[4])
			if Done
				Dialog.Lease[Parts[2]] := Parts[6]
			return Done
		case "GetWindowThreadProcessId":
			%Parts[4]% := Dialog.Process
			return Story.Ask("owner of", Dialog.Thread, Parts[2])
		case "SHParseDisplayName":
			Status := Story.Ask("root", 0, Parts[2] . "," . Parts[4] . "," . Parts[8] . "," . Parts[10])
			%Parts[6]% := Dialog.Root
			return Status
		case "CoTaskMemFree": return Story.Ask("free", 1, Parts[2])
		case "SHBrowseForFolderW":
			Info := Parts[2], Size := A_PtrSize, Dialog.Info := Info
			Story.Say("browse(" . NumGet(Info, 0, "Ptr") . "," . NumGet(Info, Size, "Ptr") . "," . StrGet(NumGet(Info, Size * 3, "Ptr"), "UTF-16") . "," . Format("{:X}", NumGet(Info, Size * 4, "UInt")) . "," . NumGet(Info, Size * 5, "Ptr") . "," . Info.Size . ")")
			Dialog.Cookie := NumGet(Info, Size * 6, "Ptr")
			if IsObject(Dialog.Play)
				Dialog.Open := true, Dialog.Play.Call(), Dialog.Open := Dialog.Stays
			return Story.Ask("browse", 600)
		case "SetWindowTextW": return Story.Ask("caption", 1, Parts[2] . "," . Parts[4])
		case "SendMessageW": return Story.Ask("initial", 1, Parts[2] . "," . Parts[4] . "," . Parts[6] . "," . Parts[8])
		case "PostMessageW": return Story.Ask("post", 1, Parts[2] . "," . Parts[4] . "," . Parts[6] . "," . Parts[8])
		case "SHGetPathFromIDListW":
			StrPut("C:\chosen", Parts[4], "UTF-16")
			return Story.Ask("path", 1, Parts[2] . "," . Parts[4].Size)
	}
	return Story.Ask(Name, 1)
}
CallbackCreate(Fn, Options, Count) => (Dialog.Back := Fn, Story.Ask("callback", 700, Options . "," . Count))
CallbackFree(Address) => Story.Ask("free callback", 1, Address)
#Include ..\..\..\..\core\ui\engine\native_dialogs.ahk

Shown(Value) => IsObject(Value) ? Type(Value) . (Value.HasOwnProp("Result") ? " " . Value.Result . " '" . Value.Value . "'" : "") : Value == "" ? "-" : Value
Run(Label, Work, Said := 0, Every := false, Kinds := [0, "raise"]) {
	Before() => (Dialog.Lease := Map(), Dialog.Play := 0, Dialog.Process := 41, Dialog.Thread := 42, Dialog.Root := 500, Dialog.Open := false, Dialog.Stays := false, Shown(Work()))
	Every ? Story.Each(Label, Before, Said, , Kinds) : Story.One(Label, Before, Said)
}
; A call of the dialog: 1 when it is ready, 2 a folder looked at, 4 a name typed.
Back(Message, Hwnd := 900, Cookie := 0) => Story.Say("back " . Dialog.Back.Call(Hwnd, Message, 0, Cookie || Dialog.Cookie))
Choose(Play := 0, Given*) {
	Dialog.Play := Play, Wanted := ["C:\root*C:\start", 0, "Prompt", "Title", 800]
	for Index, Item in Given
		if IsSet(Item)
			Wanted[Index] := Item
	return Ui_DirSelect(Wanted*)
}
Ready() => Back(1)
Usual() => (Back(1), Back(2), Back(4))
Run("choose", Choose), Run("choose a folder", () => Choose(Usual), , true), Run("choose nothing", () => Choose(Usual), Map("browse1", 0)), Run("choose without root nor owner", () => Choose(Usual, "", , , , 0)), Run("choose, the dialog stays", () => (Dialog.Stays := true, Choose(Usual)), , true)
for Options in [0, 1, 2, 3, 4, 5, 6, 7, 8, -1, "7", "x", 1.0]
	Run("choose with " . (Options is Float ? "a real" : Options is String ? "'" . Options . "'" : Options), Choose.Bind(, , Options))
for Name, Root in Map("a root alone", "C:\root", "a start alone", "*C:\start", "a blank root", " `t *C:\start", "a root and a blank", "C:\root *C:\start", "a root and a tab", "C:\root`t*C:\start", "a root and two blanks", "C:\root  *C:\start", "a blank alone", "  ", "a root that ends in a blank", "C:\root ", "two stars", "C:\root*C:\a*b")
	Run("choose in " . Name, Choose.Bind(Ready, Root))
for Name, Given in Map("a number for root", [5], "a number for prompt", [, , 5], "a number for title", ["", , , 5], "an owner below nothing", [, , , , -1], "an owner in words", [, , , , "x"], "an owner of one", [, , , , 1])
	Run("choose with " . Name, Choose.Bind(, Given*))
Run("choose for the window of another", () => (Dialog.Process := 9, Choose())), Run("choose for the window of another thread", () => (Dialog.Thread := 9, Choose())), Run("choose without a root found", () => (Dialog.Root := 0, Choose())), Run("choose with a root refused", () => Choose(), Map("root1", 5)), Run("choose, COM there already", () => Choose(), Map("com1", 1)), Run("choose, COM of another kind", () => Choose(), Map("com1", 2)), Run("choose by another native", () => _Ui_FolderSelect("", 0, "", "", 0, "x")), Run("choose by no native", () => _Ui_FolderSelect("", 0, "", "", 0, 1))

; What the dialog calls badly.
for Name, Play in Map("ready twice", () => (Back(1), Back(1), Back(4)), "typed before it is ready", () => Back(4), "ready for another", () => Back(1, , 5), "typed for another", () => (Back(1), Back(4, , 5)), "typed in another window", () => (Back(1), Back(4, 901)), "ready in no window", () => Back(1, 0), "an unknown call", () => (Back(1), Back(3), Back(0)))
	Run("dialog, " . Name, Choose.Bind(Play))
Run("dialog of another process", () => Choose(() => (Dialog.Process := 9, Back(1)))), Run("dialog lent already", () => Choose(() => (Dialog.Lease[900] := 5, Back(1)))), Run("dialog whose lease is lost", () => Choose(() => (Back(1), Dialog.Lease[900] := 5, Back(4)))), Run("dialog, no lease, stays", () => Choose(() => (Back(1), Dialog.Lease[900] := 5)))
Run("dialog, no caption nor end", () => Choose(Ready), Map("caption1", 0, "post1", 0, "post2", 0)), Run("dialog, no caption, end raises", () => Choose(Ready), Map("caption1", 0, "post1", Error("no post"), "post2", Error("no post again"))), Run("dialog called back once done", () => (Choose(), Dialog.Back.Call(900, 1, 0, Dialog.Cookie))), Run("dialog, nothing freed", () => Choose(), Map("free1", Error("no free"), "free2", Error("no free again"), "free callback1", Error("no callback"), "com end1", Error("no com")))
Run("no window", () => _Ui_FolderNative.ExistsWindow(0)), Run("no window to match", () => _Ui_FolderNative.MatchesWindow(0, 41, 42)), Run("no path", () => _Ui_FolderNative.PathFromPidl(5), Map("path1", 0))

; The other dialogs.
Run("message", () => Ui_MsgBox("t", "title", "Iconx"), , true), Run("message bare", () => Ui_MsgBox()), Run("file", () => Ui_FileSelect("S", "C:\", "title", "*.txt"), , true), Run("file bare", () => Ui_FileSelect())
Run("input", () => Ui_InputBox("p", "title", "w5", "d"), , true), Run("input bare", () => Ui_InputBox()), Run("input twice", () => (Ui_InputBox("a"), Ui_InputBox("b"))), Run("input after one that failed", () => (Try1(() => Ui_InputBox("a")), Ui_InputBox("b")), Map("input1", Error("no input")))
Try1(Work) {
	try return Work.Call()
	return "raised"
}
Nested() => (Story.Say("inside " . Shown(Ui_InputBox("q", "other"))), {Result: "OK", Value: "outer"})
Run("input in an input", () => Ui_InputBox("p", "title"), Map("input1", Nested)), Run("input in an input not found", () => Ui_InputBox("p", "title"), Map("input1", Nested, "find1", 0))
ExitApp(0)
