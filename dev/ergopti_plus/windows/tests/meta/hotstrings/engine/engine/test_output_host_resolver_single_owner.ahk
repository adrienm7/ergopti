; tests/meta/hotstrings/engine/engine/test_output_host_resolver_single_owner.ahk

; ==============================================================================
; MODULE: Output Host Resolver Ownership Guard
; DESCRIPTION:
; AHK-002 source contract: functional routing has one bounded foreground owner.
; ==============================================================================

#Requires AutoHotkey v2.0

_OHRSO_Count(Haystack, Needle) {
	Count := 0
	Pos := 1
	while Pos := InStr(Haystack, Needle, true, Pos) {
		Count += 1
		Pos += StrLen(Needle)
	}
	return Count
}

_OHRSO_NoFunctionalMetricsReaders() {
	AllSource := _DriverSourceNoComments()
	; One folder since the structure moves joined modules/keystats and infra/metrics.
	Allowed := _StripFullLineComments(_DriverDirConcat("metrics/engine"))
	AssertTrue(AllSource != "" && Allowed != "",
		"the guard must read both the full source and its nonempty allowance")
	AssertEqual(_OHRSO_Count(Allowed, "KLHook.prev_app"),
		_OHRSO_Count(AllSource, "KLHook.prev_app"),
		"KLHook.prev_app must have no functional readers outside metrics/engine")
}
Test("output host: metrics cache has no functional readers (ahk-002)",
	_OHRSO_NoFunctionalMetricsReaders)

_OHRSO_ResolverAndDispatchOwnBoundedReceipts() {
	MetadataBody := _DriverFuncBody("_OutputHostReadMetadata")
	TitleBody := _DriverFuncBody("_OutputHostReadTitle")
	ValidBody := _DriverFuncBody("_OutputHostValidReceipt")
	InvalidBody := _DriverFuncBody("_OutputHostInvalidReceipt")
	ResolveBody := _DriverFuncBody("OutputHostResolve")
	DispatchBody := _DriverFuncBody("HSE_DispatchMatch")
	for Body in [MetadataBody, TitleBody, ValidBody, InvalidBody,
			ResolveBody, DispatchBody]
		AssertTrue(Body != "", "every audited production function must be readable")
	AssertEqual(0, _OHRSO_Count(MetadataBody, "WinGetTitle("),
		"cached metadata must exclude mutable window titles")
	AssertEqual(1, _OHRSO_Count(MetadataBody,
		"_WIReadProcessIdentityCached(Pid)"),
		"the production metadata port must call the retained PID identity helper "
		. "instead of a removed function hidden by injected test ports (AHK-074)")
	AssertEqual(1, _OHRSO_Count(MetadataBody,
		"GetWindowThreadProcessId"),
		"metadata acquisition must still bind the supplied HWND to the expected PID "
		. "before consulting the process cache")
	AssertTrue(InStr(TitleBody, "_WIReadTitleBounded(") > 0,
		"title routing must delegate to the bounded WindowInfo primitive")
	AssertTrue(InStr(ValidBody, '"Valid", true') > 0
		&& InStr(InvalidBody, '"Valid", false') > 0
		&& InStr(ResolveBody, '"focus_changed"') > 0,
		"the resolver must publish a typed receipt and reject mixed identities")
	AssertEqual(2, _OHRSO_Count(DispatchBody, "OutputHostResolve(_HSE_OutputHostNeedsTitle)"),
		"normal and raw dispatch must each acquire exactly one receipt with the canonical title policy")
	AssertEqual(0, _OHRSO_Count(DispatchBody, "HostSnapshot"),
		"terminal ownership must reuse the dispatch receipt")
}
Test("output host: resolver and dispatch own one bounded receipt (ahk-002)",
	_OHRSO_ResolverAndDispatchOwnBoundedReceipts)
