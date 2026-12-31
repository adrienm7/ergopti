; metrics/ui/wpm/display.ahk

; ==============================================================================
; MODULE: WPM Widget — Display Engine
; DESCRIPTION:
; Constants, module state, ring-buffer helpers, color-resolution utilities,
; default-position helpers, and the show/hide/tick rendering loop for the
; real-time WPM widget. This file owns everything that drives what the user
; sees on screen; configuration persistence lives in config.ahk.
;
; Split from metrics/ui/wpm/init.ahk; see that file for the full module overview.
; ==============================================================================

#Requires Autohotkey v2.0+
#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk

#Include ../../../menu/engine/row_order.ahk
#Include ../../engine/constants.ahk





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

class WPMWidgetConst {
    ; ── Loaded at runtime by WPMWidget_LoadSharedConst() ─────────────────────────
    ; From common/metrics/data/wpm_widget/constants.toml (the canon every driver
    ; reads) and common/core/timing/data/constants.toml. Zero here, never a
    ; copied default: a key missing from the canon keeps the widget off.
    ; [compact]
    ; [typing_burst]: scan code name ("SC14B") → "ends", "modifier" or "neutral".
    static BURST              := 0
    static W                  := 0
    static H                  := 0
    static H_NUMBER           := 0
    static H_GAP              := 0
    static H_UNIT             := 0
    static NUMBER_FONT_SIZE   := 0
    static UNIT_FONT_SIZE     := 0
    static UNIT_DARKEN        := 0.0
    static CORNER_R           := 0
    static EDGE_MARGIN        := 0
    ; [graph]
    static GRAPH_W            := 0
    static GRAPH_H            := 0
    static GRAPH_CORNER_R     := 0
    static GRAPH_PAD          := 0
    static GRAPH_HISTORY      := 0
    static GRAPH_SCALE_MAX    := 0
    static GRAPH_LABEL_PX     := 0
    static GRAPH_BG           := ""
    static GRAPH_BG_ALPHA     := 0.0
    static GRAPH_BORDER       := ""
    static GRAPH_BORDER_ALPHA := 0.0
    static GRAPH_BORDER_W     := 0
    static GRAPH_LINE_W       := 0
    static GRAPH_LINE_ALPHA   := 0.0
    static GRAPH_FILL_ALPHA   := 0.0
    static GRAPH_TEXT         := ""
    ; [colors]  (hex strings without leading '#')
    static COLOR_BG_MANUAL    := ""
    static COLOR_BG_AI        := ""
    static COLOR_BG_IDLE      := ""
    static COLOR_TXT_ACTIVE   := ""
    static COLOR_TXT_IDLE     := ""
    static COLOR_FALLBACK     := ""
    ; [neutral_sources] — categories that never colour the widget.
    static NEUTRAL            := Map()
    ; [transparency]
    static ALPHA_ACTIVE       := 0
    static ALPHA_IDLE         := 0
    ; [edit] — placing and sizing the widget by hand (edit.ahk); hex strings
    ; without the leading '#'. EDIT_MIN_SCALE, EDIT_MAX_SCALE, EDIT_BAR_MIN_W
    ; and SIM_PERIOD_S have no placeholder: WPMWidget_LoadSharedConst creates
    ; them from wpm [edit], so a read before the load raises.
    static EDIT_SCALE_STEP    := 0.0
    static EDIT_BAR_H         := 0
    static EDIT_BAR_FONT      := 0
    static EDIT_BAR_BG        := ""
    static EDIT_BUTTON_BG     := ""
    static EDIT_TEXT          := ""
    static SIM_CENTER_WPM     := 0
    static SIM_SWING_WPM      := 0
    ; [menubar] — the notification-area readout (tray_readout.ahk); hex
    ; strings without the leading '#'.
    static MENUBAR_ALPHA      := 0.0
    static MENUBAR_TEXT       := ""
    static MENUBAR_NEUTRAL_BG := ""
    static ICON_FONT_RATIO    := 0.0
    static ICON_INSET_RATIO   := 0.0
    static ICON_DIGIT_GAP_RATIO := 0.0
    ; ICON_RADIUS_RATIO and ICON_MIN_WIDTH_SCALE have no placeholder either:
    ; WPMWidget_LoadSharedConst creates them from wpm [menubar], as IDLE_RESET_MS
    ; below, so a read before the load raises instead of drawing with a zero.
    ; Timings: [ui] and [keystats].
    static IDLE_HIDE_MS       := 0
    static COLOR_HOLD_MS      := 0
    static TICK_MS            := 0
    static MENUBAR_TICK_MS    := 0
    static WINDOW_MS          := 0
    static WPM_MIN_DURATION_MS := 0
    ; IDLE_RESET_MS has no placeholder: WPMWidget_LoadSharedConst creates it from
    ; timings [keystats] wpm_idle_reset_ms, and a read before that raises.

    ; ── Windows-only: no counterpart on the other drivers ────────────────────────
    ; Fast cursor-movement poll (ms). The display tick is too coarse to get the
    ; widget out of the way: this dedicated poll hides the surface within
    ; MOUSE_WATCH_MS of the slightest cursor movement. Polling MouseGetPos keeps
    ; it hook-free (no global WH_MOUSE_LL install).
    static MOUSE_WATCH_MS     := 50
    ; Delay (ms) after "ready" before the widget first appears, so it arrives a
    ; beat after boot rather than mid-startup.
    static BOOT_SHOW_DELAY_MS := 2500
    ; Delay (ms) after "ready" before the graph window is PRE-WARMED (created +
    ; first hidden render + GDI+ startup) off the typing path, so the one-time DWM
    ; window-allocation cost is not absorbed by a tooltip render when the widget
    ; first appears (it showed up as a ~110 ms Tooltip.Present blip).
    static PREWARM_DELAY_MS := 900
    ; Storage key of the saved position, from the shared canon ([position]
    ; storage_pair): one [x, y] value, so the registry publishes the pair in a
    ; single atomic write (WCF-001).
    static STORE_PAIR         := ""
    ; Storage key of the size the user gave the widget ([position] storage_scale).
    static STORE_SCALE        := ""
    ; Config key names written to config.toml under [metrics].
    static CFG_VISIBLE        := ConfigLeaf.WPM_WIDGET_VISIBLE
    static CFG_COLORS         := ConfigLeaf.WPM_WIDGET_COLORS
    static CFG_GRAPH          := ConfigLeaf.WPM_WIDGET_GRAPH
    ; Ring buffer capacity for recent keystrokes.
    static RING_CAP           := 2000
}




