; tests/unit/widgets/test_desktop_widgets_desk.ahk

; ==============================================================================
; MODULE: Desktop Widgets, Their Desk And Their Windows
; DESCRIPTION:
; Plays every story of common/tests/corpus/widgets/widget_desk_vectors.json on the desk of
; Windows, as common/tests/lua/widgets/widget_desk_contract.lua does on the desk of
; macOS and Linux; then the session of the page, what crosses the disk from the worker,
; and the windows, painted for real.
; ==============================================================================

#Requires AutoHotkey v2.0

class _WidgetDeskTest_World {
	Lines := []
	Now := 0
	Asked := 0

	__New(Story, Document) {
		this.Env := Document["env"].Clone(), this.Screens := Document["screens"]
		this.Ports := Map("read", () => Story["start"], "write", (Text) => (this.Note("write"), this.Env["writes"]),
			"screens", () => this.List(), "show", (Id, Spec) => this.Show(Id, Spec), "close", (Id) => this.Note("close " . Id),
			"appearance", () => this.Env["appearance"], "is_on", () => this.Env["is_on"], "enable", () => (this.Note("enable"), this.Env["is_on"] := true),
			"query", (Needs, Today, Done) => (this.Note("query " . StrReplace(WidgetReading_Ask(Needs), ",", " ")),
				this.Asked := { Count: Needs.Length, Done: Done }),
			"typed", () => this.Env["typed"], "live", () => this.Env["live"],
			"letters", () => Map("KeyA", this.Env["letter"], "KeyQ", Map("dead", "^"), "KeyZ", " "), "is_shared", () => this.Env["is_shared"],
			"language", () => this.Env["language"], "now_ms", () => this.Now, "today", () => [this.Env["day"], 4])
	}

	Note(Text) => this.Lines.Push(Text)

	List() {
		Out := []
		for Name in this.Env["screens"] {
			S := this.Screens[Name]
			Out.Push({ Name: Name, Zoom: S["zoom"], Area: { X: S["x"], Y: S["y"], W: S["w"], H: S["h"] } })
		}
		return Out
	}

	Show(Id, Spec) {
		At := Spec.Area
		this.Note("show " . Id . " at " . At.X . "," . At.Y . "," . At.W . "," . At.H . " " . Spec.Colors.Ink . " " . Spec.Ground
			. (Spec.Above ? " above" : "") . (Spec.Locked ? " locked" : ""))
		if this.Env["refused"] == Id
			throw Error("no window")
	}
}

_WidgetDeskTest_Play(Desk, World, Step) {
	Id := Step.Get("id", 0), A := Step.Get("a", ""), B := Step.Get("b", "")
	switch Step["act"], true {
		case "tick": Desk.Tick()
		case "toggle": return Desk.Toggle(A) ? "true" : "false"
		case "take": Desk.Remove(Id)
		case "follow": Desk.Follow((*) => World.Note("tell"))
		case "leave": Desk.Follow(0)
		case "answer":
			Answers := []
			loop World.Asked.Count
				Answers.Push([])
			World.Asked.Done.Call(Answers)
		case "fail": World.Asked.Done.Call(0)
		case "drag":
			At := Desk.Moving(Id, Integer(A), Integer(B))
			return At ? At.X . "," . At.Y : ""
		case "drop": Desk.Dropped(Id, Integer(A), Integer(B))
		case "stretch": Desk.Stretched(Id, Integer(A), Integer(B))
		default: return Desk.Act(Step["act"], Id, A, B)
	}
	return ""
}

_WidgetDeskTest_Join(List) {
	Out := ""
	for Item in List
		Out .= (A_Index == 1 ? "" : "`n") . Item
	return Out
}

; Runs a test with the keys of the interface for texts.
_WidgetDeskTest_WithTexts(Fn) {
	Kept := [WidgetHostPorts.Texts, WidgetHostPorts.Shortcut, WidgetHostPorts.Application]
	WidgetHost_SetPorts((Key) => Key, (Stored) => Stored, (Stored) => Stored)
	try Fn.Call()
	finally WidgetHost_SetPorts(Kept*)
}

