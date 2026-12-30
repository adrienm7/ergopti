; tests/unit/menu/engine/manifest/test_manifest_menu_late_withdrawal_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Late Withdrawal Tests
; DESCRIPTION:
; An owner replaced right after one precise check of a publication or of an
; admission is never asked by the step that follows the next check, and the
; native constructor is checked before anything of the renderer loads. The
; look trigger is the replaced owner file's.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Publication =======
; ==============================
; ==============================

; Publishes with Owner replaced at look number Nth of the last native method the
; owners check walks, which ends each of its passes.
_MMLW_Late(Publish, Next, Owner, Nth, Reply) {
	Calls := {N: 0}, Method := Menu.Prototype.GetOwnPropDesc("Uncheck").Call
	Lie(*) {
		Calls.N += 1
		return Reply
	}
	Change() => Owner.DefineProp("Call", {Call: Lie})
	try Answer := _MMLI_OnLook(Method, Nth, Change, () => Publish.Call(Next))
	catch as Failure
		Answer := "thrown"
	finally Owner.DeleteProp("Call")
	return Answer . " asked " . Calls.N
}

; How many passes the owners check makes during one refused or whole publication.
_MMLW_Passes(Publish, Next) {
	Invoke := Func.Prototype.Call, Seen := {N: 0}, Method := Menu.Prototype.GetOwnPropDesc("Uncheck").Call
	Watch(Self, Params*) {
		if Params.Length && IsObject(Params[1]) && Params[1] == Method
			Seen.N += 1
		return Invoke.Call(Self, Params*)
	}
	Port := Object.Prototype.HasOwnProp
	Port.DefineProp("Call", {Call: Watch})
	try Publish.Call(Next)
	finally Port.DeleteProp("Call")
	return Seen.N
}

_MMLW_Publication(Root, Target, Previous, Next) {
	Publish := MenuRenderer_GroupReplacement(Target, "m", "g", Previous)
	; One pass opens the publication, then three make each check of the source.
	AssertEqual("0 asked 0", _MMLW_Late(Publish, Next, TrayMenuItemCaption, 4, "Title"), "after the check of the slot")
	AssertEqual("0 asked 0", _MMLW_Late(Publish, Next, TrayMenuSubmenuHandle, 7, 0), "after the count")
	AssertEqual("0 asked 1", _MMLW_Late(Publish, Next, TrayMenuSubmenuHandle, 10, 0), "asked once, then refused")
	AssertEqual("0 asked 0", _MMLW_Late(Publish, Next, TrayMenuItemCaption, 10, "Title"), "after the first caption")
	Passes := _MMLW_Passes(Publish, Next)
	AssertEqual(Next.Handle, TrayMenuSubmenuHandle(Target.Handle, 1))
	Target.Add("Title", Previous)
	AssertEqual("0 asked 1", _MMLW_Late(Publish, Next, _MR_RenderRows, Passes, 0), "a drawing that drew nothing")
	AssertEqual(Previous.Handle, TrayMenuSubmenuHandle(Target.Handle, 1))
}
Test("late withdrawal: a publication asks no owner replaced since its last check",
	() => _MMRP_With(_MMLW_Publication))

_MMLW_Admission(Root, Target, Previous, Next) {
	Item := Root["m"][1], Item.Extra := 1, Item["disabled_when"] := ["ready"]
	Answer := ""
	Text := _MMDG_Lines(() => Answer := MenuRenderer_GroupReplacement(Target, "m", "g", Previous))
	AssertEqual("0", String(Answer))
	AssertEqual("", Text, "a source that is not plain data is not read further")
	Item.DeleteProp("Extra"), Item.Delete("disabled_when")
	Publish := MenuRenderer_GroupReplacement(Target, "m", "g", Previous)
	Shipped := Menu.Prototype.GetOwnPropDesc("Handle"), Empty := Menu(), Other := Empty.Handle
	Menu.Prototype.DefineProp("Handle", {Get: (Self) => Self == Target ? Other : Shipped.Get.Call(Self)})
	try Answer := Publish.Call(Next)
	catch as Failure
		Answer := "thrown " . Failure.Message
	finally Menu.Prototype.DefineProp("Handle", Shipped)
	AssertEqual("0", String(Answer), "a destination answering another handle is refused, not read")
}
Test("late withdrawal: a replacement reads neither a tagged source nor another handle",
	() => _MMRP_With(_MMLW_Admission))





; =====================================
; =====================================
; ======= 2/ Numbered Snapshots =======
; =====================================
; =====================================

