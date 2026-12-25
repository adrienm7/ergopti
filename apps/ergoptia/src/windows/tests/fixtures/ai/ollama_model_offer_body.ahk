; tests/fixtures/ai/ollama_model_offer_body.ahk

; ==============================================================================
; MODULE: Missing Model Offer Child
; DESCRIPTION:
; Runs the shipped offer of a missing local model over recording stand-ins of
; the dialog, the notifier, the downloader and the managed runtime, so its
; default ports are exercised too. Nothing is asked, shown or downloaded.
; ==============================================================================

#Requires AutoHotkey v2.0

global _LLM_ManagedBootstrap := 0
; What the stand-ins answer.
global _LOMV_Set := 0





; ============================
; ============================
; ======= 1/ Stand-Ins =======
; ============================
; ============================

/** The managed bootstrap's shape: an owned runtime and its own downloader. */
class OllamaManagedBootstrap {
	__New(Owned) {
		this.Runtime := {HasOwner: (*) => Owned}
	}
	PullModel(Model, Done, Current) {
		_LOCH_Note("managed pull " . Model)
		_LOMV_Set.Done := Done, _LOMV_Set.Current := Current
		return _LOMV_Set.Pulled
	}
}

t(Key) => "<" . Key . " {1}>"

Ui_MsgBox(Body, Title, Options) {
	_LOCH_Note("ask " . Body . " " . Title . " " . Options)
	_LOMV_Set.During.Call()
	return _LOMV_Set.Answer
}

NotifierSend(Body, Options) {
	_LOCH_Note("notify " . Body . " " . Options["title"] . " " . Options["level"] . " " . Options.Count)
	_LOMV_Set.During.Call()
	return _LOMV_Set.Notified
}

_LLM_Menu_PullModel(Model, IsTag, Origin, RunFn := "none", ScheduleFn := "none") {
	_LOCH_Note("pull " . Model . " " . IsTag . " " . Origin . " " . _LOCH_Show(RunFn))
	_LOMV_Set.Schedule := ScheduleFn
	if _LOMV_Set.Pulled is Error
		throw _LOMV_Set.Pulled
	return _LOMV_Set.Pulled
}

LLM_AuxGeneration() => _LOMV_Set.Generation

LLM_OllamaOriginMatches(Origin) {
	if _LOMV_Set.Origin is Error
		throw _LOMV_Set.Origin
	return Origin == _LOMV_Set.Origin
}

_LLM_CurlArtifactPortFn(Port, Name, DefaultFn) => Port is Map && Port.Has(Name) ? Port[Name] : DefaultFn

LLM_Menu_RequestBuild(Reason) {
	_LOCH_Note("build " . Reason)
	return "built"
}

TimerArmOneShotMs(Callback, Delay) {
	_LOCH_Note("timer " . Delay)
	_LOMV_Set.Timer := Callback
}

LoggerWarn(Tag, Text, Values*) => _LOCH_Note("warned")

_LOMV_Reset() {
	global _LOMV_Set, _LLM_ManagedBootstrap, _LLM_LocalModelAsking, _LLM_LocalModelNotified, _LLM_LocalModelOfferPort
	Suspend(false)
	_LLM_ManagedBootstrap := 0, _LLM_LocalModelAsking := false
	_LLM_LocalModelNotified := Map(), _LLM_LocalModelOfferPort := 0
	_LOMV_Set := {Answer: "Yes", Notified: true, Pulled: true, Generation: 5, Origin: "http://localhost:1", During: () => 0,
		Done: 0, Current: 0, Schedule: 0, Timer: 0}
	_LOCH_Take()
}

_LOMV_Missing(Model := "q:1", Origin := "http://localhost:1") {
	return Map("reason", "model_missing", "model", Model, "base_url", Origin)
}

_LOMV_Ask() => "ask <llm.local_model.missing_body q:1> <llm.local_model.missing_title {1}> YesNo Default2 Icon?"
_LOMV_Notice() => "notify <llm.local_model.missing_notice q:1> <llm.local_model.missing_title {1}> warning 2"

_LOMV_Fail(*) {
	throw OSError("refused")
}





; ========================
; ========================
; ======= 2/ Cases =======
; ========================
; ========================

