; tests/unit/ai/prediction/test_prediction_request_admission.ahk

; ==============================================================================
; MODULE: Prediction Request Admission (Windows)
; DESCRIPTION:
; What a prediction request may carry before it is sent: the prompt override of
; a binding, the token budgets of a call and of its retry, the field the answer
; may be typed into, and the applications predictions never run in. Each
; refusal is checked with its reason, each limit just below, at and above it.
;
; FEATURES & RATIONALE:
; 1. The first section is the fixture of the prediction execution tests: the
;    real engine on recorded tooltip, HTTP and timer ports, with one ordered
;    journal of what those ports received.
; 2. Every global the scenarios touch is put back by the fixture itself.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Shared fixture =======
; =================================
; =================================

; A tooltip port that writes every call into the journal it is given.
class _LXA_Tooltip {
	__New(Journal) {
		this.Journal := Journal
		this.Opts := 0
		this.Visible := false
		this.Loading := false
		this.Token := 0
		this.Receipt := 1
		; Run inside the call of the same name, as a keystroke would interrupt it
		this.DuringOpts := 0
		this.DuringPresentedToken := 0
	}

	SetDisplayOpts(Opts) {
		this.Opts := Opts
		this.Journal.Push(Map("kind", "opts", "opts", Opts))
		if this.DuringOpts
			this.DuringOpts.Call()
	}

	Show(Slots, Active, IsFinal, Meta) {
		Texts := ""
		for Index, Slot in Slots
			Texts .= (Index == 1 ? "" : "|") . (IsObject(Slot) ? Slot.Text : Slot)
		this.Journal.Push(Map("kind", IsFinal ? "final" : "show", "slots", Slots.Clone(), "texts", Texts,
			"active", Active, "meta", Meta, "opts", this.Opts))
		this.Visible := true, this.Loading := false
		this.Token := { Slots: Slots }
		return this.Receipt
	}

	ShowLoading(Meta) {
		this.Journal.Push(Map("kind", "loading", "meta", Meta))
		this.Visible := true, this.Loading := true
		this.Token := { Slots: [] }
	}

	IsVisible() {
		return this.Visible
	}

	IsLoading() {
		return this.Loading
	}

	PresentedToken() {
		Token := this.Token
		if this.DuringPresentedToken
			this.DuringPresentedToken.Call()
		return Token
	}

	Hide(Token) {
		this.Journal.Push(Map("kind", "hide", "token", Token))
		this.Visible := false, this.Loading := false
		return true
	}

	MarkChainStart() {
		this.Journal.Push(Map("kind", "chain_start"))
	}

	MarkChainTiming(NowTick) {
		this.Journal.Push(Map("kind", "chain_timing", "tick", NowTick))
	}
}

; An HttpClient port that keeps every request with its callbacks.
class _LXA_Http {
	__New(Journal) {
		this.Journal := Journal
		this.Posts := []
	}

	Post(Entry, SystemPrompt, Context, Temperature, OnSuccess, OnFail, Tail := "",
			MaxTokens := "", Kind := "", TimeoutMs := 0, CurrentFn := 0) {
		this.Posts.Push(Map("entry", Entry, "system", SystemPrompt, "ctx", Context, "temp", Temperature,
			"ok", OnSuccess, "fail", OnFail, "tail", Tail, "tokens", MaxTokens, "kind", Kind,
			"timeout", TimeoutMs, "current", CurrentFn))
		this.Journal.Push(Map("kind", "post"))
		return this.Posts.Length
	}

	Cancel(SpareKind := "") {
		this.Journal.Push(Map("kind", "http_cancel", "spare", SpareKind))
		return true
	}
}

; A TimerScheduler port that arms nothing: a scenario fires what it holds.
class _LXA_Timer {
	__New(Journal) {
		this.Journal := Journal
		this.Armed := []
	}

	After(Callback, DelayMs) {
		this.Armed.Push(Map("callback", Callback, "delay", DelayMs))
		this.Journal.Push(Map("kind", "arm"))
	}

	Cancel(Callback) {
	}
}

