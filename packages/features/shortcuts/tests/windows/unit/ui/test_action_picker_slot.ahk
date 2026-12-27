; tests/unit/shortcuts/ui/test_action_picker_slot.ahk

; ==============================================================================
; MODULE: Action And Slot Picker Entry Tests
; DESCRIPTION:
; What ShowActionPicker accepts and hands to the page, the native slot list of a
; keyboard-shortcut group, and the picker it opens on the chosen slot.
; ==============================================================================

#Requires AutoHotkey v2.0

_TAPK_Refusal(Kind, Call, Message) {
	Seen := ""
	try Call.Call()
	catch Error as Failure
		Seen := Type(Failure) . ": " . Failure.Message
	AssertEqual(Kind . ": " . Message, Seen)
}

_TAPK_Arguments(F) {
	Show := (Slot, Items := 0) => ShowActionPicker("t", "none", (Id) => 1, false, "", Slot, Items)
	After := (Id) => 0
	Needs := "A picker slot needs its items and its after_close step."
	for Slot in [Map(), Map("items", []), Map("after_close", After), Map("items", 1, "after_close", After),
			Map("items", [], "after_close", 1)]
		_TAPK_Refusal("ValueError", Show.Bind(Slot), Needs)
	for Slot in [1, "", "0", {}]
		_TAPK_Refusal("TypeError", Show.Bind(Slot), "A picker slot is a Map.")
	for Items in [1, "", "0", Map()]
		_TAPK_Refusal("TypeError", Show.Bind(0, Items), "Picker items are an Array.")
	_TAPK_Refusal("ValueError", Show.Bind(Map("items", [], "after_close", After), []),
		"A picker slot already brings its own items.")
	AssertEqual(0, F.Creations.Length, "a refused request opens nothing")
}
Test("action picker entry: a malformed slot or item list is refused (action-picker-ui-slot)",
	(*) => TAPW_With(TAPW_Host(), _TAPK_Arguments))

_TAPK_Page(F) {
	global _ActPickWeb_InitJs
	return TAPW_InitData(_ActPickWeb_InitJs)
}

_TAPK_Ids(Items) {
	Text := ""
	for Item in Items
		Text .= (Item is Map ? Item.Get("id", "") : (Item.HasOwnProp("Id") ? Item.Id : "")) . "|"
	return Text
}

_TAPK_Handed(F) {
	global _ActPickWeb_OnConfirm, _ActPickWeb_AfterClose, GestureActionParameters
	Confirm := (Id) => 1, After := (Id) => 0
	Saved := GestureActionParameters
	GestureActionParameters := Saved.Clone()
	GestureActionParameters["gesture__tapk__send_text"] := "kept"
	try {
		AssertTrue(ShowActionPicker("Catalogue", "send_text", Confirm))
		Data := _TAPK_Page(F)
		Full := _ActPickWeb_AppendSections(GestureActionPickerItems())
		AssertEqual(Full.Length, Data["items"].Length)
		AssertTrue(Data["items"].Length > 50, "the whole catalogue")
		AssertEqual("Catalogue", Data["title"])
		AssertEqual("send_text", Data["current"])
		AssertFalse(Data["allowNative"], "the native row is offered only when asked for")
		AssertEqual(Confirm, _ActPickWeb_OnConfirm)
		AssertEqual(0, _ActPickWeb_AfterClose)

		Own := [{Type: "action", Id: "send_text", Label: "Only"}]
		AssertTrue(ShowActionPicker("Own", "none", Confirm, true, "gesture__tapk", 0, Own))
		Data := _TAPK_Page(F)
		AssertEqual(1, Data["items"].Length)
		AssertEqual("Only", Data["items"][1]["label"])
		AssertEqual("kept", Data["items"][1]["parameterValue"])
		AssertTrue(Data["allowNative"])

		Slotted := [{Type: "action", Id: "none_such_hold", Label: "Hold"}]
		AssertTrue(ShowActionPicker("Slot", "none", Confirm, false, "", Map("items", Slotted, "after_close", After)))
		Data := _TAPK_Page(F)
		AssertEqual("none_such_hold|", _TAPK_Ids(Data["items"]))
		AssertEqual(After, _ActPickWeb_AfterClose)
	} finally GestureActionParameters := Saved
}
Test("action picker entry: the items, binding and slot reach the page (action-picker-ui-slot)",
	(*) => TAPW_With(TAPW_Host(), _TAPK_Handed))

