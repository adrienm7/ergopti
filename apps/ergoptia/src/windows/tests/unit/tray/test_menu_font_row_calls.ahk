; tests/unit/tray/test_menu_font_row_calls.ahk

; ==============================================================================
; MODULE: Tray Menu Font Row Calls
; DESCRIPTION:
; How the module reads, marks and gives back the rows of a popup, which menus it
; walks, and how it loads a face: what is asked of Windows, once and with which
; flags, what is written, and what each refusal says.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ The rows =======
; ===========================
; ===========================

; The calls Body makes to the menu functions given, as argument lists by name.
_MRC_Calls(Body, Answer := 0) {
	All := _MSC_Recorded(DllCall, Body, Answer), Calls := Map()
	for Name in ["GetMenuItemInfoW", "SetMenuItemInfoW", "GetMenuItemCount", "GetSubMenu"]
		Calls[Name] := _MSC_Only(All, _MSC_Target("user32", Name))
	return Calls
}

; A menu of the captions given; "" is a separator.
_MRC_Menu(Captions*) {
	M := Menu()
	for Caption in Captions
		Caption == "" ? M.Add() : M.Add(Caption, (*) => 0)
	return M
}

_MRC_ARowIsRead() {
	M := _MRC_Menu("first", "", "X"), Item := 0
	; The state, submenu, data, text, bitmap and type of the row.
	Wanted := 0x1E5
	Calls := _MRC_Calls(() => Item := _TrayMenuFont_ReadItem(M.Handle, 0))["GetMenuItemInfoW"]
	AssertEqual("first", Item.Text)
	AssertEqual(2, Calls.Length, "its length, then its text")
	Info := Calls[1][9]
	AssertEqual(80, NumGet(Info, 0, "uint"), "MENUITEMINFOW says its size")
	AssertEqual(Wanted, NumGet(Info, 4, "uint"))
	Bounds := [], Read := _MSC_Target("user32", "GetMenuItemInfoW")
	_MSC_Recorded(DllCall, () => _TrayMenuFont_ReadItem(M.Handle, 0),
		(Args) => (_MSC_Is(Args, Read) ? Bounds.Push(NumGet(Args[9], 64, "uint")) : 0, 0))
	AssertEqual("0,6", _NIL_Join(Bounds), "Windows is told the room of the text and its terminator")
	Calls := _MRC_Calls(() => Item := _TrayMenuFont_ReadItem(M.Handle, 1))["GetMenuItemInfoW"]
	AssertEqual("", Item.Text, "a separator has no text")
	AssertEqual(1, Calls.Length, "and none is asked for")
	AssertEqual("X", _TrayMenuFont_ReadItem(M.Handle, 2).Text, "one letter is a text")
	; The row became another between the two reads: Windows answers without a text.
	Nth := { N: 0 }
	_MSC_Recorded(DllCall, () => Item := _TrayMenuFont_ReadItem(M.Handle, 0),
		(Args) => _MSC_Is(Args, Read) && ++Nth.N == 2 ? { Value: 1 } : 0)
	AssertEqual("", Item.Text, "a text Windows did not write is none")
	Missing := _TrayMenuFont_ReadItem(M.Handle, 9)
	AssertTrue(Missing is Integer && Missing == 0, "a row that is not there reads as nothing")
}
Test("menu font row calls: a row is read whole, its text only when it has one (menu-font-rows)", _MRC_ARowIsRead)

_MRC_RowsAreMarkedOnce() {
	global _TrayMenuFont
	M := _MRC_Menu("first", "second"), H := M.Handle, Rows := 0
	Face := { Family: "Tahoma" }, Other := { Family: "Verdana" }
	Convert := (Wanted) => () => Rows := TrayMenuFont_ConvertPopup(H, Wanted)
	Writes := _MRC_Calls(Convert(Face))["SetMenuItemInfoW"]
	AssertEqual(2, Rows)
	AssertEqual(2, Writes.Length)
	for Write in Writes {
		AssertEqual(0x120, NumGet(Write[9], 4, "uint"), "only the type and the data are written")
		AssertEqual(0x100, NumGet(Write[9], 8, "uint"), "a text row, drawn by its owner")
	}
	AssertEqual(0, _MRC_Calls(Convert(Face))["SetMenuItemInfoW"].Length, "the same face changes no row")
	AssertEqual(2, _MRC_Calls(Convert(Other))["SetMenuItemInfoW"].Length, "another one has every row measured again")
	Gone := _TrayMenuFont.MenuTokens[H][2]
	M.Delete("second")
	Convert(Other)()
	AssertFalse(_TrayMenuFont.Items.Has(Gone), "a row that left the menu is forgotten")
	AssertEqual(1, _TrayMenuFont.Items.Count, "the others are kept")
}
Test("menu font row calls: a row is marked once for each face (menu-font-rows)",
	(*) => _TMFL_With("dyslexic", _MRC_RowsAreMarkedOnce))

