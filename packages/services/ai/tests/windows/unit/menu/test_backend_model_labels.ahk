; tests/unit/ai/menu/test_backend_model_labels.ahk

; ==============================================================================
; MODULE: LLM Menu Model Button Labels
; DESCRIPTION:
; The tray's one model button (maintainer, 2026-10-27) reads the backend's
; emoji, then the model: "🦙 qwen3:4b", "🌐 OpenAI/gpt-4o-mini". The emoji
; comes from _shared/ai/data/backends.json and the API form names the
; provider by its display name. The shown model follows the active backend:
; with backend api it is the selected entry, never the stale Ollama tag. The
; model the page adds is validated against the shared identifier corpus.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk



_LBMD_ModelDisplayText() {
	global _LLM_Menu, LLM_API_PROVIDERS
	SavedMenu := _LLM_Menu
	try {
		_LLM_Menu := Map("backend", "api", "model", "stale-ollama-tag",
			"api_entry_id", "e1",
			"api_entries", [Map("Id", "e1", "Name", "Cerebras",
				"Provider", "cerebras", "BaseUrl", "https://b.invalid/v1",
				"Token", "sekret", "Model", "qwen-3.8-27b")])
		AssertEqual("cerebras/qwen-3.8-27b", _LLM_Menu_ModelDisplayText(),
			"with backend api the row shows the entry's automatic name, not its stored one")
		AssertEqual("cerebras/qwen-3.8-27b",
			_LLM_Menu_ApiEntryDisplayName(_LLM_Menu["api_entries"][1]))
		_LLM_Menu["api_entries"][1]["Model"] := ""
		AssertEqual("cerebras/" . LLM_API_PROVIDERS["cerebras"]["DefaultModel"],
			_LLM_Menu_ModelDisplayText(),
			"an entry without a model is named after the provider default")
		_LLM_Menu["api_entry_id"] := "ghost"
		AssertEqual("", _LLM_Menu_ModelDisplayText(),
			"an unknown entry never resurrects the stale ollama tag")
		_LLM_Menu["backend"] := "ollama"
		_LLM_Menu["api_entry_id"] := "e1"
		AssertEqual("stale-ollama-tag", _LLM_Menu_ModelDisplayText(),
			"with backend ollama the preserved slot shows untouched")
	} finally _LLM_Menu := SavedMenu
}
Test("llm menu: model row follows the active backend (llm-menu-model-label)",
	_LBMD_ModelDisplayText)


; model-button-emoji-first: each backend form, with the emoji read from the
; shared file independently of the driver's loader.
_LBMD_SelectorCaptionForms() {
	global _LLM_Menu, LLM_API_PROVIDERS, _SharedDir
	Shared := JsonParse(FileRead(_SharedDir . "\ai\data\backends.json", "UTF-8"))["backends"]
	AssertEqual(Shared["ollama"]["emoji"] . " qwen3:4b", LLM_ModelSelectorCaption("ollama", "qwen3:4b"))
	AssertEqual(Shared["mlx"]["emoji"] . " Qwen3-4B", LLM_ModelSelectorCaption("mlx", "Qwen3-4B"))
	SavedMenu := _LLM_Menu
	try {
		_LLM_Menu := Map("backend", "api", "model", "stale-ollama-tag", "api_entry_id", "e1",
			"api_entries", [Map("Id", "e1", "Name", "Mine", "Provider", "cerebras",
				"BaseUrl", "https://b.invalid/v1", "Token", "sekret", "Model", "qwen-3.8-27b")])
		Label := LLM_API_PROVIDERS["cerebras"]["Label"]
		AssertEqual(Label . "/qwen-3.8-27b", _LLM_Menu_ModelCaptionText(),
			"the API button names the provider's display name, then the model")
		AssertEqual(Shared["api"]["emoji"] . " " . Label . "/qwen-3.8-27b",
			LLM_ModelSelectorCaption("api", _LLM_Menu_ModelCaptionText()))
		_LLM_Menu["api_entries"][1]["Model"] := ""
		AssertEqual(Label . "/" . LLM_API_PROVIDERS["cerebras"]["DefaultModel"], _LLM_Menu_ModelCaptionText(),
			"an entry without a model is named after the model its requests use")
		_LLM_Menu["backend"] := "ollama"
		AssertEqual("stale-ollama-tag", _LLM_Menu_ModelCaptionText(), "a local backend shows its model")
	} finally _LLM_Menu := SavedMenu
	Refused := false
	try LLM_ModelSelectorCaption("kanata", "x")
	catch ValueError
		Refused := true
	AssertTrue(Refused, "an unknown backend is refused")
	Refused := false
	try LLM_ModelSelectorCaption("ollama", "")
	catch ValueError
		Refused := true
	AssertTrue(Refused, "an empty model text is refused")
}
Test("model-button-emoji-first: each backend form starts with the shared emoji",
	_LBMD_SelectorCaptionForms)

