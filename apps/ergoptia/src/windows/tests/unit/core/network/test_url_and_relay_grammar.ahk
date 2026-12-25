; tests/unit/core/network/test_url_and_relay_grammar.ahk

; ==============================================================================
; MODULE: URL and Relay Grammar Boundaries
; DESCRIPTION:
; Both sides of every boundary of the two grammars that decide what may leave the
; driver: the external URLs a page may open, and the relays a download may use.
; Also holds the menu row and the boot sealing to what they answer and log.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\fs\captured_log.ahk





; ================================
; ================================
; ======= 1/ External URLs =======
; ================================
; ================================

_NetGram_ExternalUrls() {
	for Url in ["http://a", "https://a", "HTTPS://a/b?c#d", "http://[::1]/", "http://a:8080"]
		AssertTrue(ExternalUrl_IsHttp(Url), "accepted: " . Url)
	for Url in ["http://", "https://?q", "https://#f", "https:///p", "http:/a", "http//a", " http://a", "xhttp://a",
			"http://a b", "http://a`tb", "http://a" . Chr(127), "http://" . Chr(127), "ftp://a", "httpss://a", ""]
		AssertFalse(ExternalUrl_IsHttp(Url), "refused: <" . Url . ">")
	AssertFalse(ExternalUrl_IsHttp(["http://a"]), "a value that is not a text")
}
Test("url grammar: an external URL is an absolute http(s) URL with a host", _NetGram_ExternalUrls)

_NetGram_Throw(*) {
	throw Error("no browser")
}

_NetGram_ExternalUrlRefusals() {
	Answers := []
	Lines := CoreCapturedLog(() => Answers.Push(ExternalUrl_OpenHttp("file:///C:/secret", _NetGram_Throw)))
	AssertTrue(Answers[1] is Integer && Answers[1] == 0, "a refused URL answers false")
	AssertEqual(1, Lines.Length, "one line")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [ExternalUrl]", "Refusing external URL"), "the refusal is a warning")
	AssertEqual(0, CoreCapturedLogCount(Lines, "secret"), "the URL stays out of the log")
	Lines := CoreCapturedLog(() => Answers.Push(ExternalUrl_OpenHttp("https://a/private", _NetGram_Throw)))
	AssertTrue(Answers[2] is Integer && Answers[2] == 0, "an opener that throws answers false")
	AssertEqual(1, Lines.Length, "one line")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [ExternalUrl]", "Failed to open"), "the failure is an error")
	AssertEqual(0, CoreCapturedLogCount(Lines, "private"), "the URL stays out of the log")
	Lines := CoreCapturedLog(() => Answers.Push(ExternalUrl_OpenHttp("https://a", (*) => 0)))
	AssertTrue(Answers[3] is Integer && Answers[3] == 1, "an opened URL answers true")
	AssertEqual(0, Lines.Length, "a success is silent")
}
Test("url grammar: a refused or failed opening is logged without its URL", _NetGram_ExternalUrlRefusals)





; =========================
; =========================
; ======= 2/ Relays =======
; =========================
; =========================

_NetGram_Relays() {
	for Relay in ["http://h:1", "http://h:65535", "https://h:80", "socks5://h:1080", "socks5h://h:1080",
			"http://h_1.a-b:80", "http://[2001:db8::Ff]:80", "http://u@h:80", "http://u:@h:80",
			"http://Az09._~%!$&()*+,;=:-@h:80", "http://h:00080"]
		AssertTrue(ProxyOverride_IsValidRelay(Relay), "accepted: " . Relay)
	for Relay in ["http://h:0", "http://h:65536", "http://h:000080", "http://h:", "http://h", "http://:80",
			"http://h:8a", "http://h:-1", "HTTP://h:80", "socks4://h:80", "socks5x://h:80", "http:/h:80", "http://",
			"1http://h:80", "http://@h:80", "http://u'@h:80", "http://u#@h:80", "http://a@b@h:80", "http://h/x:80",
			"http://h x:80", "http://h!:80", "http://h:80:81", "http://[::1:80", "http://[::g]:80", "http://[]:80",
			"http://::1:80", "http://[::1]x:80", ""]
		AssertFalse(ProxyOverride_IsValidRelay(Relay), "refused: " . Relay)
	for Value in [80, ["http://h:80"]]
		AssertFalse(ProxyOverride_IsValidRelay(Value), "a value that is not a text")
}
Test("relay grammar: scheme, userinfo, host and port boundaries", _NetGram_Relays)