_WidgetDeskTest_Document() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\widgets\widget_desk_vectors.json", "UTF-8"))
}

_WidgetDeskTest_New(World, Document) {
	return WidgetDeskOwner(World.Ports, Document["timings"], (*) => World.Note("change"))
}

_WidgetDeskTest_Stories() {
	Document := _WidgetDeskTest_Document()
	AssertTrue(Document["stories"].Length > 0)
	for Story in Document["stories"] {
		World := _WidgetDeskTest_World(Story, Document), Desk := _WidgetDeskTest_New(World, Document)
		for Index, Step in Story["steps"] {
			Name := Story["name"] . ", step " . Index
			World.Lines := [], World.Now := Step.Get("now", World.Now)
			for Key, Value in Step.Get("env", Map())
				World.Env[Key] := Value
			Answer := _WidgetDeskTest_Play(Desk, World, Step)
			AssertEqual(_WidgetDeskTest_Join(Step["log"]), _WidgetDeskTest_Join(World.Lines), Name)
			AssertEqual(Step["answer"], Answer, Name)
			AssertEqual(Step["is_visible"], Desk.IsVisible(), Name)
		}
		AssertEqual(Story["text"], WidgetBoard_Text(Desk.Owner.Board), Story["name"])
	}
}

Test_DesktopWidgets_Desk() {
	_WidgetDeskTest_WithTexts(_WidgetDeskTest_Stories)
}
Test("Desktop widgets: the desk plays the stories every system plays", Test_DesktopWidgets_Desk)

; Each drawing asks for the texts of the interface: none is asked by a turn that computes nothing.
_WidgetDeskTest_Idle() {
	Asked := 0
	WidgetHost_SetPorts((Key) => (Asked += 1, Key), (Stored) => Stored, (Stored) => Stored)
	Document := _WidgetDeskTest_Document()
	Story := Map("start", "ergopti-widgets`t1`t0`t0`t1`nspeed`tspeed`t2`t2`t7`t60`tblue`t100`t90`t0`tA`t1`t0`t12`t12`n")
	World := _WidgetDeskTest_World(Story, Document), Desk := _WidgetDeskTest_New(World, Document)
	Desk.Tick()
	World.Asked.Done.Call([[]])
	AssertTrue(Asked > 0, "the first turn draws")
	Asked := 0, World.Now := Document["timings"]["watch_ms"]
	Desk.Tick()
	AssertEqual(0, Asked, "nothing changed, nothing is computed")
	World.Env["appearance"] := "contrast", World.Now := 2 * Document["timings"]["watch_ms"]
	Desk.Tick()
	AssertTrue(Asked > 0, "another appearance is drawn")
}

Test_DesktopWidgets_IdleTurn() {
	_WidgetDeskTest_WithTexts(_WidgetDeskTest_Idle)
}
Test("Desktop widgets: a turn after which nothing changed computes no drawing", Test_DesktopWidgets_IdleTurn)

; A read the pause of the driver cut says nothing false, and is made again.
_WidgetDeskTest_Canceled() {
	Document := _WidgetDeskTest_Document()
	Story := Map("start", "ergopti-widgets`t1`t0`t0`t1`nspeed`tspeed`t2`t2`t7`t60`tblue`t100`t90`t0`tA`t1`t0`t12`t12`n")
	World := _WidgetDeskTest_World(Story, Document), Desk := _WidgetDeskTest_New(World, Document)
	Desk.Tick()
	World.Lines := []
	World.Asked.Done.Call("canceled")
	AssertEqual("", _WidgetDeskTest_Join(World.Lines))
	AssertEqual("loading", Desk.Owner.Stats.State)
	World.Now := Document["timings"]["watch_ms"]
	Desk.Tick()
	AssertEqual("query days:730", _WidgetDeskTest_Join(World.Lines))
}

Test_DesktopWidgets_CanceledRead() {
	_WidgetDeskTest_WithTexts(_WidgetDeskTest_Canceled)
}
Test("Desktop widgets: a read the pause cut is asked again", Test_DesktopWidgets_CanceledRead)

