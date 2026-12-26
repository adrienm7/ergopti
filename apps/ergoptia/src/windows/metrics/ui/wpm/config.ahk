; metrics/ui/wpm/config.ahk

; ==============================================================================
; MODULE: WPM Widget — Configuration Persistence
; DESCRIPTION:
; Startup loading and runtime saving of WPM widget settings: shared TOML
; constants (dimensions, colors, timings), per-user config (position,
; visibility, color mode, graph mode), and position-reset helpers.
;
; Split from metrics/ui/wpm/init.ahk; see that file for the full module overview.
; ==============================================================================





; =====================================
; =====================================
; ======= 8/ Config persistence =======
; =====================================
; =====================================

; Reads one required key of a parsed canon, or records it as missing.
; @param Cache {Map} ParseTomlFile() result.
; @param Section {String}
; @param Key {String}
; @param Missing {Array} Receives "[section] key" for every absent key.
; @returns The value, or 0 when absent.
_WPMWidget_Need(Cache, Section, Key, Missing) {
		Value := IniCacheGet(Cache, Section, Key)
		if (Value == "_" || Value == "") {
				Missing.Push("[" . Section . "] " . Key)
				return 0
		}
		return Value
}

; Reads one required timing, or records it as missing.
_WPMWidget_NeedTiming(Section, Key, Missing) {
		try return TimingsGet(Section, Key)
		catch as Err {
				Missing.Push("timings [" . Section . "] " . Key . " (" . Err.Message . ")")
				return 0
		}
}

; Builds scan code name → burst role from the canon's [typing_burst] and the
; physical-key registry, the index macOS and Linux build in
; _shared/metrics/engine/wpm/typing_keys.lua. A key absent from it is text.
; @param Canon {Map} The parsed wpm_widget constants.
; @param SharedRoot {String} The _shared folder (a test seam).
; @returns {Map}
WPMWidget_TypingBurstIndex(Canon, SharedRoot := unset) {
		global _SharedDir
		if !Canon.Has("typing_burst") || !(Canon["typing_burst"] is Map)
				throw ValueError("[typing_burst] is missing")
		Burst := Canon["typing_burst"]
		for _, Key in ["ending_groups", "modifier_codes", "neutral_codes", "level_codes"]
				if !Burst.Has(Key) || !(Burst[Key] is Array) || !Burst[Key].Length
						throw ValueError("[typing_burst]." . Key . " must be a non-empty list")
		Root := IsSet(SharedRoot) ? SharedRoot : _SharedDir
		RegistryPath := Root . "\layouts\data\keycodes\physical_keys.json"
		Registry := JsonParseShared(RegistryPath, FSReadStrict(RegistryPath))
		Ending := Map()
		for _, Group in Burst["ending_groups"]
				Ending[Group] := true
		Index := Map()
		for Code, Record in Registry["keys"]
				if Record is Map && Record.Has("ahk") && Record["ahk"] is String && Record.Has("group") && Ending.Has(Record["group"])
						Index[StrUpper(Record["ahk"])] := "ends"
		for _, Pair in [["modifier_codes", "modifier"], ["neutral_codes", "neutral"], ["level_codes", "level"]]
				for _, Code in Burst[Pair[1]] {
						if !Registry["keys"].Has(Code)
								throw ValueError("[typing_burst]." . Pair[1] . " names an unknown key " . Code)
						Index[StrUpper(Registry["keys"][Code]["ahk"])] := Pair[2]
				}
		return Index
}

; The role of a scan code in a burst: "ends", "modifier", "neutral", "level" or "" (text).
; @param Index {Map|Integer} From WPMWidget_TypingBurstIndex, 0 before the canon loads.
; @param Sc {Integer}
; @returns {String}
WPMWidget_BurstRole(Index, Sc) {
		if !(Index is Map)
				return ""
		Name := Format("SC{:03X}", Sc)
		return Index.Has(Name) ? Index[Name] : ""
}

; One key press that is not text by itself, the rule of activity.observe_key
; on macOS and Linux: a modifier waits for its release, any other key cancels
; that wait, and a shortcut or an ending key ends the burst.
; @param State {Object} Holds _lone_modifier, _last_break_ms and _last_input_ms (WPMWidget).
; @param Role {String} From WPMWidget_BurstRole.
; @param Sc {Integer}
; @param IsShortcut {Boolean}
; @param Now {Integer}
WPMWidget_BurstObserveKey(State, Role, Sc, IsShortcut, Now) {
		if Role == "modifier" {
				State._lone_modifier := Sc
				return
		}
		; Shift and AltGr type text: they never end a burst, and one pressed after a
		; Ctrl (the LCtrl Windows sends with AltGr) means that Ctrl was no lone tap.
		State._lone_modifier := 0
		if Role == "level"
				return
		; A correction, a new line or a Tab keeps a live burst going, never starts one.
		if IsShortcut || Role == "ends"
				State._last_break_ms := Now
		else if Role == "neutral" && State._last_input_ms != 0 && State._last_break_ms < State._last_input_ms
				State._last_input_ms := Max(State._last_input_ms, Now)
}

