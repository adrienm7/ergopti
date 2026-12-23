; apps/ergoptia/src/windows/tests/unit/ai/actions/test_vision.ahk

; ==============================================================================
; MODULE: Answering What Is on the Screen (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/llm/vision_vectors.json, which the shared Lua
; module (macOS, Linux) replays too, through ai/engine/prediction/vision.ahk, comparing
; every request body as decoded JSON. Then drives llm_screen_region and
; llm_screen_full through the real code path with only the outer boundaries
; faked: the capture (a private PNG the fake writes), the vision transport
; (answered with an OpenAI-dialect body the real classifier reads), the menu's
; text transport, the focus probe and the keyboard. Binding -> capture ->
; vision request (address, key, image) -> transcription -> three answer
; requests -> tooltip candidates in order -> accept types one at the caret.
;
; The network, keyboard and log fixtures are those of
; test_llm_prompt_prediction.ahk (_LPP_Run, _LPP_WithKeyboard, _LPP_Answer).
;
; ROOT CAUSE ENCODED:
; No request could carry an image, so answering a message on the screen meant
; retyping it into a chat. The screen actions read the screen with a vision
; model and offer the replies where the user types.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================================
; =================================================
; ======= 1/ Shared corpus (vision_vectors) =======
; =================================================
; =================================================

_LVS_Corpus() {
	global _SharedDir
	Path := _SharedDir . "\tests\corpus\llm\vision_vectors.json"
	AssertTrue(FileExist(Path) != "", "the vision corpus must exist at " . Path)
	return JsonParse(FileRead(Path, "UTF-8"))
}

; Compares two decoded JSON values structurally.
; @returns {String} "" when equal, else where they differ.
_LVS_DeepEqual(A, B, Where := "$") {
	if (A is Map) {
		if !(B is Map)
			return Where . ": object vs " . Type(B)
		if (A.Count != B.Count)
			return Where . ": " . A.Count . " vs " . B.Count . " keys"
		for Key, Value in A {
			if !B.Has(Key)
				return Where . "." . Key . " is missing"
			Why := _LVS_DeepEqual(Value, B[Key], Where . "." . Key)
			if (Why != "")
				return Why
		}
		return ""
	}
	if (A is Array) {
		if !(B is Array)
			return Where . ": array vs " . Type(B)
		if (A.Length != B.Length)
			return Where . ": " . A.Length . " vs " . B.Length . " items"
		for Index, Value in A {
			Why := _LVS_DeepEqual(Value, B[Index], Where . "[" . Index . "]")
			if (Why != "")
				return Why
		}
		return ""
	}
	if (B is Map || B is Array)
		return Where . ": " . Type(A) . " vs " . Type(B)
	if (Type(A) != Type(B))
		return Where . ": " . Type(A) . " vs " . Type(B)
	return (A == B) ? "" : Where . ": <" . String(A) . "> vs <" . String(B) . ">"
}

_LVS_DeepEqualCanFail() {
	AssertEqual("", _LVS_DeepEqual(JsonParse('{"a":[1,{"b":"x"}]}'), JsonParse('{"a":[1,{"b":"x"}]}')),
		"equal documents compare equal")
	AssertTrue(_LVS_DeepEqual(JsonParse('{"a":[1]}'), JsonParse('{"a":[2]}')) != "", "a value differs")
	AssertTrue(_LVS_DeepEqual(JsonParse('{"a":1}'), JsonParse('{"a":1,"b":1}')) != "", "a key is missing")
	AssertTrue(_LVS_DeepEqual(JsonParse('{"a":"X"}'), JsonParse('{"a":"x"}')) != "", "the case of a string counts")
	AssertTrue(_LVS_DeepEqual(JsonParse('{"a":"1"}'), JsonParse('{"a":1}')) != "", "a string is not a number")
}
Test("LLM vision: the structural comparison can fail", _LVS_DeepEqualCanFail)

_LVS_ParseVectors() {
	Checked := 0
	for Vector in _LVS_Corpus()["parse_vectors"] {
		Parsed := LLM_Vision_Parse(Vector["value"], &Reason)
		if (Vector.Get("valid", true) == false) {
			AssertEqual("", Parsed, Vector["id"] . ": refused")
			AssertTrue(Reason != "", Vector["id"] . ": with a reason")
			AssertFalse(LLM_Vision_IsValid(Vector["value"]), Vector["id"] . ": invalid")
		} else {
			AssertTrue(Parsed is Map, Vector["id"] . ": must parse")
			AssertEqual(Vector["backend"], Parsed["backend"], Vector["id"] . ": backend")
			AssertEqual(Vector.Get("model", "<none>"), Parsed.Get("model", "<none>"), Vector["id"] . ": model")
			AssertTrue(LLM_Vision_IsValid(Vector["value"]), Vector["id"] . ": valid")
		}
		Checked += 1
	}
	AssertTrue(Checked >= 13, "expected at least 13 parse vectors, found " . Checked)
}
Test("LLM vision: the binding parameter replays the shared corpus", _LVS_ParseVectors)

_LVS_ModelVectors() {
	Config := LLM_Vision_Config()
	Checked := 0
	for Vector in _LVS_Corpus()["model_vectors"] {
		AssertEqual(Vector.Get("model", ""), LLM_Vision_ResolveModel(LLM_Vision_Parse(Vector["value"]), Config),
			Vector["id"] . ": model")
		Checked += 1
	}
	AssertTrue(Checked >= 5, "expected at least 5 model vectors, found " . Checked)
}
Test("LLM vision: the vision model replays the shared corpus", _LVS_ModelVectors)

_LVS_RequestVectors() {
	Checked := 0
	Formats := Map()
	for Vector in _LVS_Corpus()["request_vectors"] {
		Spec := Vector["spec"]
		; The spec's think is JSON source (LLM_OllamaThink); the decoder read false as 0
		if Spec.Has("think")
			Spec["think"] := (Spec["think"] is String) ? JsonStringLiteral(Spec["think"]) : "false"
		Body := LLM_Vision_BuildRequest(Vector["format"], Spec)
		AssertEqual("", _LVS_DeepEqual(Vector["body"], JsonParse(Body)), Vector["id"] . ": body")
		; The decoder reads false as 0: the wire text must say false
		if (Vector["format"] == "openai" || Vector["format"] == "ollama")
			AssertContains(Body, '"stream":false', Vector["id"] . ": streaming is off")
		if (Vector["format"] == "ollama")
			AssertContains(Body, '"think":' . Spec["think"], Vector["id"] . ": the resolved think is sent")
		Formats[Vector["format"]] := true
		Checked += 1
	}
	AssertTrue(Checked >= 8, "expected at least 8 request vectors, found " . Checked)
	AssertEqual(4, Formats.Count, "every dialect is replayed")
}
Test("LLM vision: every request dialect replays the shared corpus", _LVS_RequestVectors)

_LVS_ExtractVectors() {
	Checked := 0
	for Vector in _LVS_Corpus()["extract_vectors"] {
		AssertEqual(Vector.Get("text", ""), LLM_Vision_Extract(Vector["block"], Vector["tag"]),
			Vector["id"] . ": extracted text")
		Checked += 1
	}
	AssertTrue(Checked >= 6, "expected at least 6 extract vectors, found " . Checked)
}
Test("LLM vision: reading a tagged answer replays the shared corpus", _LVS_ExtractVectors)

_LVS_RequestRefusals() {
	Spec := Map("model", "m", "system", "S", "text", "T", "max_tokens", 10)
	AssertThrows(() => LLM_Vision_BuildRequest("xml", Spec), "an unknown dialect is a caller bug")
	AssertThrows(() => LLM_Vision_BuildRequest("ollama", Spec), "an ollama request needs its think value")
	Spec["think"] := "0"
	AssertThrows(() => LLM_Vision_BuildRequest("ollama", Spec), "think is false or a quoted level")
	Spec["think"] := '"low"'
	AssertContains(LLM_Vision_BuildRequest("ollama", Spec), '"think":"low"', "a level is sent as given")
	Spec.Delete("think")
	Spec["image"] := "QUJD"
	AssertThrows(() => LLM_Vision_BuildRequest("openai", Spec), "an image needs its mime type")
	Spec["mime"] := "image/png"
	Spec["image"] := ""
	AssertThrows(() => LLM_Vision_BuildRequest("gemini", Spec), "an image needs data")
	AssertEqual("SCREEN:`nhi", LLM_Vision_AnswerUserText("hi"), "the answer's user turn")
	AssertEqual("Say it in fr, fr.", LLM_Vision_FillLanguage("Say it in {language}, {language}.", "fr"),
		"every {language} is filled")
}
Test("LLM vision: malformed requests are refused", _LVS_RequestRefusals)

_LVS_ShippedConfig() {
	global LLM_VISION_LOCAL_BACKEND
	Config := LLM_Vision_Config()
	AssertContains(Config["read_prompt"], Config["screen_tag"], "the reading prompt asks for the screen tag")
	AssertEqual(3, Config["answers"].Length, "reply, translate, explain")
	for Answer in Config["answers"]
		AssertContains(Answer["prompt"], Config["answer_tag"], Answer["id"] . " asks for the answer tag")
	AssertTrue(Config["default_models"].Has(LLM_VISION_LOCAL_BACKEND), "a local default model")
	AssertThrows(() => _LLM_Vision_ValidateConfig(Map("screen_tag", "S:"), "vision.json"),
		"an incomplete configuration is refused")
	; "Why this error?": the explanation first, in the interface language, then the fix
	AssertEqual(2, Config["error_answers"].Length, "cause, then fix")
	AssertEqual("cause", Config["error_answers"][1]["id"], "the explanation comes first")
	AssertEqual("fix", Config["error_answers"][2]["id"], "the fix second")
	AssertContains(Config["error_answers"][1]["prompt"], "{language}", "the explanation is in the interface language")
	for Answer in Config["error_answers"]
		AssertContains(Answer["prompt"], Config["answer_tag"], Answer["id"] . " asks for the answer tag")
	Broken := Map()
	for Key, Value in Config
		Broken[Key] := Value
	Broken.Delete("error_answers")
	AssertThrows(() => _LLM_Vision_ValidateConfig(Broken, "vision.json"),
		"a configuration without the error answers is refused")
}
Test("LLM vision: vision.json holds what the screen actions need", _LVS_ShippedConfig)

_LVS_Base64OfAFile() {
	Path := A_Temp . "\ergopti_test_vision_" . A_TickCount . ".bin"
	File := FileOpen(Path, "w", "UTF-8-RAW")
	File.Write("ABC")
	File.Close()
	try AssertEqual("QUJD", _LLM_Vision_Base64File(Path), "the file is encoded without line breaks")
	finally FileDelete(Path)
}
Test("LLM vision: a screenshot file is sent as base64", _LVS_Base64OfAFile)

; Writes a Width x Height GDI+ bitmap through the capture's own writer and
; reads back the saved dimensions.
; @returns {String} "WxH" of the saved file.
_LVS_WriteSized(Width, Height, MaxEdge, Encoder) {
	return _GestureScreenshotWithGdiplus(_LVS_WriteSizedGdip.Bind(Width, Height, MaxEdge, Encoder))
}

_LVS_WriteSizedGdip(Width, Height, MaxEdge, Encoder) {
	Path := A_Temp . "\ergopti_test_vision_size_" . A_TickCount . "_" . Random(1000, 999999)
	Image := 0, Saved := 0
	_GestureScreenshotGdipCheck(DllCall("gdiplus\GdipCreateBitmapFromScan0", "Int", Width, "Int", Height,
		"Int", 0, "Int", GESTURE_SCREENSHOT_PIXEL_FORMAT_32BPP_ARGB, "Ptr", 0, "Ptr*", &Image, "Int"),
		"GdipCreateBitmapFromScan0")
	try {
		_GestureScreenshotGdipWrite(&Image, Path, Encoder, MaxEdge)
		_GestureScreenshotGdipCheck(DllCall("gdiplus\GdipLoadImageFromFile", "WStr", Path,
			"Ptr*", &Saved, "Int"), "GdipLoadImageFromFile")
		SavedWidth := 0, SavedHeight := 0
		DllCall("gdiplus\GdipGetImageWidth", "Ptr", Saved, "UInt*", &SavedWidth)
		DllCall("gdiplus\GdipGetImageHeight", "Ptr", Saved, "UInt*", &SavedHeight)
		return SavedWidth . "x" . SavedHeight
	} finally {
		_GestureScreenshotGdipDispose(Saved)
		_GestureScreenshotGdipDispose(Image)
		if FileExist(Path)
			FileDelete(Path)
	}
}

_LVS_DownscaleCapture() {
	Png := GESTURE_SCREENSHOT_PNG_ENCODER
	AssertEqual("3000x2000", _LVS_WriteSized(3000, 2000, 0, Png), "no limit, no resize")
	AssertEqual("1568x1045", _LVS_WriteSized(3000, 2000, 1568, Png), "a larger image is shrunk to the longest edge")
	AssertEqual("800x600", _LVS_WriteSized(800, 600, 1568, Png), "a smaller image keeps its size")
	AssertEqual("523x1568", _LVS_WriteSized(1000, 3000, 1568, Png), "a portrait image is shrunk by its height")
	AssertEqual("1568x1045", _LVS_WriteSized(3000, 2000, 1568, GESTURE_SCREENSHOT_BMP_ENCODER),
		"the clipboard stage is shrunk the same way")
	AssertThrows(() => _GestureScreenshotRequireMaxEdge(-1), "a negative edge is a caller bug")
	AssertThrows(() => _GestureScreenshotRegionCapture("C:\t.png", 123, -1),
		"the region capture refuses a negative edge before any worker exists")
	Direct := _DriverFuncBody("_GestureScreenshotCaptureScreenGdip")
	Region := _DriverFuncBody("_GestureScreenshotCaptureClipboardImage")
	AssertTrue(InStr(Direct, "_GestureScreenshotGdipWrite(&Image, Stage, Encoder, MaxEdge)") > 0,
		"the full-screen capture shrinks through the shared writer")
	AssertTrue(InStr(Region, "_GestureScreenshotGdipWrite(&Image, Stage, GESTURE_SCREENSHOT_PNG_ENCODER, MaxEdge)") > 0,
		"the region capture shrinks the selection through the shared writer")
}
Test("LLM vision: the capture shrinks the image to the longest edge", _LVS_DownscaleCapture)

_LVS_ScreenCaptureWritesTheRectangle() {
	Stage := A_Temp . "\ergopti_test_vision_screen_" . A_TickCount . "_" . Random(1000, 999999) . ".png"
	try {
		_GestureScreenshotCaptureScreen(0, 0, 32, 24, GESTURE_SCREENSHOT_PNG_ENCODER, Stage, 0)
		AssertTrue(FileExist(Stage) != "", "the in-process screen capture must write its stage")
		Header := FileRead(Stage, "RAW m8")
		AssertEqual(0x474E5089, NumGet(Header, 0, "UInt"), "the stage must be a PNG")
		Info := Buffer(8)
		File := FileOpen(Stage, "r")
		try {
			File.Seek(16)
			File.RawRead(Info, 8)
		} finally File.Close()
		Width := (NumGet(Info, 0, "UChar") << 24) | (NumGet(Info, 1, "UChar") << 16)
			| (NumGet(Info, 2, "UChar") << 8) | NumGet(Info, 3, "UChar")
		Height := (NumGet(Info, 4, "UChar") << 24) | (NumGet(Info, 5, "UChar") << 16)
			| (NumGet(Info, 6, "UChar") << 8) | NumGet(Info, 7, "UChar")
		AssertEqual("32x24", Width . "x" . Height, "the stage must hold the requested rectangle")
	} finally {
		if FileExist(Stage)
			FileDelete(Stage)
	}
}
Test("LLM vision: the in-process screen capture writes the requested rectangle", _LVS_ScreenCaptureWritesTheRectangle)

_LVS_ParameterKind() {
	global LLM_API_PROVIDER_ORDER, LLM_API_PROVIDERS
	AssertTrue(GestureValidateActionParameter("llm_screen_region", "openai|gpt-4.1-mini"),
		"a provider and a model validate")
	AssertTrue(GestureValidateActionParameter("llm_screen_full", "cerebras"),
		"a provider without a default still validates: the model is checked at run time")
	ErrorText := ""
	AssertFalse(GestureValidateActionParameter("llm_screen_full", "OpenAI", &ErrorText), "the syntax is checked")
	AssertEqual(t("dialog.gestures.param_err_llm_vision"), ErrorText, "with the kind's refusal")
	Choices := LLM_Vision_BackendChoices()
	AssertEqual("local", Choices[1]["value"], "the local server comes first")
	AssertEqual(t("llm.vision.local_backend"), Choices[1]["label"], "under its localized label")
	AssertEqual(LLM_Vision_Config()["default_models"]["local"], Choices[1]["defaultModel"],
		"with its default model")
	; Backboard's messages carry text only and a decisions provider answers
	; typed questions only: neither can read the screenshot
	Readers := []
	for ProviderId in LLM_API_PROVIDER_ORDER {
		if LLM_RemoteFormatServes(LLM_API_PROVIDERS[ProviderId]["Format"], "images")
			Readers.Push(ProviderId)
	}
	AssertTrue(Readers.Length < LLM_API_PROVIDER_ORDER.Length, "some providers cannot read an image")
	AssertEqual(Readers.Length + 1, Choices.Length, "then every provider that reads an image")
	for Index, ProviderId in Readers {
		AssertEqual(ProviderId, Choices[Index + 1]["value"], "providers keep their order")
		AssertEqual(LLM_API_PROVIDERS[ProviderId]["Label"], Choices[Index + 1]["label"], ProviderId . " label")
	}
	for Choice in Choices
		AssertFalse(Choice["value"] == "backboard" || Choice["value"] == "perplexity"
			|| LLM_RemoteProviderFormat(Choice["value"]) == "decisions",
			Choice["value"] . " is no vision backend")
	AssertFalse(InStr(GestureActionParameterPrompt("llm_screen_region"), "typesafe"),
		"the prompt does not list a decisions provider")
	Prompt := GestureActionParameterPrompt("llm_screen_region")
	AssertContains(Prompt, "local — " . t("llm.vision.local_backend") . "`n", "the prompt lists the local server")
	AssertContains(Prompt, "openai — " . LLM_API_PROVIDERS["openai"]["Label"], "and the providers")
}
Test("LLM vision: the llm_vision parameter validates, lists and prompts", _LVS_ParameterKind)

_LVS_ComposeParameter() {
	AssertEqual("openai", LLM_Vision_ComposeParameter("openai", "  ", "gpt-x"), "an empty model keeps the default")
	AssertEqual("openai|m", LLM_Vision_ComposeParameter("openai", " m ", "gpt-x"), "a typed model is trimmed and kept")
	AssertEqual("cerebras|", LLM_Vision_ComposeParameter("cerebras", "", ""), "no default and no model stays refusable")
	AssertFalse(LLM_Vision_IsValid("cerebras|"), "which validation refuses")
}
Test("LLM vision: the value of a picked backend and a typed model", _LVS_ComposeParameter)

; Replays the two steps through the real prompt entry. Answers are consumed in
; order; "" as a pick and a non-OK Result are the user's cancel.
_LVS_PromptTwoSteps(Picks, Asks, Seed := "") {
	global _GestureVisionPromptPorts, GestureActionParameters
	Binding := "keyboard__primary_shift_i"
	Key := GestureActionParameterKey(Binding, "llm_screen_full")
	Run := { Picks: [], Asks: [], Refusals: [], Result: 0 }
	PickAt := 0, AskAt := 0
	Saved := _GestureVisionPromptPorts
	Had := GestureActionParameters.Has(Key)
	Prior := Had ? GestureActionParameters[Key] : ""
	Pick(Title, Label, Choices, Selected) {
		Run.Picks.Push(Map("label", Label, "count", Choices.Length, "selected", Selected))
		return Picks[++PickAt]
	}
	Ask(Prompt, Title, Options, Default) {
		Run.Asks.Push(Map("prompt", Prompt, "default", Default))
		return Asks[++AskAt]
	}
	Refuse(Text, Title, Options) {
		Run.Refusals.Push(Text)
	}
	_GestureVisionPromptPorts := Map("pick", Pick, "ask", Ask, "refuse", Refuse)
	try {
		if (Seed != "")
			GestureActionParameters[Key] := Seed
		else if Had
			GestureActionParameters.Delete(Key)
		Run.Result := GesturePromptActionParameter(Binding, "llm_screen_full")
	} finally {
		_GestureVisionPromptPorts := Saved
		if Had
			GestureActionParameters[Key] := Prior
		else if GestureActionParameters.Has(Key)
			GestureActionParameters.Delete(Key)
	}
	return Run
}

_LVS_NativePromptPicksTheBackend() {
	Default := LLM_Vision_Config()["default_models"]["local"]
	Run := _LVS_PromptTwoSteps(["local"], [{ Result: "OK", Value: "" }])
	AssertEqual(1, Run.Picks.Length, "the backend is picked in a list, not typed")
	AssertEqual(t("dialog.action_picker.vision_provider_label"), Run.Picks[1]["label"], "under the page's label")
	AssertEqual(LLM_Vision_BackendChoices().Length, Run.Picks[1]["count"], "from the page's list")
	AssertFalse(InStr(Run.Asks[1]["prompt"], "`nopenai"), "the model step does not print the backends")
	AssertContains(Run.Asks[1]["prompt"], Default, "it shows the backend's default model")
	AssertEqual("local", Run.Result["value"], "an empty model stores the bare backend")

	Run := _LVS_PromptTwoSteps(["openai"], [{ Result: "OK", Value: " gpt-x " }], "openai|gpt-y")
	AssertEqual("openai", Run.Picks[1]["selected"], "the stored backend is selected first")
	AssertEqual("gpt-y", Run.Asks[1]["default"], "the stored model is offered")
	AssertEqual("openai|gpt-x", Run.Result["value"], "a typed model is stored")

	Run := _LVS_PromptTwoSteps(["local"], [{ Result: "OK", Value: "m" }], "openai|gpt-y")
	AssertEqual("", Run.Asks[1]["default"], "another backend's model is not offered")

	AssertFalse(_LVS_PromptTwoSteps([""], []).Result, "cancel at the list cancels")
	Run := _LVS_PromptTwoSteps(["local"], [{ Result: "Cancel", Value: "x" }])
	AssertFalse(Run.Result, "cancel at the model cancels")
}
Test("LLM vision: the native prompt picks the backend, then asks the optional model", _LVS_NativePromptPicksTheBackend)

; A backend with no default needs a model: refused in words, then asked again.
_LVS_NativePromptRequiresAModel() {
	Bare := ""
	for Choice in LLM_Vision_BackendChoices() {
		if (Choice["defaultModel"] == "") {
			Bare := Choice["value"]
			break
		}
	}
	Assert(Bare != "", "the catalogue holds a backend with no default model")
	Run := _LVS_PromptTwoSteps([Bare, Bare], [{ Result: "OK", Value: "" }, { Result: "OK", Value: "m" }])
	AssertEqual(1, Run.Refusals.Length, "the empty model is refused")
	AssertEqual(t("dialog.gestures.param_err_llm_vision"), Run.Refusals[1], "with the kind's refusal")
	AssertContains(Run.Asks[1]["prompt"], t("dialog.action_picker.vision_model_required"), "the step said it is required")
	AssertEqual(Bare, Run.Picks[2]["selected"], "the second round keeps the backend")
	AssertEqual(Bare . "|m", Run.Result["value"], "then stores the typed model")
}
Test("LLM vision: a backend with no default refuses an empty model", _LVS_NativePromptRequiresAModel)

_LVS_ActionsAreRegistered() {
	global GESTURE_ACTIONS
	for ActionId, Kind in LLM_VisionActions() {
		AssertTrue(GESTURE_ACTIONS.Has(ActionId), ActionId . " must be a gesture action")
		AssertEqual("llm_vision", GestureActionParameterSpec(ActionId), ActionId . " takes llm_vision")
	}
	AssertEqual(3, LLM_VisionActions().Count, "three screen actions")
	AssertEqual("region", LLM_VisionActions()["llm_screen_region"], "the region action draws a region")
	AssertEqual("full", LLM_VisionActions()["llm_screen_full"], "the full action takes the whole screen")
	AssertEqual("region", LLM_VisionActions()["llm_screen_error"], "the error action draws a region")
	AssertEqual("answers", LLM_Vision_AnswersKey("llm_screen_region"), "the region action replies")
	AssertEqual("answers", LLM_Vision_AnswersKey("llm_screen_full"), "so does the full one")
	AssertEqual("error_answers", LLM_Vision_AnswersKey("llm_screen_error"), "the error action explains and fixes")
	AssertThrows(() => LLM_Vision_AnswersKey("llm_screen_nope"), "an unknown action is a caller bug")
	AssertThrows(() => LLM_Vision_Trigger("region", "openai", "nope"), "so is an unknown answer list")
}
Test("LLM vision: the three screen actions are registered", _LVS_ActionsAreRegistered)





; ==================================================
; ==================================================
; ======= 2/ Fixture: capture, vision, focus =======
; ==================================================
; ==================================================

global LVS_SCREEN := "Salut, on se voit demain à 14h ?"

; Records a capture; the scenario completes it with _LVS_Complete.
_LVS_FakeCapture(Fx, Kind, Path, MaxEdge, OnDone) {
	Fx.Captures.Push({ Kind: Kind, Path: Path, MaxEdge: MaxEdge, OnDone: OnDone })
}

; Ends a recorded capture: a saved screenshot ("ABC", QUJD in base64) or a failure.
_LVS_Complete(Capture, Ok, Reason := "saved") {
	if Ok {
		File := FileOpen(Capture.Path, "w", "UTF-8-RAW")
		File.Write("ABC")
		File.Close()
	}
	Capture.OnDone.Call(Ok, Reason)
}

_LVS_RecordRemote(Fx, Resolved, Url, Body, OnSuccess, OnFail, CurrentFn) {
	Fx.Vision.Push(Map("resolved", Resolved, "url", Url, "body", Body, "requester_current", CurrentFn,
		"on_success", OnSuccess, "on_fail", OnFail))
}

_LVS_RecordOllama(Fx, Body, OnSuccess, OnFail, CurrentFn) {
	Fx.Ollama.Push(Map("body", Body, "on_success", OnSuccess, "on_fail", OnFail, "requester_current", CurrentFn))
}

; Runs Body(Calls, Lines, Sent, Fx) with the prompt-prediction fixture, a fake
; capture, fake vision transports and a fixed focused control; everything is put
; back afterwards. Calls are the menu backend's requests (_LPP_RecordTransport).
_LVS_Run(Menu, Body) {
	global _LLM_Vision_CaptureFn, _LLM_Vision_RemoteTransport, _LLM_Vision_OllamaTransport
	global _LLM_Vision_SourceProbe, _LLM_Vision_Generation
	Saved := {
		Capture: _LLM_Vision_CaptureFn, Remote: _LLM_Vision_RemoteTransport,
		Ollama: _LLM_Vision_OllamaTransport, Probe: _LLM_Vision_SourceProbe,
		Generation: _LLM_Vision_Generation
	}
	Fx := { Captures: [], Vision: [], Ollama: [] }
	try {
		_LLM_Vision_CaptureFn := _LVS_FakeCapture.Bind(Fx)
		_LLM_Vision_RemoteTransport := _LVS_RecordRemote.Bind(Fx)
		_LLM_Vision_OllamaTransport := _LVS_RecordOllama.Bind(Fx)
		_LLM_Vision_SourceProbe := () => Map("hwnd", 7, "control", 9)
		_LPP_Run(Menu, "", _WithNetwork)
	} finally {
		for Capture in Fx.Captures
			try FileDelete(Capture.Path)
		_LLM_Vision_CaptureFn := Saved.Capture
		_LLM_Vision_RemoteTransport := Saved.Remote
		_LLM_Vision_OllamaTransport := Saved.Ollama
		_LLM_Vision_SourceProbe := Saved.Probe
		_LLM_Vision_Generation := Saved.Generation
	}
	_WithNetwork(Calls, Lines) {
		_LPP_WithKeyboard(_WithKeyboard)
		_WithKeyboard(Sent) {
			Body.Call(Calls, Lines, Sent, Fx)
		}
	}
}

; Stores a binding's llm_vision value and runs its action.
_LVS_Invoke(ActionId, Value) {
	global GestureActionParameters
	Binding := "keyboard__primary_shift_i"
	GestureActionParameters[GestureActionParameterKey(Binding, ActionId)] := Value
	return GestureInvokeAction(ActionId, Binding)
}

; Asserts that a menu-backend request asks for the answer at Index of a list.
_LVS_AssertAnswerRequest(Call, Index, ListKey := "answers") {
	Config := LLM_Vision_Config()
	AssertEqual(LLM_Vision_FillLanguage(Config[ListKey][Index]["prompt"], "fr"), Call["system"],
		"answer " . Index . " runs its own prompt in the interface language")
	AssertEqual("SCREEN:`n" . LVS_SCREEN, Call["ctx"], "the user turn is the transcription")
	AssertEqual("", Call["tail"], "without a TAIL")
	AssertEqual(Config["answer_max_tokens"], Call["max_tokens"], "within the answer budget")
	Request := _LLMRemote_BuildRequestContext(Call["system"], Call["ctx"], Call["tail"])
	AssertEqual("SCREEN:`n" . LVS_SCREEN, Request["user"], "no PREFIX/TAIL wrapping reaches the wire")
}

; Sends an accepted answer with Exe in front. The paste queue is a private one
; whose timer never runs, so the user's clipboard is never touched.
; @returns {Array} The requests queued for a paste.
_LVS_SendFrom(Exe, Transaction, Results) {
	global _Stub_OutputHostExe, _Stub_OutputHostTitle, _TEXT_CLIPBOARD_QUEUE
	Saved := { Exe: _Stub_OutputHostExe, Title: _Stub_OutputHostTitle, Queue: _TEXT_CLIPBOARD_QUEUE }
	Queue := []
	PreviousCritical := Critical("On")
	try {
		_Stub_SetOutputHost(Exe, "")
		_TEXT_CLIPBOARD_QUEUE := Queue
		TextSend(Transaction.Text, _LLM_Bridge_InjectionOptions(Transaction),
			(Ok, ErrorMessage := "") => Results.Push(Ok))
	} finally {
		SetTimer(_TextSenderStartClipboard, 0)
		_TEXT_CLIPBOARD_QUEUE := Saved.Queue
		_Stub_SetOutputHost(Saved.Exe, Saved.Title)
		OutputHostResolverConfigure()
		Critical(PreviousCritical)
	}
	return Queue
}

; @returns {Integer} How many captured lines mention Needle, at any level.
_LVS_LinesMentioning(Lines, Needle) {
	Count := 0
	for Line in Lines
		if InStr(Line, Needle, true)
			Count += 1
	return Count
}





; ===================================================
; ===================================================
; ======= 3/ The screen, end to end, answered =======
; ===================================================
; ===================================================

_LVS_RegionEndToEnd() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		global _Stub_LlmTooltipCalls, LLM_VISION_READ_USER_TEXT
		Config := LLM_Vision_Config()
		AssertTrue(_LVS_Invoke("llm_screen_region", "openai|gpt-4.1-mini"), "the capture starts")
		AssertEqual(1, Fx.Captures.Length, "one capture")
		Capture := Fx.Captures[1]
		AssertEqual("region", Capture.Kind, "the user draws a region")
		AssertEqual(Config["max_image_edge"], Capture.MaxEdge, "shrunk to the configured edge")
		AssertEqual(0, Fx.Vision.Length, "nothing is sent before the capture ends")

		_LVS_Complete(Capture, true)
		AssertFalse(FileExist(Capture.Path), "the screenshot is deleted once read")
		AssertEqual(1, Fx.Vision.Length, "one vision request")
		Vision := Fx.Vision[1]
		AssertEqual("https://example.invalid/v1/chat/completions", Vision["url"],
			"the provider's chat endpoint, at the entry's address")
		AssertEqual("gpt-4.1-mini", Vision["resolved"]["Model"], "the binding's model")
		AssertContains(_LLMRemote_BuildCurlConfig(Vision["resolved"]["Format"], Vision["resolved"]["Token"],
			Vision["url"]), "Authorization: Bearer secret", "with the entry's key as a bearer token")
		Expected := JsonParse(LLM_Vision_BuildRequest("openai", Map(
			"model", "gpt-4.1-mini", "system", Config["read_prompt"], "text", LLM_VISION_READ_USER_TEXT,
			"image", "QUJD", "mime", Config["image_mime"], "max_tokens", Config["read_max_tokens"])))
		AssertEqual("", _LVS_DeepEqual(Expected, JsonParse(Vision["body"])), "the body carries the image")
		AssertContains(Vision["body"], '"url":"data:image/png;base64,QUJD"', "as a data URL")
		AssertEqual(0, Calls.Length, "no answer is asked before the screen is read")

		_LPP_Answer(Vision, "SCREEN: " . LVS_SCREEN)
		Answers := ["Oui, à demain 14h !`nBonne soirée", "Hi, see you tomorrow at 2 pm?", "Marc propose un rendez-vous."]
		loop 3 {
			AssertEqual(A_Index, Calls.Length, "the answers are asked one after the other")
			_LVS_AssertAnswerRequest(Calls[A_Index], A_Index)
			_LPP_Answer(Calls[A_Index], "ANSWER: " . Answers[A_Index])
		}
		AssertEqual(3, Calls.Length, "three answers, no more")
		First := _Stub_LlmTooltipCalls[1]
		AssertFalse(First.is_final, "the first answer is shown as soon as it arrives")
		AssertEqual(1, First.slots.Length, "alone")
		Final := _LPP_LastFinalRender()
		AssertTrue(IsObject(Final), "the answers reach the tooltip")
		AssertEqual(3, Final.slots.Length, "three candidates")
		loop 3
			AssertEqual(Answers[A_Index], Final.slots[A_Index], "candidate " . A_Index . " in answer order")
		AssertEqual(7, Final.meta["accept_source"]["hwnd"], "accepted in the focused window")
		AssertEqual(9, Final.meta["accept_source"]["control"], "and control")
		AssertEqual(0, _LVS_LinesMentioning(Lines, "Salut"), "the screen's text is never logged")
		AssertEqual(0, _LVS_LinesMentioning(Lines, "QUJD"), "nor the image")
		AssertEqual(0, _LVS_LinesMentioning(Lines, "[ERROR]"), "nothing failed")

		Presented := LLM_Tooltip_GetAcceptSnapshot()
		AssertTrue(IsObject(Presented), "the final candidates are acceptable")
		Transaction := _LPP_AcceptTransaction(Presented)
		AssertEqual(0, Transaction.Deletes, "accepting erases nothing")
		Results := []
		Queued := _LVS_SendFrom("editor.exe", Transaction, Results)
		AssertEqual(0, Sent.Length, "an ordinary application is never typed a line break")
		AssertEqual(1, Queued.Length, "one paste")
		AssertEqual(StrReplace(Answers[1], "`n", "`r`n"), Queued[1].Text, "the first answer, both lines, pasted once")
		AssertEqual(0, Results.Length, "and not reported before the paste")
		Queued := _LVS_SendFrom("windowsterminal.exe", Transaction, Results)
		AssertEqual(0, Queued.Length, "a terminal is never pasted into")
		AssertEqual(1, Sent.Length, "one output")
		AssertEqual("{Text}" . Answers[1], Sent[1], "the first answer, both lines, typed at the caret")
		AssertTrue(Results.Length == 1 && Results[1], "and reported as typed")
	}
}
Test("LLM vision: a region is read, answered three ways and one answer typed", _LVS_RegionEndToEnd)

