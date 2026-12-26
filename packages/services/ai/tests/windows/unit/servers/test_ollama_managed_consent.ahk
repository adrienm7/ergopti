; tests/unit/ai/servers/test_ollama_managed_consent.ahk

; ==============================================================================
; MODULE: Managed Ollama Consent Tests
; DESCRIPTION:
; Answers the managed Ollama flow's own questions through the suite's dialog
; stub: the words of the install, start and model questions, and the answers
; that count as a consent.
; ==============================================================================

#Requires AutoHotkey v2.0

_NBQ_Questions(Rig, Native) {
	Asked := []
	Reply := "Yes"
	try {
		TestMsgBoxResponder((Text, Title, Options) => (Asked.Push([Text, Title]), Reply))
		AssertEqual(true, Rig.Flow._Consent("install"))
		AssertEqual(true, Rig.Flow._Consent("start"))
		AssertEqual(true, Rig.Flow._Consent("model", "qwen3:0.6b"))
		for Row in [[t("ollama.native_offer_title"), StrReplace(t("ollama.native_offer_body"), "%s", "0.24.0")],
				[t("ollama.runtime_start"), StrReplace(t("llm.unreachable.start"), "{1}", "Ollama") . "?"],
				[t("llm.local_model.missing_title"), StrReplace(t("llm.local_model.missing_body"), "{1}", "qwen3:0.6b")]] {
			AssertEqual(WindowTitle(Row[1]), Asked[A_Index][2], "title of question " . A_Index)
			AssertEqual(Row[2], Asked[A_Index][1], "words of question " . A_Index)
		}
		AssertContains(Asked[1][1], "0.24.0", "the install names the version")
		AssertContains(Asked[3][1], "qwen3:0.6b", "the download names the model")
		for Answer in ["No", "", "Timeout"] {
			Reply := Answer
			for Kind in ["install", "start", "model"]
				AssertEqual(false, Rig.Flow._Consent(Kind, "qwen3:0.6b"), Kind . " answered " . Answer)
		}
		; The menu changes while the question is open.
		TestMsgBoxResponder((Text, Title, Options) => (_LLM_Menu["model"] := "other", "Yes"))
		AssertEqual(false, Rig.Flow._Consent("install"), "an answer to a withdrawn question")
		Count := TestMsgBoxCount()
		AssertEqual(false, Rig.Flow._Consent("install"))
		AssertEqual(Count, TestMsgBoxCount(), "a withdrawn flow asks nothing")
	} finally TestMsgBoxResponder("")
}
Test("managed consent: each question names its subject and only Yes accepts it", _NBW_With.Bind(_NBQ_Questions))

_NBQ_SilentAsksNothing(Rig, Native) {
	Count := TestMsgBoxCount()
	AssertEqual(true, Rig.Flow._Consent("start"), "a silent restart starts what is installed")
	AssertEqual(false, Rig.Flow._Consent("install"))
	AssertEqual(false, Rig.Flow._Consent("model", "qwen3:0.6b"))
	AssertEqual(Count, TestMsgBoxCount())
}
Test("managed consent: a silent restart opens no question", _NBW_With.Bind(_NBQ_SilentAsksNothing, "", true))
