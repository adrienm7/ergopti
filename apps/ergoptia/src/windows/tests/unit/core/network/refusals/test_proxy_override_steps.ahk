; tests/unit/core/network/refusals/test_proxy_override_steps.ahk

; ==============================================================================
; MODULE: Proxy Override Steps
; DESCRIPTION:
; The proxy override from its declaration to its menu row and its sealing, over a
; stand-in of the settings store, the dialogs and the account sealing
; (proxy_override_fake_driver_body.ahk). A refused step changes neither the choice
; in force nor the feature, says so once, and gives its write lease back.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\report_child.ahk

; Checks scenarios: label, answer, state left, what was asked, what was logged.
_PoStep_Expect(Report, Rows*) {
	for Row in Rows
		AssertEqual(Row[2] . " " . Row[3] . " trace=" . Row[4] . " log=" . (Row.Length > 4 ? "[ProxyOverride] " . Row[5] : ""),
			RegExReplace(Report.Get(Row[1], "(no such line)"), " log=(info|warning|error) ", " log=", , 1), Row[1])
}

; The state a scenario leaves: the choice typed, published, sealed, then the source its sealing may use.
_PoStep_State(Stored := "", Published := Stored, Sealed := 0, Source := "0", Config := "before") =>
	"stored=" . Stored . " published=" . Published . " sealed=" . Sealed . " source=" . Source . " config=" . Config

; The shared declaration is read once and refused when damaged.
_PoStep_Declaration(Report) {
	Read := "read shared\core\network\data\proxy_override.json UTF-8", Nothing := _PoStep_State()
	Rows := [["first moments", "<0automatic>", Nothing, ""],
		["declaration", "<default= direct=direct key=proxy_override section=network storage_key=network.proxy_override 1>", Nothing, Read]]
	for Label in ["schema_version <>", "schema_version <2>", "default <>", 'default <"x">', "default <0>", "storage_key <>", 'storage_key <"network">',
			'storage_key <"network.a.b">', 'storage_key <"1.b">', "storage_key <5>", "direct <>", 'direct <"">', 'direct <"Direct">', "direct <5>"]
		Rows.Push(["declaration with " . Label, "ValueError: The proxy override declaration is invalid.", Nothing, Read])
	Rows.Push(["declaration of a list", "ValueError: The proxy override declaration is invalid.", Nothing, Read])
	_PoStep_Expect(Report, Rows*)
}

; The boot publishes the stored choice and names its mode only.
_PoStep_Boot(Report) {
	Relay := "http://user:key@h:80", Asked := "environment ERGOPTI_PROXY_OVERRIDE removed ", Snapshot := Asked . "snapshot network.proxy_override"
	Cache := Asked . "cache network.proxy_override", Exact := Snapshot . " exact C:\config.toml"
	Source := (Text, Present, Stored) => "C:\config.toml," . Text . "," . Present . "," . Stored
	Force := (Mode) => "Proxy override in force: " . Mode . "."
	_PoStep_Expect(Report, ["boot from the cache", "<1>", _PoStep_State("direct"), Cache, Force("direct")],
		["boot without a value", "<1>", _PoStep_State(), Cache, Force("automatic")],
		["boot refused", "<0>", _PoStep_State("h:80", "invalid"), Cache . " timer ProxyOverride_SayStoredRefused -1",
			"The stored proxy override is refused: every download refuses until it is corrected."],
		["boot twice", "Error: The proxy override was initialized twice.", _PoStep_State("direct"), Cache, Force("direct")],
		["boot from the snapshot", "<1>", _PoStep_State(Relay, , , Source("source", 1, Relay)), Exact, Force("relay")],
		["boot from a snapshot with a mark", "<1>", _PoStep_State(Relay, , , Source("BOM source", 1, Relay)), Exact, Force("relay")],
		["boot from another text", "<1>", _PoStep_State(Relay), Exact, Force("relay")],
		["boot from a locked file", "<1>", _PoStep_State(Relay), Exact, Force("relay")],
		["boot without a file", "<1>", _PoStep_State(, , , Source("", 0, "_")), Snapshot, Force("automatic")],
		["boot from an envelope", "<1>", _PoStep_State(Relay, , 1), Exact, Force("relay")],
		["boot from a moved file", "Error: The proxy bootstrap source changed its configuration path.", _PoStep_State(), Snapshot])
	AssertContains(Report["boot refused"], "log=error ", "a refused value is an error")
	AssertContains(Report["boot from the cache"], "log=info ")
}