; A modifier released with no other key since its press ends the burst.
; @param State {Object}
; @param Sc {Integer}
; @param Now {Integer}
WPMWidget_BurstObserveKeyUp(State, Sc, Now) {
		if State._lone_modifier != 0 && State._lone_modifier == Sc {
				State._lone_modifier := 0
				State._last_break_ms := Now
		}
}

; Any physical pointer input newer than the last physical key — a single pixel
; of movement, a click, a wheel or touchpad scroll — ends the burst (TWD-2,
; decided by the maintainer on 2026-11-16). Both clocks count physical input
; only, so the driver's own cursor moves never hide the widget.
; @param MouseIdleMs {Integer} A_TimeIdleMouse.
; @param KeyboardIdleMs {Integer} A_TimeIdleKeyboard.
; @returns {Boolean}
WPMWidget_PointerEndsBurst(MouseIdleMs, KeyboardIdleMs) {
		return MouseIdleMs < KeyboardIdleMs
}

; Whether the pointer was used after the last key, by the physical idle clocks.
; Both grow with time, so the keyboard's is read first: a tick between the two
; reads can then only age the pointer. Read the other way round, it made equal
; clocks say the pointer moved, and hid the widget (wpm-idle-read-order).
; @param ReadKeyboard {Func} Test seam for A_TimeIdleKeyboard.
; @param ReadMouse {Func} Test seam for A_TimeIdleMouse.
; @returns {Boolean}
WPMWidget_PointerEndedBurst(ReadKeyboard := () => A_TimeIdleKeyboard, ReadMouse := () => A_TimeIdleMouse) {
	KeyboardIdleMs := ReadKeyboard.Call()
	return WPMWidget_PointerEndsBurst(ReadMouse.Call(), KeyboardIdleMs)
}

; Whether the burst ended after the last text: the widget then hides.
; @param LastInput {Integer} Tick of the last text, 0 when none.
; @param LastBreak {Integer} Tick of the last burst end, 0 when none.
; @returns {Boolean}
WPMWidget_BurstEnded(LastInput, LastBreak) {
		if !(LastBreak is Integer) || LastBreak == 0
				return false
		return !(LastInput is Integer) || LastBreak >= LastInput
}

; Whether the floating widget shows, the rule of the shared
; Model.widget_visible (TWD-2): during a typing burst only, so the last text
; is newer than the last burst end and the last pointer use and within the
; idle delay; a preview is the only exception. The speed is not read: the
; first text key shows « 0 » as on macOS and Linux, where the pill waited for
; a second key while the speed needs two (MET-18).
; @param TooltipUp {Boolean} A hotstring preview is shown.
; @param Now {Integer} A_TickCount.
; @param LastInput {Integer} Tick of the last text, 0 when none.
; @param LastBreak {Integer} Tick of the last burst end, 0 when none.
; @param PointerEnds {Boolean} From WPMWidget_PointerEndsBurst.
; @returns {Boolean}
WPMWidget_ShouldShow(TooltipUp, Now, LastInput, LastBreak, PointerEnds) {
		if TooltipUp
				return true
		if !(LastInput is Integer) || LastInput <= 0 || LastInput > Now
				return false
		return TickElapsed64(LastInput, Now) <= WPMWidgetConst.IDLE_HIDE_MS
				&& !PointerEnds && !WPMWidget_BurstEnded(LastInput, LastBreak)
}

