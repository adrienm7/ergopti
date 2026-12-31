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

for _LNLL_Row in [["first", "a library that loads under a frame is its own"], ["again", "a stopped library frees its numbers"],
	["spent", "a refused registration spends its numbers"], ["ported", "a port's numbers count while rows may be held"],
	["lists", "only an acknowledged registration's list retires"], ["once", "a frame admits its rows once"], ["noted", "a layout is its model and its number"],
	["stamped", "a receipt names its row whole"], ["vouched", "a guard that is made to agree vouches for nothing"],
	["changed", "a source that changes late leaves a frame uncertain"], ["watched", "a captured layout answers as captured"],
	["digits", "a frame follows its number row"],
	["constructing", "nothing starts while a frame is issued"], ["released", "a closed scope keeps nothing"],
	["foreign", "a stop answers for its own frame"]]
	Test("native library custody: " . _LNLL_Row[2] . " (nav-owner-custody)",
		_LOCH_Verdict.Bind(_LNLL_Row[1], "LLM_NavEventOwner_RefreshTerminalRoutes", "nav_owner\custody_body.ahk"))