_NetGram_Choices() {
	Automatic := ProxyOverride_Parse(" `t`r`n")
	AssertEqual("automatic", Automatic["mode"], "blank characters are automatic")
	AssertEqual(1, Automatic.Count, "automatic names no relay")
	AssertEqual("", ProxyOverride_Canonical(Automatic), "automatic is stored empty")
	Direct := ProxyOverride_Parse("`r`nDIRECT`t")
	AssertEqual("direct", Direct["mode"])
	AssertEqual(1, Direct.Count, "direct names no relay")
	Relay := ProxyOverride_Parse("http://direct:1")
	AssertEqual("relay", Relay["mode"], "a host named direct is a relay")
	AssertEqual("http://direct:1", ProxyOverride_Canonical(Relay), "stored as typed")
	for Value in ["directx", "direct direct", [], 0, 1.5] {
		Refused := ProxyOverride_Parse(Value)
		AssertTrue(Refused is Integer && Refused == 0, "refused with 0")
	}
}
Test("relay grammar: a blank value is automatic and anything else is a choice or a refusal", _NetGram_Choices)

_NetGram_Declaration() {
	Declaration := ProxyOverride_Declaration()
	AssertEqual("network.proxy_override", Declaration["storage_key"])
	AssertEqual("network", Declaration["section"])
	AssertEqual("proxy_override", Declaration["key"])
	AssertEqual("", Declaration["default"])
	AssertEqual("direct", Declaration["direct"])
	AssertTrue(ProxyOverride_Declaration() == Declaration, "the file is read once")
}
Test("relay grammar: the declaration names the setting other drivers use", _NetGram_Declaration)

; Runs Body over a copy of the declaration whose fields Changes replaces; the
; canonical folder and the cached declaration come back on every path.
_NetGram_WithDeclaration(Text, Body) {
	global _SharedDir, _ProxyOverrideDeclaration
	SavedDir := _SharedDir, SavedDeclaration := _ProxyOverrideDeclaration
	Root := A_Temp . "\ergopti_netgram_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	try {
		DirCreate(Root . "\core\network\data")
		FileAppend(Text, Root . "\core\network\data\proxy_override.json", "UTF-8-RAW")
		_SharedDir := Root, _ProxyOverrideDeclaration := 0
		return Body.Call()
	} finally {
		_SharedDir := SavedDir, _ProxyOverrideDeclaration := SavedDeclaration
		DirDelete(Root, true)
	}
}

_NetGram_DeclarationRefusals() {
	Good := '{"schema_version":1,"storage_key":"a_b.c_d","default":"","direct":"none"}'
	Read := _NetGram_WithDeclaration(Good, ProxyOverride_Declaration)
	AssertEqual("a_b", Read["section"], "the section comes from the file")
	AssertEqual("c_d", Read["key"], "the key comes from the file")
	AssertEqual("none", Read["direct"], "the direct token comes from the file")
	for Pair in [['"schema_version":1', '"schema_version":2'], ['"default":""', '"default":"x"'],
			['"default":""', '"default":0'], ['"a_b.c_d"', '"a_b"'], ['"a_b.c_d"', '"a_b.C"'], ['"a_b.c_d"', '"_a.c"'],
			['"a_b.c_d"', '1'], ['"none"', '"No"'], ['"none"', '""'], ['"none"', '1']] {
		Broken := StrReplace(Good, Pair[1], Pair[2])
		Refused := ""
		try _NetGram_WithDeclaration(Broken, ProxyOverride_Declaration)
		catch as Err
			Refused := Type(Err)
		AssertEqual("ValueError", Refused, "refused declaration: " . Broken)
	}
	AssertThrows(() => _NetGram_WithDeclaration("[]", ProxyOverride_Declaration), "a list is no declaration")
}
Test("relay grammar: a damaged declaration is refused, never guessed", _NetGram_DeclarationRefusals)