_MMLW_Snapshots(Root) {
	Item := Map("type", "command", "id", "c", "i18n", "k.numbered", "caption_format", "numbered", "caption_getter", "n")
	Rows := [Item], Commands := Map("c", (*) => 0), Getters := Map("n", () => "4"), Root["m"] := Rows
	Current := _MR_NumberedCommandCurrent
	for Port in [Rows, Commands, Getters] {
		Calls := {N: 0}, Port.Extra := 1
		Change := ((C) => () => Current.DefineProp("Call", {Call: (*) => (C.N += 1, true)}))(Calls)
		try Answer := _MMPP_Answer(_MMLI_OnLook(Port, 1, Change,
			() => _MR_NumberedCommandCohort(Item, "m", Commands, Getters)))
		finally Current.DeleteProp("Call")
		Port.DeleteProp("Extra")
		AssertEqual("refused 0 asked 0", Answer . " asked " . Calls.N, "source " . A_Index . " that is not plain data")
	}
}
Test("late withdrawal: a refused snapshot ends the admission of a numbered command",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMLW_Snapshots))

_MMLW_Guard(Root, Key, Make, Owned) {
	Guard := _MR_DeclaredParentCallable, Asked := {N: 0}
	try Answer := _MMLI_During("menu.extensions.empty",
		() => Guard.DefineProp("Call", {Call: (*) => (Asked.N += 1, true)}), Make)
	finally Guard.DeleteProp("Call")
	AssertEqual("refused 0 asked 0", Answer . " asked " . Asked.N, "a guard replaced while the markers are read")
	AssertEqual(0, Owned.Length)
}
; Counts the looks after which a construction still reads its result template,
; though the root moved and no longer declares it.
_MMLW_Result(Root, Key, Make, Owned) {
	Frame := Root[Key]["result_frame"], Rows := Root[Frame], Late := 0
	Build() {
		try return Make()
		catch
			return "thrown"
	}
	_MMWS_At(0, () => 0, Build, &Total)
	loop Total {
		At := A_Index
		Text := _MMDG_Lines(() => _MMWS_At(At, () => (Root.Delete(Frame), Root.Extra := 1), Build, &Looks))
		Root[Frame] := Rows
		if Root.HasOwnProp("Extra")
			Root.DeleteProp("Extra")
		Late += InStr(Text, "child template '" . Frame . "'") ? 1 : 0
	}
	AssertTrue(Late > 0, "the frame is read at last")
	; Those four end the last check itself, after it has compared the root.
	AssertTrue(Late <= 4, Late . " looks let a moved root's result template be read")
}
Test("late withdrawal: a result template is not read from a moved root", () => _MMXC_With(_MMLW_Result))

Test("late withdrawal: a replaced guard is not asked about the marker owners", () => _MMXC_With(_MMLW_Guard))





; ==============================
; ==============================
; ======= 3/ Constructor =======
; ==============================
; ==============================

_MMLW_Reader() {
	Reader := Func.Prototype.GetOwnPropDesc("IsBuiltIn").Get, Asked := {N: 0}
	Reader.DefineProp("Call", {Call: (*) => (Asked.N += 1, true)})
	try Answer := String(_MR_FrameNativeConstructorCurrent(Menu))
	finally Reader.DeleteProp("Call")
	AssertEqual("0 asked 0", Answer . " asked " . Asked.N)
}
Test("late withdrawal: a replaced native reader is refused unasked", _MMLW_Reader)

; Loads the renderer alone in a new process, after Before ran there.
_MMLW_Loaded(Before) {
	global _DriverDir
	Folder := A_Temp . "\ergopti_menu_load_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Folder)
	Script := Folder . "\subject.ahk", Receipt := Folder . "\receipt.txt"
	Tell := "(Failure, *) => (FileAppend(Failure.Message, A_Args[1], 'UTF-8-RAW'), ExitApp(3))"
	try {
		FileAppend("#Requires AutoHotkey v2.0`n#NoTrayIcon`n#SingleInstance Off`n#Warn All, Off`nOnError(" . Tell . ")`n"
			. Before . "`n#Include " . _DriverDir . "\menu\engine\manifest_menu.ahk`n"
			. "FileAppend('loaded', A_Args[1], 'UTF-8-RAW')`nExitApp(0)`n", Script, "UTF-8")
		RunWait('"' . A_AhkPath . '" /ErrorStdOut=UTF-8 "' . Script . '" "' . Receipt . '"', , "Hide")
		return FileExist(Receipt) ? FileRead(Receipt, "UTF-8") : "no receipt"
	} finally DirDelete(Folder, true)
}

_MMLW_Include() {
	AssertEqual("loaded", _MMLW_Loaded(""))
	AssertEqual("The native Menu constructor lost its interpreter-owned authority",
		_MMLW_Loaded("Menu.DefineProp('Call', {Call: (*) => 0})"))
}
Test("late withdrawal: the renderer does not load over a replaced native constructor", _MMLW_Include)
