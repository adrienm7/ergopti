; tests/meta/core/ui/windows/test_spotlight_gdiplus_leak.ahk

; ==============================================================================
; MODULE: Spotlight GDI+ Leak Meta Test
; DESCRIPTION:
; Static source guard for the "spotlight-gdiplus-token-leak-on-error" finding.
; SpotlightMouseAt must reserve one session owner before allocation and settle
; its exact receipt on every startup or publication failure.
;
; The receipt release order, the overlay window, Graphics, brush and pen
; ownership are driven with a native double in
; unit/core/ui/windows/test_spotlight_ownership.ahk. The orchestration in
; SpotlightMouseAt stays a source check: it allocates real windows and GDI+.
; ==============================================================================

#Requires AutoHotkey v2.0

_SGL_SpotlightHasSessionTransaction() {
	; Move-resilient: scan by function name, not a pinned core/ui/ui/spotlight path.
	Seg := _DriverFuncBody("SpotlightMouseAt")
	Assert(Seg != "", "SpotlightMouseAt declaration must exist")
	Assert(InStr(Seg, "_SpotlightClaimStart") > 0,
		"SpotlightMouseAt must reserve its builder before native allocation")
	Assert(InStr(Seg, "_SpotlightSessionAcquireGdi") > 0
		and InStr(Seg, "_SpotlightPublishStart") > 0,
		"SpotlightMouseAt must acquire and publish one exact session receipt")
	Assert(InStr(Seg, "_SpotlightSessionSettle(Receipt)") > 0
		and InStr(Seg, "_SpotlightAbandonStart") > 0,
		"failed Spotlight startup must settle its local receipt before releasing the reservation")
}
Test("spotlight: startup is one exact ownership transaction (spotlight-session-transaction)",
	_SGL_SpotlightHasSessionTransaction)