; What a scenario receives: the ports, their journal and the log lines.
class _LXA_World {
	__New() {
		this.Journal := []
		this.Lines := []
		this.Tooltip := _LXA_Tooltip(this.Journal)
		this.Http := _LXA_Http(this.Journal)
		this.Timer := _LXA_Timer(this.Journal)
		; Called with each log line, as a hook that interrupts the logger would be
		this.DuringLog := 0
	}

	Posts => this.Http.Posts

	Log(Line) {
		this.Lines.Push(Line)
		if this.DuringLog
			this.DuringLog.Call(Line)
	}

	; The port calls in order, display options left out: they precede each paint.
	Order() {
		Text := ""
		for Entry in this.Journal {
			if (Entry["kind"] != "opts")
				Text .= (Text == "" ? "" : " ") . Entry["kind"]
		}
		return Text
	}

	; Forgets what was recorded so far; the same line may then be written again.
	Clear() {
		global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		this.Journal.Length := 0
		this.Lines.Length := 0
	}

	; The last journal entry of one kind.
	Last(Kind) {
		Index := this.Journal.Length
		while (Index >= 1) {
			if (this.Journal[Index]["kind"] == Kind)
				return this.Journal[Index]
			Index -= 1
		}
		throw Error("the ports never received '" . Kind . "', only: " . this.Order())
	}

	; How many log lines hold Needle.
	Logged(Needle) {
		Count := 0
		for Line in this.Lines {
			if InStr(Line, Needle, true)
				Count += 1
		}
		return Count
	}
}

/**
 * Runs Body(World) on the real engine with its three ports recorded.
 * @param {Map} Settings Engine keys laid over one prediction of the "basic"
 *     prompt on the recorded API backend, from one word up to five.
 * @param {Func} Body Receives the _LXA_World.
 */