_WidgetDeskTest_Session() {
	Document := _WidgetDeskTest_Document()
	World := _WidgetDeskTest_World(Map("start", ""), Document), Desk := _WidgetDeskTest_New(World, Document)
	Pushed := []
	Session := WidgetSession(Desk, (Reply) => Pushed.Push(Reply))
	Read := (Reply) => JsonParse(JsonParse(Reply)["state"])
	First := Read(Session.Handle("ready")["reply"])
	AssertEqual(Session.Token, First["session"])
	AssertEqual("", Session.Handle(Map("action", "add", "session", "other", "field", "speed"))["reply"])
	Added := Read(Session.Handle(Map("action", "add", "session", Session.Token, "field", "speed"))["reply"])
	AssertEqual("added", Added["notice"])
	AssertEqual(1, Added["widgets"].Length)
	Answers := []
	loop World.Asked.Count
		Answers.Push([])
	World.Asked.Done.Call(Answers)
	AssertEqual(1, Pushed.Length)
	AssertEqual("ok", Read(Pushed[1])["state"])
	Desk.Aim("gallery")
	Told := JsonParse(Pushed[2])
	AssertEqual("1 gallery", Told["aim"] . " " . Told["target"])
	Desk.Tick()
	AssertTrue(Session.Handle(Map("action", "cancel", "session", ""))["close"])
	Session.Close()
	AssertEqual("", Session.Handle("ready")["reply"])
	AssertFalse(Desk.Owner.HasPage)
}

Test_DesktopWidgets_Session() {
	_WidgetDeskTest_WithTexts(_WidgetDeskTest_Session)
}
Test("Desktop widgets: the page gets the whole state at each answer", Test_DesktopWidgets_Session)

; A reset leaves no widget and keeps a copy; a reset refused brings them back.
_WidgetDeskTest_Aside() {
	Store := Map(), Refused := ""
	ReadStore(Key, Default) => Store.Get(Key, Default)
	WriteStore(Key, Value) {
		if Refused == "write"
			return false
		Store[Key] := Value
		return true
	}
	DeleteStore(Key) {
		if Refused != "delete" && Store.Has(Key)
			Store.Delete(Key)
		return Refused != "delete"
	}
	UpdaterDoubles_With([[ST_Get, ReadStore], [ST_Set, WriteStore], [ST_Delete, DeleteStore]], Play)
	Play() {
		AssertEqual(0, WidgetDesk_SetAside(), "a user without a widget keeps nothing more")
		AssertEqual(0, Store.Count)
		Store["desktop_widgets"] := "mine"
		PutBack := WidgetDesk_SetAside()
		AssertFalse(Store.Has("desktop_widgets"))
		AssertEqual("mine", Store["desktop_widgets_before_reset"])
		AssertTrue(PutBack.Call())
		AssertEqual("mine", Store["desktop_widgets"])
		for Step in ["write", "delete"] {
			Refused := Step
			AssertThrows(WidgetDesk_SetAside, "the reset is refused: " . Step)
			AssertEqual("mine", Store["desktop_widgets"], Step)
		}
	}
}
Test("Desktop widgets: a reset takes them away and keeps a copy", _WidgetDeskTest_Aside)

; Words cross the disk sealed, and figures and days as they are.
Test_DesktopWidgets_Reading() {
	AssertEqual("days:730 words:30", WidgetReading_Ask([{ What: "days", Days: 730 }, { What: "words", Days: 30 }]))
	for What in ["days", "hours", "applications", "shortcuts", "words"]
		AssertTrue(InStr(WidgetReading_Statement({ What: What, Days: 30 }, "2026-12-31"), "2026-12-31") > 0, What)
	Answers := WidgetReading_Open('[[["0","12"]],[["caf\u00e9","3"]]]')
	AssertEqual("0", Answers[1][1][1])
	AssertEqual("café", Answers[2][1][1])
	AssertEqual("3", Answers[2][1][2])
}
Test("Desktop widgets: the worker's answer is opened as it was read", Test_DesktopWidgets_Reading)

