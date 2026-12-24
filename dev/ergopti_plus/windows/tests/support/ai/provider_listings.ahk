; tests/support/ai/provider_listings.ahk

; ==============================================================================
; MODULE: Provider Listings Already Read
; DESCRIPTION:
; A request to an AI provider also schedules the fetch of its capability listing
; when none is known. With the cache of a fresh process, any test that built a
; request armed a real HTTP call, which fired inside whichever test came next.
; ==============================================================================

#Requires AutoHotkey v2.0

; @returns {Map} A cache whose every provider listing was just read, and is empty.
TestProviderListingsRead() {
	Cache := Map()
	for Provider in LLM_THINKING_FAMILIES.Capability["providers"]
		LLM_ModelCapsFinish(Cache, Provider, "", _LLMRemoteEpochNow())
	AssertTrue(Cache.Count > 0, "the shared table must name the providers that publish a listing")
	return Cache
}
