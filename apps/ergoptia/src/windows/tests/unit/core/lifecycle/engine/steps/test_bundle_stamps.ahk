; tests/unit/core/lifecycle/engine/steps/test_bundle_stamps.ahk

; ==============================================================================
; MODULE: Release Stamp Placeholder Tests
; DESCRIPTION:
; A source run holds, unstamped, the placeholders the release pipeline replaces
; (the Windows build action). A release stamps nothing over a placeholder
; that changed, and only the build year's step refuses to go on without it.
; ==============================================================================

#Requires AutoHotkey v2.0

_TBSP_ASourceRunIsUnstamped() {
	global BUNDLE_BUILD_YEAR, BUNDLE_RELEASE_URL, BUNDLE_CHANNEL
	AssertEqual("__BUNDLE_BUILD_YEAR__", BUNDLE_BUILD_YEAR)
	AssertEqual("__BUNDLE_RELEASE_URL__", BUNDLE_RELEASE_URL)
	AssertEqual("__BUNDLE_CHANNEL__", BUNDLE_CHANNEL)
}
Test("bundle: a source run holds the placeholders the release stamps (bundle-stamps)", _TBSP_ASourceRunIsUnstamped)