_LVS_LocalBackendEndToEnd() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		global _LLM_Engine
		Config := LLM_Vision_Config()
		AssertTrue(_LVS_Invoke("llm_screen_full", "local"), "the capture starts")
		AssertEqual("full", Fx.Captures[1].Kind, "the whole screen, no selection")
		_LVS_Complete(Fx.Captures[1], true)
		AssertEqual(0, Fx.Vision.Length, "no provider is asked")
		AssertEqual(1, Fx.Ollama.Length, "the local server reads the screen")
		Body := JsonParse(Fx.Ollama[1]["body"])
		AssertEqual(Config["default_models"]["local"], Body["model"], "with the default local model")
		AssertEqual("QUJD", Body["messages"][2]["images"][1], "the image rides with the user turn")

		; The answers follow the menu's backend: the local server this time.
		_LLM_Engine["backend"] := "ollama"
		_LLM_Engine["model"] := "local-a"
		Fx.Ollama[1]["on_success"].Call("SCREEN: " . LVS_SCREEN)
		AssertEqual(0, Calls.Length, "no remote answer request")
		AssertEqual(2, Fx.Ollama.Length, "the first answer is asked locally")
		Answer := JsonParse(Fx.Ollama[2]["body"])
		AssertEqual(LLM_ResolveOllamaTag(_LLM_Engine["model"]), Answer["model"], "on the menu's model")
		AssertEqual("SCREEN:`n" . LVS_SCREEN, Answer["messages"][2]["content"], "about the transcription")
		AssertFalse(Answer["messages"][2].Has("images"), "without the image")
		AssertFalse(Answer.Has("options") && Answer["options"].Has("stop"), "and no line stop")
		Fx.Ollama[2]["on_success"].Call("ANSWER: Oui !")
		Fx.Ollama[3]["on_fail"].Call()
		Fx.Ollama[4]["on_success"].Call("No tag here")
		Final := _LPP_LastFinalRender()
		AssertTrue(IsObject(Final), "the answer that came is offered")
		AssertEqual(1, Final.slots.Length, "a failed or untagged answer is skipped")
		AssertEqual("Oui !", Final.slots[1], "the good one stays")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "holds no text"), "the untagged answer is logged")
	}
}
Test("LLM vision: the local backend reads the screen with the image, answers follow the menu",
	_LVS_LocalBackendEndToEnd)