; Reads _shared/metrics/data/wpm_widget/constants.toml — the canon macOS and Linux
; draw from too — and the timings registry into WPMWidgetConst. No key carries
; a copied default: one missing key keeps the widget off and names itself.
; @returns {Integer} true when every key was read.
WPMWidget_LoadSharedConst() {
		global _SharedDir
		wpm_c := ParseTomlFile(_SharedDir . "\metrics\data\wpm_widget\constants.toml")
		if !wpm_c.Count {
				LoggerError("WPMWidget", "_shared/metrics/data/wpm_widget/constants.toml not found — the widget stays off.")
				return false
		}
		Missing := []
		_hex := (s) => (SubStr(s, 1, 1) = "#") ? SubStr(s, 2) : s

		; [compact]
		WPMWidgetConst.W                := Integer(_WPMWidget_Need(wpm_c, "compact", "width", Missing))
		WPMWidgetConst.H                := Integer(_WPMWidget_Need(wpm_c, "compact", "height", Missing))
		WPMWidgetConst.H_NUMBER         := Integer(_WPMWidget_Need(wpm_c, "compact", "height_number", Missing))
		WPMWidgetConst.H_GAP            := Integer(_WPMWidget_Need(wpm_c, "compact", "height_gap", Missing))
		WPMWidgetConst.H_UNIT           := Integer(_WPMWidget_Need(wpm_c, "compact", "height_unit", Missing))
		WPMWidgetConst.NUMBER_FONT_SIZE := Integer(_WPMWidget_Need(wpm_c, "compact", "number_font_size", Missing))
		WPMWidgetConst.UNIT_FONT_SIZE   := Integer(_WPMWidget_Need(wpm_c, "compact", "unit_font_size", Missing))
		WPMWidgetConst.UNIT_DARKEN      := Float(_WPMWidget_Need(wpm_c, "compact", "unit_strip_darken_factor", Missing))
		WPMWidgetConst.CORNER_R         := Integer(_WPMWidget_Need(wpm_c, "compact", "corner_radius", Missing))
		WPMWidgetConst.EDGE_MARGIN      := Integer(_WPMWidget_Need(wpm_c, "compact", "edge_margin", Missing))

		; [graph]
		WPMWidgetConst.GRAPH_W            := Integer(_WPMWidget_Need(wpm_c, "graph", "width", Missing))
		WPMWidgetConst.GRAPH_H            := Integer(_WPMWidget_Need(wpm_c, "graph", "height", Missing))
		WPMWidgetConst.GRAPH_CORNER_R     := Integer(_WPMWidget_Need(wpm_c, "graph", "corner_radius", Missing))
		WPMWidgetConst.GRAPH_PAD          := Integer(_WPMWidget_Need(wpm_c, "graph", "padding", Missing))
		WPMWidgetConst.GRAPH_HISTORY      := Integer(_WPMWidget_Need(wpm_c, "graph", "history_samples", Missing))
		WPMWidgetConst.GRAPH_SCALE_MAX    := Integer(_WPMWidget_Need(wpm_c, "graph", "scale_max", Missing))
		WPMWidgetConst.GRAPH_LABEL_PX     := Integer(_WPMWidget_Need(wpm_c, "graph", "text_size", Missing))
		WPMWidgetConst.GRAPH_BG           := _hex(_WPMWidget_Need(wpm_c, "graph", "background", Missing))
		WPMWidgetConst.GRAPH_BG_ALPHA     := Float(_WPMWidget_Need(wpm_c, "graph", "background_alpha", Missing))
		WPMWidgetConst.GRAPH_BORDER       := _hex(_WPMWidget_Need(wpm_c, "graph", "border", Missing))
		WPMWidgetConst.GRAPH_BORDER_ALPHA := Float(_WPMWidget_Need(wpm_c, "graph", "border_alpha", Missing))
		WPMWidgetConst.GRAPH_BORDER_W     := Integer(_WPMWidget_Need(wpm_c, "graph", "border_width", Missing))
		WPMWidgetConst.GRAPH_LINE_W       := Integer(_WPMWidget_Need(wpm_c, "graph", "line_width", Missing))
		WPMWidgetConst.GRAPH_LINE_ALPHA   := Float(_WPMWidget_Need(wpm_c, "graph", "line_alpha", Missing))
		WPMWidgetConst.GRAPH_FILL_ALPHA   := Float(_WPMWidget_Need(wpm_c, "graph", "fill_alpha", Missing))
		WPMWidgetConst.GRAPH_TEXT         := _hex(_WPMWidget_Need(wpm_c, "graph", "text_color", Missing))

		; [colors] — without the leading '#', as AHK Gui colours take them
		WPMWidgetConst.COLOR_BG_MANUAL  := _hex(_WPMWidget_Need(wpm_c, "colors", "bg_manual", Missing))
		WPMWidgetConst.COLOR_BG_AI      := _hex(_WPMWidget_Need(wpm_c, "colors", "bg_ai", Missing))
		WPMWidgetConst.COLOR_BG_IDLE    := _hex(_WPMWidget_Need(wpm_c, "colors", "bg_idle", Missing))
		WPMWidgetConst.COLOR_TXT_ACTIVE := _hex(_WPMWidget_Need(wpm_c, "colors", "text_active", Missing))
		WPMWidgetConst.COLOR_TXT_IDLE   := _hex(_WPMWidget_Need(wpm_c, "colors", "text_idle", Missing))
		WPMWidgetConst.COLOR_FALLBACK   := _hex(_WPMWidget_Need(wpm_c, "colors", "fallback_accent", Missing))

		; [neutral_sources]
		Neutral := Map()
		if wpm_c.Has("neutral_sources") && (wpm_c["neutral_sources"] is Map) {
				for Name, IsNeutral in wpm_c["neutral_sources"]
						if IsNeutral
								Neutral[Name] := true
		}
		if !Neutral.Count
				Missing.Push("[neutral_sources]")
		WPMWidgetConst.NEUTRAL := Neutral

		; [position]
		WPMWidgetConst.STORE_PAIR := _WPMWidget_Need(wpm_c, "position", "storage_pair", Missing)
		WPMWidgetConst.STORE_SCALE := _WPMWidget_Need(wpm_c, "position", "storage_scale", Missing)

		; [edit] — placing and sizing the widget by hand (edit.ahk)
		WPMWidgetConst.EDIT_MIN_SCALE  := Float(_WPMWidget_Need(wpm_c, "edit", "min_scale", Missing))
		WPMWidgetConst.EDIT_MAX_SCALE  := Float(_WPMWidget_Need(wpm_c, "edit", "max_scale", Missing))
		WPMWidgetConst.EDIT_SCALE_STEP := Float(_WPMWidget_Need(wpm_c, "edit", "scale_step", Missing))
		WPMWidgetConst.EDIT_BAR_H      := Integer(_WPMWidget_Need(wpm_c, "edit", "bar_height", Missing))
		WPMWidgetConst.EDIT_BAR_MIN_W  := Integer(_WPMWidget_Need(wpm_c, "edit", "bar_min_width", Missing))
		WPMWidgetConst.EDIT_BAR_FONT   := Integer(_WPMWidget_Need(wpm_c, "edit", "bar_font_size", Missing))
		; The edit bar brings no colour of its own: wpm_widget_model.edit_style.
		WPMWidgetConst.EDIT_BAR_BG     := _hex(_WPMWidget_Need(wpm_c, "graph", "background", Missing))
		WPMWidgetConst.EDIT_BUTTON_BG  := _hex(_WPMWidget_Need(wpm_c, "colors", "bg_manual", Missing))
		WPMWidgetConst.EDIT_TEXT       := _hex(_WPMWidget_Need(wpm_c, "colors", "text_active", Missing))
		WPMWidgetConst.SIM_CENTER_WPM  := Float(_WPMWidget_Need(wpm_c, "edit", "simulation_center_wpm", Missing))
		WPMWidgetConst.SIM_SWING_WPM   := Float(_WPMWidget_Need(wpm_c, "edit", "simulation_swing_wpm", Missing))
		WPMWidgetConst.SIM_PERIOD_S    := Float(_WPMWidget_Need(wpm_c, "edit", "simulation_period_s", Missing))

		; [transparency]
		WPMWidgetConst.ALPHA_ACTIVE := Integer(_WPMWidget_Need(wpm_c, "transparency", "alpha_active", Missing))
		WPMWidgetConst.ALPHA_IDLE   := Integer(_WPMWidget_Need(wpm_c, "transparency", "alpha_idle", Missing))

		; [menubar] — the notification-area readout
		WPMWidgetConst.MENUBAR_ALPHA      := Float(_WPMWidget_Need(wpm_c, "menubar", "background_alpha", Missing))
		WPMWidgetConst.MENUBAR_TEXT       := _hex(_WPMWidget_Need(wpm_c, "menubar", "text_color", Missing))
		WPMWidgetConst.MENUBAR_NEUTRAL_BG := _hex(_WPMWidget_Need(wpm_c, "menubar", "neutral_background", Missing))
		WPMWidgetConst.ICON_FONT_RATIO      := Float(_WPMWidget_Need(wpm_c, "menubar", "icon_font_ratio", Missing))
		WPMWidgetConst.ICON_INSET_RATIO     := Float(_WPMWidget_Need(wpm_c, "menubar", "icon_inset_ratio", Missing))
		WPMWidgetConst.ICON_RADIUS_RATIO    := Float(_WPMWidget_Need(wpm_c, "menubar", "icon_radius_ratio", Missing))
		WPMWidgetConst.ICON_MIN_WIDTH_SCALE := Float(_WPMWidget_Need(wpm_c, "menubar", "icon_min_width_scale", Missing))
		WPMWidgetConst.ICON_DIGIT_GAP_RATIO := Float(_WPMWidget_Need(wpm_c, "menubar", "icon_digit_gap_ratio", Missing))

		; [typing_burst] — the keys that end, keep or never start a burst (TWD-2).
		try WPMWidgetConst.BURST := WPMWidget_TypingBurstIndex(wpm_c)
		catch as BurstErr
				Missing.Push("[typing_burst] (" . BurstErr.Message . ")")

		; Timings, from the registry every driver reads.
		WPMWidgetConst.IDLE_HIDE_MS        := _WPMWidget_NeedTiming("ui", "wpm_widget_idle_hide_ms", Missing)
		WPMWidgetConst.COLOR_HOLD_MS       := _WPMWidget_NeedTiming("ui", "wpm_color_hold_ms", Missing)
		WPMWidgetConst.TICK_MS             := _WPMWidget_NeedTiming("ui", "wpm_widget_update_ms", Missing)
		WPMWidgetConst.MENUBAR_TICK_MS     := _WPMWidget_NeedTiming("ui", "wpm_menubar_update_ms", Missing)
		WPMWidgetConst.WINDOW_MS           := _WPMWidget_NeedTiming("keystats", "wpm_window_ms", Missing)
		WPMWidgetConst.WPM_MIN_DURATION_MS := _WPMWidget_NeedTiming("keystats", "wpm_min_duration_ms", Missing)
		WPMWidgetConst.IDLE_RESET_MS       := _WPMWidget_NeedTiming("keystats", "wpm_idle_reset_ms", Missing)

		if Missing.Length {
				Names := ""
				for _, Name in Missing
						Names .= (Names == "" ? "" : ", ") . Name
				LoggerError("WPMWidget", "The WPM canon is missing {1} — the widget stays off.", Names)
				return false
		}
		LoggerDone("WPMWidget", "Shared constants loaded (W={1} H={2} graph={3}x{4} tick={5}ms).",
				WPMWidgetConst.W, WPMWidgetConst.H, WPMWidgetConst.GRAPH_W, WPMWidgetConst.GRAPH_H,
				WPMWidgetConst.TICK_MS)
		return true
}