_LXA_Run(Settings, Body) {
	global _LLM_Engine, _LLM_Menu, _LLM_Live, _LLM_Deps_State, _LLM_Bridge_Buffer
	global _LLM_Ollama_Async, _LLM_Ollama_Pending, _LLM_Ollama_ActiveStreams, _LLM_Ollama_IsReady
	global _LLM_Ollama_WarmupStartedTick, _LLM_Ollama_WarmupRetryModel
	global HSE_PreviewSwitches, _TooltipActiveSurface, _Stub_LlmLogCalls, _Stub_LlmLogFailedCalls
	global _LOGGER_TEST_SINK, _LOGGER_REPEAT_ENABLED, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	global _LOGGER_DEBUG_ENABLED, _LOGGER_INFO_ENABLED, _LOGGER_WARN_ENABLED, _LOGGER_ERROR_ENABLED
	Names := ["_LLM_Engine", "_LLM_Menu", "_LLM_Live", "_LLM_Deps_State", "_LLM_Bridge_Buffer",
		"_LLM_Ollama_Async", "_LLM_Ollama_Pending", "_LLM_Ollama_ActiveStreams", "_LLM_Ollama_IsReady",
		"_LLM_Ollama_WarmupStartedTick", "_LLM_Ollama_WarmupRetryModel",
		"HSE_PreviewSwitches", "_TooltipActiveSurface", "_Stub_LlmLogCalls", "_Stub_LlmLogFailedCalls",
		"_LOGGER_TEST_SINK", "_LOGGER_REPEAT_ENABLED", "_LOGGER_DEDUP_KEY", "_LOGGER_DEDUP_COUNT",
		"_LOGGER_DEBUG_ENABLED", "_LOGGER_INFO_ENABLED", "_LOGGER_WARN_ENABLED", "_LOGGER_ERROR_ENABLED"]
	Saved := Map()
	for Name in Names
		Saved[Name] := %Name%
	Displays := _LLM_Engine_SlotDisplayStore()
	SavedCtx := Displays.Ctx, SavedByText := Displays.ByText
	SavedPorts := Map()
	World := _LXA_World()
	; No deferred callback of the scenario may run before its state is put back.
	PreviousCritical := Critical("On")
	; The window of _LXA_Source is hidden, and the engine names its program.
	PreviousHidden := DetectHiddenWindows(true)
	try {
		_LLM_Engine := _LPP_Engine(Saved["_LLM_Engine"])
		for Key, Value in Map("request_id", 40, "profile_id", "basic", "n_predictions", 1,
				"show_all_at_once", false, "show_info_bar", false, "temperature", "0.4",
				"auto_raise_temp", true, "timer_active", false, "pending_timer", "",
				"request_prompt_override", "", "while_hotstring_tooltip", "wait")
			_LLM_Engine[Key] := Value
		for Key, Value in Settings
			_LLM_Engine[Key] := Value
		_LLM_Menu := _LPP_Menu(false)
		_LLM_Live := Map("active", false, "profile_id", "", "num_predictions", 0)
		_LLM_Ollama_Async := Map(), _LLM_Ollama_Pending := "", _LLM_Ollama_ActiveStreams := []
		_LLM_Ollama_IsReady := true
		HSE_PreviewSwitches := Map("preview_ai_enabled", true)
		_TooltipActiveSurface := 0
		_Stub_LlmLogCalls := [], _Stub_LlmLogFailedCalls := []
		Displays.Ctx := "", Displays.ByText := Map()
		SavedPorts["tooltip"] := LLM_Engine_SetPort("tooltip", World.Tooltip)
		SavedPorts["http"] := LLM_Engine_SetPort("http", World.Http)
		SavedPorts["timer"] := LLM_Engine_SetPort("timer", World.Timer)
		_LOGGER_REPEAT_ENABLED := false
		_LOGGER_DEBUG_ENABLED := true, _LOGGER_INFO_ENABLED := true
		_LOGGER_WARN_ENABLED := true, _LOGGER_ERROR_ENABLED := true
		LoggerSetTestSink((Line) => World.Log(Line))
		World.Clear()
		Body(World)
	} finally {
		for PortName, Owner in SavedPorts
			LLM_Engine_SetPort(PortName, Owner)
		Displays.Ctx := SavedCtx, Displays.ByText := SavedByText
		for Name in Names
			%Name% := Saved[Name]
		DetectHiddenWindows(PreviousHidden)
		Critical(PreviousCritical)
	}
}

; The field every scenario types into: this process' own window, so that the
; engine can name the application it belongs to.
_LXA_Source() {
	return Map("hwnd", A_ScriptHwnd, "control", 7)
}

; The file name of the program that runs the tests, the application of _LXA_Source.
_LXA_OwnProgram() {
	SplitPath(A_AhkPath, &Name)
	return Name
}

; How a call ended: "accepted", or the type and message of what it threw.
_LXA_Outcome(Fn) {
	try
		Fn.Call()
	catch Any as Failure
		return Type(Failure) . ": " . Failure.Message
	return "accepted"
}

/**
 * Runs Body(Window, Edit) with a window of this process in the foreground and
 * its edit field focused, then gives the foreground back.
 * @param {String} EditOptions Extra options of the field ("Password").
 * @param {Func} Body Receives the window and the field.
 */
_LXA_WithFocusedField(EditOptions, Body) {
	Previous := WIGetForegroundHwnd()
	PreviousCritical := Critical("Off")
	Window := Gui(, "Prediction source")
	try {
		Field := Window.AddEdit("w200 " . EditOptions)
		Window.Show("w220 h60")
		WinActivate("ahk_id " . Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000),
			"the fixture window takes the foreground")
		ControlFocus(Field.Hwnd)
		AssertEqual(Field.Hwnd, WIGetFocusedControlToken(), "the fixture field has the focus")
		Critical("On")
		Body(Window, Field)
	} finally {
		Critical("Off")
		Window.Destroy()
		if Previous && WinExist("ahk_id " . Previous)
			WinActivate("ahk_id " . Previous)
		Critical(PreviousCritical)
	}
}





; ======================================
; ======================================
; ======= 2/ The prompt override =======
; ======================================
; ======================================

