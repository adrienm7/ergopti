; tests/support/updater/manual_check.ahk

; ==============================================================================
; MODULE: Manual Update Check For Tests
; DESCRIPTION:
; Runs a click on "Check for updates" as if the updater had just started: the
; window, the menu and the network are replaced by a list of what they were
; asked, in order, and every global is put back afterwards.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\scripted_request.ahk
#Include %A_LineFile%\..\fresh_requests.ahk

; What one check did.
class ManualCheck {
	; Events: "menu 1" (the menu is rebuilt while a check runs), "menu 0", "begin",
	; "show", "offer", "abandon" and "ask list" or "ask feed", in order.
	Events := [], Shown := 0, OnList := 0, OnFeed := 0, Log := ""
	; The time, from 1, at which the check learns that nobody waits for it any more.
	Ends := 0, Asked := 0

	__New() {
		this.Request := _Updater_NewRequestContext(UPDATER_REQUEST_ORIGIN_MANUAL, false, "dev")
		this.Request.OtherChannels := ["others"], this.Request.Withheld := Map("withheld", 1)
	}

	; The events since the last call, as one text.
	Seen() {
		Text := ""
		for Event in this.Events
			Text .= (A_Index > 1 ? ", " : "") . Event
		this.Events := []
		return Text
	}

	; What the window was told, as "key=value" in the order of the names.
	Answer() {
		Text := ""
		for Key, Value in this.Shown
			Text .= (A_Index > 1 ? " " : "") . Key . "=" . (IsObject(Value) ? this.Name(Value) : Value)
		return Text
	}

	Name(Value) {
		for Known in ["OtherChannels", "Withheld", "NetworkFailureReport"]
			if this.Request.HasOwnProp(Known) && this.Request.%Known% == Value
				return Known
		return Type(Value)
	}

	MayPublish(Request) {
		AssertTrue(Request == this.Request, "the answer belongs to the check that asked")
		return ++this.Asked != this.Ends
	}

	; Hands an answer to the check and keeps the lines it logged.
	Complete(Json, Arguments*) {
		this.Events := [], this.Asked := 0, this.Shown := 0
		this.Log := UpdaterLog_Of(() => _Updater_OneClickUpdateCallback(Json, "1.0.0", this.Request, Arguments*))
	}
}

; @param Fn {Func} Called with a ManualCheck.
; @param Doubles {Array} More pairs for UpdaterDoubles_With.
ManualCheck_With(Fn, Doubles := []) => UpdaterRequests_Fresh(() => _ManualCheck_Run(ManualCheck(), Fn, Doubles))

_ManualCheck_Run(Check, Fn, Doubles) {
	global _UpdaterCheckInProgress
	Saved := _UpdaterCheckInProgress
	Note(Event, Request) {
		AssertTrue(Request.Origin == UPDATER_REQUEST_ORIGIN_MANUAL, "a click asks for itself")
		Check.Events.Push(Event)
		return true
	}
	Ask(Source, Channel, Request, OnJson) {
		Check.On%Source% := OnJson, Check.Request := Request
		return Note("ask " . Source . " " . Channel, Request)
	}
	All := [[_Updater_ScheduleMenuRebuildForRequest, (Request, *) => Note("menu " . _UpdaterCheckInProgress, Request)],
		[UpdateCheck_Begin, (Request, Current) => Note("begin " . Current, Request)],
		[UpdateCheck_ShowResult, (Request, State) => (Check.Shown := State, Note("show", Request))],
		[UpdateCheck_ShowAvailable, (Release, Request) => (Check.Shown := Release, Note("offer", Request))],
		[UpdateCheck_Abandon, (Request) => Note("abandon", Request)],
		[_Updater_FetchLatestJsonAsync, (Arguments*) => Ask("List", Arguments*)],
		[_Updater_FetchFeedJsonAsync, (Arguments*) => Ask("Feed", Arguments*)],
		[Updater_IsLocalSource, () => false], [Updater_CurrentVersion, () => "1.0.0"], [_Updater_InstalledChannel, () => "dev"]]
	All.Push(Doubles*)
	try {
		_UpdaterCheckInProgress := false
		return UpdaterDoubles_With(All, () => Fn(Check))
	} finally
		_UpdaterCheckInProgress := Saved
}
