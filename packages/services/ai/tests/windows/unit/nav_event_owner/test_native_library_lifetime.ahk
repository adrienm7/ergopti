; tests/unit/ai/nav_event_owner/test_native_library_lifetime.ahk

; ==============================================================================
; MODULE: Native Library Lifetime
; DESCRIPTION:
; The library of the navigation owner from its loading to its stop: when it is
; refused, who may call it, and which recipes its answers retire. A private
; child holds the owner over a recording double of the library.
; It needs no library, hook or layout of the machine.
; ==============================================================================

#Requires AutoHotkey v2.0

for _LNLL_Row in [["unloaded", "a library that lacks a part is released"], ["issued", "each export is read once"],
	["resident", "a changed issuance is refused, never loaded again"], ["registered", "a held recipe outlives its registration"],
	["held", "an unusable held list retires nothing"], ["refused", "an unknown answer waits for the stop"],
	["documented", "a documented refusal lets the next registration in"],
	["pruned", "a retirement matches the held list"], ["custody", "a registered row needs its layout"],
	["answered", "a retirement tells whether it was done"], ["supplied", "a port retires no row the library holds"],
	["outside", "a direct registration is uncertain"], ["stop", "a stop needs the retained lifetime"],
	["diagnostic", "a stop with a diagnostic releases"], ["started", "a start registers or raises"],
	["direct", "a released capture reaches its export"],
	["stepped", "a held route steps while its library is the issued one"]]
	Test("native library lifetime: " . _LNLL_Row[2] . " (nav-owner-library)",
		_LOCH_Verdict.Bind(_LNLL_Row[1], "LLM_NavEventOwner_RefreshTerminalRoutes", "nav_owner\library_body.ahk"))