; A_TickCount is monotonic GetTickCount64 on the supported runtime. Keep the
; complete age; callers reject absent/future observations before this helper.
_WPMWidget_TickDelta(now, last) => TickElapsed64(last, now)





; ===============================
; ===============================
; ======= 2/ Module state =======
; ===============================
; ===============================

class WPMWidget {
    ; Compact mode GUI handles.
    static _gui           := false
    static _lbl_wpm       := false
    static _lbl_unit      := false
    static _lbl_strip     := false   ; Darker background strip behind the unit label

    ; Graph mode GUI (a layered window painted with GDI+ — no WebView2).
    static _graph_gui        := false

    ; GDI+ handles, created once and reused for every graph render. The token is
    ; held for the process lifetime (the graph re-renders every tick, so per-call
    ; startup/shutdown would be pure waste). The font is in logical pixels; the
    ; per-render world transform scales it to the correct physical size per DPI.
    static _gdip_started     := false
    static _gdip_initializing := false
    static _gdip_cleanup_debt := 0
    static _gdip_module      := 0
    static _gdip_token       := 0
    static _gdip_family      := 0
    static _gdip_font        := 0
    static _gdip_fmt         := 0
    static _gdip_frame_rendering := false
    ; True while the last graph frame upload was refused by the native bitmap owner,
    ; so a persistent refusal is logged once instead of on every 200 ms tick.
    static _graph_upload_refused := false
    static _gdip_frame_cleanup_debt := 0

    ; Visibility + position.
    static visible        := false
    static _visibility_revision := 0
    static pos_x          := -1         ; -1 = auto-position on first show
    static pos_y          := -1
    ; Size: the factor the surfaces were built at, and the one the user chose
    ; (0 = the default, the canon size).
    static scale          := 1.0
    static user_scale     := 0
    ; Placing the widget by hand (edit.ahk): runtime state, never stored.
    static editing        := false
    static _edit_gui      := false

    ; Ring buffer of recent keystrokes.
    static _ring          := []
    static _ring_head     := 0

    ; WPM history array for graph (newest last).
    static _graph_hist    := []

    ; Derived state refreshed by the tick.
    static _last_wpm      := 0
    static _last_tick     := 0
    static _last_hs       := false
    static _last_ai       := false
    static _last_ac       := false
    ; Timestamps of the last HS/AI/AC keystroke (for source_color_duration logic).
    static _last_hs_tick      := 0
    static _last_ai_tick      := 0
    static _last_ac_tick      := 0
    ; TOML category of the last HS expansion (e.g. "magickey", "autocorrection").
    ; Used to resolve the widget color from the same pipeline as the tooltip.
    static _last_hs_category  := "magickey"
    ; Section hint for the last HS expansion. When the category is "personal" the
    ; section name mirrors a standard category (e.g. "autocorrectionJ") and is
    ; used as a color fallback so personal hotstrings match their group color.
    static _last_hs_section   := ""

    ; Display options. Placeholders only: WPMWidget_LoadConfig() replaces them at
    ; boot with the configured value or the manifest default.
    static use_colors     := false
    static show_graph     := false

    ; Drag state.
    static _drag_start_x  := 0
    static _drag_start_y  := 0
    static _drag_win_x    := 0
    static _drag_win_y    := 0
    static _dragging      := false

    ; Idle-hide state: wall clock of the last keyboard event seen by the widget.
    static _last_input_ms := 0

    ; Typing burst (TWD-2): tick of the last burst end (shortcut, ending key,
    ; modifier tapped alone, focus change), the scan code of a modifier pressed
    ; with no key since, and the foreground window the last tick saw.
    static _last_break_ms := 0
    static _lone_modifier := 0
    static _last_foreground := 0

    ; Last observed cursor position for the fast mouse-watch hide. Seeded in
    ; WPMWidget_Show so the very first poll never fires a spurious hide.
    static _last_mouse_x  := 0
    static _last_mouse_y  := 0
}





; ======================================
; ======================================
; ======= 3/ Ring buffer helpers =======
; ======================================
; ======================================

; Categories whose expansions must not color the widget (no visible tooltip,
; or ergonomic substitutions that should stay at the default blue color).
_WPMWidget_NeutralCategory(category) {
    return WPMWidgetConst.NEUTRAL.Has(category)
}

; Whether a readout needs the ring: the floating widget, the notification-area
; readout or a desktop widget of the live speed, which draw from the same
; keystrokes. None costs anything when off.
_WPMWidget_Collecting() {
	return WPMWidget.visible || (IsSet(WPMTrayReadout) && WPMTrayReadout.running)
		|| (IsSet(WidgetDesk) && WidgetDesk.IsLive)
}

; Which sources still colour the readouts: each held for COLOR_HOLD_MS after
; its last keystroke, as Model.active_source holds the last one on macOS and
; Linux. The watermarks are sampled together under Critical, RAM-only.
; @returns {Map} has_hs, has_ai, has_ac (Booleans).
WPMWidget_ActiveSources() {
	StampCritical := Critical("On")
	try {
		now := A_TickCount
		last_hs := WPMWidget._last_hs_tick
		last_ai := WPMWidget._last_ai_tick
		last_ac := WPMWidget._last_ac_tick
	} finally {
		Critical(StampCritical)
	}
	return Map("has_hs", _WPMWidget_SourceHeld(now, last_hs), "has_ai", _WPMWidget_SourceHeld(now, last_ai),
		"has_ac", _WPMWidget_SourceHeld(now, last_ac))
}