; ======================================
; ======================================
; ======= 3/ Publication and row =======
; ======================================
; ======================================

; Keeps the override this process holds whatever Body publishes.
_NetGram_KeepOverride(Body) {
	global _ProxyOverrideStored, _ProxyOverridePublished, _ProxyOverrideSealed, _ProxyOverrideBootSealSource
	Saved := [_ProxyOverrideStored, _ProxyOverridePublished, _ProxyOverrideSealed, _ProxyOverrideBootSealSource]
	try Body.Call()
	finally {
		_ProxyOverrideStored := Saved[1], _ProxyOverridePublished := Saved[2]
		_ProxyOverrideSealed := Saved[3], _ProxyOverrideBootSealSource := Saved[4]
	}
}

_NetGram_PublishedFields() {
	global _ProxyOverrideStored, _ProxyOverridePublished, _ProxyOverrideSealed, _ProxyOverrideBootSealSource
	_ProxyOverrideBootSealSource := {Path: "x"}
	Answer := ProxyOverride_Publish(" Direct ")
	AssertTrue(Answer is Integer && Answer == 1, "a usable value answers true")
	AssertEqual(" Direct ", _ProxyOverrideStored, "the row shows the stored text")
	AssertEqual("direct", _ProxyOverridePublished, "the workers receive the canonical text")
	AssertFalse(_ProxyOverrideSealed, "a readable value is not sealed")
	AssertEqual(0, _ProxyOverrideBootSealSource, "a publication ends the boot sealing")

	Envelope := ProxyOverride_Seal("http://u:p@h:80")
	AssertTrue(ProxyOverride_Publish(Envelope), "an envelope opens")
	AssertEqual("http://u:p@h:80", _ProxyOverrideStored, "the row shows the opened text")
	AssertTrue(_ProxyOverrideSealed, "the value is known as sealed")

	Answer := ProxyOverride_Publish("dpapi:broken")
	AssertTrue(Answer is Integer && Answer == 0, "a refused value answers false")
	AssertEqual("dpapi:broken", _ProxyOverrideStored, "an envelope that does not open is shown as it is")
	AssertEqual("invalid", _ProxyOverridePublished, "the workers receive the refusal")
	AssertFalse(ProxyOverride_Publish(3128), "a number is refused")
	AssertEqual("3128", _ProxyOverrideStored, "and shown as a text")
	AssertTrue(_ProxyOverrideStored is String, "and shown as a text")
}
Test("relay publication: the stored, published and sealed values",
	() => _NetGram_KeepOverride(_NetGram_PublishedFields))

_NetGram_EnvelopeKinds() {
	AssertTrue(ProxyOverride_IsSealed("dpapi:"), "the prefix alone")
	for Value in ["dpap", "xdpapi:", "", 5, []]
		AssertFalse(ProxyOverride_IsSealed(Value), "no envelope")
	AssertEqual("direct", ProxyOverride_Unseal("direct"), "a readable value is unchanged")
	Refused := ProxyOverride_Unseal("dpapi:broken")
	AssertTrue(Refused is Integer && Refused == 0, "an envelope that does not open answers false")
	Nested := LLM_ApiToken_Encrypt("dpapi:inner")
	Refused := ProxyOverride_Unseal(Nested)
	AssertTrue(Refused is Integer && Refused == 0, "an envelope inside an envelope is refused")
}
Test("relay publication: what counts as an envelope", _NetGram_EnvelopeKinds)

