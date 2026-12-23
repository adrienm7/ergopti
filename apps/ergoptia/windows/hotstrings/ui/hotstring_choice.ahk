; hotstrings/ui/hotstring_choice.ahk

; ==============================================================================
; MODULE: Hotstring Choice List
; DESCRIPTION:
; The palette's window as the list at the caret of a trigger with several
; results, and as the palette of a « {palette:#category} » hotstring: both report
; what the user picked, or that nothing was, to the template that waits
; (hotstrings/engine/template/draws.ahk). The page is
; _shared/ui/hotstring_palette (page/choice_list.js for the list); the macOS and Linux hosts
; answer the same messages through
; _shared/hotstrings/engine/catalogue/choice_session.lua.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\hotstring_palette.ahk

/**
 * The page contract of one choice list: it offers its lines and settles once.
 */
class HotstringChoiceSession {
	static Sequence := 0

	/**
	 * @param {Array} Lines The texts to show, in order.
	 * @param {Object} Answer A HotstringPaletteAnswer.
	 */
	__New(Lines, Answer) {
		if !(Lines is Array) || !Lines.Length
			throw ValueError("A choice list needs its lines.")
		HotstringChoiceSession.Sequence += 1
		this.Token := "hotstring-choice-" . HotstringChoiceSession.Sequence
		this.Lines := Lines
		this.Answer := Answer
	}

	/**
	 * Handles one page message.
	 * @param {String|Map} Message "ready", or { action: insert|cancel, session, id? }.
	 * @returns {Map} { reply: the page state as JSON or "", close: whether the window closes }.
	 */
	Handle(Message) {
		Ignored := Map("reply", "", "close", false)
		if this.Answer.Settled
			return Ignored
		if (Message is String)
			return Message == "ready" ? Map("reply", this.Json(), "close", false) : Ignored
		if !(Message is Map)
			return Ignored
		Action := Message.Get("action", ""), Token := Message.Get("session", "")
		; The page may close before its lines arrived: it has no token yet.
		if (Action == "cancel" && (Token == this.Token || Token == "")) {
			this.Answer.Decline()
			return Map("reply", "", "close", true)
		}
		Id := Message.Get("id", "")
		if (Action != "insert" || Token !== this.Token || !(Id is String) || !RegExMatch(Id, "^r([1-9]\d{0,2})$", &Match)
			|| Integer(Match[1]) > this.Lines.Length)
			return Ignored
		this.Answer.Choose(Integer(Match[1]))
		return Map("reply", "", "close", true)
	}

	/** The state the page receives, as JSON. */
	Json() {
		Rows := ""
		for Index, Line in this.Lines
			Rows .= (Index == 1 ? "" : ",") . "{" . _HSP_Pair("id", "r" . Index) . "," . _HSP_Pair("output", Line) . "}"
		return "{" . _HSP_Pair("session", this.Token) . "," . _HSP_Pair("mode", "choose") . ","
			. JsonStringLiteral("entries") . ":[" . Rows . "]," . JsonStringLiteral("keys") . ":{"
			. _HSP_Pair("modifier", "ctrl") . "}}"
	}
}

/**
 * The one answer a waiting template hears, once its window has closed.
 */
class HotstringPaletteAnswer {
	Settled := false

	/**
	 * @param {Integer} Previous The window the trigger was typed in.
	 * @param {Func} Chosen (Choice), once that window is active again.
	 * @param {Func} Cancelled (), once the palette closed.
	 */
	__New(Previous, Chosen, Cancelled) {
		this.Previous := Previous
		this.Chosen := Chosen
		this.Cancelled := Cancelled
	}

	Choose(Choice) {
		if !this.Settle()
			return
		Back := () => (_HSP_ActivatePrevious(this.Previous) ? this.Chosen.Call(Choice) : this.Cancelled.Call())
		TimerSetCallback(Back, -TimingsGet("ui", "hotstring_palette_insert_delay_ms"))
	}

	; The palette closed without a choice. Windows gives the focus back itself; a
	; user who left for another window stays there.
	Decline(*) {
		if this.Settle()
			TimerSetCallback(() => this.Cancelled.Call(), -TimingsGet("ui", "hotstring_palette_insert_delay_ms"))
	}

	; Another action of the palette took over (the editor opened): nothing to type.
	Settle() {
		if this.Settled
			return false
		this.Settled := true
		return true
	}
}

/**
 * Shows a short list at the caret.
 * @param {Array} Lines The texts to show, in order.
 * @param {Func} Chosen (Index), once the window of the trigger is active again.
 * @param {Func} Cancelled () when the list closed without a choice.
 * @param {Func} OpenFn Test seam: OpenFn(Opts) with WebViewHost.TryOpen's result.
 * @returns {Boolean} Whether the list opened; neither Func is called otherwise.
 */
HotstringPalette_Choose(Lines, Chosen, Cancelled, OpenFn := 0) {
	Answer := HotstringPaletteAnswer(WIGetForegroundHwnd(), Chosen, Cancelled)
	return _HSP_Present(HotstringChoiceSession(Lines, Answer), Answer,
		Map("Place", (W, H) => _TooltipPlaceOnScreen(_TooltipResolvePosition(true), W, H)), OpenFn)
}

/**
 * Opens the palette on some of its rows for a template that waits.
 * @param {Map} Catalogue { entries, records }: the only rows to offer.
 * @param {Func} Chosen (Record), once the window of the trigger is active again.
 * @param {Func} Cancelled () when the palette closed without a choice.
 * @param {Func} OpenFn Test seam, as for HotstringPalette_Choose.
 * @returns {Boolean} Whether the palette opened.
 */
HotstringPalette_Pick(Catalogue, Chosen, Cancelled, OpenFn := 0) {
	Previous := WIGetForegroundHwnd()
	Answer := HotstringPaletteAnswer(Previous, Chosen, Cancelled)
	Ports := _HSP_Ports(Previous, "")
	Ports["entries"] := () => Catalogue
	Ports["insert"] := (Record) => (Answer.Choose(Record), true)
	EditEntry := Ports["edit"], CreateEntry := Ports["create"]
	Ports["edit"] := (Args*) => (Answer.Settle(), EditEntry.Call(Args*))
	Ports["create"] := (Args*) => (Answer.Settle(), CreateEntry.Call(Args*))
	return _HSP_Present(HotstringPaletteSession(Ports), Answer, Map(), OpenFn)
}

; Opens the palette's window for a session a template waits on. A palette already
; open belongs to someone else. Unlike the palette itself, this window ends in
; typing: a pause made while it is open holds its answer (no RunsWhilePaused).
_HSP_Present(Session, Answer, Opts, OpenFn) {
	if !HasMethod(OpenFn, "Call") {
		if WebViewHost.IsOpen("hotstring_palette")
			return false
		OpenFn := (Opts) => WebViewHost.TryOpen("hotstring_palette", Opts)
	}
	Opts["OnReady"] := (Host) => HotstringPalette_Deliver(Host, Session, "ready")
	Opts["OnMessage"] := (Host, Message) => HotstringPalette_Deliver(Host, Session, Message)
	Opts["OnClosed"] := ObjBindMethod(Answer, "Decline")
	LoggerInfo("HotstringPalette", "Opening the hotstring palette for a template.")
	if IsObject(OpenFn.Call(Opts))
		return true
	; The caller hears false: a late close must not answer a second time.
	Answer.Settle()
	return false
}