; Zero means no source event, not an event in a later UInt32 era.
_WPMWidget_SourceHeld(Now, Last) {
	return Last is Integer && Last > 0 && Last <= Now
		&& _WPMWidget_TickDelta(Now, Last) < WPMWidgetConst.COLOR_HOLD_MS
}

; Called by the keystats hook after each accepted keystroke.
; category: TOML group name of the hotstring ("magickey", "rolls", …).
;   Pass "" for manual keystrokes or when the category is unknown.
;   "rolls" and "repeat_key" are treated as neutral and do not color the widget.
;   NowTick: the sample's tick, A_TickCount when unset (tests replay a clock).
WPMWidget_Push(is_hs := false, is_ai := false, is_ac := false, category := "", section := "", NowTick := unset) {
	; WPM pushes can originate from the deferred fire-log timer, which native
	; Suspend does not disarm. Guard before the ring/timestamp mutations so a
	; stale callback cannot repaint pre-pause activity after resume.
	if A_IsSuspended
		return
	if !_WPMWidget_Collecting()
		return
	; Neutral categories count as keystrokes but must not trigger HS color.
	if (is_hs and _WPMWidget_NeutralCategory(category))
		is_hs := false
	cap := WPMWidgetConst.RING_CAP
	now_t := IsSet(NowTick) ? NowTick : A_TickCount
	entry := Map("t", now_t, "hs", is_hs, "ai", is_ai, "ac", is_ac)
	; Pair the second pause check with every ring/timestamp mutation. Helpers above
	; may yield, while this region contains no Send/Sleep/I/O/logger call and stays
	; bounded regardless of replacement length.
	RingCritical := Critical("On")
	try {
		if A_IsSuspended or !_WPMWidget_Collecting()
			return
		head := WPMWidget._ring_head
		if (WPMWidget._ring.Length < cap)
			WPMWidget._ring.Push(entry)
		else
			WPMWidget._ring[head + 1] := entry
		WPMWidget._ring_head := Mod(head + 1, cap)
		WPMWidget._last_tick := now_t
		WPMWidget._last_input_ms := now_t
		WPMWidget._lone_modifier := 0
		WPMWidget._last_hs := is_hs
		WPMWidget._last_ai := is_ai
		WPMWidget._last_ac := is_ac
		if is_hs {
			WPMWidget._last_hs_tick := now_t
			WPMWidget._last_hs_category := (category != "") ? category : "magickey"
			WPMWidget._last_hs_section := section
			StoredCategory := WPMWidget._last_hs_category
		}
		if is_ai
			WPMWidget._last_ai_tick := now_t
		if is_ac
			WPMWidget._last_ac_tick := now_t
	} finally {
		; Preserve an outer injection transaction. Unconditionally switching
		; Critical off here would let the next hook callback interleave with it.
		Critical(RingCritical)
	}
	; Per-keystroke hot path — gate the arg-array build behind the cached flag so
	; nothing is interpolated when DEBUG is off (logger.ahk convention).
	if is_hs and LoggerIsDebugEnabled()
		LoggerDebug("WPMWidget", "Push hs: category='{1}' section='{2}' stored='{3}'", HotstringCategoryLogName(category), section, HotstringCategoryLogName(StoredCategory))
}


; Takes back Count characters a producer erased (a hotstring's trigger, the
; text an AI rewrite replaced): the newest samples at or before NowTick leave
; the window, so the live speed counts the produced text, not the keys pressed
; (maintainer decision MET-17, 21 November 2026, macOS's rule; vectors in
; common/tests/corpus/metrics/live_wpm_produced_text_vectors.json).
; @param Count {Integer} Characters the producer erased.
; @param NowTick {Integer} The producer's tick; A_TickCount when unset.
WPMWidget_Retract(Count, NowTick := unset) {
	if A_IsSuspended || !(Count is Integer) || Count <= 0
		return
	now_t := IsSet(NowTick) ? NowTick : A_TickCount
	RingCritical := Critical("On")
	try {
		WPMRing_Retract(WPMWidget._ring, WPMWidget._ring_head, WPMWidgetConst.RING_CAP, Count, now_t)
	} finally {
		Critical(RingCritical)
	}
}


; Compute current WPM from the ring buffer.
; @param NowTick {Integer} The reading's tick; A_TickCount when unset.
WPMWidget_Calc(NowTick := unset) {
    now      := IsSet(NowTick) ? NowTick : A_TickCount
    count    := 0
    has_hs   := false
    has_ai   := false
    has_ac   := false
    earliest := now
    latest   := 0
    ; Walk the ring under Critical so a concurrent WPMWidget_Push (keyboard thread)
    ; cannot grow the array or overwrite a slot mid-enumeration — the loop sees a
    ; consistent snapshot. No Send/Sleep/blocking call here, so the hook is safe.
    RingCritical := Critical("On")
    try {
        for _, ev in WPMWidget._ring {
            EventTick := ev["t"]
            ; A producer may run after this frame sampled now. Such a future
            ; row is not yet part of this calculation; malformed ticks refuse.
            if (!(EventTick is Integer) || EventTick < 0 || EventTick > now
                    || _WPMWidget_TickDelta(now, EventTick) > WPMWidgetConst.WINDOW_MS
                    || ev.Has("retracted"))
                continue
            count++
            if ev["hs"]
                has_hs := true
            if ev["ai"]
                has_ai := true
            if ev["ac"]
                has_ac := true
            if (EventTick < earliest)
                earliest := EventTick
            if (EventTick > latest)
                latest := EventTick
        }
    } finally {
        Critical(RingCritical)
    }
    ; After timings [keystats] wpm_idle_reset_ms without a character the speed
    ; reads 0, as on macOS and Linux (MET-01): the decaying 15 s window alone
    ; kept the tray readout showing a falling number for 15 s after a burst.
    if (count < 2 || _WPMWidget_TickDelta(now, latest) > WPMWidgetConst.IDLE_RESET_MS)
        return Map("wpm", 0, "has_hs", has_hs, "has_ai", has_ai, "has_ac", has_ac)
    ; Use now as the right edge (mirrors Hammerspoon): as time passes after the
    ; last keystroke the window grows and WPM decays naturally to 0.
    ; latest - earliest would freeze the WPM at the last typed value.
    elapsed_ms := Max(_WPMWidget_TickDelta(now, earliest), WPMWidgetConst.WPM_MIN_DURATION_MS)
    return Map("wpm", Round(KL_Wpm(count, elapsed_ms)), "has_hs", has_hs, "has_ai", has_ai, "has_ac", has_ac)
}