; ======================================================
; ======================================================
; ======= 4/ Refusals, failures and supersession =======
; ======================================================
; ======================================================

_LVS_CancelledRegionSendsNothing() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		_LVS_Invoke("llm_screen_region", "openai")
		_LVS_Complete(Fx.Captures[1], false, "selection timeout")
		AssertEqual(0, Fx.Vision.Length, "a cancelled selection sends nothing")
		AssertTrue(_LPP_PendingNotice() != t("llm.vision.capture_failed"), "and shows no notice")
		AssertEqual(1, _LPP_LinesWith(Lines, "INFO", "cancelled"), "it is logged")
	}
}
Test("LLM vision: a cancelled region does nothing", _LVS_CancelledRegionSendsNothing)

_LVS_CaptureFailureIsShown() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		_LVS_Invoke("llm_screen_full", "openai")
		_LVS_Complete(Fx.Captures[1], false, "worker exited without staged output")
		AssertEqual(0, Fx.Vision.Length, "a failed capture sends nothing")
		AssertEqual(t("llm.vision.capture_failed"), _LPP_PendingNotice(), "the user is told")
	}
}
Test("LLM vision: a failed capture is reported", _LVS_CaptureFailureIsShown)

_LVS_NoDefaultModelIsRefused() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		AssertFalse(_LVS_Invoke("llm_screen_region", "cerebras"), "a backend without a default model")
		AssertEqual(0, Fx.Captures.Length, "is refused before any capture")
		AssertEqual(t("llm.vision.no_model"), _LPP_PendingNotice(), "with its notice")
	}
}
Test("LLM vision: a backend without a default model needs one in the binding", _LVS_NoDefaultModelIsRefused)