_LXA_OverrideRefusals() {
	Prefix := "ValueError: A prompt override"
	Cases := [
		[1, "TypeError: A prompt override must be a Map, got Integer."],
		["basic", "TypeError: A prompt override must be a Map, got String."],
		[0.0, "TypeError: A prompt override must be a Map, got Float."],
		[Map(), Prefix . " must name a profile."],
		[Map("profile_id", ""), Prefix . " must name a profile."],
		[Map("profile_id", 5), Prefix . " must name a profile."],
		[Map("profile_id", "basic", "num_predictions", -1), Prefix . "'s prediction count is out of range: -1."],
		[Map("profile_id", "basic", "num_predictions", 1), "accepted"],
		[Map("profile_id", "basic", "num_predictions", 10), "accepted"],
		[Map("profile_id", "basic", "num_predictions", 11), Prefix . "'s prediction count is out of range: 11."],
		[Map("profile_id", "basic", "num_predictions", "3"), Prefix . "'s prediction count is out of range: 3."],
		[Map("profile_id", "basic", "live", 2), "TypeError: A prompt override's live flag must be a Boolean."],
		[Map("profile_id", "basic", "live", -1), "TypeError: A prompt override's live flag must be a Boolean."],
		[Map("profile_id", "basic", "live", "1"), "TypeError: A prompt override's live flag must be a Boolean."],
		[Map("profile_id", "translate", "translation_target", "en"), "accepted"],
		[Map("profile_id", "translate", "translation_target", ""),
			"ValueError: A translation override must carry an admitted language target."],
		[Map("profile_id", "basic", "translation_target", "en"),
			"ValueError: A translation override must carry an admitted language target."]
	]
	for Index, Row in Cases
		AssertEqual(Row[2], _LXA_Outcome(_LLM_Engine_NormalizePromptOverride.Bind(Row[1])),
			"override case " . Index)
}
Test("LLM prompt override: each malformed override is refused with its reason", _LXA_OverrideRefusals)

_LXA_OverrideCopy() {
	AssertEqual(0, _LLM_Engine_NormalizePromptOverride(0), "an ordinary request carries no override")
	Given := Map("profile_id", "advanced")
	Checked := _LLM_Engine_NormalizePromptOverride(Given)
	AssertEqual(3, Checked.Count, "no translation target is invented")
	AssertEqual("advanced", Checked["profile_id"])
	AssertEqual(0, Checked["num_predictions"], "an override without a count keeps the menu's")
	AssertTrue(Checked["live"] == false, "an override is not live unless it says so")
	Given["profile_id"] := "basic"
	AssertEqual("advanced", Checked["profile_id"], "the checked override is detached from the caller's")
	Checked := _LLM_Engine_NormalizePromptOverride(Map("profile_id", "translate",
		"num_predictions", 4, "live", true, "translation_target", "en"))
	AssertEqual(4, Checked["num_predictions"])
	AssertTrue(Checked["live"] == true)
	AssertEqual("en", Checked["translation_target"])
}
Test("LLM prompt override: an accepted override is copied whole", _LXA_OverrideCopy)

; Only an explicit request passes the floor the previous request left.
_LXA_FloorHoldsAutomaticRequests() {
	_LXA_Run(Map("min_request_interval_ms", 1000), _Body)
	_Body(World) {
		_LLM_Engine_Plan().OnSent(5000)
		for Index, Row in [[0, "defer"], [Map("profile_id", "basic"), "send"],
				[Map("profile_id", "basic", "live", false), "send"], [Map("profile_id", "basic", "live", true), "defer"]]
			AssertEqual(Row[2], _LLM_Engine_DispatchDecision(Row[1], 5400)["action"], "floor case " . Index)
		AssertEqual(600, _LLM_Engine_DispatchDecision(0, 5400)["delay_ms"], "the wait is what is left of the interval")
		AssertEqual("send", _LLM_Engine_DispatchDecision(0, 6000)["action"], "the interval over, it is sent")
	}
}
Test("LLM request floor: automatic and live requests wait, a named prompt does not", _LXA_FloorHoldsAutomaticRequests)