; The identifiers the page lets the user add, against the corpus the page,
; macOS and Linux validate too.
_LBMD_ModelIdentifierCorpus() {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\llm\model_identifiers.json", "UTF-8"))
	for Backend in ["ollama", "mlx"] {
		for Id in Corpus[Backend]["valid"]
			AssertTrue(LLM_ValidModelIdentifier(Backend, Id), Backend . " accepts '" . Id . "'")
		for Id in Corpus[Backend]["invalid"]
			AssertFalse(LLM_ValidModelIdentifier(Backend, Id), Backend . " refuses '" . Id . "'")
	}
	AssertFalse(LLM_ValidModelIdentifier("api", "gpt-4o"), "only local backends add models")
}
Test("model-selector-page: added model identifiers follow the shared corpus",
	_LBMD_ModelIdentifierCorpus)


; model-selector-api-listing: the API rows follow the shared listing corpus the
; macOS and Linux suites replay through _shared/ai/engine/api/model_listing.lua.
_LBMD_ApiListingCorpus() {
	global _SharedDir, LLM_API_LISTING_MAX_MODELS, LLM_API_LISTING_MAX_ID_LENGTH, LLM_API_LISTING_MAX_ENTRIES
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\llm\api_model_listing_vectors.json", "UTF-8"))
	AssertEqual(Corpus["max_models"], LLM_API_LISTING_MAX_MODELS, "the listing bound is the shared one")
	AssertEqual(Corpus["max_id_length"], LLM_API_LISTING_MAX_ID_LENGTH, "the id bound is the shared one")
	AssertEqual(Corpus["max_entries"], LLM_API_LISTING_MAX_ENTRIES, "the page bound is the shared one")
	for Vector in Corpus["ids"] {
		Result := LLM_ApiListingIds(Vector["format"], Vector["body"])
		if (Vector["expect"] == JSON_NULL) {
			AssertEqual(Vector["reason"], Result.Get("reason", ""), Vector["name"])
			continue
		}
		Joined := "", Expected := ""
		for Id in Result["ids"]
			Joined .= (Joined == "" ? "" : ",") . Id
		for Id in Vector["expect"]
			Expected .= (Expected == "" ? "" : ",") . Id
		AssertEqual(Expected, Joined, Vector["name"])
	}
	for Vector in Corpus["names"] {
		Parts := LLM_ApiListingNameParts(Vector["name"], Vector["model"])
		AssertEqual(Vector["base"], Parts[1], Vector["name"])
		AssertEqual(Vector["suffix"], Parts[2], Vector["name"])
	}
	for Vector in Corpus["plans"] {
		Listing := Vector["listing"] == JSON_NULL ? 0 : Vector["listing"]
		Plan := LLM_ApiListingPlan(Vector["view"], Listing)
		Expect := Vector["expect"]
		AssertEqual(Expect["models"].Length, Plan["models"].Length, Vector["name"] . ": row count")
		for Index, Row in Expect["models"] {
			AssertEqual(Row["model"], Plan["models"][Index]["model"], Vector["name"] . ": row " . Index)
			AssertEqual(Row["listed"] ? 1 : 0, Plan["models"][Index]["listed"] ? 1 : 0, Vector["name"] . ": listed " . Index)
		}
		AssertEqual(Expect["typed"] == JSON_NULL ? "" : Expect["typed"]["hint_key"], Plan["typed_hint"],
			Vector["name"] . ": typed hint")
	}
	Overlong := ""
	loop LLM_API_LISTING_MAX_ID_LENGTH + 1
		Overlong .= "x"
	Data := [Map("id", Overlong)]
	loop LLM_API_LISTING_MAX_MODELS + 5
		Data.Push(Map("id", Format("m{:03}", A_Index)))
	Ids := LLM_ApiListingIds("openai", Map("data", Data))["ids"]
	AssertEqual(LLM_API_LISTING_MAX_MODELS, Ids.Length, "a listing keeps at most the shared bound")
	AssertEqual("m001", Ids[1], "an overlong id is dropped")
}
Test("model-selector-api-listing: listing ids, names and plans follow the shared corpus",
	_LBMD_ApiListingCorpus)