_LVS_AiOffIsRefused() {
	_LVS_Run(_LPP_Menu(false), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		AssertFalse(_LVS_Invoke("llm_screen_region", "openai"), "an AI switched off")
		AssertEqual(0, Fx.Captures.Length, "captures nothing")
		AssertEqual(t("llm.manual_prediction.disabled"), _LPP_PendingNotice(),
			"with the notice llm_generate_prediction shows")
	}
}
Test("LLM vision: the manual-prediction refusals come before the capture", _LVS_AiOffIsRefused)

_LVS_ProviderWithoutKeyIsRefused() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		AssertFalse(_LVS_Invoke("llm_screen_region", "anthropic"), "no API entry for the provider")
		AssertFalse(_LVS_Invoke("llm_screen_region", "nope|model"), "an unknown provider")
		AssertEqual(0, Fx.Captures.Length, "neither captures")
		AssertEqual(t("llm.vision.read_failed"), _LPP_PendingNotice(), "the user is told")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "no API entry"), "the missing key is logged")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "not an API provider"), "the unknown id too")
	}
}
Test("LLM vision: a provider without a key or an unknown one is refused", _LVS_ProviderWithoutKeyIsRefused)

_LVS_TextOnlyProviderIsRefused() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		AssertFalse(_LVS_Invoke("llm_screen_region", "backboard|openai/gpt-4o-mini"), "Backboard reads no image")
		AssertFalse(_LVS_Invoke("llm_screen_full", "typesafe"), "nor does a decisions provider")
		AssertEqual(0, Fx.Captures.Length, "neither captures")
		AssertEqual(t("llm.vision.read_failed"), _LPP_PendingNotice(), "the user is told")
		AssertEqual(2, _LPP_LinesWith(Lines, "WARNING", "cannot read an image"), "and the log says why")
	}
}
Test("LLM vision: a provider that cannot read an image is refused before the capture", _LVS_TextOnlyProviderIsRefused)