; ======================================
; ======================================
; ======= 3/ Budgets and retries =======
; ======================================
; ======================================

_LXA_CallBudgets() {
	for Index, Row in [[40, 1, 40], [40, 2, 90], [40, 3, 135], [1, 2, 12], [1, 1, 5], [4, 1, 5], [5, 1, 5], [6, 1, 6]]
		AssertEqual(Row[3], _LLM_Engine_CallTokenBudget(Row[1], Row[2]), "budget case " . Index)
	Base := "ValueError: base_tokens must be a whole number from 1"
	PerCall := "ValueError: per_call must be a whole number from 1"
	for Index, Row in [[0, 1, Base], ["40", 1, Base], [40.0, 1, Base], [40, 0, PerCall], [40, "2", PerCall]]
		AssertEqual(Row[3], _LXA_Outcome(_LLM_Engine_CallTokenBudget.Bind(Row[1], Row[2])), "refused budget " . Index)
}
Test("LLM token budget: one prediction keeps the base, a batch adds five per variant", _LXA_CallBudgets)

_LXA_RetryBudgets() {
	AssertEqual(45, _LLM_Engine_RetryTokenBudget(40, 5))
	AssertEqual(1, _LLM_Engine_RetryTokenBudget(1, 0), "the smallest call with no extra room")
	Call := "ValueError: call_tokens must be a whole number from 1"
	Extra := "ValueError: extra_tokens must be a whole number from 0"
	for Index, Row in [[0, 5, Call], ["40", 5, Call], [40, -1, Extra], [40, "5", Extra]]
		AssertEqual(Row[3], _LXA_Outcome(_LLM_Engine_RetryTokenBudget.Bind(Row[1], Row[2])), "refused retry " . Index)
}
Test("LLM token budget: a retry adds the policy's extra tokens", _LXA_RetryBudgets)

; inference.json: five more tokens, 0.18 warmer, never above 1.3.
_LXA_RetryIsArmedFromTheFailedCall() {
	State := Map()
	_LLM_Engine_ArmRetry(State)
	AssertEqual(0, State.Count, "a request that records no budget arms no retry")
	State := Map("sent_tokens", 40, "sent_temp", 0.5)
	_LLM_Engine_ArmRetry(State)
	AssertEqual(45, State["retry_call"]["tokens"])
	AssertEqual("0.68", Format("{:.2f}", State["retry_call"]["temp"]))
	State := Map("sent_tokens", 40, "sent_temp", 1.25)
	_LLM_Engine_ArmRetry(State)
	AssertEqual("1.30", Format("{:.2f}", State["retry_call"]["temp"]), "the ladder's ceiling holds for a retry")
}
Test("LLM retry: the next attempt is longer and warmer than the failed one", _LXA_RetryIsArmedFromTheFailedCall)

_LXA_ConfiguredSequentialMode() {
	global Features
	Generation := Features["llm"]["generation"]
	Had := Generation.Has("sequential_mode"), Saved := Generation.Get("sequential_mode", 0)
	Refusal := "ValueError: llm.generation.sequential_mode must be a boolean"
	try {
		for Index, Row in [[0, "accepted"], [1, "accepted"], [2, Refusal], [-1, Refusal], ["1", Refusal]] {
			Generation["sequential_mode"] := Row[1]
			AssertEqual(Row[2], _LXA_Outcome(LLM_Engine_SequentialMode), "sequential mode case " . Index)
			if (Row[2] == "accepted")
				AssertEqual(Row[1], LLM_Engine_SequentialMode())
		}
	} finally {
		if Had
			Generation["sequential_mode"] := Saved
		else
			Generation.Delete("sequential_mode")
	}
}
Test("LLM sequential mode: the configured boolean is read, anything else is a broken load", _LXA_ConfiguredSequentialMode)