_MRC_ForeignRowsAreKept() {
	global _TrayMenuFont
	M := _MRC_Menu("ours"), H := M.Handle
	TrayMenuFont_ConvertPopup(H, { Family: "Tahoma" })
	M.Add("theirs", (*) => 0)
	AssertTrue(_TrayMenuFont_WriteItem(H, 1, 0, 4242), "setup: a row another code marked")
	_TrayMenuFont.MenuFaces.Delete(H)
	Given := TrayMenuFont_ConvertPopup(H, 0)
	AssertTrue(Given is Integer && Given == 0)
	AssertEqual(0, _TrayMenuFont_ReadItem(H, 0).Data, "our row is Windows' again")
	AssertEqual(4242, _TrayMenuFont_ReadItem(H, 1).Data, "the other keeps its mark")
	Again := TrayMenuFont_ConvertPopup(H, 0)
	AssertTrue(Again is Integer && Again == 0, "nothing is left to give back")
}
Test("menu font row calls: giving the rows back spares another's (menu-font-rows)",
	(*) => _TMFL_With("dyslexic", _MRC_ForeignRowsAreKept))

_MRC_ARefusedMarkIsSaid() {
	M := _MRC_Menu("a row"), Rows := 1
	Write := _MSC_Target("user32", "SetMenuItemInfoW")
	Lines := _MWT_Logged(() => _MSC_Recorded(DllCall, () => Rows := TrayMenuFont_ConvertPopup(M.Handle, { Family: "Tahoma" }),
		(Args) => _MSC_Is(Args, Write) ? _CPF_Refuse() : 0))
	AssertEqual(0, Rows, "Windows still draws the row")
	AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenuFont]", "Row 'a row' could not be owner-drawn (error 5); Windows draws it."))
}
Test("menu font row calls: a row Windows refuses to mark is named (menu-font-rows)",
	(*) => _TMFL_With("dyslexic", _MRC_ARefusedMarkIsSaid))





; ============================
; ============================
; ======= 2/ The menus =======
; ============================
; ============================

_MRC_TheTreeIsWalkedOnce() {
	global _TrayMenuFont
	Sub := _MRC_Menu("row"), Empty := Menu()
	A_TrayMenu.Add("mrc parent", Sub)
	try {
		AssertTrue(_TrayMenuFont_IsTray(Sub.Handle))
		Calls := _MRC_Calls(() => AssertTrue(_TrayMenuFont_IsTray(Sub.Handle)))
		AssertEqual(0, Calls["GetMenuItemCount"].Length, "a menu already found is not looked for again")
	} finally A_TrayMenu.Delete("mrc parent")
	Handles := Map()
	_TrayMenuFont_Collect(0, Handles)
	AssertEqual(0, Handles.Count, "no menu is no menu of the tray")
	Calls := _MRC_Calls(() => (_TrayMenuFont_Collect(Empty.Handle, Handles), _TrayMenuFont_Collect(Empty.Handle, Handles)))
	AssertEqual(1, Calls["GetMenuItemCount"].Length, "a menu met twice is walked once")
	AssertEqual(0, Calls["GetSubMenu"].Length, "an empty one has nothing below")
	Calls := _MRC_Calls(() => TrayMenuFont_ConvertPopup(Empty.Handle, { Family: "Tahoma" }))
	AssertEqual(0, Calls["GetMenuItemInfoW"].Length, "nor any row to read")
}
Test("menu font row calls: the tray's tree is walked once (menu-font-rows)",
	(*) => _TMFL_With("dyslexic", _MRC_TheTreeIsWalkedOnce))