; Returns the raw compact-mode background hex for a hotstring category
; (without leading '#'). Reads the color directly from the TOML group file
; via ParseTomlGroupConfig — the same path the tooltip uses — so the widget
; always shows the exact color configured in the hotstring TOML.
; Falls back to FallbackHex if the TOML is absent or has no color.
WPMWidget_CategoryBgColor(CategoryName, FallbackHex, SectionHint := "") {
    try {
        raw := _WPMWidget_ReadTomlColor(CategoryName)
        if (raw != "") {
            result := (SubStr(raw, 1, 1) == "#") ? SubStr(raw, 2) : raw
            LoggerDebug("WPMWidget", "CategoryBgColor '{1}' → '{2}'", HotstringCategoryLogName(CategoryName), result)
            if RegExMatch(result, "^[0-9A-Fa-f]{6}$")
                return result
            ; Falls through to fallback if format is invalid
        }
        if (SectionHint != "") {
            Basecat := _WPMWidget_SectionBaseCategory(SectionHint)
            if (Basecat != "") {
                raw2 := _WPMWidget_ReadTomlColor(Basecat)
                if (raw2 != "") {
                    result2 := (SubStr(raw2, 1, 1) == "#") ? SubStr(raw2, 2) : raw2
                    LoggerDebug("WPMWidget", "CategoryBgColor '{1}' via section '{2}' → '{3}'", HotstringCategoryLogName(CategoryName), Basecat, result2)
                    if RegExMatch(result2, "^[0-9A-Fa-f]{6}$")
                        return result2
                    ; Falls through to fallback if format is invalid
                }
            }
        }
    } catch as e {
        LoggerError("WPMWidget", "CategoryBgColor failed for '{1}': {2}", HotstringCategoryLogName(CategoryName), e.Message)
    }
    LoggerDebug("WPMWidget", "CategoryBgColor '{1}' → fallback '{2}'", HotstringCategoryLogName(CategoryName), FallbackHex)
    return FallbackHex
}

; Derive the standard category name from a section name by stripping the
; trailing PascalCase qualifier (e.g. "autocorrectionJ" → "autocorrection",
; "magickey" → "magickey", "distancesreductionQU" → "distancesreduction").
; Returns "" when no known base category can be derived.
_WPMWidget_SectionBaseCategory(SectionName) {
    static KnownCats := MenuRowOrderList("hotstring_config_categories")
    Lower := StrLower(SectionName)
    for _, Cat in KnownCats {
        if (SubStr(Lower, 1, StrLen(Cat)) == Cat)
            return Cat
    }
    return ""
}

; Resolve the compact-mode background color for the current source state.
; HS and AC colors are read live from the TOML/override pipeline so user
; customizations in the hotstrings config window are reflected immediately.
WPMWidget_ResolveBgColor(idle, has_hs, has_ai, has_ac, use_colors) {
    if idle
        return WPMWidgetConst.COLOR_BG_IDLE
    if use_colors {
        if has_ai
            return WPMWidgetConst.COLOR_BG_AI
        if has_hs {
            LoggerDebug("WPMWidget", "ResolveBgColor: has_hs cat='{1}'", WPMWidget._last_hs_category)
            ; A group with no usable colour takes the canon's fallback accent,
            ; as it does on macOS and Linux.
            return WPMWidget_CategoryBgColor(WPMWidget._last_hs_category, WPMWidgetConst.COLOR_FALLBACK, WPMWidget._last_hs_section)
        }
        if has_ac
            return WPMWidget_CategoryBgColor("autocorrection", WPMWidgetConst.COLOR_FALLBACK)
    }
    LoggerDebug("WPMWidget", "ResolveBgColor: no color — use_colors={1} has_hs={2} has_ai={3} has_ac={4}", use_colors, has_hs, has_ai, has_ac)
    return WPMWidgetConst.COLOR_BG_MANUAL
}


; Resolve the graph accent color hex string.
; HS and AC colors are sourced from the same TOML pipeline as tooltips.
WPMWidget_ResolveGraphColor(has_hs, has_ai, has_ac, use_colors) {
    ; The curve takes the pill's own colour, as on macOS and Linux.
    return WPMWidget_ResolveBgColor(false, has_hs, has_ai, has_ac, use_colors)
}





; ==================================================
; ==================================================
; ======= 4/ Default position (bottom-right) =======
; ==================================================
; ==================================================

; Returns the default top-left position for the compact widget.
; The default place (WPMWidget_DefaultPlacement, edit.ahk): the canon size
; EDGE_MARGIN inside the work area's bottom-right corner, clear of the taskbar
; on any side. A size the user chose keeps the default's bottom-right corner.
; pos_x/pos_y always store the compact top-left; WPMWidget_ShowPos() derives the
; actual top-left for the current mode from that anchor via the shared bottom-right corner.
WPMWidget_DefaultPos(&out_x, &out_y) {
    Placement := _WPMWidget_PrimaryDefaultPlacement()
    out_x := Round(Placement.x + WPMWidgetConst.W * (Placement.scale - WPMWidget.scale))
    out_y := Round(Placement.y + WPMWidgetConst.H * (Placement.scale - WPMWidget.scale))
}

