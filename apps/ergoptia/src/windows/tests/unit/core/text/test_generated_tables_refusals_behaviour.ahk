; tests/unit/core/text/test_generated_tables_refusals_behaviour.ahk

; ==============================================================================
; MODULE: Generated Tables Refusals Behavior Tests
; DESCRIPTION:
; What the tables generated for this driver answer when they are asked for
; something they do not hold: a key nobody projected, a damaged description of a
; hotstring file, a terminator that is unknown or already there; and two choices of
; the shortcuts at the edge of what Windows or their menu gives them.
; ==============================================================================

#Requires AutoHotkey v2.0

_GTR_Refused(Fn) {
	try Fn.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return "nothing"
}

_GTR_MissingKeys() {
	AssertEqual("ValueError: [registry_limits] only [limits] is generated, not [ui]", _GTR_Refused(() => RegistryLimitsCount("ui", "x")))
	AssertEqual("ValueError: [registry_limits] missing key [limits].x in constants.toml", _GTR_Refused(() => RegistryLimitsCount("limits", "x")))
	AssertEqual("ValueError: [registry_limits] [ui].x is not projected for early reads", _GTR_Refused(() => RegistryEarlyGet("ui", "x")))
	AssertTrue(InStr(_GTR_Refused(() => RepoPaths.RepoRoot(A_WinDir)), " above " . A_WinDir) > 0, "a folder outside any clone has no root")
}
Test("generated tables: a key that was never generated is named", _GTR_MissingKeys)

_GTR_QueryParameters() {
	AssertContains(KeystatsQuery("manifest.session", Map("where", "")), "FROM agg_app_day_session")
	AssertEqual("TypeError: manifest.session parameters must be a Map.", _GTR_Refused(() => KeystatsQuery("manifest.session", "where")))
}
Test("generated tables: a query takes its values by name only", _GTR_QueryParameters)

_GTR_PersonalFiles() {
	Good := PersonalFileDescribe(["work", "mails.toml"])
	AssertTrue(PersonalFileDescriptorValid(Good))
	AssertTrue(PersonalFileDescriptorCopy(Good) != Good, "a copy belongs to its reader")
	Renamed := Map()
	Renamed.CaseSense := "Off"
	Renamed["ID"] := Good["id"], Renamed["components"] := Good["components"], Renamed["label"] := Good["label"]
	AssertFalse(PersonalFileDescriptorValid(Renamed), "the names of its fields are exact")
	Empty := Good.Clone()
	Empty["components"] := []
	AssertFalse(PersonalFileDescriptorValid(Empty), "a file has a name")
	AssertEqual("TypeError: Invalid personal-file descriptor.", _GTR_Refused(() => PersonalFileDescriptorCopy(Empty)))
}
Test("generated tables: a damaged description of a hotstring file is refused", _GTR_PersonalFiles)

_GTR_Terminators() {
	Table := Terminators()
	AssertTrue(Table.isTerminator(" "))
	Table.setEnabled("no_such_key", true)
	AssertFalse(Table.isEnabled("no_such_key"), "an unknown terminator is not created")
	AssertFalse(Table.addCustom("space", ["§"], "Section", false), "a key already there is kept")
	AssertFalse(Table.isTerminator("§"))
	; A slot whose switch was never read stays off when the table is rebuilt.
	Table._enabled.Delete("space")
	Table.updateMagicKey("*")
	AssertFalse(Table.isTerminator(" "))
	AssertTrue(Table.isTerminator("*"), "the others keep theirs")
}
Test("generated tables: an unknown or a doubled terminator changes nothing", _GTR_Terminators)

; Windows counts a timer in 32 bits: a duration the shared settings accept can be longer.
_GTR_CapsWordDelay() {
	Reason := ""
	AssertEqual(2000, _CapsWordAutoOffNativeIdleMs(2, &Reason))
	AssertEqual("", _CapsWordAutoOffNativeIdleMs(1.0e12, &Reason), "a delay no timer can hold is not armed")
	AssertEqual("invalid_idle_timeout", Reason)
}
Test("generated tables: a caps word delay beyond Windows' timers is refused", _GTR_CapsWordDelay)

_GTR_WrapSymbolAdded() {
	_LMDB_Watching(Map("_WS_MenuAddCustom", (*) => 0), (Log) => _SMW_With(_SMW_Groups(), (Path) => (
		Rows := _WS_BuildSymbolRows(),
		Rows[Rows.Length]["action"].Call("row", 1, "menu"),
		AssertEqual("_WS_MenuAddCustom:", _LMDB_Take(Log)))))
}
Test("generated tables: the last wrap symbol row asks for a new symbol", _GTR_WrapSymbolAdded)
