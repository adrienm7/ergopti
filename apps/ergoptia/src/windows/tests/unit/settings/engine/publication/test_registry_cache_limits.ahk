; tests/unit/settings/engine/publication/test_registry_cache_limits.ahk

; ==============================================================================
; MODULE: Registry Cache Limits
; DESCRIPTION:
; What the registry cache holds before the first load, how it stops measuring a
; model that is too large, and what the log says of a cache of another version.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Limits =======
; =========================
; =========================

; The first menu asks for a publication even when the start had nothing to cache.
_RCM_FirstMoments() {
	AssertChildReport(["published", "0", "busy", "0", "first lease", "1"],
		TestReportOfChild("fixtures\settings\publication_first_moments_child.ahk"))
}
Test("registry cache limits: a new process has nothing to publish and no lease", _RCM_FirstMoments)

; A model over the limit is refused at the entry that passes it, not at the end.
_RCM_MeasureStops() {
	Saved := ConfigRegistryCodec.MAX_BYTES
	ConfigRegistryCodec.MAX_BYTES := 5 + 2 * 9
	try {
		AssertEqual(23, ConfigRegistryCodec.Size([1, 2]), "the limit itself is allowed")
		_RCA_Refuses(() => ConfigRegistryCodec.Size([1, 2, 3]), "exceeds its size limit")
		_RCA_Refuses(() => ConfigRegistryCodec.Size([1, 2, 3, {}]), "exceeds its size limit")
	} finally ConfigRegistryCodec.MAX_BYTES := Saved
}
Test("registry cache limits: the measure stops where the limit is passed", _RCM_MeasureStops)

_RCM_StaleCache(Root) {
	Paths := _RCP_Paths(Root)
	_RCP_Lines((*) => _RCP_Load(Paths, CryptoSha256("before")))
	_RCP_Lines((*) => AssertTrue(ConfigRegistryCacheFlushPending()))
	Log := _RCP_Lines((*) => _RCP_Load(Paths, CryptoSha256("after")))
	AssertContains(Log, "INFO|ConfigMigration|Registry parse cache is stale: "
		. "Registry cache was built from another parser or registry; parsing the authoritative source.")
	AssertFalse(InStr(Log, "WARNING"), "an update is no fault")
}
Test("registry cache limits: a cache of another version says so", _RCA_InFolder.Bind(_RCM_StaleCache))

; A map that loses its entry between the measure and the writing.
class _RCM_ShrinkingMap extends Map {
	Walks := 0
	__Enum(Arity) => ++this.Walks == 1 ? super.__Enum(Arity) : Map().__Enum(Arity)
}

; The bytes no value filled are zeros, and no reader takes them for an entry.
_RCM_UnfilledBytes() {
	Shrinking := _RCM_ShrinkingMap("a", 1)
	Bytes := ConfigRegistryCodec.Encode(Shrinking)
	AssertEqual(2, Shrinking.Walks, "measured once, written once")
	Hex := ""
	Loop Bytes.Size
		Hex .= Format("{:02X}", NumGet(Bytes, A_Index - 1, "UChar"))
	AssertEqual("010100000001" . Format("{:036}", 0), Hex)
	_RCA_Refuses(() => ConfigRegistryCodec.Decode(Bytes), "unknown value tag")
}
Test("registry cache limits: bytes left unwritten are zeros and refused", _RCM_UnfilledBytes)
