; metrics/engine/view/widgets/widget_desk.ahk

; ==============================================================================
; MODULE: Desktop Widgets, Their Desk (Windows)
; DESCRIPTION:
; Keeps the widgets on the desktop: reads the statistics for them, hands each drawing
; to the painter, follows the mouse and the screens, and writes where they are. The
; twin of common/metrics/engine/view/widgets/widget_desk.lua, over the same engine and the
; same cases (common/tests/corpus/metrics/widget_vectors.json, "desk_turns").
;
; FEATURES & RATIONALE:
; 1. A window is painted again only when its drawing, its colors or its place changed.
; 2. A widget whose window fails is left out until the next change and said once in the
;    log; the others stay, and nothing here is on the way of a key.
; 3. The places are kept as they were asked. A screen that is unplugged sends its
;    widgets to another one, and they are back when it is.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include widgets.ahk

class WidgetDeskOwner {
	Shown := Map()
	Held := 0
	Page := 0
	Appearance := "light"
	NextWatch := 0
	NextLook := 0
	NextLive := 0
	; What the widgets were drawn from the last time, and how many reads were made.
	Drawn := ""
	Reads := 0
	; Where the page goes, and how many times it was told to.
	Target := ""
	Aims := 0

	/**
	 * @param {Map} Ports read () -> text kept, write (Text) -> Boolean, screens () -> Array of { Name, Area, Zoom },
	 *   show (Id, Spec), close (Id), appearance () -> "light", "dark" or "contrast", is_on () -> Boolean, enable () turns the statistics on,
	 *   query (Needs, Today, Done), Done taking the rows, 0 when unreadable or "canceled", typed () -> a mark of the history,
	 *   live () -> Integer,
	 *   letters () -> Map, KeyboardEvent.code -> text or Map("dead", text), is_shared () -> Boolean, language () -> String, now_ms () -> Integer, today () -> Array of day, weekday.
	 * @param {Map} Timings read_ms, watch_ms, live_ms.
	 * @param {Func} OnChange Called when the menu has another tick to draw.
	 */
	__New(Ports, Timings, OnChange) {
		for Name in WidgetCatalogue_Ports()
			if !HasMethod(Ports[Name], "Call")
				throw TypeError("The desk of the widgets needs its " . Name . " port.")
		this.Ports := Ports
		this.Timings := Timings
		this.OnChange := OnChange
		this.Owner := WidgetOwner_Fresh(Ports["read"].Call())
		this.Told := this.Ticks()
	}

	; What the menu ticks.
	Ticks() => this.IsVisible() . this.IsLocked()

	; Reads what the widgets need, when it is time to.
	Read(Now) {
		Today := this.Ports["today"].Call()
		this.Owner.Stats.Weekday := Today[2]
		Needs := WidgetOwner_Due(this.Owner, Now, this.Ports["typed"].Call(), Today[1], this.Ports["is_on"].Call(),
			this.Timings["read_ms"])
		if Needs.Length
			this.Ports["query"].Call(Needs, Today[1], (Answers) => this.Took(Answers))
	}

	; Asks what the keys type, for the widget that shows it alone, no more often than the
	; statistics are read: another layout may have been chosen since.
	Look(Now) {
		if Now < this.NextLook || !WidgetOwner_ShowsLetters(this.Owner)
			return
		this.NextLook := Now + this.Timings["read_ms"]
		Typed := this.Ports["letters"].Call()
		Letters := []
		for Key in WidgetCatalogue_Keys() {
			Code := StrSplit(Key, " ")[1]
			Cell := Typed.Get(Code, "")
			if Cell is Map
				Cell := Cell["dead"]
			if Trim(Cell) != ""
				Letters.Push(Code . " " . Cell)
		}
		this.Owner.Stats.Letters := Letters
	}

	; Keeps what a read brought.
	Took(Answers) {
		if Answers is Array {
			WidgetOwner_Took(this.Owner, Answers)
		} else if Answers == "canceled" {
			; The driver was paused, or the history deleted, during the read: the next turn asks again.
			this.Owner.IsReading := false
			this.Owner.WasRead := false
			return
		} else {
			LoggerWarn("Widgets", "The statistics could not be read for the widgets.")
			WidgetOwner_Refused(this.Owner)
		}
		this.Reads += 1
		this.Draw()
		this.Tell()
	}