_LVS_VisionFailureIsShown() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		_LVS_Invoke("llm_screen_region", "openai")
		_LVS_Complete(Fx.Captures[1], true)
		Fx.Vision[1]["on_fail"].Call(_LLMRemote_FailInfo("provider_error", 400, "bad image"))
		AssertEqual(0, Calls.Length, "no answer is asked")
		AssertEqual(t("llm.vision.read_failed"), _LPP_PendingNotice(), "the user is told")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "provider_error"), "with the reason in the log")

		TooltipHide("VisionTest", true)
		_LVS_Invoke("llm_screen_region", "openai")
		_LVS_Complete(Fx.Captures[2], true)
		_LPP_Answer(Fx.Vision[2], "I cannot read this image.")
		AssertEqual(0, Calls.Length, "an answer without the screen tag asks nothing")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "holds no transcription"), "and is logged")
		AssertEqual(t("llm.vision.read_failed"), _LPP_PendingNotice(), "and reported")
	}
}
Test("LLM vision: a failed or unreadable vision answer is reported", _LVS_VisionFailureIsShown)

_LVS_AllAnswersFailing() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		global _Stub_LlmTooltipCalls
		_LVS_Invoke("llm_screen_region", "openai")
		_LVS_Complete(Fx.Captures[1], true)
		_LPP_Answer(Fx.Vision[1], "SCREEN: " . LVS_SCREEN)
		loop 3
			Calls[A_Index]["on_fail"].Call(_LLMRemote_FailInfo("timeout"))
		AssertEqual(0, _Stub_LlmTooltipCalls.Length, "no candidate is shown")
		AssertEqual(t("llm.vision.read_failed"), _LPP_PendingNotice(), "the user is told")
	}
}
Test("LLM vision: no answer at all is reported", _LVS_AllAnswersFailing)

_LVS_NewTriggerSupersedes() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		global _Stub_LlmTooltipCalls
		_LVS_Invoke("llm_screen_region", "openai")
		_LVS_Invoke("llm_screen_full", "openai")
		_LVS_Complete(Fx.Captures[1], true)
		AssertEqual(0, Fx.Vision.Length, "the superseded capture sends nothing")
		AssertFalse(FileExist(Fx.Captures[1].Path), "and its screenshot is deleted")
		_LVS_Complete(Fx.Captures[2], true)
		AssertEqual(1, Fx.Vision.Length, "the newest capture is read")
		_LPP_Answer(Fx.Vision[1], "SCREEN: " . LVS_SCREEN)
		AssertEqual(1, Calls.Length, "its first answer is asked")

		_LVS_Invoke("llm_screen_full", "openai")
		_LPP_Answer(Calls[1], "ANSWER: Trop tard")
		AssertEqual(0, _Stub_LlmTooltipCalls.Length, "an answer of a superseded reading is not shown")
		AssertEqual(1, Calls.Length, "and asks nothing more")
		AssertTrue(_LPP_LinesWith(Lines, "INFO", "superseded") >= 2, "the drops are logged")
		AssertFalse(_LLM_Vision_RenderIsCurrent(1), "an older reading can no longer paint")
	}
}
Test("LLM vision: a new trigger supersedes the reading in progress", _LVS_NewTriggerSupersedes)





; ================================================
; ================================================
; ======= 5/ "Why this error?", end to end =======
; ================================================
; ================================================

global LVS_ERROR_SCREEN := "Error: Cannot find module 'left-pad'"

_LVS_ErrorEndToEnd() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		global _Stub_LlmPresentedRecord
		Config := LLM_Vision_Config()
		AssertTrue(_LVS_Invoke("llm_screen_error", "openai|gpt-4.1-mini"), "the capture starts")
		AssertEqual(1, Fx.Captures.Length, "one capture")
		AssertEqual("region", Fx.Captures[1].Kind, "the user draws a region around the error")
		_LVS_Complete(Fx.Captures[1], true)
		AssertFalse(FileExist(Fx.Captures[1].Path), "the screenshot is deleted once read")
		AssertEqual(1, Fx.Vision.Length, "the vision model reads the region")
		_LPP_Answer(Fx.Vision[1], "SCREEN: " . LVS_ERROR_SCREEN)

		; The explanation, in the interface language, then the fix
		Answers := ["Le module left-pad n'est pas installé.", "npm install left-pad"]
		loop 2 {
			AssertEqual(A_Index, Calls.Length, "the answers are asked one after the other")
			Call := Calls[A_Index]
			AssertEqual(LLM_Vision_FillLanguage(Config["error_answers"][A_Index]["prompt"], "fr"), Call["system"],
				"answer " . A_Index . " runs the error prompt of its rank")
			AssertEqual("SCREEN:`n" . LVS_ERROR_SCREEN, Call["ctx"], "about the transcribed error")
			AssertEqual("", Call["tail"], "without a TAIL")
			AssertEqual(Config["answer_max_tokens"], Call["max_tokens"], "within the answer budget")
			_LPP_Answer(Call, "ANSWER: " . Answers[A_Index])
		}
		AssertEqual(2, Calls.Length, "two answers, no more")
		AssertFalse(InStr(Calls[1]["system"], "{language}"), "the language is filled in")
		AssertContains(Calls[1]["system"], "Explain in fr,", "with the interface language")
		AssertEqual(Config["error_answers"][2]["prompt"], Calls[2]["system"], "the fix prompt names no language")
		Final := _LPP_LastFinalRender()
		AssertTrue(IsObject(Final), "the answers reach the tooltip")
		AssertEqual(2, Final.slots.Length, "two candidates")
		loop 2
			AssertEqual(Answers[A_Index], Final.slots[A_Index], "candidate " . A_Index . " in cause-then-fix order")
		AssertEqual(0, _LVS_LinesMentioning(Lines, "left-pad"), "the screen's text is never logged")

		; The user moves to the fix and accepts it: it is typed at the caret
		_Stub_LlmPresentedRecord.ActiveIdx := 2
		Presented := LLM_Tooltip_GetAcceptSnapshot()
		AssertEqual(Answers[2], Presented.Text, "the fix is the accepted candidate")
		Transaction := _LPP_AcceptTransaction(Presented)
		AssertEqual(0, Transaction.Deletes, "accepting erases nothing")
		TextSend(Transaction.Text, _LLM_Bridge_InjectionOptions(Transaction), (Ok, ErrorMessage := "") => 0)
		AssertEqual(1, Sent.Length, "one output")
		AssertEqual("{Text}" . Answers[2], Sent[1], "the fix, typed verbatim at the caret")
	}
}
Test("LLM vision: why this error? explains then fixes, and the fix is typed", _LVS_ErrorEndToEnd)

_LVS_ErrorRefusedBeforeCapture() {
	_LVS_Run(_LPP_Menu(false), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		AssertFalse(_LVS_Invoke("llm_screen_error", "openai"), "an AI switched off")
		AssertEqual(0, Fx.Captures.Length, "captures nothing")
		AssertEqual(t("llm.manual_prediction.disabled"), _LPP_PendingNotice(),
			"with the notice llm_generate_prediction shows")
	}
}
Test("LLM vision: why this error? refuses before the capture", _LVS_ErrorRefusedBeforeCapture)