; Reads one [metrics] widget boolean. An absent key takes its manifest default,
; never a local false: the manifest is the single owner of the shipped answer.
_WPMWidget_ConfigBoolean(Raw, Key) {
	if (Raw is String) && Raw == "_" {
		Default := ManifestDefaultFor("metrics." . Key)
		if !(Default is Integer) || (Default != 0 && Default != 1)
			throw TypeError("WPM manifest default must be a boolean", -1, Key)
		return Default == 1
	}
	if !(Raw is Integer) || (Raw != 0 && Raw != 1)
		throw TypeError("WPM config value must be a TOML boolean", -1, Key)
	return Raw == 1
}

_WPMWidget_RectCenterIsOnScreen(X, Y, Width, Height, WorkAreas) {
	CenterX := X + Width / 2
	CenterY := Y + Height / 2
	for _, Area in WorkAreas {
		if (CenterX >= Area.Left && CenterX < Area.Right
				&& CenterY >= Area.Top && CenterY < Area.Bottom)
			return true
	}
	return false
}

_WPMWidget_CurrentWorkAreas() {
	Areas := []
	Loop MonitorGetCount() {
		MonitorGetWorkArea(A_Index, &Left, &Top, &Right, &Bottom)
		Areas.Push({ Left: Left, Top: Top, Right: Right, Bottom: Bottom })
	}
	if Areas.Length == 0
		throw Error("Windows reported no monitor work area for the WPM widget")
	return Areas
}