	; Closes the windows of the widgets that are not in a set.
	CloseOthers(Kept) {
		Gone := []
		for Id in this.Shown
			if !Kept.Has(Id)
				Gone.Push(Id)
		for Id in Gone {
			this.Shown.Delete(Id)
			this.Ports["close"].Call(Id)
		}
	}

	; Whether the language of the interface is written from right to left.
	IsMirrored() {
		return WidgetCatalogue_IsMirrored(StrLower(StrSplit(this.Ports["language"].Call(), ["-", "_"])[1]))
	}

	; Hands a widget to the painter, unless nothing of it changed.
	Show(Widget, Screens) {
		Drawing := WidgetBoard_Drawing(Widget, this.Owner.Stats, this.IsMirrored())
		Area := WidgetBoard_Area(Widget, Screens)
		Ground := WidgetBoard_Ground(Widget, this.Appearance)
		Locked := this.Owner.Board.Locked, Discreet := this.Owner.Board.Discreet
		Mark := WidgetShapes_Json(Drawing)
		for Part in [this.Appearance, Widget.Hue, Ground, Area.X, Area.Y, Area.W, Area.H, Widget.Above, Locked, Discreet]
			Mark .= "`n" . Part
		if this.Shown.Get(Widget.Id, "") == Mark
			return
		this.Shown[Widget.Id] := Mark
		try this.Ports["show"].Call(Widget.Id, { Drawing: Drawing, Area: Area, Ground: Ground,
			Colors: WidgetBoard_Colors(Widget, this.Appearance), Above: Widget.Above, Locked: Locked, Discreet: Discreet,
			Zoom: Area.W / Drawing.W, Grip: WidgetCatalogue_Grip() })
		catch as Err
			LoggerError("Widgets", "The widget {1} cannot be shown: {2}.", Widget.Kind, Err.Message)
	}

	; What the widgets are drawn from, the live speed aside: DrawLive follows it.
	Source(Screens) {
		Stats := this.Owner.Stats
		Out := this.Reads . "`n" . Stats.State . "`n" . Stats.Weekday . "`n" . WidgetOwner_IsShown(this.Owner) . "`n"
			. this.Appearance . "`n" . this.Ports["language"].Call() . "`n" . WidgetBoard_Text(this.Owner.Board)
		for Line in Stats.Letters
			Out .= "`n" . Line
		for Screen in Screens {
			Area := Screen.Area
			Out .= "`n" . Screen.Name . "," . Screen.Zoom . "," . Area.X . "," . Area.Y . "," . Area.W . "," . Area.H
		}
		return Out
	}

	; Shows every widget as it is now, or none when they are hidden. A turn after which
	; nothing changed computes no drawing.
	Draw() {
		Kept := Map(), Screens := this.Ports["screens"].Call()
		Source := this.Source(Screens)
		if this.Drawn == Source
			return
		this.Drawn := Source
		if Screens.Length && WidgetOwner_IsShown(this.Owner)
			for Widget in this.Owner.Board.Widgets {
				Kept[Widget.Id] := true
				if this.Held != Widget.Id
					this.Show(Widget, Screens)
			}
		this.CloseOthers(Kept)
	}

	; Shows the live speed again, alone.
	DrawLive() {
		Speed := this.Ports["live"].Call()
		if Speed == this.Owner.Stats.Live
			return
		this.Owner.Stats.Live := Speed
		Screens := this.Ports["screens"].Call()
		if !Screens.Length || !WidgetOwner_IsShown(this.Owner)
			return
		for Widget in this.Owner.Board.Widgets
			if this.Held != Widget.Id && WidgetChoices_Kind(Widget.Kind).Needs == "live"
				this.Show(Widget, Screens)
	}

	; Whether anything has to run.
	IsNeeded() => WidgetOwner_IsNeeded(this.Owner)

	; Whether a widget shows the speed as it is typed.
	IsLive() => this.IsNeeded() && WidgetBoard_Shows(this.Owner.Board, "live")

	; One turn: cheap unless something is due.
	Tick() {
		if !this.IsNeeded()
			return
		Now := this.Ports["now_ms"].Call()
		if Now >= this.NextLive {
			this.NextLive := Now + this.Timings["live_ms"]
			if WidgetBoard_Shows(this.Owner.Board, "live")
				this.DrawLive()
		}
		if Now < this.NextWatch
			return
		this.NextWatch := Now + this.Timings["watch_ms"]
		this.Owner.IsShared := this.Owner.Board.Discreet && this.Ports["is_shared"].Call()
		this.Appearance := this.Ports["appearance"].Call()
		this.Read(Now)
		this.Look(Now)
		this.Draw()
	}