_LXA_BackendKinds() {
	AssertEqual("remote", _LLM_Engine_BackendKind("api"))
	AssertEqual("ollama", _LLM_Engine_BackendKind("ollama"))
	AssertEqual("mlx", _LLM_Engine_BackendKind("mlx"))
	Refusal := "ValueError: the engine backend must be a non-empty string"
	AssertEqual(Refusal, _LXA_Outcome(_LLM_Engine_BackendKind.Bind("")))
	AssertEqual(Refusal, _LXA_Outcome(_LLM_Engine_BackendKind.Bind(5)))
}
Test("LLM backend kind: the API backend is a remote provider, the others keep their name", _LXA_BackendKinds)





; ===============================================
; ===============================================
; ======= 4/ Where an answer may be typed =======
; ===============================================
; ===============================================

; "hwnd/control" of a source, for one-line comparisons.
_LXA_Pair(Source) {
	return Source["hwnd"] . "/" . Source["control"]
}

_LXA_SourcesFailClosed() {
	for Index, Row in [["", "0/0"], [5, "0/0"], [Map(), "0/0"],
			[Map("hwnd", 1, "control", 1), "1/1"], [Map("hwnd", 9, "control", 8), "9/8"],
			[Map("hwnd", 0, "control", 8), "0/0"], [Map("hwnd", 9, "control", 0), "0/0"],
			[Map("control", 8), "0/0"], [Map("hwnd", 9), "0/0"],
			[Map("hwnd", "9", "control", 8), "0/0"], [Map("hwnd", 9, "control", "8"), "0/0"]] {
		Source := _LLM_Engine_NormalizeAcceptSource(Row[1])
		AssertEqual(Row[2], _LXA_Pair(Source), "source case " . Index)
		AssertEqual(2, Source.Count, "source case " . Index . " carries nothing else")
	}
	Given := Map("hwnd", 9, "control", 8)
	Source := _LLM_Engine_NormalizeAcceptSource(Given)
	Given["hwnd"] := 10
	AssertEqual("9/8", _LXA_Pair(Source), "the source is detached from the caller's")
}
Test("LLM accept source: a target is kept whole or not at all", _LXA_SourcesFailClosed)

; Whether the field was secure travels with it; an unreadable verdict is secure.
_LXA_SourceKeepsItsPrivacyVerdict() {
	for Index, Row in [[0, false], [1, true], [2, true], ["0", true], ["", true]] {
		Source := _LLM_Engine_NormalizeAcceptSource(Map("hwnd", 9, "control", 8, "source_secure", Row[1]))
		AssertEqual(3, Source.Count)
		AssertTrue(Source["source_secure"] == Row[2], "privacy verdict case " . Index)
	}
}
Test("LLM accept source: an unreadable privacy verdict counts as secure", _LXA_SourceKeepsItsPrivacyVerdict)

; Without a source of its own, a request takes the field focused now.
_LXA_SourceDefaultsToTheFocus() {
	_LXA_WithFocusedField("", _Body)
	_Body(Window, Field) {
		AssertEqual(Window.Hwnd . "/" . Field.Hwnd, _LXA_Pair(_LLM_Engine_NormalizeAcceptSource()))
	}
}
Test("LLM accept source: a direct request captures the focused field", _LXA_SourceDefaultsToTheFocus)