_MRC_AForgottenRowHasNoKey() {
	global _TrayMenuFont
	M := _MRC_Menu("&One", "&Two")
	TrayMenuFont_ConvertPopup(M.Handle, { Family: "Tahoma" })
	_TrayMenuFont.Items.Delete(_TrayMenuFont.MenuTokens[M.Handle][1])
	AssertEqual(1, TrayMenuFont_MnemonicPosition(M.Handle, "t"), "the rows after a forgotten one keep their key")
	AssertEqual(-1, TrayMenuFont_MnemonicPosition(M.Handle, "o"))
}
Test("menu font row calls: a forgotten row does not hide the next ones' keys (menu-font-rows)",
	(*) => _TMFL_With("dyslexic", _MRC_AForgottenRowHasNoKey))





; ============================
; ============================
; ======= 3/ The faces =======
; ============================
; ============================

; The error _TrayMenuFont_Face describes when it refuses Font, and the lines it logs.
_MRC_Refusal(Font, Answer := 0) {
	Seen := { Err: 0, Lines: 0, Face: "" }
	Keep(Self, Err, *) {
		Seen.Err := Err
		return Func.Prototype.Call.Call(Self, Err)
	}
	Seen.Lines := _MWT_Logged(() => _MWT_Override(ErrorNet_Describe, Keep,
		() => _MSC_Recorded(DllCall, () => Seen.Face := _TrayMenuFont_Face(Font), Answer)))
	return Seen
}

_MRC_EachRefusedFaceSaysWhy() {
	global _TrayMenuFont, _SharedDir
	Default := ReadingPrefs_Default(ConfigLeaf.READING_FONT)
	Seen := _MRC_Refusal(Default)
	AssertTrue(Seen.Face is Integer && Seen.Face == 0 && !Seen.Err, "the default font needs no face")
	AssertEqual(0, _TrayMenuFont.Refused.Count)
	Seen := _MRC_Refusal("no_such_font")
	AssertTrue(Seen.Err is ValueError)
	AssertEqual("menu_faces.json declares no face for no_such_font", Seen.Err.Message)
	AssertEqual(1, _MWT_Count(Seen.Lines, "[ERROR] [TrayMenuFont]", "The tray menu keeps the system font:", "no_such_font"))
	_TrayMenuFont.Faces := Map("broken", Map("file", "absent/face.ttf", "family", "Absent"))
	Seen := _MRC_Refusal("broken")
	AssertEqual(2, Seen.Err.Number, "a file that is not found")
	AssertEqual("the face " . _SharedDir . "\ui\fonts\absent\face.ttf is missing", Seen.Err.Extra)
	AssertEqual("_TrayMenuFont_Face", Seen.Err.What)
	_TrayMenuFont.Faces := 0
	Add := _MSC_Target("gdi32", "AddFontResourceExW"), Asked := []
	Seen := _MRC_Refusal("hyperlegible", (Args) => _MSC_Is(Args, Add) ? (Asked := Args, _CPF_Refuse()) : 0)
	Path := _SharedDir . "\ui\fonts\atkinson-hyperlegible\atkinson-hyperlegible-latin-400-normal.ttf"
	AssertEqual(5, Seen.Err.Number)
	AssertEqual("AddFontResourceEx refused " . Path, Seen.Err.Extra)
	AssertEqual("_TrayMenuFont_Face", Seen.Err.What)
	AssertEqual("wstr," . Path . ",uint,16,ptr,0,int", StrReplace(_NIL_Join(Asked), Asked[1] . ",", , , , 1),
		"the face is private to this process")
	AssertEqual(0, _TrayMenuFont.Loaded.Count)
}
Test("menu font row calls: each refused face says why, with its file (menu-font-rows)",
	(*) => _TMFL_With("dyslexic", _MRC_EachRefusedFaceSaysWhy))