; The page rows of one entry: its provider's listed models, or the known ones
; and a typed-id row whose hint names why the list is missing.
_LBMD_ApiListingRows() {
	global _LLM_Menu, LLM_API_PROVIDERS
	SavedMenu := _LLM_Menu
	try {
		_LLM_Menu := Map("backend", "api", "model", "", "api_entry_id", "e1",
			"api_entries", [Map("Id", "e1", "Name", "", "Provider", "openai",
				"BaseUrl", "https://api.openai.com/v1", "Token", "sekret", "Model", "gpt-4o")])
		; The rows read the entry's automatic name: "<provider>/<model>".
		Label := LLM_ApiListingNameParts(_LLM_Menu_ApiEntryNameList(_LLM_Menu["api_entries"])[1], "gpt-4o")[1]
		AssertTrue(Label != "", "the entry's automatic name holds its provider")
		Rows := Map(), Models := []
		_LLM_Menu_ApiEntryPageRows(Rows, Models, Map("e1", Map("state", "listed", "ids", ["gpt-4.1", "o3"])))
		for Name in [Label . "/gpt-4o", Label . "/gpt-4.1", Label . "/o3"]
			AssertTrue(Rows.Has("api`n" . Name), "listed row " . Name)
		AssertFalse(Rows.Has("api`n" . Label), "a listed provider has no typed-id row")
		AssertTrue(Rows["api`n" . Label . "/o3"].Has("select"), "a listed model is selectable")
		for Json in Models
			AssertEqual(0, InStr(Json, "sekret"), "the key never reaches the page payload")
		Rows := Map(), Models := []
		_LLM_Menu_ApiEntryPageRows(Rows, Models, Map("e1", Map("state", "failed", "reason", "refused")))
		AssertTrue(Rows.Has("api`n" . Label . "/gpt-4o"), "the configured model stays")
		AssertTrue(Rows.Has("api`n" . Label . "/" . LLM_API_PROVIDERS["openai"]["DefaultModel"]),
			"the provider's known default model is offered")
		AssertTrue(Rows.Has("api`n" . Label), "the typed-id row")
		Typed := Rows["api`n" . Label]
		AssertFalse(Typed.Has("select"), "the typed-id row activates nothing")
		AssertTrue(Typed["row_actions"].Has("other_model"), "the typed-id row asks for an id")
		AssertContains(Typed["json"], "model_browser.hint_api_listing_refused", "the refusal is the hint")
		AssertContains(Typed["json"], "available:false", "the typed-id row is grayed")
		Rows := Map(), Models := []
		_LLM_Menu_ApiEntryPageRows(Rows, Models)
		AssertContains(Rows["api`n" . Label]["json"], "model_browser.hint_api_listing_unavailable",
			"a provider never asked reads unavailable")
		Asked := Map()
		AssertEqual(false, _LLM_Menu_PromptApiPageModel("e1", "gpt-4o",
			(Prompt, Title, Options, Default) => (Asked["default"] := Default, { Result: "Cancel", Value: "" })),
			"a canceled prompt changes nothing")
		AssertEqual("gpt-4o", Asked.Get("default", ""), "the prompt starts from the configured model")
		AssertEqual(false, _LLM_Menu_SetApiEntryModel("e1", "has space"), "a typed id with a space is refused")
		Candidate := Map("api_entries", [Map("Id", "e1", "Name", "", "Provider", "openai",
			"BaseUrl", "https://api.openai.com/v1", "Token", "sekret", "Model", "gpt-4o")], "api_entry_id", "")
		AssertTrue(_LLM_Menu_SetApiEntryModelCandidate(Candidate, "e1", "o3"), "the candidate takes the model")
		AssertEqual("o3", Candidate["api_entries"][1]["Model"])
		AssertEqual("e1", Candidate["api_entry_id"], "and the entry becomes the active one")
		AssertEqual("gpt-4o", _LLM_Menu["api_entries"][1]["Model"], "the live entry waits for the commit")
		; A second entry whose own model is the first entry's known default
		; keeps that row: an entry's own model wins over a known one.
		Default := LLM_API_PROVIDERS["openai"]["DefaultModel"]
		_LLM_Menu["api_entries"].Push(Map("Id", "e2", "Name", "", "Provider", "openai",
			"BaseUrl", "https://api.openai.com/v1", "Token", "other", "Model", Default))
		Rows := Map(), Models := []
		_LLM_Menu_ApiEntryPageRows(Rows, Models)
		Names := _LLM_Menu_ApiEntryNameList(_LLM_Menu["api_entries"])
		AssertTrue(Rows.Has("api`n" . Names[2]), "the second entry's own row")
		AssertFalse(InStr(Rows["api`n" . Names[2]]["json"], "typed:true"), "its own row is no typed row")
	} finally _LLM_Menu := SavedMenu
}
Test("model-selector-api-listing: one row per listed model, known models and a typed row otherwise",
	_LBMD_ApiListingRows)