; Derives the top-left corner for the current display mode from the saved compact
; top-left (pos_x/pos_y). The bottom-right corner is kept constant across modes.
WPMWidget_ShowPos(&out_x, &out_y) {
    if WPMWidget.show_graph {
        ; bottom-right of compact = pos_x + W, pos_y + H (at the widget's size)
        ; top-left of graph       = bottom-right - GRAPH_W, bottom-right - GRAPH_H
        out_x := WPMWidget.pos_x + WPMWidget_Px(WPMWidgetConst.W) - WPMWidget_Px(WPMWidgetConst.GRAPH_W)
        out_y := WPMWidget.pos_y + WPMWidget_Px(WPMWidgetConst.H) - WPMWidget_Px(WPMWidgetConst.GRAPH_H)
    } else {
        out_x := WPMWidget.pos_x
        out_y := WPMWidget.pos_y
    }
}





; ==============================
; ==============================
; ======= 6/ Show / Hide =======
; ==============================
; ==============================

; Applies the widget's geometry to a surface Gui: seeds the saved anchor on first
; use, derives the current mode's top-left from it and sizes + positions the
; window WHILE HIDDEN (the tick is the only thing allowed to reveal it).
;
; THE single owner of that Show call. A Gui that was constructed but never Shown
; has a 0x0 client rect, and GR_DrawBitmap early-returns on `W <= 0 or H <= 0` —
; so a rebuilt-but-unsized graph surface never receives another
; UpdateLayeredWindow and the widget silently paints nothing for the rest of the
; session. The builders construct; this positions; every path that produces a
; usable surface must go through both.
_WPMWidget_ApplySurfaceGeometry(gui_ref) {
    if !gui_ref
        return
    if _WPMWidget_IsAutoPosition(WPMWidget.pos_x, WPMWidget.pos_y) {
        WPMWidget_DefaultPos(&def_x, &def_y)
        WPMWidget.pos_x := def_x
        WPMWidget.pos_y := def_y
    }
    w := WPMWidget_Px(WPMWidget.show_graph ? WPMWidgetConst.GRAPH_W : WPMWidgetConst.W)
    h := WPMWidget_Px(WPMWidget.show_graph ? WPMWidgetConst.GRAPH_H : WPMWidgetConst.H)
    WPMWidget_ShowPos(&show_x, &show_y)
    ; Hide alone sizes without revealing; adding NoActivate selects a visible show mode.
    gui_ref.Show("Hide x" . show_x . " y" . show_y . " w" . w . " h" . h)
}

; No-op draw callback for GR_DrawBitmap: leaves the freshly created DIB untouched.
; CreateDIBSection zero-fills its pixels, so the uploaded layered surface is FULLY
; TRANSPARENT (every ARGB = 0). This is the key to warming the graph window without
; ever flashing: see WPMWidget_PrewarmGraph.
_WPMWidget_WarmDrawTransparent(MemDC, W, H) {
    ; Intentionally draws nothing: the zero-filled DIB uploads as a fully
    ; transparent layered surface, so prewarming never leaves opaque stale content.
}

; Pre-create the graph window + warm GDI+ and the layered/DWM upload path during a
; quiet boot slot (armed earlier than WPMWidget_Show), so the one-time DWM
; window-allocation and GdiplusStartup cost is paid OFF the typing path. Previously
; that cost was absorbed by the first render after the widget appeared, surfacing as
; a ~110 ms blip (message-pump reentrancy while DWM composited the brand-new window).
;
; The warm uploads a TRANSPARENT surface, not a real "0" graph. The former geometry
; call combined Hide with NoActivate, selecting a visible show mode and revealing
; any opaque prewarmed content. Geometry now uses Hide alone. Keep the transparent
; warm frame so only the typing tick owns the first opaque upload and reveal.
WPMWidget_PrewarmGraph() {
    if (!WPMWidget.visible or !WPMWidget.show_graph or A_IsSuspended)
        return
    if !WPMWidget._graph_gui {
        WPMWidget.scale := WPMWidget_EffectiveScale()
        WPMWidget_BuildGraph()
    }
    g := WPMWidget._graph_gui
    if !g
        return
    try {
        ; Size the layered window, start GDI+, then upload one TRANSPARENT frame to
        ; warm the CreateDIBSection -> UpdateLayeredWindow -> DWM path without opaque
        ; content. GR_Hide leaves it in the clean SW_HIDE resting state.
        _WPMWidget_ApplySurfaceGeometry(g)
        WPMWidget_EnsureGdip()
        Uploaded := GR_DrawBitmap(g.Hwnd, _WPMWidget_WarmDrawTransparent)
        GR_Hide(g.Hwnd)
        if Uploaded != true
            throw Error("the native bitmap upload was refused")
        LoggerDone("WPMWidget", "Graph window pre-warmed (transparent surface), off the typing path.")
    } catch as e {
        LoggerError("WPMWidget", "Graph pre-warm failed: {1}", e.Message)
    }
}


; The typing burst rule (TWD-2, decided by the maintainer on 2026-11-16), the
; same as macOS and Linux: the widget shows only while text is typed. A key that
; is not text by itself goes through here; text arrives through WPMWidget_Push.
; @param Sc {Integer} The key's scan code.
; @param IsShortcut {Boolean} A Ctrl, Alt or Win chord.
; @param Now {Integer} A_TickCount of the press.
WPMWidget_ObserveKey(Sc, IsShortcut, Now := A_TickCount) {
	if !_WPMWidget_Collecting()
		return
	Role := WPMWidget_BurstRole(WPMWidgetConst.BURST, Sc)
	; The layout's own AltGr key, wherever it sits, is a level modifier too.
	try if Sc == KS_AltGrScanCode()
		Role := "level"
	WPMWidget_BurstObserveKey(WPMWidget, Role, Sc, IsShortcut, Now)
}

; A modifier released with no other key since its press ends the burst.
; @param Sc {Integer} The released key's scan code.
; @param Now {Integer} A_TickCount of the release.
WPMWidget_ObserveKeyUp(Sc, Now := A_TickCount) {
	WPMWidget_BurstObserveKeyUp(WPMWidget, Sc, Now)
}

; Clears the rolling WPM state (keystroke ring, history, input/category
; timestamps). Called by WPMWidget_Show so keystrokes typed during boot/reload --
; before the widget surface is armed -- cannot trigger an immediate reveal: the
; widget must stay hidden until the user actually types after it is shown.
_WPMWidget_ResetRolling() {
    RingCritical := Critical("On")
    try {
        WPMWidget._ring := []
        WPMWidget._ring_head := 0
    } finally {
        Critical(RingCritical)
    }
    WPMWidget._graph_hist    := []
    WPMWidget._last_input_ms := 0
    WPMWidget._last_break_ms := 0
    WPMWidget._lone_modifier := 0
    WPMWidget._last_foreground := 0
    WPMWidget._last_hs_tick  := 0
    WPMWidget._last_ai_tick  := 0
    WPMWidget._last_ac_tick  := 0
    WPMWidget._last_wpm      := 0
}


WPMWidget_Show(ExpectedRevision := unset) {
    PreviousCritical := Critical("On")
    try {
        if IsSet(ExpectedRevision) && WPMWidget._visibility_revision != ExpectedRevision
            return false
        Revision := ++WPMWidget._visibility_revision
    } finally Critical(PreviousCritical)
    LoggerStart("WPMWidget", "Showing widget (graph={1}, pos_x={2}, pos_y={3})…",
        WPMWidget.show_graph, WPMWidget.pos_x, WPMWidget.pos_y)
    ; The surfaces are built at the size they show at: the user's, or the one a
    ; bottom taskbar gives. A surface built at another size is rebuilt.
    Scale := WPMWidget_EffectiveScale()
    if Scale != WPMWidget.scale {
        WPMWidget.scale := Scale
        if WPMWidget._gui
            _WPMWidget_DiscardSurface(WPMWidget._gui, false)
        if WPMWidget._graph_gui
            _WPMWidget_DiscardSurface(WPMWidget._graph_gui, true)
    }
    if WPMWidget.show_graph {
        if !WPMWidget._graph_gui
            WPMWidget_BuildGraph()
    } else {
        if !WPMWidget._gui
            WPMWidget_BuildCompact()
    }

    PreviousCritical := Critical("On")
    try {
        if WPMWidget._visibility_revision != Revision
            return false
        WPMWidget.visible := true
    } finally Critical(PreviousCritical)

    ; Start from a clean slate -- discard any keystrokes counted during boot or
    ; reload so the surface stays hidden until the user types AFTER it is shown.
    _WPMWidget_ResetRolling()

    gui_ref := WPMWidget.show_graph ? WPMWidget._graph_gui : WPMWidget._gui

    ; Both modes start invisible; the tick reveals the surface once the user types.
    ; Graph mode is a layered GDI+ window: position + size it WHILE HIDDEN, then the
    ; tick paints it via UpdateLayeredWindow and reveals it (per-pixel alpha rules
    ; out WinSetTransparent here — the two layering modes are mutually exclusive).
    ; Compact mode uses the same "Hide" approach — no flash on startup.
    _WPMWidget_ApplySurfaceGeometry(gui_ref)

    ; Seed outside the RAM claim; an intervening Hide revokes both timer arms.
    MouseGetPos(&_seed_mx, &_seed_my)
    PreviousCritical := Critical("On")
    try {
        if WPMWidget._visibility_revision != Revision || !WPMWidget.visible
            return false
        WPMWidget._last_mouse_x := _seed_mx
        WPMWidget._last_mouse_y := _seed_my
        SetTimer(WPMWidget_Tick, WPMWidgetConst.TICK_MS)
        SetTimer(WPMWidget_MouseWatch, WPMWidgetConst.MOUSE_WATCH_MS)
    } finally Critical(PreviousCritical)

    LoggerSuccess("WPMWidget", "Widget shown at ({1}, {2}) mode={3}.",
        WPMWidget.pos_x, WPMWidget.pos_y, WPMWidget.show_graph ? "graph" : "compact")
}

; Deferred boot Show, armed once the tray is ready. WPMWidget_Show forces
; WPMWidget.visible := true, which is right for a user activation but wrong for
; this timer: the user can disable the widget during the post-ready delay, and a
; stale Show would then restore it and re-arm both display timers against the
; committed preference. The preference is read when the timer fires.
WPMWidget_BootShow() {
    if !WPMWidget.visible {
        LoggerDebug("WPMWidget", "Boot Show skipped: the widget was disabled before it ran.")
        return
    }
    WPMWidget_Show()
}

; Takes the widget down while metrics are switched off, keeping the user's
; choice: the widget is then in the state a boot with metrics off leaves it, and
; WPMWidget_BootShow brings it back when metrics are switched on again.
; @returns {Integer} The visibility revision this stand-down published.
WPMWidget_StandDown() {
    return _WPMWidget_TakeDown(false, "Widget stood down while metrics are off.")
}

WPMWidget_Hide() {
    return _WPMWidget_TakeDown(true, "Widget hidden.")
}

; @param ClearChoice {Boolean} True when the user hides the widget, false when
;     metrics stand it down.
; @param Done {String} The log line once the surfaces are hidden.
; @returns {Integer} The visibility revision this take-down published.
_WPMWidget_TakeDown(ClearChoice, Done) {
    PreviousCritical := Critical("On")
    try {
        Revision := ++WPMWidget._visibility_revision
        if ClearChoice
            WPMWidget.visible := false
        Compact := WPMWidget._gui, Graph := WPMWidget._graph_gui
        SetTimer(WPMWidget_Tick, 0)
        SetTimer(WPMWidget_MouseWatch, 0)
    } finally Critical(PreviousCritical)
    if Compact && WPMWidget._visibility_revision == Revision
        try Compact.Hide()
    if Graph && WPMWidget._visibility_revision == Revision
        try Graph.Hide()
    ; An edit belongs to the shown widget and ends with it.
    try _WPMWidget_EndEdit()
    try LoggerDone("WPMWidget", Done)
    return Revision
}





; =========================================
; =========================================
; ======= 7/ Tick — refresh display =======
; =========================================
; =========================================

; Retire only the exact failed surface; a replacement owns its own references.
_WPMWidget_DiscardSurface(Candidate, Graph) {
    PreviousCritical := Critical("On")
    try {
        Current := Graph ? WPMWidget._graph_gui : WPMWidget._gui
        if Current == Candidate {
            if Graph
                WPMWidget._graph_gui := false
            else {
                WPMWidget._gui := false
                WPMWidget._lbl_wpm := false
                WPMWidget._lbl_unit := false
                WPMWidget._lbl_strip := false
            }
        }
    } finally Critical(PreviousCritical)
    if Candidate
        try Candidate.Destroy()
}

; A missing surface remains retryable until both construction and geometry succeed.
; This does not reset the admitted rolling samples or start another display timer.
_WPMWidget_RebuildSurface() {
    if !WPMWidget.visible || A_IsSuspended
        return false
    Graph := WPMWidget.show_graph
    Existing := Graph ? WPMWidget._graph_gui : WPMWidget._gui
    if Existing
        return true
    Candidate := 0
    try {
        Candidate := Graph ? WPMWidget_BuildGraph() : WPMWidget_BuildCompact()
        Current := Graph ? WPMWidget._graph_gui : WPMWidget._gui
        if !Candidate || Current != Candidate || Graph != WPMWidget.show_graph
                || !WPMWidget.visible || A_IsSuspended {
            _WPMWidget_DiscardSurface(Candidate, Graph)
            return false
        }
        _WPMWidget_ApplySurfaceGeometry(Candidate)
        Current := Graph ? WPMWidget._graph_gui : WPMWidget._gui
        if Current != Candidate || Graph != WPMWidget.show_graph || !WPMWidget.visible || A_IsSuspended {
            _WPMWidget_DiscardSurface(Candidate, Graph)
            return false
        }
        return true
    } catch as Err {
        _WPMWidget_DiscardSurface(Candidate, Graph)
        try LoggerError("WPMWidget", "Surface reconstruction failed; a later display tick will retry: {1}.", Err.Message)
        return false
    }
}

WPMWidget_Tick() {
    if !WPMWidget.visible
        return
    Revision := WPMWidget._visibility_revision

    ; While the script is paused the widget must show nothing. Hide the surface
    ; directly (not via WPMWidget_Hide, which would clear .visible and stop this
    ; timer) so it reappears on resume with no restore bookkeeping.
    if A_IsSuspended {
        gui_ref := WPMWidget.show_graph ? WPMWidget._graph_gui : WPMWidget._gui
        if gui_ref
            try gui_ref.Hide()
        return
    }

    result := WPMWidget_Calc()
    wpm    := result["wpm"]
    ; Sample native time with the source/input watermarks after calculation.
    ; Keep this snapshot RAM-only and preserve an enclosing Critical caller.
    StampCritical := Critical("On")
    try {
        now := A_TickCount
        last_hs := WPMWidget._last_hs_tick
        last_ai := WPMWidget._last_ai_tick
        last_ac := WPMWidget._last_ac_tick
        last_input := WPMWidget._last_input_ms
        ; A focus change ends the typing burst, as on macOS and Linux.
        ; WinExist("A") is AHK's own foreground lookup (0 when none): no DllCall in ui/.
        Foreground := WinExist("A")
        if WPMWidget._last_foreground != 0 && Foreground != WPMWidget._last_foreground
            WPMWidget._last_break_ms := now
        WPMWidget._last_foreground := Foreground
        last_break := WPMWidget._last_break_ms
    } finally {
        Critical(StampCritical)
    }
    ; While the user places the widget it shows a simulated speed, so it looks
    ; as it will while typing. It reads the tick's one clock sample: a second
    ; A_TickCount read here is a second, unobserved clock in the same tick.
    if WPMWidget.editing
        wpm := WPMWidget_SimulatedWpm(now / 1000)
    ; Zero means no source event, not an event in a later UInt32 era.
    has_hs := last_hs is Integer && last_hs > 0 && last_hs <= now
        && _WPMWidget_TickDelta(now, last_hs) < WPMWidgetConst.COLOR_HOLD_MS
    has_ai := last_ai is Integer && last_ai > 0 && last_ai <= now
        && _WPMWidget_TickDelta(now, last_ai) < WPMWidgetConst.COLOR_HOLD_MS
    has_ac := last_ac is Integer && last_ac > 0 && last_ac <= now
        && _WPMWidget_TickDelta(now, last_ac) < WPMWidgetConst.COLOR_HOLD_MS

    ; Update graph history.
    WPMWidget._graph_hist.Push(wpm)
    while (WPMWidget._graph_hist.Length > WPMWidgetConst.GRAPH_HISTORY)
        WPMWidget._graph_hist.RemoveAt(1)

    ; The shared rule: during a typing burst, the first text key included, or
    ; while a preview is up. A_TimeIdleMouse is built into AHK and requires no
    ; hook install.
    should_show := WPMWidget.editing || WPMWidget_ShouldShow(_WPMWidget_TooltipUp(), now, last_input, last_break,
        WPMWidget_PointerEndedBurst())
    gui_ref := WPMWidget.show_graph ? WPMWidget._graph_gui : WPMWidget._gui
    if !should_show {
        if gui_ref
            try _WPMWidget_HideSurface(gui_ref)
        return
    }
    ; Hidden or paused since this tick began: nothing is painted.
    if WPMWidget._visibility_revision != Revision || A_IsSuspended
        return
    ; The surface of this moment: a resize can have replaced or lost the one read above.
    if !_WPMWidget_RebuildSurface()
        return
    gui_ref := WPMWidget.show_graph ? WPMWidget._graph_gui : WPMWidget._gui

    is_idle := false
    wpm_str := String(wpm)
    txt_col := WPMWidgetConst.COLOR_TXT_ACTIVE

    if WPMWidget.show_graph {
        ; Paint the layered window via GDI+ WHILE still hidden, then reveal it — no
        ; flash and no browser cold-start. The catch clears a stale handle (e.g. the
        ; user closed the window) so the next tick rebuilds cleanly.
        try {
            accent := WPMWidget_ResolveGraphColor(has_hs, has_ai, has_ac, WPMWidget.use_colors)
            label  := wpm_str . " " . t("menu.metrics.wpm_unit")
            if !WPMWidget_RenderGraph(label, accent)
                return
            GR_Show(WPMWidget._graph_gui.Hwnd)
            ; Named only once shown: a surface the catch below discards has no window.
            _WPMWidget_NameForReaders(WPMWidget._graph_gui, wpm_str)
        } catch as _e {
            ; Mirrors the compact-mode sibling below: LOG the failure and rebuild.
            ; A bare catch that only dropped the handle left the widget dead until
            ; the user happened to toggle the mode by hand, with nothing anywhere
            ; to say a render had thrown — the two branches of the same tick
            ; behaved differently for no reason anyone chose.
            try LoggerError("WPMWidget", "Graph mode tick threw — rebuilding widget: {1}.", _e.Message)
            _WPMWidget_DiscardSurface(gui_ref, true)
            _WPMWidget_RebuildSurface()
        }
    } else {
        bg_color := WPMWidget_ResolveBgColor(is_idle, has_hs, has_ai, has_ac, WPMWidget.use_colors)
        alpha    := WPMWidgetConst.ALPHA_ACTIVE
        try {
            WPMWidget._gui.Show("NoActivate")
            WPMWidget._gui.BackColor := bg_color
            WinSetTransparent(alpha, WPMWidget._gui)
            WinRedraw(WPMWidget._gui)
            dark_bg := _WPMWidget_DarkenHex(bg_color)
            if WPMWidget._lbl_strip
                WPMWidget._lbl_strip.Opt("Background" . dark_bg)
            if WPMWidget._lbl_wpm && (wpm_str != WPMWidget._lbl_wpm.Value)
                WPMWidget._lbl_wpm.Value := wpm_str
            if WPMWidget._lbl_wpm
                WPMWidget._lbl_wpm.SetFont("c" . txt_col)
            if WPMWidget._lbl_unit
                WPMWidget._lbl_unit.SetFont("c" . txt_col)
            _WPMWidget_NameForReaders(WPMWidget._gui, wpm_str)
        } catch as _e {
            try LoggerError("WPMWidget", "Compact mode tick threw — rebuilding widget: {1}.", _e.Message)
            _WPMWidget_DiscardSurface(gui_ref, false)
            _WPMWidget_RebuildSurface()
        }
    }
    ; The edit bar follows the surface, a drag included.
    if WPMWidget.editing {
        gui_ref := WPMWidget.show_graph ? WPMWidget._graph_gui : WPMWidget._gui
        if gui_ref
            try _WPMWidget_ShowEditBar(gui_ref)
            catch as _e
                try LoggerError("WPMWidget", "The edit bar could not be shown: {1}.", _e.Message)
    }
    WPMWidget._last_wpm := wpm
    ; Hidden while this tick painted: hiding stopped both timers, so no later tick
    ; would take the surface down again.
    if WPMWidget._visibility_revision != Revision
        try _WPMWidget_HideSurface(WPMWidget.show_graph ? WPMWidget._graph_gui : WPMWidget._gui)
}


; Hide the widget surface. Both modes hide outright now — the graph is a native
; GDI+ layered window with no WebView2 renderer to keep alive. Shared by the
; display tick and the fast mouse-watch so both hide identically.
_WPMWidget_HideSurface(gui_ref) {
    gui_ref.Hide()
}


; Fast cursor-movement watch — armed only while the widget is visible. Costs a
; MouseGetPos plus an integer compare every MOUSE_WATCH_MS; the moment the cursor
; moves, the surface is hidden so it never sits over text the user is reading.
; This only ever drives the HIDE transition: the 500 ms display tick's own
; mouse_active gate keeps it hidden afterwards and re-shows it once the user types
; again, so no re-show bookkeeping is needed here.
; Whether a hotstring preview or an AI suggestion is on screen. It keeps the
; widget up, as on macOS and Linux: the user is mid-typing, choosing what to
; insert.
_WPMWidget_TooltipUp() {
    try return (IsSet(TooltipIsVisible) && TooltipIsVisible())
        || (IsSet(LLM_TooltipIsVisible) && LLM_TooltipIsVisible())
    catch
        return false
}

WPMWidget_MouseWatch() {
    if !WPMWidget.visible
        return

    ; SetTimer callbacks keep firing under native Suspend() (only Hotkeys/Hotstrings
    ; are disarmed), so this fast watch needs its own guard — mirrors WPMWidget_Tick.
    if A_IsSuspended
        return
    ; The widget being placed stays up whatever the pointer does.
    if WPMWidget.editing
        return

    MouseGetPos(&mx, &my)
    if (mx == WPMWidget._last_mouse_x and my == WPMWidget._last_mouse_y)
        return
    WPMWidget._last_mouse_x := mx
    WPMWidget._last_mouse_y := my
    ; A move the driver made itself (a cursor restore, a pointer action) is no
    ; physical input: the physical idle clocks tell them apart (TWD-2).
    if !WPMWidget_PointerEndedBurst()
        return
    ; The tick keeps the widget up while a preview is on screen; hiding it here
    ; would only make it flicker back.
    if _WPMWidget_TooltipUp()
        return
    gui_ref := WPMWidget.show_graph ? WPMWidget._graph_gui : WPMWidget._gui
    if gui_ref
        try _WPMWidget_HideSurface(gui_ref)
}