; Only the legacy pair is the automatic-position sentinel. A single -1 can
; be a real coordinate on a monitor to the left or above the primary screen.
_WPMWidget_IsAutoPosition(X, Y) => X == -1 && Y == -1

; The saved position is read from the Storage port, never from config.toml:
; it is where the user left the widget, not a preference. StoreFn(Key) is
; injectable for tests and returns "_" for an absent key.
_WPMWidget_StoreGet(Key) => ST_Get(Key, "_")

; Called once at startup, whether Metrics is on or off: SaveFullConfig writes the
; three widget booleans back, so they must hold the user's or the manifest's
; answer rather than the class placeholders.
WPMWidget_LoadConfig(Cache, WorkAreas := unset, StoreFn := 0) {
		if !WPMWidget_LoadSharedConst() {
				WPMWidget.visible := false
				return
		}
		raw_vis    := IniCacheGet(Cache, "metrics", WPMWidgetConst.CFG_VISIBLE)
		Store      := HasMethod(StoreFn, "Call") ? StoreFn : _WPMWidget_StoreGet
		raw_pair   := Store.Call(WPMWidgetConst.STORE_PAIR)
		raw_x      := (raw_pair is Array && raw_pair.Length == 2) ? raw_pair[1] : "_"
		raw_y      := (raw_pair is Array && raw_pair.Length == 2) ? raw_pair[2] : "_"
		raw_scale  := Store.Call(WPMWidgetConst.STORE_SCALE)
		raw_colors := IniCacheGet(Cache, "metrics", WPMWidgetConst.CFG_COLORS)
		raw_graph  := IniCacheGet(Cache, "metrics", WPMWidgetConst.CFG_GRAPH)
		Visible := _WPMWidget_ConfigBoolean(raw_vis, WPMWidgetConst.CFG_VISIBLE)
		UseColors := _WPMWidget_ConfigBoolean(raw_colors, WPMWidgetConst.CFG_COLORS)
		ShowGraph := _WPMWidget_ConfigBoolean(raw_graph, WPMWidgetConst.CFG_GRAPH)

		; A saved size inside the canon's bounds, else the default (0); a value
		; that is no number (corrupt, hand-edited) reads as no saved size.
		UserScale := IsNumber(raw_scale) ? WPMWidget_ClampScale(raw_scale) : 0
		Scale := UserScale > 0 ? UserScale : 1.0

		; Position is one atomic configuration value: accepting X while blindly
		; converting a malformed Y throws during boot after other input subsystems
		; are already live. Retain the class defaults unless BOTH coordinates are
		; explicitly present and integer-shaped.
		if (raw_x != "_" && raw_x != "" && IsInteger(raw_x)
				&& raw_y != "_" && raw_y != "" && IsInteger(raw_y)) {
				SavedX := Integer(raw_x)
				SavedY := Integer(raw_y)
				SurfaceX := ShowGraph
					? SavedX + (WPMWidgetConst.W - WPMWidgetConst.GRAPH_W) * Scale : SavedX
				SurfaceY := ShowGraph
					? SavedY + (WPMWidgetConst.H - WPMWidgetConst.GRAPH_H) * Scale : SavedY
				SurfaceW := (ShowGraph ? WPMWidgetConst.GRAPH_W : WPMWidgetConst.W) * Scale
				SurfaceH := (ShowGraph ? WPMWidgetConst.GRAPH_H : WPMWidgetConst.H) * Scale
				; Saved coordinates may belong to a monitor that was disconnected.
				; Validate the actual mode-specific surface against every current work
				; area. Requiring its centre to remain on-screen leaves a substantial,
				; draggable portion visible without rejecting legitimate negative
				; coordinates on monitors placed left or above the primary display.
				CurrentAreas := IsSet(WorkAreas)
					? WorkAreas : _WPMWidget_CurrentWorkAreas()
				if _WPMWidget_RectCenterIsOnScreen(SurfaceX, SurfaceY,
						SurfaceW, SurfaceH, CurrentAreas) {
						WPMWidget.pos_x := SavedX
						WPMWidget.pos_y := SavedY
				}
		}
		WPMWidget.user_scale := UserScale
		WPMWidget.use_colors := UseColors
		WPMWidget.show_graph := ShowGraph
		WPMWidget.visible := Visible
		LoggerDone("WPMWidget", "Config loaded — raw_vis=[{1}] visible={2}, x={3}, y={4}, colors={5}, graph={6}.",
				raw_vis, WPMWidget.visible, WPMWidget.pos_x, WPMWidget.pos_y,
				WPMWidget.use_colors, WPMWidget.show_graph)
}

