; tests/meta/menu/test_init_popup_handlers_retired_at_exit.ahk

; ==============================================================================
; MODULE: Window-message handlers retired before exit
; DESCRIPTION:
; A reload a successor requests is accepted inside the tray's modal menu loop
; when the menu is open, and that loop keeps dispatching messages to the
; script's windows while the script frees its variables: each handler it
; reaches fails on a freed static and opens one error window per message
; (maintainer report 2026-12-03, a script-control slot change, the error at the
; counters owner's `return Owner`). Every window-message handler the driver
; registers must therefore be removed by the exit sequence, and the open menu
; closed before its own handlers go.
;
; MECHANISM: derived, not listed. Every OnMessage registration of a named
; function is found in the production source; each must have a matching
; removal (third argument 0) inside a function Ergopti_OnShutdown reaches
; through at most a few calls. The exemptions below say why a handler cannot
; be live at exit.
; ==============================================================================

#Requires AutoHotkey v2.0

/** Handlers that cannot be registered when the driver exits, with why. */
_IPRE_Exempt() {
	return Map(
		"_RegionSelectDown", "registered only during a screen-region capture, which removes it when the capture ends",
		"_RegionSelectRightDown", "registered only during a screen-region capture, which removes it when the capture ends")
}

/** The function enclosing a source position: the last top-level definition before it. */
_IPRE_EnclosingFunction(Src, Pos) {
	Owner := ""
	DefPos := 1
	Before := SubStr(Src, 1, Pos)
	while (DefPos := RegExMatch(Before, "m)^([A-Za-z_][\w]*)\([^)\n]*\)\s*\{", &Def, DefPos)) {
		Owner := Def[1]
		DefPos += Def.Len
	}
	return Owner
}

/** The handlers registered through OnMessage with a named function, by name. */
_IPRE_RegisteredHandlers(Src) {
	Handlers := Map()
	Pos := 1
	while (Pos := RegExMatch(Src,
			"OnMessage\(\s*([A-Za-z0-9_.]+)\s*,\s*([A-Za-z_][\w.]*)\s*(?:\)|,\s*(-?\d+)\s*\))", &M, Pos)) {
		if (M[3] != "0" && !RegExMatch(M[2], "^(Callback|Fn|Handler|Message|Payload|lParam|wParam)$"))
			Handlers[M[2]] := M[1]
		Pos += M.Len
	}
	return Handlers
}

/** Whether Ergopti_OnShutdown reaches Name through at most Depth calls. */
_IPRE_ReachedFromExit(Src, Exit, Name, Depth := 4) {
	Frontier := Map(Name, true)
	Seen := Map()
	loop Depth {
		Next := Map()
		for Callee in Frontier {
			if InStr(Exit, Callee . "(")
				return true
			Seen[Callee] := true
			Pos := 1
			while (Pos := RegExMatch(Src, "(?<![\w.])" . Callee . "\(", &C, Pos)) {
				Caller := _IPRE_EnclosingFunction(Src, Pos)
				if (Caller != "" && Caller != Callee && !Seen.Has(Caller))
					Next[Caller] := true
				Pos += C.Len
			}
		}
		if (Next.Count == 0)
			return false
		Frontier := Next
	}
	return false
}

_IPRE_EveryHandlerIsRemovedByTheExit() {
	Src := _DriverSourceNoComments()
	Handlers := _IPRE_RegisteredHandlers(Src)
	Assert(Handlers.Has("MenuPopulation_OnInitPopup") && Handlers.Has("TrayMenuFont_OnDrawItem")
		&& Handlers.Has("_OnMenuCommandWmCommand"),
		"the window-message registrations must be found; a missing known handler means the scan is vacuous")
	Exit := _DriverFuncBody("Ergopti_OnShutdown")
	Assert(Exit != "", "Ergopti_OnShutdown must exist in the driver source")
	Exempt := _IPRE_Exempt()
	for Handler, Message in Handlers {
		if Exempt.Has(Handler)
			continue
		Removal := "OnMessage\(\s*" . StrReplace(Message, ".", "\.") . "\s*,\s*"
			. StrReplace(Handler, ".", "\.") . "\s*,\s*0\s*\)"
		Found := false
		Pos := 1
		while (!Found && (Pos := RegExMatch(Src, Removal, &R, Pos))) {
			Owner := _IPRE_EnclosingFunction(Src, Pos)
			Found := Owner != "" && _IPRE_ReachedFromExit(Src, Exit, Owner)
			Pos += R.Len
		}
		Assert(Found, "the window-message handler " . Handler . " (" . Message
			. ") must be removed (OnMessage(..., " . Handler . ", 0)) by a teardown Ergopti_OnShutdown reaches, "
			. "or an exit decided inside the open tray menu reaches it with freed variables")
	}
	for Handler in Exempt
		Assert(Handlers.Has(Handler), "the exemption " . Handler . " no longer names a registered handler: drop it")
	Population := _DriverFuncBody("MenuPopulation_Shutdown")
	Close := InStr(Population, "TrayMenuCancelNavigation(")
	Assert(Close > 0 && Close < InStr(Population, "OnMessage("),
		"MenuPopulation_Shutdown must close the open tray menu before it removes its handler")
}

Test("menu: every window-message handler is removed by the exit after the open menu closes (init-popup-exit)",
	_IPRE_EveryHandlerIsRemovedByTheExit)