; The listing answer maps to the shared states: no answer is unreachable, an
; HTTP refusal is refused, a body without its list is unreadable.
_LBMD_ApiListingAnswers() {
	Got := []
	Collect := (State) => Got.Push(State)
	_LLMRemote_ListingDone("openai", "openai", Collect, false)
	_LLMRemote_ListingDone("openai", "openai", Collect, Map("status", 401, "body", '{"error":{}}'))
	_LLMRemote_ListingDone("openai", "openai", Collect, Map("status", 200, "body", '{"error":{}}'))
	_LLMRemote_ListingDone("gemini", "gemini", Collect, Map("status", 200,
		"body", '{"models":[{"name":"models/gemini-2.0-flash"}]}'))
	AssertEqual(4, Got.Length)
	AssertEqual("unavailable", Got[1]["reason"])
	AssertEqual("refused", Got[2]["reason"])
	AssertEqual("unreadable", Got[3]["reason"])
	AssertEqual("listed", Got[4]["state"])
	AssertEqual("gemini-2.0-flash", Got[4]["ids"][1])
	Refused := []
	LLM_RemoteListModels_Async(Map("Id", "d1", "Provider", "typesafe", "BaseUrl", "", "Token", "k", "Model", "jev"),
		(State) => Refused.Push(State))
	AssertEqual(1, Refused.Length, "a decisions provider is answered at once")
	AssertEqual("unsupported", Refused[1]["reason"])
}
Test("model-selector-api-listing: listing answers map to the shared states", _LBMD_ApiListingAnswers)