_NetGram_RowLogs() {
	Ports := Map("get", () => 5, "error", (*) => 0, "info", (*) => 0, "set", (*) => true)
	Initial := []
	Ports["prompt"] := (Title, Text, Shown) => (Initial.Push(Shown), "nonsense secret")
	Answers := []
	Lines := CoreCapturedLog(() => Answers.Push(ProxyOverride_Edit(Ports)))
	AssertEqual("", Initial[1], "a stored value that is not a text is not shown")
	AssertTrue(Answers[1] is Integer && Answers[1] == 0, "a refused value is not saved")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [ProxyOverride]", "refused"), "the refusal is logged")
	AssertEqual(0, CoreCapturedLogCount(Lines, "secret"), "without the typed text")

	Ports["prompt"] := (*) => "http://secret.invalid:80"
	Ports["set"] := (*) => "true"
	Lines := CoreCapturedLog(() => Answers.Push(ProxyOverride_Edit(Ports)))
	AssertTrue(Answers[2] is Integer && Answers[2] == 0, "only true acknowledges a write")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[ERROR] [ProxyOverride]", "not saved"), "the failed write is logged")

	Ports["set"] := (*) => true
	Lines := CoreCapturedLog(() => Answers.Push(ProxyOverride_Edit(Ports)))
	AssertTrue(Answers[3] is Integer && Answers[3] == 1, "a saved value answers true")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[INFO] [ProxyOverride]", "saved: relay."), "the mode is logged")
	AssertEqual(0, CoreCapturedLogCount(Lines, "secret"), "without the relay")
}
Test("relay row: every outcome is logged by its mode only", _NetGram_RowLogs)

; Answers the production dialogs in the user's place.
_NetGram_WithDialogs(OnInput, OnMessage, Body) {
	SavedInput := TestInputBoxResponder(), SavedMessage := TestMsgBoxResponder()
	try {
		TestInputBoxResponder(OnInput), TestMsgBoxResponder(OnMessage)
		Body.Call()
	} finally
		TestInputBoxResponder(SavedInput), TestMsgBoxResponder(SavedMessage)
}

_NetGram_ProductionDialogs() {
	global _ProxyOverrideStored
	_ProxyOverrideStored := "http://shown.invalid:80"
	Asked := [], Told := []
	Result := {Result: "Cancel", Value: "direct"}
	Body() {
		Refused := ProxyOverride_Command()
		AssertTrue(Refused is Integer && Refused == 0, "a cancelled dialog saves nothing")
		AssertEqual(0, Told.Length, "and says nothing")
		AssertEqual("http://shown.invalid:80", Asked[1][4], "the dialog starts from the stored value")
		AssertEqual(t("proxy_override.prompt"), Asked[1][1], "the dialog's text")
		Result.Result := "OK", Result.Value := "nonsense"
		AssertFalse(ProxyOverride_Command(), "a refused value saves nothing")
		AssertEqual(t("proxy_override.invalid"), Told[1][1], "the refusal is told")
		AssertEqual("Icon!", Told[1][3], "as a warning")
		ProxyOverride_SayStoredRefused()
		AssertEqual(t("proxy_override.invalid"), Told[2][1], "a refused stored value is told")
		AssertEqual("Icon!", Told[2][3], "as a warning")
		AssertContains(Told[2][2], t("proxy_override.title"), "under the row's title")
		_ProxyOverride_DefaultPorts()["info"].Call("Title", "Text")
		AssertEqual("Text", Told[3][1], "a saved value is told")
		AssertEqual("Iconi", Told[3][3], "as an information")
	}
	_NetGram_WithDialogs((Args*) => (Asked.Push(Args), Result), (Args*) => (Told.Push(Args), ""), Body)
}
Test("relay row: the production dialogs ask, refuse and inform",
	() => _NetGram_KeepOverride(_NetGram_ProductionDialogs))

_NetGram_AssertNothingSealed() {
	Sealed := ProxyOverride_SealStoredAtStart()
	AssertTrue(Sealed is Integer && Sealed == 0, "nothing is sealed")
}

