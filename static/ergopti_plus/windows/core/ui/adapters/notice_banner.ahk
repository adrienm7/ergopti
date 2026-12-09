; core/ui/adapters/notice_banner.ahk

; ==============================================================================
; MODULE: Notice Banner (Windows)
; DESCRIPTION:
; A held one-line notice centred at the top of a monitor, the Windows twin of
; macos/diagnostics/adapters/progress_banner.lua. The game chat indicator
; (modules/keymap/keylayout/game_chat_mode.ahk) stays on it for a whole chat.
;
; FEATURES & RATIONALE:
; 1. Its own surface: the hotstring preview and the AI tooltip keep the shared
;    typing tooltip, so neither hides the notice nor is hidden by it.
; 2. The shared look: the tooltip's background, text colour, font, padding and
;    corner radius (_shared/core/ui/data/tooltip/constants.toml, loaded by
;    core/ui/engine/style.ahk), never a colour or a font of its own.
; 3. Click-through and never activated, as the tooltip: the keys keep reaching
;    the application in front (a game) while the banner is up.
; 4. One banner per owner (NoticeBanner()): closing one owner's line never
;    takes another's. Its first line is spoken once when a screen reader runs,
;    as on macOS; the banner itself has no focusable element.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Placement =========
; ==============================
; ==============================

/**
 * Where a banner goes: centred on the work area, the shared screen margin
 * below its top. Pure, every value in physical pixels.
 * @param {Integer} W The banner's width.
 * @param {Integer} H The banner's height.
 * @param {Integer} L The work area's left edge.
 * @param {Integer} T The work area's top edge.
 * @param {Integer} R The work area's right edge.
 * @param {Integer} B The work area's bottom edge.
 * @param {Integer} Margin The gap above the banner.
 * @returns {Object} X and Y, the banner's top-left corner, inside the work area.
 */
NoticeBanner_Place(W, H, L, T, R, B, Margin) {
	X := L + (R - L - W) // 2
	Y := T + Margin
	return { X: Max(L, X), Y: Min(Y, Max(T, B - H)) }
}

; The work area of the monitor holding the centre of a window, the primary
; monitor's for 0 or a window that is gone.
_NoticeBanner_WorkArea(Hwnd) {
	if Hwnd && WinExist("ahk_id " . Hwnd) {
		WinGetPos(&WinX, &WinY, &WinW, &WinH, "ahk_id " . Hwnd)
		CentreX := WinX + WinW // 2, CentreY := WinY + WinH // 2
		Loop MonitorGetCount() {
			MonitorGet(A_Index, &MonL, &MonT, &MonR, &MonB)
			if (CentreX >= MonL && CentreX < MonR && CentreY >= MonT && CentreY < MonB) {
				MonitorGetWorkArea(A_Index, &WorkL, &WorkT, &WorkR, &WorkB)
				return { L: WorkL, T: WorkT, R: WorkR, B: WorkB }
			}
		}
	}
	MonitorGetWorkArea(MonitorGetPrimary(), &WorkL, &WorkT, &WorkR, &WorkB)
	return { L: WorkL, T: WorkT, R: WorkR, B: WorkB }
}





; =============================
; =============================
; ======= 2/ The banner =======
; =============================
; =============================

/**
 * One owner's banner: Show draws or replaces its line, Close takes it down.
 */
class NoticeBanner {
	__New() {
		this.Gui := 0
		this.Text := ""
	}

	/**
	 * Shows Text centred at the top of the monitor holding a window. The same
	 * line already up is left alone.
	 * @param {String} Text The translated line.
	 * @param {Integer} Hwnd The window whose monitor shows it, 0 for the primary one.
	 */
	Show(Text, Hwnd := 0) {
		global UI_BG_HEX, UI_TEXT_HEX, UI_FONT_NAME, UI_FONT_SIZE_MAIN, UI_PAD_X, UI_PAD_Y
		global UI_CORNER_RADIUS, UI_SCREEN_MARGIN
		if (Text == "")
			throw ValueError("A notice banner needs a line to show.")
		if IsObject(this.Gui) && this.Text == Text
			return
		this.Close()
		; WS_EX_TRANSPARENT (0x20) lets clicks through and WS_EX_TOOLWINDOW (0x80)
		; keeps it off the taskbar and out of Alt+Tab, the tooltip's own flags.
		G := Gui("+AlwaysOnTop -Caption +E0x20 +E0x80 +LastFound")
		try {
			G.BackColor := UI_BG_HEX
			G.MarginX := UI_PAD_X
			G.MarginY := UI_PAD_Y
			G.SetFont("norm c" . UI_TEXT_HEX . " s" . UI_FONT_SIZE_MAIN, UI_FONT_NAME)
			G.Add("Text", "BackgroundTrans", Text)
			G.Show("Hide AutoSize NoActivate")
			WinGetPos(, , &W, &H, G)
			Scale := A_ScreenDPI / 96
			Radius := Round(UI_CORNER_RADIUS * Scale)
			WinSetRegion(Format("0-0 w{1} h{2} R{3}-{3}", W, H, Radius), G)
			Area := _NoticeBanner_WorkArea(Hwnd)
			At := NoticeBanner_Place(W, H, Area.L, Area.T, Area.R, Area.B, Round(UI_SCREEN_MARGIN * Scale))
			G.Show(Format("x{1} y{2} NoActivate", At.X, At.Y))
		} catch as Err {
			G.Destroy()
			throw Err
		}
		this.Gui := G, this.Text := Text
		_NoticeBanner_Announce(G.Hwnd, Text)
	}

	/** Takes the banner down; nothing happens when none is up. */
	Close() {
		G := this.Gui
		this.Gui := 0, this.Text := ""
		if IsObject(G)
			G.Destroy()
	}

	/**
	 * Whether this owner's banner is up.
	 * @returns {Boolean}
	 */
	IsVisible() => IsObject(this.Gui)
}

; Speaks a new line once when a screen reader runs, on a fresh timer turn: the
; caller may be on the keyboard's path.
_NoticeBanner_Announce(Hwnd, Text) {
	if !A11ySystem_ScreenReaderOn()
		return
	SetTimer(() => A11ySystem_Announce(Hwnd, Text), -1)
}