; The page asks each entry once per session, bounded and one at a time, and
; draws its rows from those states. Scanned comment-stripped.
_LBMD_ApiListingPageWiring() {
	Ready := _StripFullLineComments(_DriverFuncBody("_LLM_MBW_OnPageReady"))
	Start := _StripFullLineComments(_DriverFuncBody("_LLM_MBW_StartListings"))
	Done := _StripFullLineComments(_DriverFuncBody("_LLM_MBW_ListingDone"))
	Build := _StripFullLineComments(_DriverFuncBody("_LLM_MBW_BuildPayload"))
	for Body in [Ready, Start, Done, Build]
		Assert(Body != "", "the page's listing owners must remain source-visible")
	AssertContains(Ready, "_LLM_MBW_StartListings(ExpectedEpoch)", "the page asks once it is ready")
	AssertContains(Start, "LLM_API_LISTING_MAX_ENTRIES", "the number of entries asked is bounded")
	AssertContains(Start, "LocalServerAuthEntryTokenAllowed(", "an entry without its key is never asked")
	AssertContains(Start, "_LLM_MBW_ListingEpoch == ExpectedEpoch", "one round per page session")
	AssertContains(Done, "ExpectedEpoch != _LLM_MBW_SessionEpoch", "a closed page's answer is dropped")
	AssertContains(Done, "_LLM_MBW_NextListing(ExpectedEpoch)", "the next entry is asked after an answer")
	AssertContains(Build, "_LLM_Menu_ApiEntryPageRows(Rows, Models, _LLM_MBW_Listings)", "the rows read the states")
}
Test("model-selector-api-listing: the page lists each entry once, bounded, one at a time",
	_LBMD_ApiListingPageWiring)

; model-selector-progress: a managed pull's percentage is read from its own
; output, as the macOS download window reads the same Ollama output.
_LBMD_PullPercentParse() {
	AssertEqual("", LLM_OllamaPullPercent(""), "no output, no percentage")
	AssertEqual("", LLM_OllamaPullPercent("pulling manifest"), "a frame without one")
	AssertEqual(45, LLM_OllamaPullPercent("pulling 6a0746a1ec1a:  45% ▕████    ▏ 2.1 GB/4.7 GB"))
	AssertEqual(46, LLM_OllamaPullPercent("`r 45% ▕██▏`r 46% ▕██▏ 2.2 GB/4.7 GB"), "the last frame wins")
	AssertEqual(7, LLM_OllamaPullPercent("pulling 7% 1.5 GB/s"), "a speed is no percentage")
	AssertEqual("", LLM_OllamaPullPercent("version 1.5% off"), "a decimal is no whole percentage")
}
Test("model-selector-progress: the pull percentage is the last whole one its output printed",
	_LBMD_PullPercentParse)

; The menu pull tells the page each new percentage, then its end; the page
; draws it on the row of that tag and keeps it in the next payload.
class _LBMD_PullProbe extends OllamaManagedBootstrap {
	__New() {
	}
}

_LBMD_PullPercentWiring() {
	global LLM_PULL_PERCENT_LISTENER
	Saved := LLM_PULL_PERCENT_LISTENER
	Told := []
	try {
		LLM_PULL_PERCENT_LISTENER := (Tag, Percent) => Told.Push(Tag . ":" . Percent)
		; windows-pull-monotonic: the template layer after the weights starts from 0 %.
		Frames := ["pulling manifest", "pulling 6a07:  12% ▕█  ▏", "pulling 6a07:  12% ▕█  ▏", "pulling 6a07:  40% ▕███▏",
			"pulling 6a07: 100% ▕███▏", "pulling 966d:   0% ▕   ▏"]
		Task := { outputTail: (Self, MaxBytes) => Frames.RemoveAt(1) }
		Probe := _LBMD_PullProbe()
		Operation := Map("tag", "qwen3:4b"), PullOwner := Map("task", Task)
		Probe.MenuPull := Operation, Probe.PullTask := PullOwner
		Last := -1
		loop 6 {
			AssertTrue(Probe._PollMenuPullPercent(Operation, PullOwner, Last), "the running pull keeps polling")
			Last := Told.Length > 0 ? Integer(StrSplit(Told[Told.Length], ":")[3]) : -1
		}
		AssertEqual("qwen3:4b:12,qwen3:4b:40,qwen3:4b:100", _LBMD_Join(Told),
			"each higher whole percentage is told once, a later layer's 0 % never")
		Probe.MenuPull := 0
		AssertFalse(Probe._PollMenuPullPercent(Operation, PullOwner, 40), "a settled pull stops polling")
		AssertEqual("qwen3:4b:", Told[Told.Length], "and tells its end")
	} finally LLM_PULL_PERCENT_LISTENER := Saved
	Page := _StripFullLineComments(_DriverFuncBody("LLM_ModelBrowser_PullPercent"))
	Ready := _StripFullLineComments(_DriverFuncBody("_LLM_MBW_OnPageReady"))
	Row := _StripFullLineComments(_DriverFuncBody("_LLM_MBW_LocalRow"))
	Tail := _StripFullLineComments(_DriverFuncBody("_SR_TreeHandleOutputTail"))
	AssertContains(Page, "injectProgress(", "the page draws the percentage")
	AssertContains(Ready, "LLM_PULL_PERCENT_LISTENER := LLM_ModelBrowser_PullPercent", "the open page observes pulls")
	AssertContains(Row, ",progress:", "a new payload keeps the percentage")
	AssertContains(Tail, 'FileOpen(State["TmpFile"], "r"', "the capture is read, never written")
}
Test("model-selector-progress: a menu pull's percentage reaches the page row of its tag",
	_LBMD_PullPercentWiring)