	; Writes the widgets and shows them as they are now.
	; @returns {Boolean} Whether they were written.
	Keep() {
		Written := this.Ports["write"].Call(WidgetBoard_Text(this.Owner.Board))
		if !Written
			LoggerError("Widgets", "The widgets could not be written: they are lost when the program stops.")
		this.NextWatch := 0, this.NextLook := 0
		if this.IsNeeded()
			this.Tick()
		else
			this.Draw()
		if this.Told != this.Ticks() {
			this.Told := this.Ticks()
			this.OnChange.Call()
		}
		return Written
	}

	; Carries out what the page asked.
	; @returns {String} What happened, "" for nothing.
	Act(Action, Id, Field, Value) {
		if Action == "enable" {
			this.Ports["enable"].Call()
			this.NextWatch := 0
			this.Tick()
			return ""
		}
		Screens := this.Ports["screens"].Call()
		if !Screens.Length
			return ""
		Done := WidgetPage_Act(this.Owner.Board, Action, Id, Field, Value, Screens)
		if Done != "" && Done != "full"
			this.Keep()
		return Done
	}

	; Turns over a choice that holds for all the widgets.
	; @param {String} Field "hidden" or "locked".
	; @returns {Boolean} Whether it holds now.
	Toggle(Field) {
		Board := this.Owner.Board
		WidgetBoard_SetAll(Board, Field, Board.%Field% ? "0" : "1")
		this.Keep()
		this.Tell()
		return Board.%Field%
	}

	; Whether the widgets are kept where they are.
	IsLocked() => this.Owner.Board.Locked

	; Says what the page brings under the eyes when it opens, or now when it is open.
	; @param {String} Target "gallery", "settings", or the number of a widget.
	Aim(Target) {
		this.Target := Target, this.Aims += 1
		this.Tell()
	}

	; Takes a widget away.
	Remove(Id) {
		this.Act("remove", Id, "", "")
		this.Tell()
	}

	HasWidgets() => this.Owner.Board.Widgets.Length > 0

	; Whether the user has widgets and lets them be seen.
	IsVisible() => this.HasWidgets() && !this.Owner.Board.Hidden

	; What the page draws, as JSON.
	State(Session, Notice) => WidgetPage_State(this.Owner.Board, this.Owner.Stats, this.IsMirrored(), Session, Notice)

	; Follows the page: Tell is called at each change while it is open, 0 once it is closed.
	Follow(Tell) {
		this.Page := Tell
		this.Owner.HasPage := IsObject(Tell)
		this.NextWatch := 0, this.NextLook := 0
		this.Tick()
	}

	; Tells the page that something changed.
	Tell() {
		if IsObject(this.Page)
			this.Page.Call()
	}

	; Where a widget goes while the mouse moves it.
	; @returns {Object|Integer} { X, Y, W, H }, 0 when it stays.
	Moving(Id, X, Y) {
		Widget := WidgetBoard_Find(this.Owner.Board, Id)
		if !Widget || this.Owner.Board.Locked
			return 0
		this.Held := Id
		return WidgetBoard_Moving(this.Owner.Board, Widget, X, Y, this.Ports["screens"].Call())
	}

	; Keeps where the mouse left a widget.
	Dropped(Id, X, Y) {
		At := this.Moving(Id, X, Y)
		this.Held := 0
		if !At
			return
		WidgetBoard_Dropped(WidgetBoard_Find(this.Owner.Board, Id), At, this.Ports["screens"].Call())
		if this.Shown.Has(Id)
			this.Shown[Id] := ""
		this.Drawn := ""
		this.Keep()
	}

	; Gives a widget the size its kind has that is the nearest to the one the mouse draws.
	Stretched(Id, W, H) {
		Widget := WidgetBoard_Find(this.Owner.Board, Id)
		if !Widget || this.Owner.Board.Locked
			return
		if WidgetBoard_Stretched(Widget, W, H, this.Ports["screens"].Call()) {
			this.Keep()
			this.Tell()
		}
	}
}