_LOMV_Asked() {
	_LOMV_Reset()
	for Failure in [0, Map(), Map("reason", "other", "model", "q:1", "base_url", "http://localhost:1")]
		_LOCH_Equal(false, LLM_LocalModelOffer(Failure), "another failure " . A_Index)
	_LOCH_Equal("", _LOCH_Take(), "is left to its caller")
	_LOCH_Equal(true, LLM_LocalModelOffer(_LOMV_Missing()))
	_LOCH_Equal(_LOMV_Ask() . " | pull q:1 1 http://localhost:1 0", _LOCH_Take(), "the download follows the consent")
	_LOCH_Equal(0, _LLM_LocalModelNotified.Count, "an answered question is no notice")
	for Answer in ["No", "", "yes!", "Cancel"] {
		_LOMV_Set.Answer := Answer
		_LOCH_Equal(true, LLM_LocalModelOffer(_LOMV_Missing()))
		_LOCH_Equal(_LOMV_Ask(), _LOCH_Take(), "answer " . A_Index)
		_LOCH_Equal(false, _LLM_LocalModelAsking)
	}
	; One question at a time, whatever fails again meanwhile.
	_LOMV_Reset()
	Nested := []
	_LOMV_Set.During := () => Nested.Push(_LLM_LocalModelAsking, LLM_LocalModelOffer(_LOMV_Missing()))
	LLM_LocalModelOffer(_LOMV_Missing())
	_LOCH_Equal("1 1 2", Nested[1] . " " . Nested[2] . " " . Nested.Length)
	_LOCH_Equal(_LOMV_Ask() . " | pull q:1 1 http://localhost:1 0", _LOCH_Take())
	_LOCH_Equal(false, _LLM_LocalModelAsking)
}

_LOMV_AskFails() {
	global _LLM_LocalModelOfferPort
	_LOMV_Reset()
	_LLM_LocalModelOfferPort := Map("confirm", _LOMV_Fail)
	_LOCH_Equal(true, LLM_LocalModelOffer(_LOMV_Missing()))
	_LOCH_Equal(_LOMV_Notice(), _LOCH_Take(), "a question that cannot be asked becomes a notice")
	_LOCH_Equal(false, _LLM_LocalModelAsking)
	_LLM_LocalModelOfferPort["notify"] := _LOMV_Fail
	_LOCH_Equal(true, LLM_LocalModelOffer(_LOMV_Missing()), "a refused notice ends there")
	_LOMV_Reset()
	_LLM_LocalModelOfferPort := Map("confirm", (*) => (_LOMV_Set.Generation += 1, _LOMV_Fail()))
	LLM_LocalModelOffer(_LOMV_Missing())
	_LOCH_Equal("", _LOCH_Take(), "a source that changed meanwhile is told nothing")
}