_LVS_ErrorOneAnswerFailing() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		global _Stub_LlmTooltipCalls
		_LVS_Invoke("llm_screen_error", "openai")
		_LVS_Complete(Fx.Captures[1], true)
		_LPP_Answer(Fx.Vision[1], "SCREEN: " . LVS_ERROR_SCREEN)
		Calls[1]["on_fail"].Call(_LLMRemote_FailInfo("timeout"))
		AssertEqual(2, Calls.Length, "a failed explanation still asks for the fix")
		_LPP_Answer(Calls[2], "ANSWER: npm install left-pad")
		Final := _LPP_LastFinalRender()
		AssertTrue(IsObject(Final), "the fix is offered")
		AssertEqual(1, Final.slots.Length, "alone")
		AssertEqual("npm install left-pad", Final.slots[1], "the fix")
		AssertEqual(1, _LPP_LinesWith(Lines, "WARNING", "'cause' answer request failed"),
			"the failed explanation is logged by its id")
	}
}
Test("LLM vision: why this error? skips a failed answer", _LVS_ErrorOneAnswerFailing)

_LVS_ErrorBothAnswersFailing() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		global _Stub_LlmTooltipCalls
		_LVS_Invoke("llm_screen_error", "openai")
		_LVS_Complete(Fx.Captures[1], true)
		_LPP_Answer(Fx.Vision[1], "SCREEN: " . LVS_ERROR_SCREEN)
		Calls[1]["on_fail"].Call(_LLMRemote_FailInfo("timeout"))
		_LPP_Answer(Calls[2], "No tag here")
		AssertEqual(2, Calls.Length, "two answers asked, no third")
		AssertEqual(0, _Stub_LlmTooltipCalls.Length, "no candidate is shown")
		AssertEqual(t("llm.vision.read_failed"), _LPP_PendingNotice(), "the user is told")
	}
}
Test("LLM vision: why this error? without any answer is reported", _LVS_ErrorBothAnswersFailing)


_LVS_MissingLocalModelStopsScreenFlow() {
	_LVS_Run(_LPP_Menu(), _Body)
	_Body(Calls, Lines, Sent, Fx) {
		global _LLM_LocalModelOfferPort, LLM_OLLAMA_BASE_URL, _LLM_Vision_Generation
		Saved := _LLM_LocalModelOfferPort
		Offers := []
		try {
			_LLM_LocalModelOfferPort := Map("confirm", (Title, Text) => (Offers.Push(Text), false))
			AssertTrue(_LVS_Invoke("llm_screen_region", "local"))
			_LVS_Complete(Fx.Captures[1], true)
			AssertEqual(1, Fx.Ollama.Length)
			Model := JsonParse(Fx.Ollama[1]["body"])["model"]
			Fx.Ollama[1]["on_fail"].Call(LLM_LocalModelFailure(Model, LLM_OLLAMA_BASE_URL))
			AssertEqual(1, Offers.Length, "current image failure offers the exact missing local model")
			AssertContains(Offers[1], Model)
			AssertEqual(0, Calls.Length, "no answer is requested without a transcription")
			AssertEqual(1, Fx.Ollama.Length, "the image failure cannot start more local requests")
			_LLM_Vision_Generation += 1
			Fx.Ollama[1]["on_fail"].Call(LLM_LocalModelFailure(Model, LLM_OLLAMA_BASE_URL))
			AssertEqual(1, Offers.Length, "a stale screenshot receipt cannot open another consent")
			AssertEqual(0, Sent.Length)
		} finally _LLM_LocalModelOfferPort := Saved
	}
}
Test("LLM vision: actual local missing-model failure stops screen answers and rejects stale offer (todo-46-local-model)",
	_LVS_MissingLocalModelStopsScreenFlow)

/** Source callbacks retain the original screenshot lifecycle across disable ABA. */
_LVS_RequesterWithdrawal(Phase) {
	_LVS_Run(_LPP_Menu(), Body)
	Body(Calls, Lines, Sent, Fx) {
		global _LLM_Menu, _LLM_AuxGeneration, _LLM_AuxOwners, _LLM_LocalModelOfferPort, _Stub_LlmTooltipCalls
		Saved := _LLM_LocalModelOfferPort, Epoch := _LLM_AuxGeneration, Owners := _LLM_AuxOwners
		State := Map("confirms", 0, "downloads", 0)
		try {
			_LLM_AuxOwners := Map()
			_LLM_LocalModelOfferPort := Map("confirm", Confirm, "install", (*) => (State["downloads"] += 1, true))
			AssertTrue(_LVS_Invoke("llm_screen_region", "local"))
			if Phase == "capture" {
				Withdraw()
				_LVS_Complete(Fx.Captures[1], true)
				AssertEqual(0, Fx.Ollama.Length, "A retired screenshot cannot reach HTTP dispatch.")
			} else {
				_LVS_Complete(Fx.Captures[1], true)
				AssertEqual(1, Fx.Ollama.Length)
				Request := Fx.Ollama[1]
				Model := JsonParse(Request["body"])["model"]
				if InStr(Phase, "answer-") == 1 {
					Request["on_success"].Call("SCREEN: " . LVS_SCREEN)
					AssertEqual(1, Calls.Length)
					if Phase != "answer-modal"
						Withdraw()
					if Phase == "answer-success"
						_LPP_Answer(Calls[1], "ANSWER: Retired answer")
					else
						Calls[1]["on_fail"].Call(LLM_LocalModelFailure("qwen2.5:3b", LLM_OllamaRequestOrigin()))
				} else {
					if Phase != "modal" && Phase != "unchanged"
						Withdraw()
					if Phase == "success"
						Request["on_success"].Call("SCREEN: " . LVS_SCREEN)
					else if Phase == "ordinary-failure"
						Request["on_fail"].Call(_LLMRemote_FailInfo("timeout"))
					else
						Request["on_fail"].Call(LLM_LocalModelFailure(Model, LLM_OllamaRequestOrigin()))
				}
			}
			AssertEqual(Phase == "modal" || Phase == "answer-modal" || Phase == "unchanged" ? 1 : 0, State["confirms"])
			AssertEqual(Phase == "unchanged" ? 1 : 0, State["downloads"])
			AssertEqual(InStr(Phase, "answer-") == 1 ? 1 : 0, Calls.Length), AssertEqual(0, Sent.Length)
			AssertEqual(0, _Stub_LlmTooltipCalls.Length)
			if Phase == "ordinary-failure"
				AssertEqual("", _LPP_PendingNotice(), "An old failure cannot publish a new notice after reenable.")
		} finally {
			_LLM_LocalModelOfferPort := Saved
			_LLM_AuxGeneration := Epoch
			_LLM_AuxOwners := Owners
		}
		Withdraw() {
			_LLM_Menu["enabled"] := false
			; This is the existing production disable boundary; empty fixtures have
			; no native owned operations to clean, and no readiness is invented.
			LLM_AuxInvalidate("requester test disable")
			_LLM_Menu["enabled"] := true
		}
		Confirm(*) {
			State["confirms"] += 1
			if Phase == "modal" || Phase == "answer-modal"
				Withdraw()
			return true
		}
	}
}
for _LVS_RequesterPhase in ["capture", "missing-failure", "ordinary-failure", "success", "modal", "unchanged",
	"answer-failure", "answer-success", "answer-modal"]
	Test("LLM vision: original requester " . _LVS_RequesterPhase . " (todo46-manual-requester)",
		_LVS_RequesterWithdrawal.Bind(_LVS_RequesterPhase))

_LVS_RequesterSurfaceReentry() {
	_LVS_Run(_LPP_Menu(), Body)
	Body(Calls, Lines, Sent, Fx) {
		global _LLM_Vision_SourceProbe, _LLM_Menu, _LLM_AuxGeneration, _LLM_AuxOwners, _Stub_LlmTooltipCalls
		Epoch := _LLM_AuxGeneration, Probe := _LLM_Vision_SourceProbe, Owners := _LLM_AuxOwners
		try {
			_LLM_AuxOwners := Map()
			_LLM_Vision_SourceProbe := WithdrawSource
			AssertTrue(_LVS_Invoke("llm_screen_region", "local"))
			_LVS_Complete(Fx.Captures[1], true)
			Fx.Ollama[1]["on_success"].Call("SCREEN: " . LVS_SCREEN)
			AssertEqual(1, Calls.Length)
			_LPP_Answer(Calls[1], "ANSWER: Hold this answer")
			AssertEqual(0, _Stub_LlmTooltipCalls.Length, "Source getter withdrawal cannot publish a screenshot surface.")
			AssertEqual(1, Calls.Length, "A withdrawn surface callback cannot send the next answer.")
			AssertEqual(0, Sent.Length)
		} finally {
			_LLM_Vision_SourceProbe := Probe
			_LLM_AuxGeneration := Epoch
			_LLM_AuxOwners := Owners
		}
		WithdrawSource() {
			_LLM_Menu["enabled"] := false
			LLM_AuxInvalidate("requester source getter withdrawal")
			_LLM_Menu["enabled"] := true
			return Map("hwnd", 7, "control", 9)
		}
	}
}
Test("LLM vision: native source getter cannot revive withdrawn requester (todo46-manual-requester)", _LVS_RequesterSurfaceReentry)


