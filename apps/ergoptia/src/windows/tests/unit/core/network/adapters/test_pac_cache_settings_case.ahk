; tests/unit/core/network/adapters/test_pac_cache_settings_case.ahk

; ==============================================================================
; MODULE: PAC Cache Settings Case
; DESCRIPTION:
; The path of a PAC address is case sensitive, so an address that changes only in
; case is another script. The change was compared without case: the answers of the
; former script stayed in force until the driver restarted.
; ==============================================================================

#Requires AutoHotkey v2.0

_TPCC_Config(PacUrl, Bypass := "") => Map("auto_detect", false, "pac_url", PacUrl, "proxy", "", "bypass", Bypass)

; Runs a body on a PAC cache of its own.
_TPCC_WithCache(Body) {
	global _SYSTEM_PROXY_PAC_CACHE, _SYSTEM_PROXY_PAC_CONFIG
	Cache := _SYSTEM_PROXY_PAC_CACHE, Config := _SYSTEM_PROXY_PAC_CONFIG
	_SYSTEM_PROXY_PAC_CACHE := Map(), _SYSTEM_PROXY_PAC_CONFIG := ""
	try Body.Call()
	finally _SYSTEM_PROXY_PAC_CACHE := Cache, _SYSTEM_PROXY_PAC_CONFIG := Config
}

_TPCC_CaseChange() {
	global _SYSTEM_PROXY_PAC_CACHE
	Url := "https://example.invalid/"
	_SystemProxy_RefreshCache(_TPCC_Config("http://pac.invalid/Paris.pac"))
	_SYSTEM_PROXY_PAC_CACHE[Url] := "http://old.invalid:3128"
	_SystemProxy_RefreshCache(_TPCC_Config("http://pac.invalid/Paris.pac"))
	AssertTrue(_SYSTEM_PROXY_PAC_CACHE.Has(Url), "the same settings keep their answers")
	_SystemProxy_RefreshCache(_TPCC_Config("http://pac.invalid/paris.pac"))
	AssertFalse(_SYSTEM_PROXY_PAC_CACHE.Has(Url), "another script starts without the old answers")
	_SYSTEM_PROXY_PAC_CACHE[Url] := "http://new.invalid:3128"
	_SystemProxy_RefreshCache(_TPCC_Config("http://pac.invalid/paris.pac"))
	AssertEqual("http://new.invalid:3128", _SYSTEM_PROXY_PAC_CACHE[Url], "the new settings are remembered")
}
Test("system proxy: a PAC address changed only in case drops the old answers (pac-settings-case)",
	() => _TPCC_WithCache(_TPCC_CaseChange))

; A strict answer resolved under the former settings is stale for the new ones.
_TPCC_CurlSelection() {
	Seen := { Pac: "http://pac.invalid/Paris.pac" }
	Reader := () => _TPCC_Config(Seen.Pac)
	NoEnv := (Name) => ""
	Identity := _SystemProxy_RefreshCache(Reader.Call())
	AssertTrue(_SystemProxy_CurlSelectionIsCurrent("https://example.invalid/", Reader, NoEnv, Identity))
	Seen.Pac := "http://pac.invalid/paris.pac"
	AssertFalse(_SystemProxy_CurlSelectionIsCurrent("https://example.invalid/", Reader, NoEnv, Identity),
		"the settings changed after the selection")
}
Test("system proxy: a selection made before a case-only PAC change is stale (pac-settings-case)",
	() => _TPCC_WithCache(_TPCC_CurlSelection))
