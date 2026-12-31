; metrics/ui/widgets/window.ahk

; ==============================================================================
; MODULE: Desktop Widgets Window (Windows)
; DESCRIPTION:
; Hosts the shared page of the widgets (common/ui/widgets) on WebView2: the gallery, and
; the settings of each widget on the desktop. The twin of
; common/metrics/engine/view/widgets/widget_session.lua.
;
; FEATURES & RATIONALE:
; 1. Every answer is the whole state, so the page never shows a widget that is gone.
; 2. The state is told again when the desktop changes: a widget the mouse moved, a read
;    that ended.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\desk.ahk

/**
 * The page contract of one window of the widgets.
 */
class WidgetSession {
	static Sequence := 0
	IsClosed := false

	/**
	 * @param {WidgetDeskOwner} Desk
	 * @param {Func} Push (Reply) hands the page a state later.
	 */
	__New(Desk, Push) {
		WidgetSession.Sequence += 1
		this.Token := "widgets-" . WidgetSession.Sequence
		this.Desk := Desk
		Desk.Follow((*) => Push.Call(this.Reply("")))
	}

	/**
	 * Handles one page message.
	 * @param {String|Map} Message "ready", or { action, session, id?, field?, value? }.
	 * @returns {Map} { reply: the page's next state as JSON or "", close: whether the window closes }.
	 */
	Handle(Message) {
		Ignored := Map("reply", "", "close", false)
		if this.IsClosed
			return Ignored
		if Message is String
			return Message == "ready" ? Map("reply", this.Reply(""), "close", false) : Ignored
		if !(Message is Map)
			return Ignored
		Action := Message.Get("action", ""), Token := Message.Get("session", "")
		; A page that never received its token may still close.
		if Action == "cancel" && (Token == this.Token || Token == "")
			return Map("reply", "", "close", true)
		if Token !== this.Token || !(Action is String)
			return Ignored
		Id := Message.Get("id", 0), Field := Message.Get("field", ""), Value := Message.Get("value", "")
		Notice := this.Desk.Act(Action, Id is Number ? Integer(Id) : 0, Field is String ? Field : "", Value is String ? Value : "")
		return Map("reply", this.Reply(Notice), "close", false)
	}

	; What the page draws, as the message it takes, and where it goes when « aim » is not the
	; last one it followed.
	; @param {String} Notice What just happened, "" for nothing.
	Reply(Notice) => "{" . JsonStringLiteral("state") . ":" . JsonStringLiteral(this.Desk.State(this.Token, Notice)) . ","
		. JsonStringLiteral("aim") . ":" . this.Desk.Aims . "," . JsonStringLiteral("target") . ":"
		. JsonStringLiteral(this.Desk.Target) . "}"

	; Ends the session: the statistics of the gallery are no longer read.
	Close() {
		if this.IsClosed
			return
		this.IsClosed := true
		this.Desk.Follow(0)
	}
}

/**
 * Opens the page of the widgets, or brings forward the one already open.
 * @param {String} Target What it shows first: "gallery", "settings", the number of a widget, or "".
 * @param {Func} OpenFn Test seam: OpenFn(Opts) with WebViewHost.TryOpen's result.
 * @returns {Boolean} Whether a window is open.
 */
WidgetWindow_Open(Target := "", OpenFn := 0) {
	if Target != ""
		WidgetDesk_Desk().Aim(Target)
	else
		WidgetDesk_Desk().Target := ""
	if !HasMethod(OpenFn, "Call")
		OpenFn := (Opts) => WebViewHost.TryOpen("widgets", Opts)
	LoggerInfo("Widgets", "Opening the page of the widgets.")
	Owner := { Session: 0 }
	Opened := OpenFn.Call(Map("RunsWhilePaused", true,
		"OnReady", (ReadyHost) => WidgetWindow_Start(ReadyHost, Owner),
		"OnMessage", (MessageHost, Message) => WidgetWindow_Deliver(MessageHost, Owner, Message),
		"OnClosed", (*) => WidgetWindow_End(Owner)))
	return IsObject(Opened)
}

; Starts the session of a window that is ready.
WidgetWindow_Start(Host, Owner) {
	if !Owner.Session
		Owner.Session := WidgetSession(WidgetDesk_Desk(), (Reply) => WidgetWindow_Send(Host, Reply))
	WidgetDesk_Pace()
	WidgetWindow_Deliver(Host, Owner, "ready")
}

/**
 * Hands one page message to its session and carries out the answer.
 * @param {Object} Host The window's WebViewHost.
 * @param {Object} Owner { Session }.
 * @param {String|Map} Message
 */
WidgetWindow_Deliver(Host, Owner, Message) {
	if !Owner.Session
		return
	Result := Owner.Session.Handle(Message)
	WidgetDesk_Pace()
	if Result["close"] {
		Host.Close()
		return
	}
	if Result["reply"] != ""
		WidgetWindow_Send(Host, Result["reply"])
}

WidgetWindow_Send(Host, Reply) {
	Host.Eval("window.receiveWidgets(" . Reply . ")")
}

; The window closed: the widgets alone say what still runs.
WidgetWindow_End(Owner) {
	if !Owner.Session
		return
	Owner.Session.Close()
	Owner.Session := 0
	WidgetDesk_Pace()
}