_MRC_ARefusedFaceIsSaidOnce() {
	A_TrayMenu.Delete()
	A_TrayMenu.Add("row", (*) => 0)
	try {
		_TMFL_SetFont("no_such_font")
		Lines := _MWT_Logged(() => _TMFL_Open(A_TrayMenu.Handle))
		AssertEqual(1, _MWT_Count(Lines, "[ERROR]"), "the popup opens with one line in the log")
		AssertFalse(_TMFL_OwnerDrawn(A_TrayMenu))
	} finally {
		A_TrayMenu.Delete()
		try MenuDispatcher_Reset()
	}
}
Test("menu font row calls: a popup whose face is refused says it once (menu-font-rows)",
	(*) => _TMFL_With("dyslexic", _MRC_ARefusedFaceIsSaidOnce))

_MRC_NothingIsFreedBeforeItIsMade() {
	Delete := _MSC_Target("gdi32", "DeleteObject"), Close := _MSC_Target("uxtheme", "CloseThemeData")
	Metrics := _MSC_Target("user32", "SystemParametersInfoW")
	Calls := _MSC_Recorded(DllCall, () => _TMFL_With("dyslexic", () => _TrayMenuFont_Handle("Tahoma")))
	AssertEqual(0, _MSC_Only(Calls, Close).Length, "a module that opened no theme closes none")
	AssertEqual(0, _MSC_Only(Calls, Metrics)[1][9], "the system's settings are read, not changed")
	AssertEqual(1, _MSC_Only(Calls, Delete).Length, "the only font deleted is the one the fixture made")
}
Test("menu font row calls: a fresh module frees nothing it did not make (menu-font-rows)", _MRC_NothingIsFreedBeforeItIsMade)

; The theme handles asked for twice in a row while the menus are Dark or not.
_MRC_Theme(Dark, Refused := "") {
	global _TrayMenuStyle, _TrayMenuFont
	Saved := _TrayMenuStyle, Asked := [], Told := { Opened: Asked, First: 0, Second: 0, Lines: 0 }
	Active := _MSC_Target("uxtheme", "IsThemeActive"), Open := _MSC_Target("uxtheme", "OpenThemeData")
	Close := _MSC_Target("uxtheme", "CloseThemeData")
	Answer(Args) {
		if _MSC_Is(Args, Active)
			return { Value: 1 }
		if _MSC_Is(Args, Close)
			return { Value: 0 }
		if !_MSC_Is(Args, Open)
			return 0
		Asked.Push(Args[5])
		return { Value: Args[5] == Refused ? 0 : 7000 + Asked.Length }
	}
	_TrayMenuFont_ReleaseTheme()
	_TrayMenuStyle := { Dark: Dark }
	try Told.Lines := _MWT_Logged(() => _MSC_Recorded(DllCall,
		() => (Told.First := _TrayMenuFont_Theme(), Told.Second := _TrayMenuFont_Theme()), Answer))
	finally {
		_TrayMenuStyle := Saved
		_TrayMenuFont.Theme := 0
		_TrayMenuFont_ReleaseTheme()
	}
	return Told
}

_MRC_TheThemeOfTheMenusIsOpenedOnce() {
	global TRAY_MENU_STYLE_DARK_THEME_CLASS
	Light := _MRC_Theme(false)
	AssertEqual("MENU", _NIL_Join(Light.Opened), "light menus have Windows' own menu theme, opened once")
	AssertEqual("7001,7001", Light.First . "," . Light.Second)
	Dark := _MRC_Theme(true)
	AssertEqual(TRAY_MENU_STYLE_DARK_THEME_CLASS, _NIL_Join(Dark.Opened), "dark menus have the dark one")
	AssertEqual("7001,7001", Dark.First . "," . Dark.Second)
	Refused := _MRC_Theme(true, TRAY_MENU_STYLE_DARK_THEME_CLASS)
	AssertEqual(TRAY_MENU_STYLE_DARK_THEME_CLASS . ",MENU", _NIL_Join(Refused.Opened), "or the light one when it is refused")
	AssertEqual("7002,7002", Refused.First . "," . Refused.Second)
	AssertEqual(1, _MWT_Count(Refused.Lines, "[ERROR] [TrayMenuFont]", "could not be opened"))
}
Test("menu font row calls: the menus' theme is opened once (menu-font-rows)",
	(*) => _TMFL_With("dyslexic", _MRC_TheThemeOfTheMenusIsOpenedOnce))