_TAPK_Shortcut(F) {
	global KeyboardShortcutAssignments, _ActPickWeb_ResetDone, _ActPickWeb_OnConfirm, GestureActionParameters
	Had := IsSet(KeyboardShortcutAssignments)
	Saved := Had ? KeyboardShortcutAssignments : 0, SavedParameters := GestureActionParameters
	KeyboardShortcutAssignments := Map()
	GestureActionParameters := SavedParameters.Clone()
	GestureActionParameters["keyboard__primary_b__send_text"] := "stored"
	try {
		ShowKeyboardShortcutPicker("primary_b")
		Data := _TAPK_Page(F)
		AssertEqual(t("dialog.keyboard_shortcut.title_prefix") . _FormatSlotLabel("primary_b"), Data["title"])
		AssertEqual("none", Data["current"], "an unassigned slot")
		AssertFalse(Data["allowNative"])
		Found := 0
		for Row in Data["items"]
			if Row.Get("id", "") == "send_text"
				Found += Row["parameterValue"] == "stored"
		AssertEqual(1, Found, "the editor opens on what this slot holds")

		; The pick goes to this slot's writer, which refuses an unknown action.
		AssertFalse(_ActPickWeb_Confirm("tapk_no_such_action"))
		AssertFalse(_ActPickWeb_ResetDone, "a refused assignment keeps the picker open")
		AssertEqual(1, F.Logged("WARNING", "Refusing unknown action 'tapk_no_such_action' for slot 'primary_b'."))

		KeyboardShortcutAssignments["primary_b"] := "send_text"
		ShowKeyboardShortcutPicker("primary_b")
		AssertEqual("send_text", _TAPK_Page(F)["current"])
	} finally {
		KeyboardShortcutAssignments := Had ? Saved : unset
		GestureActionParameters := SavedParameters
	}
}
Test("action picker entry: a keyboard shortcut's picker opens on its slot (action-picker-ui-slot)",
	(*) => TAPW_With(TAPW_Host(), _TAPK_Shortcut))

_TAPK_SlotWindow() {
	global DriverPid
	Title := WindowTitle(t("dialog.keyboard_shortcut.title_prefix") . _KeyboardSlotFamilyLabel("primary_shift_") . " + …")
	for Hwnd in WinGetList("ahk_class AutoHotkeyGUI ahk_pid " . DriverPid)
		if WinGetTitle("ahk_id " . Hwnd) == Title
			return GuiFromHwnd(Hwnd)
	return 0
}

_TAPK_Controls(Window) {
	Controls := []
	for _, Control in Window
		Controls.Push(Control)
	return Controls
}

_TAPK_Click(Window, Button) {
	PostMessage(0xF5, 0, 0, Button)
	TAPW_Drain()
}