_LOMV_Installed() {
	global _LLM_ManagedBootstrap, _LLM_LocalModelOfferPort
	_LOMV_Reset()
	_LLM_ManagedBootstrap := OllamaManagedBootstrap(true)
	LLM_LocalModelOffer(_LOMV_Missing())
	_LOCH_Equal(_LOMV_Ask() . " | managed pull q:1", _LOCH_Take(), "Ergopti's own runtime downloads for itself")
	_LOCH_Equal(true, _LOMV_Set.Current.Call())
	_LOCH_Equal("built", _LOMV_Set.Done.Call(0))
	_LOCH_Equal("build managed_post_pull", _LOCH_Take(), "and the menu is rebuilt once")
	_LOMV_Set.Generation += 1
	_LOCH_Equal(false, _LOMV_Set.Current.Call())
	_LOCH_Equal(false, _LOMV_Set.Done.Call(0))
	_LOCH_Equal("", _LOCH_Take(), "never for another source")
	for Flow in [OllamaManagedBootstrap(false), {Runtime: {HasOwner: (*) => true}}] {
		_LOMV_Reset()
		_LLM_ManagedBootstrap := Flow
		LLM_LocalModelOffer(_LOMV_Missing())
		_LOCH_Equal(_LOMV_Ask() . " | pull q:1 1 http://localhost:1 0", _LOCH_Take(), "no owned runtime " . A_Index)
	}
	; The menu's own delayed rebuild is fenced by the same source.
	_LOCH_Equal(true, _LOMV_Set.Schedule.Call(() => (_LOCH_Note("rebuilt"), "done"), -40))
	_LOCH_Equal("timer -40", _LOCH_Take())
	_LOCH_Equal("done", _LOMV_Set.Timer.Call())
	_LOCH_Equal("rebuilt", _LOCH_Take())
	_LOMV_Set.Generation += 1
	_LOCH_Equal(false, _LOMV_Set.Timer.Call())
	_LOCH_Equal(false, _LOMV_Set.Schedule.Call(() => _LOCH_Note("rebuilt"), -40))
	_LOCH_Equal("", _LOCH_Take())
	; An injected installer receives the captured origin and model.
	_LOMV_Reset()
	_LLM_ManagedBootstrap := OllamaManagedBootstrap(true)
	_LLM_LocalModelOfferPort := Map("install", (Origin, Model) => (_LOCH_Note("install " . Origin . " " . Model), true))
	LLM_LocalModelOffer(_LOMV_Missing())
	_LOCH_Equal(_LOMV_Ask() . " | install http://localhost:1 q:1", _LOCH_Take())
	_LOCH_Equal(true, _LLM_LocalModelInstall("http://localhost:1", "q:1"))
	_LOCH_Equal("pull q:1 1 http://localhost:1 none", _LOCH_Take())
}

_LOMV_InstallRefused() {
	global _LLM_LocalModelOfferPort
	for Answer in [false, "1", 1.0, 2, "", OSError("no terminal")] {
		_LOMV_Reset()
		_LOMV_Set.Pulled := Answer
		_LOCH_Equal(true, LLM_LocalModelOffer(_LOMV_Missing()), "the failure stays handled")
		_LOCH_Equal(_LOMV_Ask() . " | pull q:1 1 http://localhost:1 0 | warned", _LOCH_Take(), "download receipt " . A_Index)
	}
	_LOMV_Reset()
	_LLM_LocalModelOfferPort := Map("install", (*) => (_LOMV_Set.Generation += 1, false))
	LLM_LocalModelOffer(_LOMV_Missing())
	_LOCH_Equal(_LOMV_Ask(), _LOCH_Take(), "a source that changed meanwhile warns of nothing")
}

_LOMV_Automatic() {
	global _LLM_LocalModelAsking
	_LOMV_Reset()
	_LLM_LocalModelAsking := true
	_LOCH_Equal(true, LLM_LocalModelOffer(_LOMV_Missing(), true))
	_LOCH_Equal(_LOMV_Notice(), _LOCH_Take(), "typing only notifies, even beside a question")
	_LOCH_Equal("http://localhost:1`nq:1", _LOMV_OnlyKey())
	_LOCH_Equal(true, LLM_LocalModelOffer(_LOMV_Missing(), true))
	_LOCH_Equal("", _LOCH_Take(), "once for a model")
	LLM_LocalModelOffer(_LOMV_Missing("Z"), true)
	_LOCH_Equal("notify <llm.local_model.missing_notice Z> <llm.local_model.missing_title {1}> warning 2", _LOCH_Take())
	LLM_LocalModelOffer(_LOMV_Missing("z:LATEST"), true)
	_LOCH_Equal("", _LOCH_Take(), "a model's other spelling is the same model")
	for Answer in [false, "1", 1.0, 2, ""] {
		_LOMV_Reset()
		_LOMV_Set.Notified := Answer
		LLM_LocalModelOffer(_LOMV_Missing(), true)
		_LOCH_Equal(0, _LLM_LocalModelNotified.Count, "an unconfirmed notice may be shown again " . A_Index)
	}
	_LOMV_Reset()
	_LOMV_Set.During := () => _LOMV_Set.Generation += 1
	LLM_LocalModelOffer(_LOMV_Missing(), true)
	_LOCH_Equal(0, _LLM_LocalModelNotified.Count, "nor one whose source changed")
	_LOMV_Reset()
	_LOMV_Set.During := _LOMV_Fail
	_LOCH_Equal(true, LLM_LocalModelOffer(_LOMV_Missing(), true), "a refused notice never reaches typing")
	_LOCH_Equal(0, _LLM_LocalModelNotified.Count)
}