; The menu row stores a usable value or says why not.
_PoStep_Row(Report) {
	Asks := "asks <proxy_override.prompt> <proxy_override.title> <w560 h200> <direct>", Before := _PoStep_State("direct")
	Envelope := "dpapi:687474703a2f2f757365723a6b657940683a3830", Relay := "http://user:key@h:80"
	Commits := (Value) => Asks . " commits C:\config.toml 1 network.proxy_override=" . Value . " the proxy override|0|0|BoundFunc"
	Says := (Key, Icon) => " dialog <proxy_override." . Key . "> <proxy_override.title> <" . Icon . ">"
	Refused := "Proxy override not saved: the settings store refused the write."
	_PoStep_Expect(Report,
		["row", "<1>", _PoStep_State("http://h:80", , , , "http://h:80"), Commits("http://h:80") . Says("saved_relay", "Iconi"), "Proxy override saved: relay."],
		["row with credentials", "<1>", _PoStep_State(Relay, , 1, , Envelope), Commits(Envelope) . Says("saved_relay", "Iconi"), "Proxy override saved: relay."],
		["row emptied", "<1>", _PoStep_State(, , , , ""), Commits("") . Says("saved_automatic", "Iconi"), "Proxy override saved: automatic."],
		["row cancelled", "<0>", Before, Asks],
		["prompt cancelled", "<0>", _PoStep_State(), "asks <Text> <Title> <w560 h200> <Initial>"],
		["row refused", "<0>", Before, Asks . Says("invalid", "Icon!"), "Proxy override refused: the typed value is not a relay URL, direct or empty."],
		["row not written", "<0>", Before, Commits("direct") . Says("not_saved", "Icon!"), Refused],
		["row not sealed", "<0>", Before, Asks . Says("not_saved", "Icon!"), Refused],
		["credentials that cannot be sealed", "<0>", _PoStep_State(), ""],
		["store of a value nobody can use", "<0>", _PoStep_State(), ""],
		["publication without its feature", "Error: The native proxy feature state was withdrawn before live publication.", _PoStep_State(), ""],
		["worker", "<task>", _PoStep_State("direct"),
			"spawns shell 2 ERGOPTI_PROXY_OVERRIDE=direct PSModulePath=modules <none><none><none><0><1><0>"],
		["refusal said", "<>", _PoStep_State(), LTrim(Says("invalid", "Icon!"))])
	AssertTrue(InStr(Report["envelope of another account"], "<0> ") == 1, "an envelope this account cannot open stands for nothing")
	loop 5
		AssertEqual("<00> " . _PoStep_State() . " trace=reports the proxy override|0|the native proxy feature state is unavailable log=",
			Report["store without a feature " . A_Index], "nothing is stored without its feature, case " . A_Index)
	AssertContains(Report["row refused"], "log=warning ")
	AssertContains(Report["row not written"], "log=error ")
	AssertContains(Report["row"], "log=info ")
}