; Only the request that owns the recorded source may paint an acceptable row.
_LXA_OnlyTheOwnerIsGivenItsSource() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Engine
		Full := Map("request_id", 12, "hwnd", 9, "control", 8, "app_name", "editor.exe")
		_LLM_Engine["request_accept_source"] := Full
		Given := _LLM_Engine_RequestAcceptSourceForRender(12)
		AssertEqual("9/8", _LXA_Pair(Given))
		AssertEqual(12, Given["request_id"])
		AssertEqual("editor.exe", Given["app_name"])
		AssertEqual("", _LLM_Engine_RequestAcceptSourceForRender(13), "another request gets no source")
		_LLM_Engine["request_accept_source"] := Map("request_id", 1, "hwnd", 1, "control", 1)
		Given := _LLM_Engine_RequestAcceptSourceForRender(1)
		AssertEqual("1/1", _LXA_Pair(Given), "the smallest identities are valid")
		AssertEqual("", Given["app_name"], "an unnamed application stays unnamed")
		for Index, Partial in [Map("request_id", 1, "control", 8), Map("request_id", 1, "hwnd", 9),
				Map("request_id", 1, "hwnd", 0, "control", 8), Map("request_id", 1, "hwnd", 9, "control", 0),
				Map("request_id", 1, "hwnd", "9", "control", 8), Map("request_id", 1, "hwnd", 9, "control", "8"), "9/8"] {
			_LLM_Engine["request_accept_source"] := Partial
			AssertEqual("", _LLM_Engine_RequestAcceptSourceForRender(1), "incomplete source " . Index)
		}
		_LLM_Engine["request_accept_source"] := Map("request_id", "", "hwnd", 9, "control", 8)
		AssertEqual("", _LLM_Engine_RequestAcceptSourceForRender(), "a render without a request has no source")
		_LLM_Engine["request_accept_source"] := Map("hwnd", 9, "control", 8)
		for RequestId in [1, -2]
			AssertEqual("", _LLM_Engine_RequestAcceptSourceForRender(RequestId), "a source without an owner is nobody's")
		_LLM_Engine.Delete("request_accept_source")
		AssertEqual("", _LLM_Engine_RequestAcceptSourceForRender(1), "nothing recorded, nothing given")
	}
}
Test("LLM accept source: a render only gets the source of its own request", _LXA_OnlyTheOwnerIsGivenItsSource)

_LXA_SourceApplicationIsNamed() {
	_LXA_Run(Map(), (*) => _LXA_AssertSourceNames())
}
_LXA_AssertSourceNames() {
	AssertEqual(_LXA_OwnProgram(), _LLM_Engine_AppNameForAcceptSource(_LXA_Source()))
	for Index, Source in ["", Map(), Map("hwnd", 0), Map("hwnd", A_ScriptHwnd . ""), Map("hwnd", 0x7FFFFFF1)]
		AssertEqual("", _LLM_Engine_AppNameForAcceptSource(Source), "unnameable source " . Index)
}
Test("LLM accept source: the application of the source window is named, or nothing is", _LXA_SourceApplicationIsNamed)





; =================================================
; =================================================
; ======= 5/ Applications that are left out =======
; =================================================
; =================================================

_LXA_ExclusionMatching() {
	for Index, Row in [
			["notepad.exe", ["notepad"], true], ["notepad", ["notepad.exe"], true],
			[" NotePad.EXE ", ["  NOTEPAD "], true], ["notepad.exe", ["word", "excel.exe", "Notepad"], true],
			["notepad.exe", ["word.exe"], false], ["notepad.exe", [], false],
			["notepad.exe.exe", ["notepad"], false], ["notepadxexe", ["notepad"], false],
			["", ["notepad"], true], ["", [], true], [5, ["notepad"], true], [5, [], true],
			[".exe", ["notepad"], true], ["  ", ["notepad"], true],
			["notepad.exe", "word.exe", true], ["notepad.exe", 0, true],
			["notepad.exe", [5], true], ["notepad.exe", ["word", "  "], true], ["notepad.exe", [""], true]]
		AssertTrue(_LLM_Engine_AppIsExcluded(Row[1], Row[2]) == Row[3], "exclusion case " . Index)
}
Test("LLM excluded applications: names match without case or extension, and a broken policy excludes",
	_LXA_ExclusionMatching)

; Runs the policy with a focus probe that counts its calls.
; @returns {Object} Suppressed, Probes and the World of the run.
_LXA_Suppression(World, Policy, Focused, SourceApp := unset) {
	global _LLM_Engine
	World.Clear()
	_LLM_Engine["disabled_apps"] := Policy
	Seen := { Probes: 0, Suppressed: 0 }
	Probe() {
		Seen.Probes += 1
		if (Focused is Func)
			return Focused.Call()
		return Focused
	}
	Seen.Suppressed := _LLM_Engine_ShouldSuppressForDisabledApps(Probe, SourceApp?)
	return Seen
}