_LOMV_OnlyKey() {
	for Key in _LLM_LocalModelNotified
		return _LLM_LocalModelNotified.Count == 1 ? Key : "several"
	return "none"
}

_LOMV_Source() {
	global _LLM_ManagedBootstrap, _LLM_LocalModelOfferPort, _LLM_LocalModelNotified
	Port := () => Map("confirm", _LOMV_Fail, "notify", _LOMV_Fail, "install", _LOMV_Fail)
	Other := (*) => 0
	Changes := [["nothing", () => 0, true], ["pause", () => Suspend(true), false],
		["generation", () => _LOMV_Set.Generation += 1, false], ["origin", () => _LOMV_Set.Origin := "http://localhost:2", false],
		["an origin that throws", () => _LOMV_Set.Origin := OSError("gone"), false], ["flow", _LOMV_NewFlow, false],
		["port", () => _LOMV_NewPort(_LLM_LocalModelOfferPort.Clone()), false], ["notices", _LOMV_NewNotices, false],
		["confirm", () => _LLM_LocalModelOfferPort["confirm"] := Other, false],
		["notify", () => _LLM_LocalModelOfferPort["notify"] := Other, false],
		["install", () => _LLM_LocalModelOfferPort["install"] := Other, false]]
	for Row in Changes {
		_LOMV_Reset()
		_LLM_LocalModelOfferPort := Port()
		Receipt := _LLM_LocalModelOfferCapture(_LOMV_Missing(), 0)
		_LOCH_Equal(true, Receipt is Map)
		Row[2].Call()
		_LOCH_Equal(Row[3], _LLM_LocalModelOfferCurrent(Receipt) ? true : false, Row[1])
		_LOCH_Equal(Row[3] ? "ran" : false, _LLM_LocalModelOfferPublished(Receipt, () => "ran"), Row[1])
		if !Row[3]
			_LOCH_Equal(false, _LLM_LocalModelOfferInstall(Receipt), Row[1])
	}
	_LOMV_Reset()
	_LOCH_Equal(false, _LLM_LocalModelOfferCurrent(0))
	_LOCH_Equal(false, _LLM_LocalModelOfferCurrent({}))
	; The requesting flow's own fence, when it has one.
	for Row in [[true, true], [false, false], ["1", false], [1.0, false], [2, false]] {
		Answer := Row[1]
		LLM_LocalModelOffer(_LOMV_Missing(), false, () => Answer)
		_LOCH_Equal(Row[2] ? _LOMV_Ask() . " | pull q:1 1 http://localhost:1 0" : "", _LOCH_Take(), "current " . A_Index)
	}
	_LOCH_Equal(true, LLM_LocalModelOffer(_LOMV_Missing(), false, _LOMV_Fail), "a fence that throws asks nothing")
	_LOCH_Equal("", _LOCH_Take())
	_LOCH_Equal(0, _LLM_LocalModelOfferCapture(_LOMV_Missing(), _LOMV_Fail))
	; The source changes while the question is open: the consent is worth nothing.
	_LOMV_Set.During := () => _LOMV_Set.Generation += 1
	LLM_LocalModelOffer(_LOMV_Missing())
	_LOCH_Equal(_LOMV_Ask(), _LOCH_Take())
}

_LOMV_NewFlow() {
	global _LLM_ManagedBootstrap
	_LLM_ManagedBootstrap := OllamaManagedBootstrap(true)
}

_LOMV_NewPort(Port) {
	global _LLM_LocalModelOfferPort
	_LLM_LocalModelOfferPort := Port
}

_LOMV_NewNotices() {
	global _LLM_LocalModelNotified
	_LLM_LocalModelNotified := Map()
}

for _LOMV_Row in [["asked", _LOMV_Asked], ["ask-fails", _LOMV_AskFails], ["installed", _LOMV_Installed],
	["install-refused", _LOMV_InstallRefused], ["automatic", _LOMV_Automatic], ["source", _LOMV_Source]]
	_LOCH_Case(_LOMV_Row*)
_LOCH_RunAll()
