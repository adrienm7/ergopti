; tests/unit/ai/servers/test_ollama_managed_handoff.ahk

; ==============================================================================
; MODULE: Managed Ollama Enable Handoff Tests
; DESCRIPTION:
; Proves which settings and menu a ready managed Ollama runtime follows while the
; AI is being turned on, and which change withdraws it.
; ==============================================================================

#Requires AutoHotkey v2.0





; =================================
; =================================
; ======= 1/ Enable handoff =======
; =================================
; =================================

_NBC_Source(Text) {
	Bytes := Buffer(StrLen(Text), 0)
	Loop StrLen(Text)
		NumPut("UChar", Ord(SubStr(Text, A_Index, 1)), Bytes, A_Index - 1)
	return Map("path", "C:\config.toml", "bytes", Bytes)
}

/** A ready flow bound to a settings image and a menu the case can edit. */
_NBC_WithSource(Body) {
	Rig := _NBF_Rig()
	try {
		Rig.Launch()
		Rig.Text := "off", Rig.Generation := 5
		Rig.Menu := Map("backend", "ollama", "model", "m", "enabled", false, "api_entry_id", "")
		Rig.Port["read_source"] := (*) => _NBC_Source(Rig.Text)
		Rig.Port["menu_intent"] := (*) => Rig.Menu, Rig.Port["aux_generation"] := (*) => Rig.Generation
		Rig.Flow.Source := _NBC_Source("off"), Rig.Flow.MenuIntent := Rig.Menu.Clone(), Rig.Flow.AuxGeneration := 5
		Rig.Answer(), Rig.Version()
		SetTimer(Rig.Flow.Timer, 0)
		AssertTrue(Rig.Flow.Ready)
		Body.Call(Rig)
	} finally Rig.Close()
}

_NBC_HandoffPrepared(Rig) {
	Flow := Rig.Flow
	Foreign := _NBC_Source("on"), Foreign["path"] := "C:\other.toml"
	for Expected in [0, Map("path", "C:\config.toml"), Map("path", "C:\config.toml", "bytes", "on"), Foreign]
		AssertEqual(0, Flow.PrepareEnableHandoff(_NBC_Source("off"), Expected), "expected image " . A_Index)
	AssertEqual(0, Flow.PrepareEnableHandoff(_NBC_Source("old"), _NBC_Source("on")), "a source the flow never read")
	for Value in [true, "0", ""] {
		Flow.MenuIntent["enabled"] := Value, Rig.Menu["enabled"] := Value
		AssertEqual(0, Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on")), "an AI not exactly off " . A_Index)
	}
	Flow.MenuIntent["enabled"] := false, Rig.Menu["enabled"] := false
	Token := Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on"))
	AssertTrue(Token is Map)
	AssertEqual(5, Token["generation"])
	AssertEqual(true, Token["menu"]["enabled"])
	AssertEqual("m", Token["menu"]["model"])
	AssertEqual(false, Flow.MenuIntent["enabled"], "the flow's own intent is not edited")
	AssertEqual(0, Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on")), "one handoff at a time")
	Flow.AbortEnableHandoff(Map())
	AssertTrue(Flow.EnableHandoff == Token, "a foreign token aborts nothing")
	Flow.AbortEnableHandoff(Token)
	AssertEqual(0, Flow.EnableHandoff)
	AssertEqual(false, Flow.FinishEnableHandoff(Token), "an aborted handoff cannot finish")
	Flow.Ready := false
	AssertEqual(0, Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on")), "a runtime that is not ready")
}
Test("managed custody: an enable is handed off from its exact settings alone", _NBC_WithSource.Bind(_NBC_HandoffPrepared))

_NBC_HandoffFinished(Rig) {
	Flow := Rig.Flow
	Token := Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on"))
	AssertEqual(false, Flow.FinishEnableHandoff(0))
	AssertEqual(false, Flow.FinishEnableHandoff(Token.Clone()), "a copy of the token")
	AssertEqual(false, Flow.FinishEnableHandoff(Token), "the settings are not written yet")
	; The file is written before the menu changes: both moments stay current.
	Rig.Text := "on"
	AssertEqual(true, Flow._Current())
	AssertEqual(false, Flow.FinishEnableHandoff(Token), "the menu is not on yet")
	Rig.Menu["enabled"] := true
	AssertEqual(true, Flow._Current())
	AssertEqual(true, Flow.FinishEnableHandoff(Token))
	AssertEqual(0, Flow.EnableHandoff)
	AssertEqual(true, Flow.MenuIntent["enabled"])
	AssertEqual(true, Flow._Current(), "the written settings are now the flow's own")
	Rig.Text := "off"
	AssertEqual(false, Flow._Current(), "the former ones are not")
	Rig.Text := "on", Rig.Generation := 6
	AssertEqual(false, Flow._Current(), "a new auxiliary generation withdraws the flow")
}
Test("managed custody: a finished enable replaces the settings the flow follows", _NBC_WithSource.Bind(_NBC_HandoffFinished))

_NBC_Intent(Rig) {
	Flow := Rig.Flow
	for Row in [["model", "other"], ["backend", "api"], ["enabled", "0"], ["enabled", true], ["api_entry_id", 0]] {
		Rig.Menu := Flow.MenuIntent.Clone()
		AssertEqual(true, Flow._Current())
		Rig.Menu[Row[1]] := Row[2]
		AssertEqual(false, Flow._Current(), "the menu's " . Row[1] . " " . A_Index)
	}
	Rig.Menu := Flow.MenuIntent.Clone()
	Rig.Menu["unrelated"] := 1
	AssertEqual(true, Flow._Current(), "another menu value is not its concern")
	; Once ready, the running daemon follows the intent and not the file.
	AssertEqual(true, Flow._ReadyIntentCurrent(Rig.Menu, 5))
	AssertEqual(false, Flow._ReadyIntentCurrent(Rig.Menu, 6))
	On := Flow.MenuIntent.Clone()
	On["enabled"] := true
	AssertEqual(false, Flow._ReadyIntentCurrent(On, 5))
	Flow.PrepareEnableHandoff(_NBC_Source("off"), _NBC_Source("on"))
	AssertEqual(true, Flow._ReadyIntentCurrent(On, 5), "the prepared enable is the flow's own")
	On["model"] := "other"
	AssertEqual(false, Flow._ReadyIntentCurrent(On, 5))
	AssertEqual(false, Flow._ConfigCurrent(_NBC_Source("other"), Rig.Menu, 5), "a handoff admits its own image alone")
	AssertEqual(false, Flow._ConfigCurrent(_NBC_Source("on"), On, 5))
}
; The captured intent reads a value the menu does not hold as empty: so must
; every later comparison, or the install ends on the menu it started from.
_NBC_IntentIncomplete(Rig) {
	Rig.Menu.Delete("api_entry_id")
	AssertEqual(true, Rig.Flow._Current(), "a value the menu never held is the empty one captured")
	Rig.Menu["api_entry_id"] := "entry"
	AssertEqual(false, Rig.Flow._Current())
	Rig.Menu.Delete("api_entry_id"), Rig.Menu.Delete("enabled")
	AssertEqual(false, Rig.Flow._Current(), "an absent switch is not a switch that is off")
}
Test("managed custody: a menu without an API entry keeps the flow it started", _NBC_WithSource.Bind(_NBC_IntentIncomplete))
Test("managed custody: a changed AI intent withdraws the flow, type included", _NBC_WithSource.Bind(_NBC_Intent))