_WPMWidget_SaveBuilt(BuildFn, Operation, WriterFn := 0, NotifyFn := 0) {
	global ConfigurationFile
	Committed := ConfigCommitBuilt(ConfigurationFile, Operation, BuildFn,
		WriterFn, NotifyFn)
	return (Committed is Integer) && Committed == 1
}

; Publication stays inside the gateway's short Critical window. Direct callers
; own only GUI effects after the durable configuration and live state agree.
_WPMWidget_PublishVisibleCandidate(TargetVisible) {
	WPMWidget.visible := TargetVisible
}

_WPMWidget_PublishDisplayCandidate(TargetColors, TargetGraph) {
	WPMWidget.use_colors := TargetColors
	WPMWidget.show_graph := TargetGraph
}

_WPMWidget_BuildVisibleCandidate(HasVisible, Visible) {
	TargetVisible := HasVisible ? !!Visible : WPMWidget.visible
	PublishFn := _WPMWidget_PublishVisibleCandidate.Bind(TargetVisible)
	return { updates: [
		{ Section: "metrics", Key: WPMWidgetConst.CFG_VISIBLE, Value: TargetVisible },
	], publish: PublishFn }
}

_WPMWidget_BuildVisibleToggleCandidate() {
	return _WPMWidget_BuildVisibleCandidate(true, !WPMWidget.visible)
}

WPMWidget_SaveVisible(Visible := unset, WriterFn := 0, NotifyFn := 0) {
	HasVisible := IsSet(Visible)
	VisibleValue := false
	if HasVisible
		VisibleValue := Visible
	BuildFn := _WPMWidget_BuildVisibleCandidate.Bind(HasVisible, VisibleValue)
	return _WPMWidget_SaveBuilt(BuildFn, "widget visibility", WriterFn, NotifyFn)
}

WPMWidget_ToggleVisibleConfig(WriterFn := 0, NotifyFn := 0) {
	return _WPMWidget_SaveBuilt(_WPMWidget_BuildVisibleToggleCandidate,
		"widget visibility", WriterFn, NotifyFn)
}

WPMWidget_Toggle(WriterFn := 0, NotifyFn := 0, ShowFn := 0, HideFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return WPMWidget_Toggle(WriterFn, NotifyFn, ShowFn, HideFn)
		finally Critical(InheritedCritical)
	}
	if !WPMWidget_ToggleVisibleConfig(WriterFn, NotifyFn)
		return false
	if WPMWidget.visible {
		if HasMethod(ShowFn, "Call")
			ShowFn.Call()
		else
			WPMWidget_Show()
	} else {
		if HasMethod(HideFn, "Call")
			HideFn.Call()
		else
			WPMWidget_Hide()
	}
	return true
}

