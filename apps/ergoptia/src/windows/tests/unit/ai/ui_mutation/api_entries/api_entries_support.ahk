; tests/unit/ai/ui_mutation/api_entries_support.ahk

; ==============================================================================
; MODULE: API Entry Mutation Tests: shared fixtures
; DESCRIPTION:
; Scoped replacements shared by the api_entries mutation tests: the provider
; catalogue, the menu state, the pause, the logger sink and the notifier
; display. Each one runs a body and puts back exactly what it replaced.
; ==============================================================================

#Requires AutoHotkey v2.0

/** A Map that reports the Critical state and a hook at each keyed read. */
class _APIENT_WatchedMap extends Map {
	__New(Pairs*) {
		super.__New(Pairs*)
		this.Critical := []
		this.OnRead := 0
	}

	__Item[Key] {
		get {
			this.Critical.Push(A_IsCritical)
			if HasMethod(this.OnRead, "Call")
				this.OnRead.Call(Key)
			return super[Key]
		}
		set => super[Key] := Value
	}

	Has(Key) {
		this.Critical.Push(A_IsCritical)
		return super.Has(Key)
	}
}

/** Small catalogue: one chat provider, one decisions provider. */
_APIENT_Providers() {
	return Map(
		"chatty", Map("Label", "Chatty", "Format", "openai", "DefaultModel", "chat-default",
			"BaseUrl", "https://chatty.invalid/v1"),
		"judge", Map("Label", "Judge", "Format", "decisions", "DefaultModel", "judge-default",
			"BaseUrl", "https://judge.invalid/v1"))
}

/** Runs Body with a replaced provider catalogue. */
_APIENT_WithProviders(Providers, Body) {
	global LLM_API_PROVIDERS
	Saved := LLM_API_PROVIDERS
	LLM_API_PROVIDERS := Providers
	try return Body.Call()
	finally LLM_API_PROVIDERS := Saved
}

/** Runs Body with a replaced live menu state. */
_APIENT_WithMenu(MenuState, Body) {
	global _LLM_Menu
	Saved := _LLM_Menu
	_LLM_Menu := MenuState
	try return Body.Call()
	finally _LLM_Menu := Saved
}

/** Runs Body while the driver is paused. */
_APIENT_WhilePaused(Body) {
	WasSuspended := A_IsSuspended
	Suspend(true)
	try return Body.Call()
	finally Suspend(WasSuspended)
}

/** Runs Body and returns every log line it wrote, repeated ones included. */
_APIENT_Lines(Body) {
	global _LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Saved := _LOGGER_TEST_SINK, SavedRepeat := _LOGGER_REPEAT_ENABLED
	Lines := []
	_LOGGER_REPEAT_ENABLED := false
	; Without a previous line, the logger withholds nothing as identical to it.
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body.Call()
	finally {
		LoggerSetTestSink(Saved)
		_LOGGER_REPEAT_ENABLED := SavedRepeat
	}
	return Lines
}

/** Counts the lines that hold a text, case included. */
_APIENT_CountLines(Lines, Text) {
	Count := 0
	for Line in Lines
		Count += InStr(Line, Text, true) > 0
	return Count
}

/** Requires one line, of one level, that holds a text. */
_APIENT_AssertLine(Lines, Level, Text) {
	All := ""
	for Line in Lines {
		All .= Line . "`n"
		if InStr(Line, "[" . Level . "]", true) && InStr(Line, Text, true)
			return
	}
	throw Error("no " . Level . " line holds <" . Text . "> in: " . All)
}

/** Runs Body and returns the notices the desktop would have shown. */
_APIENT_Notices(Body) {
	global _NotifierDisplaySink
	Saved := _NotifierDisplaySink
	Shown := []
	NotifierSetDisplaySink((Message, Title, Flag) => (Shown.Push([Message, Title, Flag]), true))
	try Body.Call()
	finally NotifierSetDisplaySink(Saved)
	return Shown
}

/** Requires an exception of one type with one exact message. */
_APIENT_AssertThrows(ExpectedType, ExpectedMessage, Body) {
	try Body.Call()
	catch as Err {
		AssertEqual(ExpectedType, Type(Err))
		AssertEqual(ExpectedMessage, Err.Message)
		return
	}
	throw Error("nothing was thrown, expected: " . ExpectedMessage)
}

/** Runs Body with a private auxiliary owner registry. */
_APIENT_WithOwners(Body) {
	Saved := _LAT_ResetOwners()
	try return Body.Call()
	finally _LAT_RestoreOwners(Saved)
}

/** One complete entry; each field carries the id, so a mix-up shows. */
_APIENT_Entry(Id, Provider := "chatty", Model := "") {
	return Map("Id", Id, "Name", "name-" . Id, "Provider", Provider, "BaseUrl", "https://" . Id . ".invalid/v1",
		"Token", "token-" . Id, "Model", Model == "" ? "model-" . Id : Model)
}

/** The ids of a list of entries, joined, so order counts. */
_APIENT_Ids(Entries) {
	Joined := ""
	for Entry in Entries
		Joined .= (A_Index > 1 ? "," : "") . Entry["Id"]
	return Joined
}
