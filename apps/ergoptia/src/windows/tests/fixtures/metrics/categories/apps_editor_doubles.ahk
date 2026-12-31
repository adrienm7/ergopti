; tests/fixtures/metrics/categories/apps_editor_doubles.ahk

; ==============================================================================
; MODULE: Application Editor Doubles
; DESCRIPTION:
; Loads the dashboard's application editor with a page, dialogs and a store that
; are recorded doubles; no window is shown.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../child_watch.ahk
#Include ../../../../core/text/engine/json.ahk
#Include ../../../../core/lifecycle/engine/value_check.ahk
#Include ../../../../metrics/engine/apps/editor.ahk


class KLWV {
	static windows := Map()
}

class KLAppCatConst {
	static UNEDITED_SCORE := 0
}

; The page: its address, and what happens when it is read for the Nth time.
class Page {
	reads := 0, at := 0, then := 0, url := "file://apps", asked := 0, lost := 0
	; Whether another thread has not closed it yet: it does at the check of the page numbered "lost".
	Open() => !this.lost || ++this.asked < this.lost
	Source {
		get {
			this.reads += 1
			if this.reads == this.at
				this.then.Call()
			return this.url
		}
	}
}

; A real window that is never shown; what is put in it is written down.
class Dialog extends Gui {
	AddText(Options, Text) => Called("text", Options, Text)
	AddEdit(Options, Value) => (Called("edit", Options, Value), Child.answers["field"] := Surface("field"), Child.answers["field"])
	AddButton(Options, Text) => (Called("button", Options, Text), Surface(Text))
	SetFont(Options) => Called("font", Options)
	OnEvent(Event, Callback) => (Called("on", Event), Child.answers["on " . Event] := Callback)
	Show(Options) => Called("show", Options)
	Destroy() => (Called("destroy"), super.Destroy())
}

t(Key) => InStr(Key, "chooser_placeholder") || InStr(Key, "score_prompt") ? "[" . Key . " %s]" : "[" . Key . "]"
KLWV_Current(Which, Epoch) => Which == "apps" && Epoch == Child.answers.Get("epoch", 3) && View.Open() ? KLWV.windows["apps"] : 0
KLWV_ClaimFullBuild(Entry) => Called("claim")
KLWV_OnFullBuildTerminal(Args*) => Called("built", Args*)
KLPF_RequestBuild(Which, Root, Kind, Epoch, Callback) => (Child.answers["terminal"] := Callback, Called("build", Which, Root, Kind, Epoch))
KL_AppCat_EditorStoreSnapshot(Root) => Called("store", Root) ? Child.answers.Get("stored", Map()) : false
KL_AppCat_EditorSnapshot(App, Root) => Called("snapshot", App, Root) ? Map("current_type", "old", "current_score", 1) : false
KL_AppCat_CommitEdit(Snapshot, Category, Score, Full, Admission) => Called("commit", Category, Score, Full.Call(), Admission.Call())
AppPicker_Show(Options) => Called("picker")
AppPicker_ClaimReceipt(Receipt, List) => Called("pick", Receipt["name"], List.Length)
AppPicker_RetireReceipt(Receipt) => Called("retire", Receipt["name"])
TimerSetCallback(Callback, Period) => Called("timer", Period)
Gui_Create(Options, Title) => (Called("window", RegExReplace(Options, "\d+", "N"), Title), Child.answers["dialog"] := Dialog())
; The size of the text the person chose in the system: the usual one
RegRead(Key, Name, Default) => Default
Gui_HarmoniseButtonWidths(Buttons) => Called("widths", Buttons.Length)
WinWaitClose(Title) => Called("wait", Title == "ahk_id " . Child.answers["hwnd"], A_IsCritical ? "alone" : "open")

Refuse(*) {
	throw Error("it broke")
}

global Entry := 0, Request := 0, View := 0

Reset() {
	global View := Page(), Entry := Map("webview", View, "navigation_url", View.url, "metrics_dir", "root", "gui", {Hwnd: A_ScriptHwnd})
	global Request := Map("active", true, "action", "edit", "app", "a.exe", "root", "root", "url", View.url, "webview", View, "ports", Map())
	Entry["apps_editor_request"] := Request
	KLWV.windows["apps"] := Entry
}

; Nothing of the request is left.
Gone() => !Entry.Has("apps_editor_request") && !Request["active"]

; The page closes when it is read for the Nth time from now.
CloseAt(N) => (View.at := View.reads + N, View.then := () => KLWV.windows["apps"] := 0)

; Runs Body once for each reading of the page it makes, with the page closed there.
; Answers each time "answer calls", without repeats.
ClosedAnywhere(Body) {
	Text := "", N := 0
	loop {
		Reset()
		CloseAt(++N)
		Calls()
		Answer := Body.Call()
		if View.reads < N
			return Text
		Text .= (N > 1 ? "`n" : "") . Answer . " " . Calls()
	}
}

; The answers of the two questions, in turn.
Answering(Category, Score, Result := "OK", Result2 := "OK") {
	Asked := 0
	return (Prompt, Title, Options, Default) => (Called("ask", Prompt, Title, Options, Default),
		++Asked == 1 ? {Result: Result, Value: Category} : {Result: Result2, Value: Score})
}

Ports(Category := "new", Score := "2", More*) {
	Request["ports"] := Map("input", Answering(Category, Score, More*), "message", (Text, Title, Options) => Called("tell", Title, Options))
}

global QUESTIONS := "snapshot a.exe root, ask [metrics_apps.chooser_placeholder a.exe] [metrics_apps.window_title]  old, "
	. "ask [metrics_apps.score_prompt a.exe] [metrics_apps.score_title]  1"