; The worker reads a real history, and no name of it crosses the disk in clear, even
; one that is only digits.
_WidgetDeskTest_Worker(Db) {
	_KLT_With((Root) => _WidgetDeskTest_WorkerIn(Db))
}
_WidgetDeskTest_WorkerIn(Db) {
	KL_Vault_Create(&Reason)
	_KLRDC_EnsureSharedDir()
	AssertTrue(KLR_LoadSchema(Db))
	AssertTrue(SQLite_Exec(Db, "INSERT INTO agg_app_day(device_id,date,app,chars) VALUES('dev','2026-12-31','editor',40),"
		. "('dev','2026-12-30','editor',2),('dev','2026-12-31','Unknown',9);"
		. "INSERT INTO ngram_words(device_id,date,app,token,c) VALUES('dev','2026-12-31','editor','0612345678',3),"
		. "('dev','2026-12-30','editor','bonjour',2);"))
	Asked := WidgetReading_Ask([{ What: "days", Days: 7 }, { What: "applications", Days: 7 }, { What: "words", Days: 7 }])
	Json := WidgetReading_BuildJson(Db, Asked, "2026-12-31")
	for Name in ["editor", "0612345678", "bonjour"]
		AssertFalse(InStr(Json, Name), Name)
	Answers := WidgetReading_Open(Json)
	AssertEqual("0:49 1:2", _WidgetDeskTest_Rows(Answers[1]), "the days are told from today")
	AssertEqual("editor:42", _WidgetDeskTest_Rows(Answers[2]))
	AssertEqual("0612345678:3 bonjour:2", _WidgetDeskTest_Rows(Answers[3]))
}
; The first two cells of each row, sorted.
_WidgetDeskTest_Rows(Rows) {
	Text := ""
	for Row in Rows
		Text .= Row[1] . ":" . Row[2] . " "
	return RTrim(Sort(Text, "D "))
}
Test("Desktop widgets: the worker reads the history and seals every name", _SQLRD_WithDatabase.Bind(_WidgetDeskTest_Worker))

Test_DesktopWidgets_Shortcut() {
	AssertEqual(KeyNameLabel("ctrl") . " + C", WidgetDesk_ShortcutLabel("ctrl+c"))
	AssertEqual(KeyNameLabel("ctrl") . " + +", WidgetDesk_ShortcutLabel("ctrl++"))
}
Test("Desktop widgets: a shortcut is named as the keyboard names it", Test_DesktopWidgets_Shortcut)

; Every kind of shape is painted by GDI+, and the window goes when its widget does.
_WidgetDeskTest_Surface() {
	Text := { Kind: "text", X: 100, Y: 100, W: 600, H: 200, Foot: 260, Size: 180, Least: 0, Strong: true, Align: "end",
		Color: "ink", Text: "A long line that must be made smaller", Turn: 0, Sweep: 0, Points: [] }
	Shapes := [{ Kind: "box", X: 0, Y: 0, W: 880, H: 880, Size: 180, Color: "ground" },
		{ Kind: "box", X: 100, Y: 700, W: 90, H: 60, Size: 0, Color: "series" },
		{ Kind: "ring", X: 200, Y: 300, W: 300, Size: 40, Turn: 0, Sweep: 270, Color: "series" },
		{ Kind: "line", Points: [100, 600, 300, 500, 700, 650], Size: 20, Color: "series" },
		{ Kind: "area", Points: [100, 600, 300, 500, 700, 650], Color: "wash" }, Text,
		{ Kind: "text", X: 100, Y: 100, W: 600, H: 200, Foot: 260, Size: 100, Least: 0, Strong: false, Align: "start",
			Color: "ink", Text: Chr(0x05D0) . " 12" },
		{ Kind: "note", X: 100, Y: 640, W: 700, H: 160, Size: 110, Least: 80, Step: 5, Strong: false, Align: "start", Color: "muted",
			Text: "Several words that take more than a line in a box as narrow as this one" }]
	Spec := { Drawing: { W: 880, H: 880, Said: "A sentence", Shapes: Shapes }, Area: { X: 40, Y: 50, W: 88, H: 88 },
		Colors: WidgetCatalogue_Palette("light", "blue", false), Ground: 90, Above: true, Locked: true, Discreet: false,
		Zoom: 0.1, Grip: 24 }
	WidgetSurface_Show(901, Spec)
	try {
		Hwnd := WidgetSurface.Windows[901].Window.Hwnd
		WinGetPos(&X, &Y, &W, &H, Hwnd)
		AssertEqual("40,50,88,88", X . "," . Y . "," . W . "," . H)
		AssertTrue(WinGetExStyle(Hwnd) & 0x20, "a locked widget lets the mouse through")
		Spec.Locked := false, Spec.Above := false
		WidgetSurface_Show(901, Spec)
		AssertFalse(WinGetExStyle(Hwnd) & 0x20)
		AssertFalse(WinGetExStyle(Hwnd) & 0x8, "a widget under the windows is not on top")
		AssertTrue(WinGetExStyle(Hwnd) & 0x08000000, "a click never takes the focus")
	} finally WidgetSurface_Close(901)
	AssertFalse(WidgetSurface.Windows.Has(901))
	AssertFalse(WinExist(Hwnd))
	Screens := WidgetSurface_Screens()
	AssertTrue(Screens.Length > 0 && Screens[1].Zoom >= 100 && Screens[1].Area.W > 0)
}