_NetGram_SealSkips() {
	for Stored in ["", "direct", "http://h:80", "nonsense"] {
		ProxyOverride_Publish(Stored)
		Lines := CoreCapturedLog(_NetGram_AssertNothingSealed)
		AssertEqual(0, Lines.Length, "nothing to log either: " . Stored)
	}
	; Credentials already sealed, and readable credentials without their boot source.
	ProxyOverride_Publish(ProxyOverride_Seal("http://u:p@h:80"))
	AssertFalse(ProxyOverride_SealStoredAtStart(), "an envelope is not sealed again")
	ProxyOverride_Publish("http://u:p@h:80")
	AssertFalse(ProxyOverride_SealStoredAtStart(), "a value published after boot has no boot source to replace")
}
Test("relay sealing: only readable boot credentials are sealed", () => _NetGram_KeepOverride(_NetGram_SealSkips))

_NetGram_BootSourceIdentity() {
	global _ProxyOverrideBootSealSource, _ProxyOverrideStored, _ProxyOverrideSealed, ConfigurationFile
	_ProxyOverrideStored := "http://u:p@h:80", _ProxyOverrideSealed := false
	Source := {Path: ConfigurationFile, Stored: "http://u:p@h:80"}
	_ProxyOverrideBootSealSource := Source
	AssertTrue(_ProxyOverride_BootSourceCurrent(Source), "the retained source, value and path")
	AssertFalse(_ProxyOverride_BootSourceCurrent({Path: Source.Path, Stored: Source.Stored}), "an equal copy is another source")
	AssertFalse(_ProxyOverride_BootSourceCurrent(0), "no source")
	_ProxyOverrideSealed := true
	AssertFalse(_ProxyOverride_BootSourceCurrent(Source), "a sealed value")
	_ProxyOverrideSealed := false, _ProxyOverrideStored := "http://U:p@h:80"
	AssertFalse(_ProxyOverride_BootSourceCurrent(Source), "a value that changed by its case")
	_ProxyOverrideStored := Source.Stored, Source.Path .= "x"
	AssertFalse(_ProxyOverride_BootSourceCurrent(Source), "another configuration file")
	Source.Path := ConfigurationFile, Source.Stored := 5
	AssertFalse(_ProxyOverride_BootSourceCurrent(Source), "a value that is not a text")
}
Test("relay sealing: the boot source is one exact object, value and file",
	() => _NetGram_KeepOverride(_NetGram_BootSourceIdentity))

_NetGram_FeatureTarget() {
	global Features
	Saved := Features
	try {
		Features := Map("network", Map("proxy_override", "", "count", 3), "flat", 1)
		AssertTrue(_ProxyOverride_FeatureTargetReady("network", "proxy_override"), "a text leaf")
		AssertFalse(_ProxyOverride_FeatureTargetReady("network", "count"), "a leaf that is not a text")
		AssertFalse(_ProxyOverride_FeatureTargetReady("network", "absent"), "an absent leaf")
		AssertFalse(_ProxyOverride_FeatureTargetReady("flat", "proxy_override"), "a section that is no map")
		AssertFalse(_ProxyOverride_FeatureTargetReady("absent", "proxy_override"), "an absent section")
		Publication := _ProxyOverride_PreparePublication("DIRECT")
		AssertTrue(_ProxyOverride_PublishStored(Publication, "network", "proxy_override"), "a usable choice")
		AssertEqual("DIRECT", Features["network"]["proxy_override"], "the settings hold the stored form")
		AssertEqual("direct", _ProxyOverridePublished, "the workers receive the canonical form")
		AssertThrows(() => _ProxyOverride_PublishStored(Publication, "absent", "proxy_override"),
			"a withdrawn section refuses the publication")
		Features := 0
		AssertFalse(_ProxyOverride_FeatureTargetReady("network", "proxy_override"), "no settings at all")
	} finally
		Features := Saved
}
Test("relay publication: the settings leaf must exist before the choice is published",
	() => _NetGram_KeepOverride(_NetGram_FeatureTarget))

_NetGram_InitTwice() {
	global _ProxyOverrideInitialized
	Saved := _ProxyOverrideInitialized
	try {
		_ProxyOverrideInitialized := true
		AssertThrows(() => ProxyOverride_Init(Map()), "a second initialization")
	} finally
		_ProxyOverrideInitialized := Saved
}
Test("relay publication: a second initialization is refused", _NetGram_InitTwice)
