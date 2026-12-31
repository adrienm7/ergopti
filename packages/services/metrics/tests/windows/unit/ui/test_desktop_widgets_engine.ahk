; tests/unit/metrics/ui/test_desktop_widgets_engine.ahk

; ==============================================================================
; MODULE: Desktop Widgets, Their Engine In AutoHotkey
; DESCRIPTION:
; Replays every case of common/tests/corpus/metrics/widget_vectors.json against the
; AutoHotkey generated from the Lua of the widgets, as
; common/tests/lua/metrics/widgets_contract.lua does for the Lua macOS and Linux run:
; the three systems count, draw, place and keep the widgets the same way.
; ==============================================================================

#Requires AutoHotkey v2.0

_WidgetEngineTest_Text(Texts, Key) {
	if InStr(Key, "widgets.") != 1
		return RegExReplace(Key, "^.*\.")
	Id := SubStr(Key, StrLen("widgets.") + 1)
	if Id == "thousand"
		return "1 000"
	return Texts.Has(Id) ? Id . "(" . RegExReplace(Texts[Id], "\w+", "{$0}") . ")" : Id
}

_WidgetEngineTest_Screens(List) {
	Screens := []
	for Screen in List
		Screens.Push({ Name: Screen["name"], Zoom: Screen["zoom"],
			Area: { X: Screen["x"], Y: Screen["y"], W: Screen["w"], H: Screen["h"] } })
	return Screens
}

_WidgetEngineTest_Stats(Document) {
	Stats := WidgetFacts_Nothing()
	Stats.State := "ok", Stats.Weekday := Document["weekday"], Stats.Live := Document["live"], Stats.Letters := Document["letters"]
	for What, Days in Map("days", 1, "hours", 30, "applications", 7, "shortcuts", 7, "words", 30, "strokes", 30)
		WidgetFacts_Take(Stats, { What: What, Days: Days }, Document["rows"][What])
	return Stats
}

_WidgetEngineTest_Answer(Board, Step, Screens) {
	switch Step["act"], true {
		case "drag":
			Widget := WidgetBoard_Find(Board, Step["id"])
			At := WidgetBoard_Moving(Board, Widget, Integer(Step["a"]), Integer(Step["b"]), Screens)
			WidgetBoard_Dropped(Widget, At, Screens)
			return At.X . "," . At.Y
		case "stretch":
			return WidgetBoard_Stretched(WidgetBoard_Find(Board, Step["id"]), Integer(Step["a"]), Integer(Step["b"]), Screens)
				? "true" : "false"
	}
	return WidgetPage_Act(Board, Step["act"], Step["id"], Step["a"], Step["b"], Screens)
}

; The widgets of the first screens, over regular typing.
_WidgetEngineTest_Examples(Document) {
	Stats := WidgetFacts_Nothing()
	Stats.State := "ok", Stats.Weekday := Document["weekday"]
	WidgetFacts_Take(Stats, { What: "days", Days: 1 }, Document["examples"]["days"])
	AssertTrue(Document["examples"]["drawings"].Length > 0)
	for Case_ in Document["examples"]["drawings"] {
		Widget := WidgetBoard_Read("ergopti-widgets`t1`t0`t0`t1`n" . Case_["widget"] . "`n").Widgets[1]
		AssertEqual(Case_["drawing"], WidgetShapes_Json(WidgetBoard_Drawing(Widget, Stats, false)), Case_["name"])
	}
}

_WidgetEngineTest_Desk(Desk) {
	Board := WidgetBoard_Read(Desk["start"]), Screens := _WidgetEngineTest_Screens(Desk["screens"])
	for Index, Step in Desk["steps"]
		AssertEqual(Step["answer"], _WidgetEngineTest_Answer(Board, Step, Screens), Desk["name"] . ", step " . Index)
	AssertEqual(Desk["text"], WidgetBoard_Text(Board), Desk["name"])
	AssertEqual(Desk["areas"].Length, Board.Widgets.Length, Desk["name"])
	for Index, Widget in Board.Widgets {
		At := WidgetBoard_Area(Widget, Screens)
		AssertEqual(Desk["areas"][Index], At.X . "," . At.Y . "," . At.W . "," . At.H, Desk["name"])
	}
	Needs := ""
	for Need in WidgetBoard_Needs(Board)
		Needs .= (A_Index == 1 ? "" : " ") . Need.What . ":" . Need.Days
	AssertEqual(Desk["needs"], Needs, Desk["name"])
	AssertEqual(Desk["is_live"], WidgetBoard_Shows(Board, "live"), Desk["name"])
}