; Field report 2026-12-16: a pull from the missing-model offer or a repair ran
; with nothing on screen when the model page was closed, since only that page
; heard the percentage. The progress window now shows it, and its end.
class _LBMD_MenuWindowProbe extends OllamaManagedBootstrap {
	__New() {
		this.Seen := []
		this.Port := 0, this.UiShown := false, this.Ready := true
		this.PullTask := 0, this.MenuPull := 0, this.Plan := Map("pull_deadline_ms", 60000)
	}

	_MenuPullWindow(Action, Operation, Value := "") {
		this.Seen.Push(Action . (Value == "" ? "" : ":" . Value))
		return true
	}

	_Current() => true
	RuntimeIdentityReady() => true
	_Now() => 1
	_Consent(*) => true
	_MenuPullCurrent(Operation) => this.MenuPull == Operation && !Operation["failed"]
	_Ui(*) => 0
	Cancel(*) => 0

	_MenuPullDispatch(Operation) {
		this.Seen.Push("dispatch")
		return true
	}
}

_LBMD_MenuPullWindow() {
	global LLM_PULL_PERCENT_LISTENER
	Saved := LLM_PULL_PERCENT_LISTENER
	try {
		Probe := _LBMD_MenuWindowProbe()
		LLM_PULL_PERCENT_LISTENER := (Tag, Percent) => 0
		Shown := Map("tag", "qwen3:4b")
		AssertFalse(Probe._MenuPullWindowOpen(Shown), "the open page shows the pull itself")
		AssertEqual(0, Probe.Seen.Length)
		LLM_PULL_PERCENT_LISTENER := 0
		Operation := Map("tag", "qwen3:4b")
		AssertTrue(Probe._MenuPullWindowOpen(Operation), "with the page closed the window shows the pull")
		Frames := ["pulling 6a07:  12% x", "pulling 6a07:  40% x", "pulling 966d:   0% x"]
		Task := { outputTail: (Self, MaxBytes) => Frames.RemoveAt(1) }
		PullOwner := Map("task", Task)
		Probe.MenuPull := Operation, Probe.PullTask := PullOwner
		Last := -1
		loop 3 {
			Probe._PollMenuPullPercent(Operation, PullOwner, Last)
			Last := InStr(Probe.Seen[Probe.Seen.Length], "progress:") ? Integer(SubStr(Probe.Seen[Probe.Seen.Length], 10)) : Last
		}
		AssertEqual("open,progress:12,progress:40", _LBMD_Join(Probe.Seen), "the window's bar follows the pull")
		Probe.MenuPull := 0
	} finally LLM_PULL_PERCENT_LISTENER := Saved
	; Driven end to end: the window opens before the pull starts, and its end shows.
	LLM_PULL_PERCENT_LISTENER := 0
	try {
		Started := _LBMD_MenuWindowProbe()
		AssertTrue(Started.PullModel("qwen3:4b"), "the menu pull starts")
		AssertEqual("open,dispatch", _LBMD_Join(Started.Seen), "the window opens before the pull starts")
		Heard := Map("done", false)
		Started.MenuPull["callback"] := (*) => Heard["done"] := true
		Started._MenuPullModels(Started.MenuPull, Map("ok", true, "names", Map("qwen3:4b", true)))
		AssertEqual("open,dispatch,done", _LBMD_Join(Started.Seen), "the window shows the success")
		AssertTrue(Heard["done"], "the caller still hears the success")
		Failing := _LBMD_MenuWindowProbe()
		Failing.PullModel("qwen3:4b")
		Failing._MenuPullFail(Failing.MenuPull)
		AssertEqual("fail:", SubStr(Failing.Seen[Failing.Seen.Length], 1, 5), "the window shows the failure")
	} finally LLM_PULL_PERCENT_LISTENER := Saved
}
Test("menu-pull-window: a pull with the model page closed shows its progress and its end",
	_LBMD_MenuPullWindow)

