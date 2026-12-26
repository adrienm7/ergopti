; tests/unit/settings/engine/publication/test_registry_cache_answers.ahk

; ==============================================================================
; MODULE: Registry Parse Cache Boundaries
; DESCRIPTION:
; The stored bytes, the limits and refusals of the codec and its envelope, and
; what a failed publication or an unusable cache leaves behind.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk





; ========================
; ========================
; ======= 1/ Codec =======
; ========================
; ========================

_RCA_Hex(Bytes) {
	Hex := ""
	Loop Bytes.Size
		Hex .= Format("{:02X}", NumGet(Bytes, A_Index - 1, "UChar"))
	return Hex
}

_RCA_Buffer(Hex) {
	Bytes := Buffer(StrLen(Hex) // 2)
	Loop Bytes.Size
		NumPut("UChar", Integer("0x" . SubStr(Hex, A_Index * 2 - 1, 2)), Bytes, A_Index - 1)
	return Bytes
}

_RCA_Refuses(Fn, Fragment) {
	Message := "no refusal"
	try Fn.Call()
	catch as Err
		Message := Err.Message
	AssertTrue(InStr(Message, Fragment) > 0, Fragment . " <> " . Message)
}

_RCA_StoredBytes() {
	Sensitive := Map()
	Sensitive.CaseSense := "On"
	Insensitive := Map()
	Insensitive.CaseSense := "Off"
	for Pair in [[TOML_Bool(true), "0301"], ["A", "040100000041000000"],
		["", "04000000000000"], [2, "050200000000000000"],
		[1.5, "06000000000000F83F"], [[], "0200000000"],
		[[TOML_Bool(false)], "02010000000300"], [Sensitive, "010000000001"],
		[Insensitive, "010000000000"]] {
		Expected := Pair[2]
		AssertEqual(Expected, _RCA_Hex(ConfigRegistryCodec.Encode(Pair[1])), Expected)
		AssertEqual(Expected, _RCA_Hex(ConfigRegistryCodec.Encode(
			ConfigRegistryCodec.Decode(_RCA_Buffer(Expected)))), "round trip " . Expected)
	}
}
Test("registry cache bytes: each type has one stored form (registry-cache-bytes)",
	_RCA_StoredBytes)

_RCA_EncodeRefusals() {
	_RCA_Refuses(() => ConfigRegistryCodec.Encode({}), "unsupported value")
	_RCA_Refuses(() => ConfigRegistryCodec.Encode(Map(1, "a")), "keys must be strings")
	Locale := Map()
	Locale.CaseSense := "Locale"
	_RCA_Refuses(() => ConfigRegistryCodec.Encode(Locale), "locale-dependent")
}
Test("registry cache bytes: values it cannot restore are refused (registry-cache-encode)",
	_RCA_EncodeRefusals)

_RCA_Nested(Levels) {
	Value := []
	Loop Levels
		Value := [Value]
	return Value
}

_RCA_Limits() {
	AssertEqual(129 * 5, ConfigRegistryCodec.Encode(_RCA_Nested(128)).Size)
	_RCA_Refuses(() => ConfigRegistryCodec.Encode(_RCA_Nested(129)), "nesting")
	Deep := ""
	Loop 129
		Deep .= "0201000000"
	AssertTrue(ConfigRegistryCodec.Decode(_RCA_Buffer(SubStr(Deep, 1, 128 * 10)
		. "0200000000")) is Array)
	_RCA_Refuses(() => ConfigRegistryCodec.Decode(_RCA_Buffer(Deep . "0200000000")),
		"nesting")
	Longest := _CTT_Repeat("a", 2097146)
	Bytes := ConfigRegistryCodec.Encode([Longest])
	AssertEqual(4194304, Bytes.Size, "exactly 4 MiB is allowed")
	AssertEqual(2097146, StrLen(ConfigRegistryCodec.Decode(Bytes)[1]))
	_RCA_Refuses(() => ConfigRegistryCodec.Encode([Longest . "a"]), "size limit")
	_RCA_Refuses(() => ConfigRegistryCodec.Encode(Longest . "aaaa"), "size limit")
	_RCA_Refuses(() => ConfigRegistryCodec.Decode(Buffer(4194305, 0)), "bounded byte buffer")
	_RCA_Refuses(() => ConfigRegistryCodec.Decode("0301"), "bounded byte buffer")
}
Test("registry cache bytes: depth and size stop at their limits (registry-cache-limits)",
	_RCA_Limits)

_RCA_DecodeRefusals() {
	for Hex, Reason in Map(
		"", "truncated",
		"030100", "trailing bytes",
		"0302", "invalid boolean",
		"07", "unknown value tag",
		"00", "unknown value tag",
		"010000000002", "comparison flag",
		"020200000003", "impossible collection count",
		"0101000000010301" . "0301", "invalid or duplicate map key",
		"010200000001" . "040100000061000000" . "0301" . "040100000061000000" . "0300",
		"invalid or duplicate map key",
		"040100000061006200", "terminator",
		"0402000000" . "000061000000", "embedded terminator")
		_RCA_Refuses(_RCA_DecodeFn(Hex), Reason)
}

_RCA_DecodeFn(Hex) {
	return () => ConfigRegistryCodec.Decode(_RCA_Buffer(Hex))
}
Test("registry cache bytes: each damage names its refusal (registry-cache-decode)",
	_RCA_DecodeRefusals)

_RCA_Envelope(Identity, Bytes, Hash := "") {
	return "ERGOPTI_REGISTRY_CACHE_V1`n" . Identity . "`n"
		. (Hash == "" ? CryptoSha256Bytes(Bytes) : Hash) . "`n"
		. CryptoBase64Encode(Bytes) . "`n"
}

_RCA_EnvelopeRefusals() {
	Bytes := ConfigRegistryCodec.Encode("kept")
	Good := _RCA_Envelope("id", Bytes)
	AssertEqual("kept", ConfigRegistryCacheDecode(Good, "id"))
	for Text, Reason in Map(
		Good . "`n", "malformed",
		SubStr(Good, 1, StrLen(Good) - 1), "malformed",
		StrReplace(Good, "_V1", "_V2"), "malformed",
		Good . "x", "malformed",
		_RCA_Envelope("id", Bytes, "AB"), "encoding is invalid",
		StrReplace(Good, CryptoBase64Encode(Bytes), "@@@@"), "encoding is invalid",
		_RCA_Envelope("id", Bytes, _CTT_Repeat("0", 64)), "checksum does not match")
		_RCA_Refuses(_RCA_DecodeEnvelope(Text), Reason)
	Kind := ""
	try ConfigRegistryCacheDecode(Good, "other")
	catch as Err
		Kind := Type(Err)
	AssertEqual("ConfigRegistryCacheStale", Kind, "another identity is stale, not corrupt")
}

_RCA_DecodeEnvelope(Text) {
	return () => ConfigRegistryCacheDecode(Text, "id")
}
Test("registry cache envelope: damage and staleness are told apart (registry-cache-envelope)",
	_RCA_EnvelopeRefusals)





; ==============================
; ==============================
; ======= 2/ Publication =======
; ==============================
; ==============================

; Runs a body with its own folder and pending slot, then removes both.
_RCA_InFolder(Body) {
	global _ConfigRegistryCachePending
	Saved := _ConfigRegistryCachePending
	Root := TestLongTemp() . "\registry_answers_" . A_ScriptHwnd . "_" . A_TickCount
		. "_" . Random(1, 999999)
	DirCreate(Root)
	_ConfigRegistryCachePending := false
	try Body.Call(Root)
	finally {
		_ConfigRegistryCachePending := Saved
		DirDelete(Root, true)
	}
}

_RCA_Files(Root) {
	Count := 0
	Loop Files Root . "\*", "FR"
		Count += 1
	return Count
}

_RCA_Publish(Root) {
	global _ConfigRegistryCachePending
	Target := Root . "\deep\er\registry.cache"
	AssertFalse(ConfigRegistryCacheFlushPending(), "nothing is pending")
	_ConfigRegistryCachePending := 1
	Kind := ""
	try ConfigRegistryCacheFlushPending()
	catch as Err
		Kind := Type(Err)
	AssertEqual("TypeError", Kind, "a flag is not a model")
	_ConfigRegistryCachePending := {Path: Target, Identity: "id", Model: "model"}
	AssertTrue(ConfigRegistryCacheFlushPending())
	AssertEqual(_RCA_Envelope("id", ConfigRegistryCodec.Encode("model")),
		FileRead(Target, "UTF-8-RAW"))
	AssertEqual(1, _RCA_Files(Root), "no stage is left behind")
	AssertFalse(ConfigRegistryCacheFlushPending(), "a model is published once")
	; A model that cannot be encoded leaves the previous cache in place
	_ConfigRegistryCachePending := {Path: Target, Identity: "id2", Model: {}}
	AssertFalse(ConfigRegistryCacheFlushPending())
	AssertEqual(_RCA_Envelope("id", ConfigRegistryCodec.Encode("model")),
		FileRead(Target, "UTF-8-RAW"))
	; A destination that cannot be replaced keeps no stage either
	DirCreate(Root . "\blocked")
	_ConfigRegistryCachePending := {Path: Root . "\blocked", Identity: "id", Model: "m"}
	AssertFalse(ConfigRegistryCacheFlushPending())
	AssertEqual(1, _RCA_Files(Root))
}
Test("registry cache publication: one verified file, or nothing changed (registry-cache-publish)",
	_RCA_InFolder.Bind(_RCA_Publish))

_RCA_Model(Source, Label) {
	return Map("source", Source)
}

_RCA_Same(Model) {
	return Model
}

_RCA_Reject(Model) {
	throw Error("rejected by validation")
}

_RCA_LoadCases(Root) {
	global _ConfigRegistryCachePending
	Source := Root . "\registry.toml", Cache := Root . "\registry.cache"
	Code := CryptoSha256("answers")
	_RCA_Refuses(() => ConfigRegistryCacheLoad(Source, Cache, Code, _RCA_Model, _RCA_Same),
		"authoritative migration registry could not be read: " . Source)
	FileAppend("one", Source, "UTF-8-RAW")
	_RCA_Refuses(() => ConfigRegistryCacheLoad(Source, Cache, Code, _RCA_Model, _RCA_Reject),
		"rejected by validation")
	AssertFalse(_ConfigRegistryCachePending, "an invalid registry is never cached")
	AssertEqual(0, ConfigRegistryPristineFor(Source, CryptoSha256("one")))
	AssertEqual("one", ConfigRegistryCacheLoad(Source, Cache, "short",
		_RCA_Model, _RCA_Same)["source"])
	AssertFalse(_ConfigRegistryCachePending, "an unknown parser identity is not cached")
	AssertEqual("one", ConfigRegistryCacheLoad(Source, Cache, Code,
		_RCA_Model, _RCA_Same)["source"])
	AssertEqual(Cache, _ConfigRegistryCachePending.Path)
	AssertEqual(Code . ":" . CryptoSha256("one"), _ConfigRegistryCachePending.Identity)
	AssertFalse(FileExist(Cache), "publication waits for the flush")
	Big := FileOpen(Cache, "w")
	Big.Length := 8388609
	Big.Close()
	AssertEqual("one", ConfigRegistryCacheLoad(Source, Cache, Code,
		_RCA_Model, _RCA_Same)["source"], "an oversized cache is parsed around")
	First := ConfigRegistryPristineFor(Source, CryptoSha256("one"))
	AssertEqual("one", First["source"])
	First["source"] := "changed"
	AssertEqual("one", ConfigRegistryPristineFor(Source, CryptoSha256("one"))["source"],
		"each reader gets its own copy")
	AssertEqual(0, ConfigRegistryPristineFor(Source, CryptoSha256("two")))
	AssertEqual(0, ConfigRegistryPristineFor(Cache, CryptoSha256("one")))
	_ConfigRegistryPristineStore().Delete(Source)
}
Test("registry cache load: the source stays authoritative (registry-cache-load)",
	_RCA_InFolder.Bind(_RCA_LoadCases))

_RCA_MapWithKeys() {
	Source := Map("alpha", 1, "beta", ["two"])
	Read := ConfigRegistryCodec.Decode(ConfigRegistryCodec.Encode(Source))
	AssertEqual(2, Read.Count)
	AssertEqual(1, Read["alpha"])
	AssertEqual("two", Read["beta"][1])
}
Test("registry cache bytes: a map with keys comes back as it was (registry-cache-map)",
	_RCA_MapWithKeys)

; A build without its version stamp cannot be told from another of the same
; commit, so only its bytes name it.
_RCA_UnstampedIdentity(Root) {
	global BUNDLE_VERSION, BUNDLE_COMMIT
	Path := Root . "\program.bin"
	FileAppend("bytes", Path, "UTF-8-RAW")
	Saved := [BUNDLE_VERSION, BUNDLE_COMMIT]
	try {
		BUNDLE_VERSION := "__" . "BUNDLE_VERSION__", BUNDLE_COMMIT := "abc123"
		AssertEqual(CryptoSha256Bytes(FSReadBytesStrict(Path)), _ConfigRegistryExecutableIdentity(Path))
	} finally BUNDLE_VERSION := Saved[1], BUNDLE_COMMIT := Saved[2]
}
Test("registry cache identity: an unstamped executable is named by its content (registry-cache-identity)",
	_RCA_InFolder.Bind(_RCA_UnstampedIdentity))

_RCA_PublishFailureLogged(Root) {
	global _ConfigRegistryCachePending
	DirCreate(Root . "\blocked")
	_ConfigRegistryCachePending := {Path: Root . "\blocked", Identity: "id", Model: "m"}
	Lines := []
	LoggerSetTestSink((Line) => InStr(Line, "[ConfigMigration]") ? Lines.Push(Line) : 0)
	try AssertFalse(ConfigRegistryCacheFlushPending())
	finally LoggerClearTestSink()
	AssertEqual(1, Lines.Length, "the failed publication is reported")
	AssertContains(Lines[1], "[WARNING]")
}
Test("registry cache publication: a failure is reported (registry-cache-warning)",
	_RCA_InFolder.Bind(_RCA_PublishFailureLogged))