_WidgetEngineTest_Round(Round) {
	Owner := WidgetOwner_Fresh(Round["start"])
	for Index, Step in Round["steps"] {
		Name := Round["name"] . ", step " . Index, Answer := ""
		switch Step["act"], true {
			case "due":
				for Need in WidgetOwner_Due(Owner, Step["now"], Step["typed"], Step["day"], Step["on"], Round["every"])
					Answer .= (A_Index == 1 ? "" : " ") . Need.What . ":" . Need.Days
			case "took":
				Answers := []
				loop Step["now"]
					Answers.Push([])
				WidgetOwner_Took(Owner, Answers)
			case "refused": WidgetOwner_Refused(Owner)
			case "page": Owner.HasPage := Step["now"] == 1
			case "share": Owner.IsShared := Step["now"] == 1
			case "hide": WidgetBoard_SetAll(Owner.Board, "hidden", String(Step["now"]))
			default: throw ValueError("Unknown step", -1, Step["act"])
		}
		AssertEqual(Step["answer"], Answer, Name)
		AssertEqual(Step["state"], Owner.Stats.State, Name)
		AssertEqual(Step["shown"], WidgetOwner_IsShown(Owner), Name)
	}
}

Test_DesktopWidgets_Engine() {
	global _SharedDir
	Document := JsonParse(FileRead(_SharedDir . "\tests\corpus\metrics\widget_vectors.json", "UTF-8"))
	Kept := [WidgetHostPorts.Texts, WidgetHostPorts.Shortcut, WidgetHostPorts.Application]
	WidgetHost_SetPorts(_WidgetEngineTest_Text.Bind(Document["texts"]), (Stored) => "<" . Stored . ">",
		(Stored) => "[" . Stored . "]")
	try {
		Stats := _WidgetEngineTest_Stats(Document)
		AssertTrue(Document["figures"].Length > 0 && Document["drawings"].Length > 0 && Document["desks"].Length > 0)
		for Case_ in Document["figures"] {
			Name := Case_["metric"] . " over " . Case_["days"]
			AssertEqual(Case_["value"], WidgetFigures_Value(WidgetFigures_Sum(Stats.Days, Case_["days"] - 1, 0),
				Case_["metric"]), Name)
			AssertEqual(Case_["change"], WidgetFigures_Change(Stats.Days, Case_["days"], Case_["metric"]), Name)
		}
		for Case_ in Document["weekdays"] {
			Averages := ""
			for Average in WidgetFigures_ByWeekday(Stats.Days, Case_["days"], Case_["metric"], Stats.Weekday)
				Averages .= (A_Index > 1 ? " " : "") . Average
			AssertEqual(Case_["averages"], Averages)
		}
		for Case_ in Document["records"] {
			Values := WidgetFigures_Candidates(Stats.Days, Case_["days"], Case_["metric"])
			AssertEqual(Case_["value"], WidgetFigures_Largest(Values), Case_["metric"])
			AssertEqual(Case_["back"], Values.Length - WidgetFigures_PlaceOfLargest(Values), Case_["metric"])
		}
		for Case_ in Document["runs"] {
			AssertEqual(Case_["run"], WidgetFigures_Run(Stats.Days, Case_["metric"], Case_["goal"]))
			AssertEqual(Case_["longest"], WidgetFigures_LongestRun(Stats.Days, Case_["metric"], Case_["goal"]))
		}
		for Case_ in Document["drawings"] {
			Stats.State := Case_["state"]
			Widget := WidgetBoard_Read("ergopti-widgets`t1`t0`t0`t1`n" . Case_["widget"] . "`n").Widgets[1]
			AssertEqual(Case_["drawing"], WidgetShapes_Json(WidgetBoard_Drawing(Widget, Stats, Case_["mirrored"])),
				Case_["widget"])
		}
		_WidgetEngineTest_Examples(Document)
		Stats.State := "ok"
		for Desk in Document["desks"]
			_WidgetEngineTest_Desk(Desk)
		AssertTrue(Document["rounds"].Length > 0)
		for Round in Document["rounds"]
			_WidgetEngineTest_Round(Round)
		AssertEqual(Document["page"]["state"],
			WidgetPage_State(WidgetBoard_Read(Document["page"]["file"]), Stats, false, "token", "changed"))
	} finally WidgetHost_SetPorts(Kept*)
}
Test("Desktop widgets: the engine answers the cases every system reads", Test_DesktopWidgets_Engine)