; The first-use pull runs under the bootstrap window, whose bar stayed empty for
; the whole download: only a menu pull read the percentage, for the page alone.
class _LBMD_BootstrapPullProbe extends OllamaManagedBootstrap {
	__New() {
		global _LLM_Deps_Epoch
		this.Shown := []
		this.Cancelled := false, this.Failed := false, this.UiShown := true
		this.Epoch := _LLM_Deps_Epoch
	}

	_ShowPullPercent(Percent) {
		this.Shown.Push(Percent)
	}
}

_LBMD_BootstrapPullPercent() {
	Frames := ["pulling manifest", "pulling 6a07:  12% ▕█  ▏", "pulling 6a07:  12% ▕█  ▏",
		"pulling 6a07:  40% ▕███▏", "pulling 6a07: 100% ▕███▏", "pulling 966d:   0% ▕   ▏"]
	Task := { outputTail: (Self, MaxBytes) => Frames.RemoveAt(1) }
	Probe := _LBMD_BootstrapPullProbe()
	PullOwner := Map("task", Task)
	Probe.PullTask := PullOwner
	Last := -1
	loop 6 {
		AssertTrue(Probe._PollBootstrapPullPercent(PullOwner, Last), "the running pull keeps polling")
		Last := Probe.Shown.Length > 0 ? Probe.Shown[Probe.Shown.Length] : -1
	}
	AssertEqual("12,40,100", _LBMD_Join(Probe.Shown),
		"the window's bar takes each higher whole percentage once, a later layer's 0 % never")
	Probe.PullTask := 0
	AssertFalse(Probe._PollBootstrapPullPercent(PullOwner, 40), "a settled pull stops polling")
	; Both first-use starts, the first pull and its digest retry, go through the
	; polled start; the menu pull keeps its own poll for the page.
	Source := _DriverSourceNoComments()
	AssertEqual(2, _LBMD_Count(Source, "return this._BootstrapPull()"), "every first-use pull is polled")
	AssertEqual(0, _LBMD_Count(Source, "return this._NativePull()"), "no first-use pull starts unpolled")
	AssertEqual(1, _LBMD_Count(Source, "this._PollBootstrapPullPercent(this.PullTask, -1)"),
		"the polled start arms the poll")
	AssertEqual(1, _LBMD_Count(Source, "this._PollMenuPullPercent(Operation, this.PullTask, -1)"),
		"the menu pull's poll starts below every percentage")
	AssertEqual(1, _LBMD_Count(Source, "OllamaWV_SetProgress(Percent)"), "the percentage fills the bootstrap bar")
}

_LBMD_Count(Haystack, Needle) {
	Count := 0, Pos := 1
	while (Pos := InStr(Haystack, Needle, true, Pos)) {
		Count += 1
		Pos += StrLen(Needle)
	}
	return Count
}
Test("bootstrap-pull-progress: the first-use pull fills the bootstrap window's bar",
	_LBMD_BootstrapPullPercent)