_LVS_GenericRemoteRequesterAdmission(Boundary, Withdraw) {
	global _LLM_Remote_Async, _LLM_Remote_AsyncCounter, _LLM_AuxGeneration, _LLM_AuxOwners
	SavedRemote := [_LLM_Remote_Async, _LLM_Remote_AsyncCounter, _LLM_AuxGeneration, _LLM_AuxOwners]
	try {
		_LLM_Remote_Async := Map()
		_LLM_AuxOwners := Map()
		_LVS_Run(_LPP_Menu(), Body)
	} finally {
		_LLM_Remote_Async := SavedRemote[1]
		_LLM_Remote_AsyncCounter := SavedRemote[2]
		_LLM_AuxGeneration := SavedRemote[3]
		_LLM_AuxOwners := SavedRemote[4]
	}
	Body(Calls, Lines, Sent, Fx) {
		global _LLM_Menu
		Gate := Boundary == "target" ? _LLM_Engine_GetActiveApiEntry
			: Boundary == "resolved" ? _LLMRemoteResolveEntry
			: Boundary == "context" ? _LLMRemote_BuildRequestContext : _LLMRemoteBuildPayload
		Dispatch := _LLMRemote_DispatchManagedCurl
		AssertFalse(Dispatch.HasOwnProp("Call"))
		AssertFalse(Gate.HasOwnProp("Call"))
		Epoch := LLM_AuxGeneration()
		State := _ManagedCurlControlState()
		Callbacks := []
		Seen := false
		try {
			LLM_Engine_SetPort("http", 0)
			Dispatch.DefineProp("Call", {Call: ObserveDispatch})
			if Boundary != "before_launch"
				Gate.DefineProp("Call", {Call: ObserveGate})
			AssertTrue(_LLM_Vision_RequestScopeCurrent(Epoch), "the actual requester starts admitted")
			LLM_Vision_SendText("Return an answer.", "Private original screen context.", 64,
				(*) => Callbacks.Push("success"), (*) => Callbacks.Push("failure"), _LLM_Vision_RequestScopeCurrent.Bind(Epoch))
			AssertTrue(Seen, "the genuine selected request boundary must execute")
			AssertEqual(Withdraw ? 0 : 1, State["spawns"],
				"a withdrawn original screen requester cannot acquire a managed HTTP worker")
			AssertEqual(Withdraw ? 0 : 1, State["starts"])
			AssertEqual(0, Callbacks.Length, "withdrawal and a still-pending native request publish no terminal verdict")
			AssertEqual(0, Calls.Length, "the outer fixture recorder must not replace generic generation")
		} finally {
			if Gate.HasOwnProp("Call")
				Gate.DeleteProp("Call")
			if Dispatch.HasOwnProp("Call")
				Dispatch.DeleteProp("Call")
			if State.Has("id") {
				LLM_RemoteCancelAsync(State["id"])
				_LLMRemote_PollRequest(State["id"])
			}
			if State.Has("request")
				_ManagedCurlControlRelease(State)
		}
		ObserveGate(Self, Args*) {
			Gate.DeleteProp("Call")
			Result := Gate.Call(Args*)
			Seen := true
			if Withdraw
				WithdrawBackend()
			return Result
		}
		ObserveDispatch(Self, Id, Reservation, Resolved, Url, Payload, Port := 0) {
			Dispatch.DeleteProp("Call")
			State["id"] := Id
			return Dispatch.Call(Id, Reservation, Resolved, Url, Payload,
				Map("managed_settings", (*) => Map("auto_detect", false, "pac_url", "", "proxy", "", "bypass", ""),
					"create_http", Create))
		}
		Create() {
			Request := CurlAsyncRequest(Map("spawn", _ManagedCurlControlSpawn.Bind(State), "before_launch", BeforeLaunch))
			State["request"] := Request
			return Request
		}
		BeforeLaunch(Request) {
			if Boundary == "before_launch" {
				Seen := true
				if Withdraw
					WithdrawBackend()
			}
		}
		WithdrawBackend() {
			_LLM_Menu["enabled"] := false
			LLM_AuxInvalidate("vision generic requester test disable")
			_LLM_Menu["enabled"] := true
			AssertFalse(_LLM_Vision_RequestScopeCurrent(Epoch), "the original backend lifecycle is genuinely withdrawn")
		}
	}
}
for _LVS_AdmissionBoundary in ["target", "resolved", "context", "payload", "before_launch"] {
	for _LVS_AdmissionWithdraw in [true, false]
		Test("LLM vision: generic remote admission " . _LVS_AdmissionBoundary . " withdrawal=" . _LVS_AdmissionWithdraw . " (vision-generic-requester-admission)",
			_LVS_GenericRemoteRequesterAdmission.Bind(_LVS_AdmissionBoundary, _LVS_AdmissionWithdraw))
}


_LVS_ImageRemoteRequesterAdmission(Withdraw) {
	global _LLM_Remote_Async, _LLM_Remote_AsyncCounter, _LLM_AuxGeneration, _LLM_AuxOwners
	Saved := [_LLM_Remote_Async, _LLM_Remote_AsyncCounter, _LLM_AuxGeneration, _LLM_AuxOwners]
	try {
		_LLM_Remote_Async := Map()
		_LLM_AuxOwners := Map()
		_LVS_Run(_LPP_Menu(), Body)
	} finally {
		_LLM_Remote_Async := Saved[1]
		_LLM_Remote_AsyncCounter := Saved[2]
		_LLM_AuxGeneration := Saved[3]
		_LLM_AuxOwners := Saved[4]
	}
	Body(Calls, Lines, Sent, Fx) {
		global _LLM_Vision_RemoteTransport, _LLM_Menu
		Dispatch := _LLMRemote_DispatchManagedCurl
		AssertFalse(Dispatch.HasOwnProp("Call"))
		Epoch := LLM_AuxGeneration()
		State := _ManagedCurlControlState()
		Seen := false
		try {
			_LLM_Vision_RemoteTransport := 0
			Dispatch.DefineProp("Call", {Call: ObserveDispatch})
			AssertTrue(_LVS_Invoke("llm_screen_region", "openai|gpt-4.1-mini"))
			AssertEqual(1, Fx.Captures.Length, "the real screen action owns a retained image capture")
			_LVS_Complete(Fx.Captures[1], true)
			AssertTrue(Seen, "the real screen action must reach actual native launch admission")
			AssertEqual(Withdraw ? 0 : 1, State["spawns"],
				"a withdrawn image requester cannot acquire a managed HTTP worker")
			AssertEqual(Withdraw ? 0 : 1, State["starts"])
			AssertEqual(0, Fx.Vision.Length, "the fixture image recorder cannot replace real PostBody generation")
		} finally {
			if Dispatch.HasOwnProp("Call")
				Dispatch.DeleteProp("Call")
			if State.Has("id") {
				LLM_RemoteCancelAsync(State["id"])
				_LLMRemote_PollRequest(State["id"])
			}
			if State.Has("request")
				_ManagedCurlControlRelease(State)
		}
		ObserveDispatch(Self, Id, Reservation, Resolved, Url, Payload, Port := 0) {
			Dispatch.DeleteProp("Call")
			State["id"] := Id
			return Dispatch.Call(Id, Reservation, Resolved, Url, Payload,
				Map("managed_settings", (*) => Map("auto_detect", false, "pac_url", "", "proxy", "", "bypass", ""),
					"create_http", Create))
		}
		Create() {
			Request := CurlAsyncRequest(Map("spawn", _ManagedCurlControlSpawn.Bind(State), "before_launch", BeforeLaunch))
			State["request"] := Request
			return Request
		}
		BeforeLaunch(Request) {
			Seen := true
			if Withdraw {
				_LLM_Menu["enabled"] := false
				LLM_AuxInvalidate("vision image requester test disable")
				_LLM_Menu["enabled"] := true
				AssertFalse(_LLM_Vision_RequestScopeCurrent(Epoch))
			}
		}
	}
}
for _LVS_ImageWithdraw in [true, false]
	Test("LLM vision: original image requester native launch withdrawal=" . _LVS_ImageWithdraw . " (vision-image-requester-admission)",
		_LVS_ImageRemoteRequesterAdmission.Bind(_LVS_ImageWithdraw))