Test_DesktopWidgets_Surface() {
	DetectHiddenWindows(true)
	_WidgetDeskTest_Surface()
}
Test("Desktop widgets: a window paints every kind of shape and goes with its widget", Test_DesktopWidgets_Surface)

; The rows of a menu, "label" for a live one and "*label" for a ticked one.
_WidgetDeskTest_MenuRows(Shown) {
	Text := ""
	loop TrayMenuItemCount(Shown) {
		State := TrayMenuHandleItemState(Shown.Handle, A_Index - 1)
		Label := TrayMenuHandleItemText(Shown.Handle, A_Index - 1)
		Text .= (Text == "" ? "" : "|") . (State & 0x8 ? "*" : "") . (Label == "" ? "-" : Label)
	}
	return Text
}

; The two menus are the shared manifest's: the entry of the tray, and a right click.
_WidgetDeskTest_Menus() {
	Kept := WidgetDesk.Desk
	Document := _WidgetDeskTest_Document()
	Start := "ergopti-widgets`t1`t0`t0`t1`nspeed`tspeed`t2`t2`t7`t60`tblue`t100`t90`t0`tA`t1`t0`t12`t12`n"
	World := _WidgetDeskTest_World(Map("start", Start), Document)
	WidgetDesk.Desk := _WidgetDeskTest_New(World, Document)
	try {
		Entry := BuildWidgetsMenu()
		AssertEqual(t("menu.widgets.add") . "|" . t("menu.widgets.settings") . "|-|*" . t("menu.widgets.show") . "|"
			. t("widgets.locked"), _WidgetDeskTest_MenuRows(Entry))
		WidgetDesk_Toggle("locked")
		AssertTrue(WidgetDesk_IsLocked())
		AssertContains(_WidgetDeskTest_MenuRows(BuildWidgetsMenu()), "*" . t("widgets.locked"))
		WidgetDesk_Toggle("hidden")
		AssertFalse(WidgetDesk_IsVisible())
		AssertEqual(t("menu.widgets.this_settings") . "|" . t("menu.widgets.add_another") . "|-|" . t("widgets.locked") . "|"
			. t("widgets.hide_all") . "|-|" . t("menu.widgets.remove_this"), _WidgetDeskTest_MenuRows(WidgetMenu_Build(1)))
		WidgetDesk.Desk.Remove(1)
		AssertFalse(WidgetDesk.Desk.HasWidgets())
	} finally WidgetDesk.Desk := Kept
}
Test("Desktop widgets: their menus are the shared ones, with what they tick", _WidgetDeskTest_WithTexts.Bind(_WidgetDeskTest_Menus))