_WPMWidget_StoreSet(Key, Value) => ST_Set(Key, Value)

; A publication receipt is opaque: a successor which acknowledges the same
; coordinates still retires the older writer's right to compensate them.
_WPMWidget_PositionAuthority(Replacement := unset) {
	static State := {active: 0, published: 0}
	if IsSet(Replacement)
		State := Replacement
	return State
}

; Pure memory admission only. Storage and notification remain outside Critical.
_WPMWidget_PositionOwnerIsCurrent(State, Token) {
	global STORAGE_REG_BASE
	PreviousCritical := Critical("On")
	try return State == _WPMWidget_PositionAuthority() && State.active == Token
		&& WPMWidgetConst.STORE_PAIR == Token.key
		&& (!Token.native || STORAGE_REG_BASE == Token.storagePath)
	finally Critical(PreviousCritical)
}

; Stores both coordinates as one [x, y] value and publishes RAM only after its
; ACK, so the stored pair is always one that some caller asked for (WCF-001).
; The optional publication receipt is used by the enclosing config operation.
_WPMWidget_StorePosition(TargetX := unset, TargetY := unset, StoreFn := 0, NotifyFn := 0,
		&PublishedReceipt := 0, ExpectedPublication := unset) {
	global STORAGE_REG_BASE
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return _WPMWidget_StorePosition(TargetX?, TargetY?, StoreFn, NotifyFn,
			&PublishedReceipt, ExpectedPublication?)
		finally Critical(InheritedCritical)
	}
	PublishedReceipt := 0
	Store := HasMethod(StoreFn, "Call") ? StoreFn : _WPMWidget_StoreSet
	PreviousCritical := Critical("On")
	try {
		State := _WPMWidget_PositionAuthority()
		; The native write and its publication form one owned operation. A
		; reentrant contender cannot publish its pair under this writer's ACK.
		if State.active != 0
			return false
		if IsSet(ExpectedPublication) && (!(ExpectedPublication is Object) || State.active != 0
				|| State.published != ExpectedPublication
				|| WPMWidget.pos_x != ExpectedPublication.x || WPMWidget.pos_y != ExpectedPublication.y
				|| WPMWidgetConst.STORE_PAIR != ExpectedPublication.key
				|| (ExpectedPublication.native && STORAGE_REG_BASE != ExpectedPublication.storagePath))
			return false
		PreviousX := WPMWidget.pos_x, PreviousY := WPMWidget.pos_y
		if !IsSet(TargetX)
			TargetX := PreviousX
		if !IsSet(TargetY)
			TargetY := PreviousY
		Token := {x: TargetX, y: TargetY, previousX: PreviousX, previousY: PreviousY,
			key: WPMWidgetConst.STORE_PAIR, native: !HasMethod(StoreFn, "Call"), storagePath: STORAGE_REG_BASE}
		State.active := Token
	} finally Critical(PreviousCritical)
	try {
		; One value holds the pair: the registry replaces it whole or not at all,
		; so a refusal leaves the previous pair and needs no compensation.
		Stored := false
		try Stored := (Store.Call(Token.key, [TargetX, TargetY]) == true)
		if !_WPMWidget_PositionOwnerIsCurrent(State, Token)
			return false
		if !Stored {
			; Retire before diagnostics/notification, which may legitimately
			; publish a new position and receive its ACK.
			PreviousCritical := Critical("On")
			try {
				if State.active == Token
					State.active := 0
			} finally Critical(PreviousCritical)
			return ConfigReportPersistenceFailure("widget position", NotifyFn,
				"the position store refused the write")
		}
		PreviousCritical := Critical("On")
		try {
			if !_WPMWidget_PositionOwnerIsCurrent(State, Token)
				return false
			WPMWidget.pos_x := TargetX, WPMWidget.pos_y := TargetY
			State.published := Token
			PublishedReceipt := Token
		} finally Critical(PreviousCritical)
		return true
	} finally {
		PreviousCritical := Critical("On")
		try {
			if State.active == Token
				State.active := 0
		} finally Critical(PreviousCritical)
	}
}

WPMWidget_SavePosition(X := unset, Y := unset, StoreFn := 0, NotifyFn := 0) {
	return _WPMWidget_StorePosition(X?, Y?, StoreFn, NotifyFn)
}