_LXA_SuppressionReasons() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Engine
		Allowed := Map("appId", "word.exe")
		Unavailable := "[ERROR] [LLM] Prediction suppressed because focused-app identity is unavailable."
		Excluded := "[INFO] [LLM] Prediction suppressed - 'notepad' is on the disabled-apps list."
		Broken := "[ERROR] [LLM] Prediction suppressed because disabled-app state contains an invalid entry."
		for Index, Row in [
				["notepad", Allowed, true, 0,
					"[ERROR] [LLM] Prediction suppressed because disabled-app state is not a validated array."],
				[[], () => _LXA_Raise("no probe may run"), false, 0, ""],
				[["excel", 5], Allowed, true, 0, Broken], [["excel", " "], Allowed, true, 0, Broken],
				[["notepad"], Allowed, false, 1, ""], [["notepad"], Map("appId", "Notepad.EXE"), true, 1, Excluded],
				[["notepad"], () => _LXA_Raise("boom"), true, 1,
					"[ERROR] [LLM] Prediction suppressed because focused-app resolution failed: boom."],
				[["notepad"], "word.exe", true, 1, Unavailable], [["notepad"], Map(), true, 1, Unavailable],
				[["notepad"], Map("appId", "  "), true, 1, Unavailable], [["notepad"], Map("appId", 5), true, 1, Unavailable]] {
			Seen := _LXA_Suppression(World, Row[1], Row[2])
			AssertTrue(Seen.Suppressed == Row[3], "suppression case " . Index)
			AssertEqual(Row[4], Seen.Probes, "focus probes of case " . Index)
			AssertEqual(Row[5] == "" ? 0 : 1, World.Lines.Length, "log lines of case " . Index)
			if (Row[5] != "")
				AssertEqual(1, World.Logged(Row[5]), "the reason of case " . Index)
		}
		_LLM_Engine.Delete("disabled_apps")
		AssertFalse(_LLM_Engine_ShouldSuppressForDisabledApps(() => _LXA_Raise("no probe may run")),
			"an engine without the option excludes nothing")
	}
}
Test("LLM excluded applications: each suppression says why, and no exclusion costs no probe", _LXA_SuppressionReasons)

_LXA_Raise(Message) {
	throw Error(Message)
}

; The text belongs to the application it was typed in, whatever has focus now.
_LXA_SourceApplicationDecidesFirst() {
	_LXA_Run(Map(), _Body)
	_Body(World) {
		global _LLM_Engine
		Allowed := Map("appId", "word.exe")
		Captured := "Prediction suppressed - captured source app is excluded or unavailable."
		for Name in ["notepad.exe", ""] {
			Seen := _LXA_Suppression(World, ["notepad"], Allowed, Name)
			AssertTrue(Seen.Suppressed == true, "source '" . Name . "' is refused")
			AssertEqual(0, Seen.Probes, "before the focus is asked")
			AssertEqual(1, World.Logged(Captured))
		}
		AssertTrue(_LXA_Suppression(World, ["notepad"], Allowed, "word.exe").Suppressed == false,
			"an allowed source goes on to the focus")
		; A menu change during the probe cannot rewrite the decision under way.
		Policy := ["notepad"]
		Probe := () => (Policy.RemoveAt(1), Map("appId", "notepad.exe"))
		AssertTrue(_LXA_Suppression(World, Policy, Probe).Suppressed == true)
	}
}
Test("LLM excluded applications: the source application decides before the focused one",
	_LXA_SourceApplicationDecidesFirst)

; The real focus is asked when no probe is given.
_LXA_FocusedWindowIsAsked() {
	_LXA_WithFocusedField("", _Body)
	_Body(Window, Field) {
		_LXA_Run(Map("disabled_apps", [_LXA_OwnProgram()]), _Ask)
		_Ask(World) {
			AssertTrue(_LLM_Engine_ShouldSuppressForDisabledApps() == true, "this window's program is excluded")
			AssertEqual(1, World.Logged("is on the disabled-apps list."))
		}
	}
}
Test("LLM excluded applications: the focused window is asked by default", _LXA_FocusedWindowIsAsked)