_TAPK_SlotList(F) {
	global _ActPickWeb_InitJs, KeyboardShortcutAssignments
	Had := IsSet(KeyboardShortcutAssignments)
	Saved := Had ? KeyboardShortcutAssignments : 0
	KeyboardShortcutAssignments := Map()
	ShowKeyboardSlotPicker("primary_shift_")
	Window := _TAPK_SlotWindow()
	AssertTrue(IsObject(Window), "the group's picker is titled with its modifiers")
	try {
		Controls := _TAPK_Controls(Window)
		AssertEqual(4, Controls.Length)
		Prompt := Controls[1], List := Controls[2], Ok := Controls[3], Cancel := Controls[4]
		AssertEqual(t("dialog.keyboard_shortcut.prompt"), Prompt.Text)
		Keys := KeyboardSlotDeclaration()["keys"]
		Rows := ControlGetItems(List)
		AssertEqual(Keys.Length, Rows.Length)
		for Index, Key in Keys
			AssertEqual(_FormatSlotLabel("primary_shift_" . Key), Rows[Index])
		AssertEqual(t("button.ok"), Ok.Text)
		AssertEqual(t("button.cancel"), Cancel.Text)
		AssertEqual(12, Window.MarginX)
		AssertEqual(12, Window.MarginY)
		Prompt.GetPos(&PX, &PY)
		AssertEqual("12,12", PX . "," . PY)
		List.GetPos(&LX, , &LW, &LH)
		AssertEqual(12, LX, "each control starts at the margin")
		AssertEqual(320, LW)
		ItemHeight := SendMessage(0x1A1, 0, 0, List)
		AssertTrue(LH >= 16 * ItemHeight && LH < 17 * ItemHeight, "sixteen rows: " . LH . " / " . ItemHeight)
		Ok.GetPos(&OX, &OY, &OW)
		Cancel.GetPos(&CX, &CY, &CW)
		AssertEqual("12,80,80", OX . "," . OW . "," . CW)
		AssertEqual(OY, CY, "the buttons share a row")
		AssertEqual(OX + OW + 6, CX)
		_TAPK_Font(Prompt)

		AssertEqual(0, List.Value)
		_TAPK_Click(Window, Ok)
		AssertTrue(IsObject(_TAPK_SlotWindow()), "OK without a choice keeps the list")
		AssertEqual(0, F.Creations.Length)
		List.Choose(3)
		_TAPK_Click(Window, Ok)
		AssertFalse(IsObject(_TAPK_SlotWindow()), "the list gives way to the picker")
		AssertEqual(1, F.Creations.Length)
		AssertEqual(t("dialog.keyboard_shortcut.title_prefix") . _FormatSlotLabel("primary_shift_" . Keys[3]),
			TAPW_InitData(_ActPickWeb_InitJs)["title"], "the picker opens on the chosen slot")

		ShowKeyboardSlotPicker("primary_shift_")
		Window := _TAPK_SlotWindow()
		_TAPK_Click(Window, _TAPK_Controls(Window)[4])
		AssertFalse(IsObject(_TAPK_SlotWindow()), "Cancel closes the list")
		AssertEqual(1, F.Creations.Length)
	} finally {
		KeyboardShortcutAssignments := Had ? Saved : unset
		if IsObject(Left := _TAPK_SlotWindow())
			Left.Destroy()
	}
}

; The window's text is the shared scale's 10 point Segoe UI, as the system
; resolves that request.
_TAPK_Font(Control) {
	Reference := Gui()
	try {
		Gui_SetFont(Reference, "s10", "Segoe UI")
		Expected := _TAPK_LogFont(Reference.Add("Text", "", "x"))
		AssertEqual(Expected, _TAPK_LogFont(Control))
		Gui_SetFont(Reference, "s14", "Segoe UI")
		Assert(_TAPK_LogFont(Reference.Add("Text", "", "x")) != Expected, "the comparison sees the size")
		Plain := Gui()
		try Assert(_TAPK_LogFont(Plain.Add("Text", "", "x")) != Expected, "and the request")
		finally Plain.Destroy()
	} finally Reference.Destroy()
}

_TAPK_LogFont(Control) {
	Data := Buffer(92, 0)
	AssertTrue(DllCall("Gdi32\GetObjectW", "Ptr", SendMessage(0x31, 0, 0, Control), "Int", 92, "Ptr", Data))
	return NumGet(Data, 0, "Int") . " " . StrGet(Data.Ptr + 28, 32, "UTF-16")
}
Test("action picker entry: the slot list of a group opens the picker on the choice (action-picker-ui-slot)",
	(*) => TAPW_With(TAPW_Host(), _TAPK_SlotList))

_TAPK_EmptyDomain(F) {
	Declaration := KeyboardSlotDeclaration()
	Saved := Declaration["keys"]
	Declaration["keys"] := []
	try ShowKeyboardSlotPicker("primary_shift_")
	finally Declaration["keys"] := Saved
	AssertFalse(IsObject(_TAPK_SlotWindow()), "a domain without keys shows no empty list")
}
Test("action picker entry: no slot, no list (action-picker-ui-slot)",
	(*) => TAPW_With(TAPW_Host(), _TAPK_EmptyDomain))

_TAPK_NativeClose(F) {
	Window := Gui()
	Window.Show("Hide")
	Hwnd := Window.Hwnd
	AssertTrue(_ActionPickerNativeClose(Window), "the default close is replaced")
	AssertFalse(DllCall("IsWindow", "Ptr", Hwnd))
}
Test("action picker entry: a slot list's close destroys it (action-picker-ui-slot)",
	(*) => TAPW_With(TAPW_Scope(), _TAPK_NativeClose))