; The runtime archive download showed its step text and no bar: the native
; transfer printed nothing until its receipt. Its helper now prints transfer
; lines, which the install window's bar follows without ever going back.
_LBMD_ArchivePercentParse() {
	Line := (Bytes) => '{"phase":"transfer","bytes":' . Bytes . ',"total":1000}`n'
	AssertEqual("", LLM_OllamaArchivePercent(""), "no output, no percentage")
	AssertEqual("", LLM_OllamaArchivePercent('{"ticket":"ab","creation_wal_identity":"x"}`n'),
		"the creation receipt holds no percentage")
	AssertEqual(45, LLM_OllamaArchivePercent(Line(10) . Line(456)), "the last transfer line counts")
	AssertEqual(45, LLM_OllamaArchivePercent(Line(456) . '{"phase":"transfer","bytes":9'),
		"a line still being written is not read")
	AssertEqual(99, LLM_OllamaArchivePercent(Line(1000)), "only the verified receipt fills the bar")
}
Test("install-archive-progress: the runtime download's percentage is its last transfer line",
	_LBMD_ArchivePercentParse)

class _LBMD_ArchiveFilesProbe {
	__New(Frames) {
		this.Frames := Frames
		this.Running := true
	}

	OutputTail(Action, TicketId, MaxBytes) {
		AssertEqual("download", Action, "the poll reads the download helper")
		AssertEqual("t1", TicketId, "the poll reads its own ticket")
		return this.Running && this.Frames.Length ? this.Frames.RemoveAt(1) : false
	}
}

_LBMD_ArchivePollPercent() {
	Line := (Bytes) => '{"phase":"transfer","bytes":' . Bytes . ',"total":200}`n'
	; A redirect's body then the archive restarted at zero: the bar never goes back.
	Files := _LBMD_ArchiveFilesProbe(["", Line(0), Line(24), Line(2), Line(24) . Line(90), Line(150)])
	Probe := _LBMD_BootstrapPullProbe()
	Probe.Files := Files
	; Each poll arms the next one: none may take a frame meant for a poll of this case.
	TestTimersHeld(PollEachFrame)
	PollEachFrame() {
		Told := -1
		loop 6 {
			AssertTrue(Probe._PollArchivePercent("t1", Told), "the running download keeps polling")
			Told := Probe.Shown.Length > 0 ? Probe.Shown[Probe.Shown.Length] : -1
		}
		AssertEqual("0,12,45,75", _LBMD_Join(Probe.Shown), "the bar takes each higher percentage once")
		Files.Running := false
		AssertFalse(Probe._PollArchivePercent("t1", Told), "a settled download stops polling")
	}
	; The download's start arms the poll and its verified receipt fills the bar.
	Source := _DriverSourceNoComments()
	AssertEqual(1, _LBMD_Count(Source, 'this._PollArchivePercent(Request["TicketId"], -1)'),
		"the download start arms the poll")
	AssertEqual(1, _LBMD_Count(Source, "this._ShowPullPercent(100)"), "the verified archive fills the bar")
	AssertEqual(1, _LBMD_Count(Source, '"ProgressIntervalMs", TimingsGet("llm", "install_progress_poll_ms")'),
		"the helper measures the archive at the shared interval")
}
Test("install-archive-progress: the runtime download fills the install window's bar",
	_LBMD_ArchivePollPercent)

_LBMD_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (Text == "" ? "" : ",") . Item
	return Text
}

; model-selector-single-json-encoder: a rename of the page's string helper
; turned it into a second JsonStringLiteral definition, which AutoHotkey
; refuses at load ("This function declaration conflicts with an existing
; Func"), so the suite itself cannot start with two. The one the page calls
; must be the shared encoder, which neutralizes the HTML delimiters.
_LBMD_OneJsonStringEncoder() {
	AssertEqual('"\u003ca\u0026\"b\"\u003e"', JsonStringLiteral('<a&"b">', true),
		"the page's encoder escapes quotes and the HTML delimiters")
	AssertEqual('"<a&>"', JsonStringLiteral("<a&>"), "HTML escaping is opt-in")
}
Test("model-selector-single-json-encoder: the driver defines one JSON string encoder",
	_LBMD_OneJsonStringEncoder)