; Resets the widget to its default place and size: bottom-right, as tall as a
; bottom taskbar. The place is stored, the saved size deleted.
WPMWidget_ResetPosition(StoreFn := 0, NotifyFn := 0, DefaultPosFn := 0,
		ShowPosFn := 0, MoveFn := 0) {
	InheritedCritical := A_IsCritical
	if InheritedCritical {
		Critical("Off")
		try return WPMWidget_ResetPosition(StoreFn, NotifyFn, DefaultPosFn,
			ShowPosFn, MoveFn)
		finally Critical(InheritedCritical)
	}
	if HasMethod(DefaultPosFn, "Call") {
		DefaultPos := DefaultPosFn.Call()
		def_x := DefaultPos.x
		def_y := DefaultPos.y
	} else {
		; The default size first: the default place is computed for it.
		if WPMWidget.user_scale > 0 {
			if !_WPMWidget_StoreScale(0)
				return false
			WPMWidget.user_scale := 0
			_WPMWidget_Resize(WPMWidget_EffectiveScale())
		}
		WPMWidget_DefaultPos(&def_x, &def_y)
	}
	if !WPMWidget_SavePosition(def_x, def_y, StoreFn, NotifyFn)
		return false
	if WPMWidget.visible {
		if HasMethod(ShowPosFn, "Call") {
			ShowPos := ShowPosFn.Call()
			show_x := ShowPos.x
			show_y := ShowPos.y
		} else
			WPMWidget_ShowPos(&show_x, &show_y)
		gui_ref := WPMWidget.show_graph ? WPMWidget._graph_gui : WPMWidget._gui
		if gui_ref {
			try {
				if HasMethod(MoveFn, "Call")
					MoveFn.Call(gui_ref, show_x, show_y)
				else
					gui_ref.Move(show_x, show_y)
			}
		}
	}
	return true
}

_WPMWidget_BuildDisplayCandidate(HasColors, Colors, HasGraph, Graph) {
	TargetColors := HasColors ? !!Colors : WPMWidget.use_colors
	TargetGraph := HasGraph ? !!Graph : WPMWidget.show_graph
	PublishFn := _WPMWidget_PublishDisplayCandidate.Bind(TargetColors,
		TargetGraph)
	return { updates: [
		{ Section: "metrics", Key: WPMWidgetConst.CFG_COLORS, Value: TargetColors },
		{ Section: "metrics", Key: WPMWidgetConst.CFG_GRAPH, Value: TargetGraph },
	], publish: PublishFn }
}

; Saves the two display preferences. A graph change also moves the saved anchor
; (a new position, or -1 for the default), stored first and put back when the
; configuration refuses, so the pair of stores never disagree with config.toml.
WPMWidget_SaveConfig(Colors := unset, Graph := unset, X := unset, Y := unset,
		WriterFn := 0, NotifyFn := 0, StoreFn := 0) {
	HasColors := IsSet(Colors)
	HasGraph := IsSet(Graph)
	Moves := IsSet(X) || IsSet(Y)
	if Moves && !_WPMWidget_StorePosition(X?, Y?, StoreFn, NotifyFn, &PositionReceipt)
		return false
	BuildFn := _WPMWidget_BuildDisplayCandidate.Bind(
		HasColors, HasColors ? Colors : false,
		HasGraph, HasGraph ? Graph : false)
	if _WPMWidget_SaveBuilt(BuildFn, "widget display settings", WriterFn, NotifyFn)
		return true
	if Moves
		_WPMWidget_StorePosition(PositionReceipt.previousX, PositionReceipt.previousY,
			StoreFn, (*) => 0, , PositionReceipt)
	return false
}

_WPMWidget_BuildDisplayToggleCandidate(Field) {
	switch Field {
	case "colors":
		return _WPMWidget_BuildDisplayCandidate(true,
			!WPMWidget.use_colors, false, false)
	case "graph":
		return _WPMWidget_BuildDisplayCandidate(false, false,
			true, !WPMWidget.show_graph)
	default:
		throw ValueError("Unknown WPM display toggle field: " . Field)
	}
}

WPMWidget_ToggleColorsConfig(WriterFn := 0, NotifyFn := 0) {
	BuildFn := _WPMWidget_BuildDisplayToggleCandidate.Bind("colors")
	return _WPMWidget_SaveBuilt(BuildFn, "widget display settings",
		WriterFn, NotifyFn)
}

; The graph mode has another footprint, so the saved anchor goes back to the
; default (-1) with it. The anchor is stored first and put back when the
; configuration refuses.
WPMWidget_ToggleGraphConfig(WriterFn := 0, NotifyFn := 0, StoreFn := 0) {
	if !_WPMWidget_StorePosition(-1, -1, StoreFn, NotifyFn, &PositionReceipt)
		return false
	BuildFn := _WPMWidget_BuildDisplayToggleCandidate.Bind("graph")
	if _WPMWidget_SaveBuilt(BuildFn, "widget display settings", WriterFn, NotifyFn)
		return true
	_WPMWidget_StorePosition(PositionReceipt.previousX, PositionReceipt.previousY,
			StoreFn, (*) => 0, , PositionReceipt)
	return false
}