_LVS_PublicAuxRemoteAdmission(Action, Boundary, Mode) {
	global _LLM_Remote_Async, _LLM_Remote_AsyncCounter, _LLM_AuxGeneration, _LLM_AuxOwners
	Saved := [_LLM_Remote_Async, _LLM_Remote_AsyncCounter, _LLM_AuxGeneration, _LLM_AuxOwners]
	try {
		_LLM_Remote_Async := Map()
		_LLM_AuxOwners := Map()
		Screen := _LTN_Screen("merci pour votre aide")
		if Action == "tone"
			_LTN_Run(_LPP_Menu(), Screen, Body)
		else
			_LTR_Run(_LPP_Menu(), Screen, "fr", Body)
	} finally {
		_LLM_Remote_Async := Saved[1]
		_LLM_Remote_AsyncCounter := Saved[2]
		_LLM_AuxGeneration := Saved[3]
		_LLM_AuxOwners := Saved[4]
	}
	Body(Calls, Lines, Sent) {
		global _LLM_Menu, _LLM_Tone_ReadSelection
		global _LLM_Tone_Generation, _LLM_Translate_Generation
		Gate := Boundary == "target" ? _LLM_Engine_GetActiveApiEntry : _LLMRemote_BuildRequestContext
		Dispatch := _LLMRemote_DispatchManagedCurl
		AssertFalse(Dispatch.HasOwnProp("Call"))
		AssertFalse(Gate.HasOwnProp("Call"))
		Epoch := LLM_AuxGeneration()
		State := _ManagedCurlControlState()
		Seen := false
		try {
			LLM_Engine_SetPort("http", 0)
			Dispatch.DefineProp("Call", {Call: ObserveDispatch})
			if Boundary != "before_launch"
				Gate.DefineProp("Call", {Call: ObserveGate})
			Invoke()
			AssertTrue(Seen, "the public auxiliary action must execute its genuine selected request boundary")
			AssertEqual(Mode == "unchanged" ? 1 : 0, State["spawns"],
				"the original auxiliary action cannot acquire HTTP after its backend or action is withdrawn")
			AssertEqual(Mode == "unchanged" ? 1 : 0, State["starts"])
			AssertEqual(0, Calls.Length, "the fixture recorder cannot replace generic generation")
			AssertEqual(0, Sent.Length, "the controlled HTTP boundary supplies no completion to type")
		} finally {
			if Gate.HasOwnProp("Call")
				Gate.DeleteProp("Call")
			if Dispatch.HasOwnProp("Call")
				Dispatch.DeleteProp("Call")
			if State.Has("id") {
				LLM_RemoteCancelAsync(State["id"])
				_LLMRemote_PollRequest(State["id"])
			}
			if State.Has("request")
				_ManagedCurlControlRelease(State)
		}
		Invoke() {
			return Action == "tone" ? GestureInvokeAction("llm_tone_more_formal") : _LTR_Invoke("en")
		}
		ObserveGate(Self, Args*) {
			Gate.DeleteProp("Call")
			Result := Gate.Call(Args*)
			Seen := true
			WithdrawSource()
			return Result
		}
		ObserveDispatch(Self, Id, Reservation, Resolved, Url, Payload, Port := 0) {
			Dispatch.DeleteProp("Call")
			State["id"] := Id
			return Dispatch.Call(Id, Reservation, Resolved, Url, Payload,
				Map("managed_settings", (*) => Map("auto_detect", false, "pac_url", "", "proxy", "", "bypass", ""),
					"create_http", Create))
		}
		Create() {
			Request := CurlAsyncRequest(Map("spawn", _ManagedCurlControlSpawn.Bind(State), "before_launch", BeforeLaunch))
			State["request"] := Request
			return Request
		}
		BeforeLaunch(Request) {
			if Boundary == "before_launch" {
				Seen := true
				WithdrawSource()
			}
		}
		WithdrawSource() {
			if Mode == "unchanged"
				return
			if Mode == "newer" {
				OldGeneration := Action == "tone" ? _LLM_Tone_Generation : _LLM_Translate_Generation
				Reader := _LLM_Tone_ReadSelection
				Refusals := 0
				try {
					; A real newer action supersedes the original even when its
					; actual outer selection port is busy and refuses capture.
					_LLM_Tone_ReadSelection := (*) => (Refusals += 1, false)
					AssertFalse(Invoke())
				} finally _LLM_Tone_ReadSelection := Reader
				AssertEqual(1, Refusals, "the real newer action must reach its selection port")
				NewGeneration := Action == "tone" ? _LLM_Tone_Generation : _LLM_Translate_Generation
				AssertEqual(OldGeneration + 1, NewGeneration, "the public newer action must actually revoke the original generation")
			} else {
				_LLM_Menu["enabled"] := false
				LLM_AuxInvalidate("public auxiliary requester test disable")
				if Mode == "aba"
					_LLM_Menu["enabled"] := true
				AssertFalse(_LLM_Vision_RequestScopeCurrent(Epoch))
			}
		}
	}
}
for _LVS_PublicAction in ["tone", "translation"] {
	for _LVS_PublicBoundary in ["target", "context", "before_launch"] {
		for _LVS_PublicMode in ["off", "aba", "newer", "unchanged"]
			Test("LLM public " . _LVS_PublicAction . ": remote " . _LVS_PublicBoundary . " " . _LVS_PublicMode . " (public-aux-requester-admission)",
				_LVS_PublicAuxRemoteAdmission.Bind(_LVS_PublicAction, _LVS_PublicBoundary, _LVS_PublicMode))
	}
}

_LVS_PublicLocalRequester(Action, Withdraw) {
	global _LLM_Ollama_Async, _LLM_Ollama_Pending, _LLM_Ollama_PreflightPort, _LLM_Vision_OllamaTransport
	global _LLM_AuxGeneration, _LLM_AuxOwners, _LLM_AuxCleanupDebt
	global _LLM_Deps_State, _LLM_Deps_Checking, _LLM_Deps_Epoch
	Saved := [_LLM_Ollama_Async, _LLM_Ollama_Pending, _LLM_Ollama_PreflightPort,
		_LLM_Vision_OllamaTransport, _LLM_AuxGeneration, _LLM_AuxOwners, _LLM_AuxCleanupDebt,
		_LLM_Deps_State, _LLM_Deps_Checking]
	Origin := LLM_OllamaCaptureOriginCustody, Spawn := _LLM_Ollama_DoSpawn
	AssertFalse(Origin.HasOwnProp("Call")), AssertFalse(Spawn.HasOwnProp("Call"))
	State := Map("timer", 0, "runs", 0, "seen", false, "paths", [])
	Port := Map("write", Write, "run", Run, "poll", (*) => 0,
		"terminate_process", (*) => true, "wait_process", (*) => 0, "close_process", (*) => true)
	try {
		_LLM_Ollama_Async := Map(), _LLM_Ollama_Pending := ""
		_LLM_AuxOwners := Map(), _LLM_AuxCleanupDebt := Map(), _LLM_Vision_OllamaTransport := 0
		_LLM_Ollama_PreflightPort := Map("schedule", (Callback, Period) => State["timer"] := Callback, "list_models", List)
		Menu := _LPP_Menu(), Menu["backend"] := "ollama", Menu["model"] := _LLM_LOCAL_DEFAULTS["llm_model"]
		Screen := _LTN_Screen("merci pour votre aide")
		if Action == "tone"
			_LTN_Run(Menu, Screen, Body)
		else
			_LTR_Run(Menu, Screen, "fr", Body)
	} finally {
		if Origin.HasOwnProp("Call")
			Origin.DeleteProp("Call")
		if Spawn.HasOwnProp("Call")
			Spawn.DeleteProp("Call")
		try {
			for _, Entry in _LLM_Ollama_Async.Clone() {
				_LLM_CurlReleaseEntryProcess(Entry, true, Port)
				_LLM_Ollama_CleanupCurlFiles(Entry)
			}
			for _, Owner in _LLM_AuxOwners.Clone()
				_LLM_AuxRetireOwner(Owner, true)
			for Path in State["paths"]
				AssertFalse(FileExist(Path), "each original private local payload must retire")
		} finally {
			_LLM_Ollama_Async := Saved[1], _LLM_Ollama_Pending := Saved[2], _LLM_Ollama_PreflightPort := Saved[3]
			_LLM_Vision_OllamaTransport := Saved[4], _LLM_AuxGeneration := Saved[5]
			_LLM_AuxOwners := Saved[6], _LLM_AuxCleanupDebt := Saved[7]
			_LLM_Deps_State := Saved[8], _LLM_Deps_Checking := Saved[9]
		}
	}
	Body(Calls, Lines, Sent) {
		global _LLM_Engine
		PriorCritical := Critical("Off")
		try {
			_LLM_Engine["backend"] := "ollama", _LLM_Engine["model"] := Menu["model"]
			; Controlled server reachability enters the real dependency owner; source
			; admission, origin custody and all request state remain production code.
			_LLM_Deps_DoCheck_Result(true, A_TickCount, _LLM_Deps_Epoch, _LLM_Engine["model"], , , , , (*) => true)
			AssertTrue(LLM_Deps_IsReady(), "the genuine dependency owner records the supplied server reachability")
			Origin.DefineProp("Call", {Call: ObserveOrigin})
			Spawn.DefineProp("Call", {Call: ObserveSpawn})
			AssertTrue(Action == "tone" ? GestureInvokeAction("llm_tone_more_formal") : _LTR_Invoke("en"),
				"the actual public action starts from an admitted local requester")
			if HasMethod(State["timer"], "Call")
				State["timer"].Call()
			Started := A_TickCount
			while State["runs"] == 0 && _LLM_Ollama_Async.Count > 0 && TickElapsed64(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
				Sleep(10)
			AssertTrue(State["seen"], "the genuine original local origin capture must execute")
			AssertEqual(Withdraw ? 0 : 1, State["runs"], "the original public action cannot adopt a fresh source after withdrawal")
			AssertEqual(0, Calls.Length, "a local action cannot be replaced by the fixture's remote recorder")
			AssertEqual(0, Sent.Length)
		} finally Critical(PriorCritical)
	}
	ObserveOrigin(Self, Args*) {
		global _LLM_Tone_ReadSelection, _LLM_Tone_Generation, _LLM_Translate_Generation
		Origin.DeleteProp("Call")
		Result := Origin.Call(Args*)
		State["seen"] := true
		if Withdraw {
			Before := Action == "tone" ? _LLM_Tone_Generation : _LLM_Translate_Generation
			Epoch := LLM_AuxGeneration()
			_LLM_Tone_ReadSelection := (*) => false
			AssertFalse(Action == "tone" ? GestureInvokeAction("llm_tone_more_formal") : _LTR_Invoke("en"),
				"the actual newer action reaches the busy selection boundary")
			After := Action == "tone" ? _LLM_Tone_Generation : _LLM_Translate_Generation
			AssertTrue(After > Before, "the actual newer action retires its predecessor")
			AssertEqual(Epoch, LLM_AuxGeneration(), "this retirement does not alter origin custody")
			AssertTrue(LLM_OllamaOriginCustodyCurrent(Result, Result.Call("origin")), "the genuine origin remains admitted")
		}
		return Result
	}
	ObserveSpawn(Self, Id, Payload, PayloadPath, OutputPath, Job, OriginalPort := 0) {
		Spawn.DeleteProp("Call")
		return Spawn.Call(Id, Payload, PayloadPath, OutputPath, Job, Port)
	}
	List(Callback, Owner, Strict) {
		LLM_AuxBindResources(Owner, Map("finalizer", Owner["on_retired"]))
		Callback.Call(LLM_LocalModelListReceipt(Map("ok", true, "status", 200,
			"body", '{"models":[{"name":' . JsonStringLiteral(Owner["identity"]) . '}]}')))
	}
	Write(Path, Payload) {
		State["paths"].Push(Path)
		return FSWrite(Path, Payload)
	}
	Run(Command, WorkingDir, Options, &Pid, &ProcessOwner) {
		State["runs"] += 1
		Pid := 990002
		ProcessOwner := Map("pid", Pid, "handle", 990002, "released", false)
	}
}
for Action in ["tone", "translation"]
	for Withdraw in [true, false]
		Test("LLM public " . Action . ": local newer-action admission withdrawal=" . Withdraw . " (public-local-requester)",
			_LVS_PublicLocalRequester.Bind(Action, Withdraw))