; Clear credentials are sealed once, over their own file only.
_PoStep_Sealing(Report) {
	Relay := "http://user:key@h:80", Envelope := "dpapi:687474703a2f2f757365723a6b657940683a3830"
	Clear := _PoStep_State(Relay, , , "C:\config.toml,source,1," . Relay), Lease := "lease C:\config.toml proxy-boot-seal"
	Builds := Lease . " builds C:\config.toml the proxy override 0 1", Writes := Builds . " writes C:\config.toml 1 network.proxy_override=" . Envelope . " 0 admitted 1 over source 1"
	Kept := "The stored proxy credentials could not be sealed: they stay in the file until the next start."
	_PoStep_Expect(Report, ["sealing planned", "<>", _PoStep_State(), "timer ProxyOverride_SealStoredAtStart -1"],
		["sealing", "<1>", _PoStep_State(Relay, , 1, , Envelope), Writes . " release 1", "The stored proxy credentials are sealed."],
		["sealing twice", "<10>", _PoStep_State(Relay, , 1, , Envelope), Writes . " release 1", "The stored proxy credentials are sealed."],
		["sealing direct", "<0>", _PoStep_State("direct", , , "C:\config.toml,source,1,direct"), ""],
		["sealing without credentials", "<0>", _PoStep_State("http://h:80", , , "C:\config.toml,source,1,http://h:80"), ""],
		["sealing a refused value", "<0>", _PoStep_State("h:80", "invalid"), ""], ["sealing an envelope", "<0>", _PoStep_State(Relay, , 1), ""],
		["sealing without a source", "<0>", _PoStep_State(Relay), ""], ["sealing in another file", "<0>", Clear, ""],
		["sealing another choice", "<0>", StrReplace(Clear, "stored=http", "stored=HTTP"), ""],
		["sealing without a lease", "<0>", Clear,
			Lease . " reports C:\config.toml|the proxy override|0|another configuration transaction is already in progress", Kept],
		["sealing lost at once", "<0>", Clear, Builds . " nothing built <0> release 1", Kept],
		["sealing without its feature", "<0>", StrReplace(Clear, "config=before", "config=5"), Builds . " nothing built <0> release 1", Kept],
		["sealing lost before the write", "<0>", Clear, Builds . " not written release 1", Kept],
		["sealing lost before the publication", "Error: The automatic proxy sealing source was withdrawn before live publication.", Clear, Writes . " release 1"],
		["sealing not written", "<0>", Clear, Writes . " not written release 1", Kept], ["sealing without Windows", "<0>", Clear, "", Kept])
	AssertContains(Report["sealing not written"], "log=error ")
	AssertContains(Report["sealing"], "log=info ")
}

_PoStep_Whole() {
	Report := TestReportOfChild("fixtures\core\network\proxy_override_fake_driver_body.ahk")
	_PoStep_Declaration(Report), _PoStep_Boot(Report), _PoStep_Row(Report), _PoStep_Sealing(Report)
}
Test("proxy override steps: a refused step changes nothing, says so once and gives its lease back (proxy-override-steps)", _PoStep_Whole)

_PoStep_Grammar() {
	for Relay in ["http://h:1", "https://h:65535", "socks5://h:00001", "socks5h://h:80", "http://u@h:80", "http://Aa0._~%!$&()*+,;=:-@h:80",
			"http://A-b_c.9:80", "http://[::1]:80", "http://[ABCDEF:09]:80"]
		AssertTrue(ProxyOverride_IsValidRelay(Relay), "a relay: " . Relay)
	for Value in ["http://h:0", "http://h:65536", "http://h:000080", "http://h:", "http://h", "http://:80", "HTTP://h:80", "socks4://h:80", "http:/h:80",
			"http://@h:80", "http://u@v@h:80", "http://u v@h:80", "http://ué@h:80", "http://u#@h:80", "http://u@h", "http://h/:80", "http://h :80",
			"http://h:80/", "http://h:80`n", "http://[g]:80", "http://[]:80", "http://[::1:80", "http://[::1]x:80", "http://h?:80", "http://é:80", " http://h:80", "", 80]
		AssertFalse(ProxyOverride_IsValidRelay(Value), "no relay: " . Value)
	AssertFalse(ProxyOverride_CarriesCredentials("http://h:80"))
	AssertTrue(ProxyOverride_CarriesCredentials("@"), "at the first character")
	AssertFalse(ProxyOverride_IsSealed("DPAPI:61"), "the mark is exact")
	AssertTrue(ProxyOverride_IsSealed("dpapi:"))
	AssertFalse(ProxyOverride_IsSealed(5))
	AssertEqual("http://h:80", ProxyOverride_Parse("`r`n http://h:80`t")["relay"], "blanks around a value go")
	AssertEqual(2, ProxyOverride_Parse("http://h:80").Count)
	AssertEqual(1, ProxyOverride_Parse("DIRECT").Count)
	Publication := _ProxyOverride_PreparePublication(3128)
	AssertTrue(Publication.stored is String && Publication.stored == "3128", "a number is shown as the text of the file")
	AssertEqual(3128, Publication.config)
}
Test("proxy override steps: the edges of the relay grammar (proxy-override-steps)", _PoStep_Grammar)
