; tests/meta/hotstrings/engine/prefix/test_onkeydown_tab_llm_feed_gap.ahk

; ==============================================================================
; MODULE: PrefixWatcher OnKeyDown LLM Flush-On-Nav Meta Test
; DESCRIPTION:
; Static source guard for finding `prefix-onkeydown-tab-llm-feed-gap`.
;
; The reset_on_nav contract requires the rolling LLM context buffer to flush
; when the user presses Enter (and Tab when no suggestion is accepted) so the
; next prediction starts fresh after a line break. On the PrefixWatcher hook
; path that flush lived in a trailing else-if that AHK could never reach,
; because the live Tab/Enter clause above it matched first and returned. The
; net effect: Enter never flushed the LLM bridge through this watcher.
;
; The current fix routes Tab/Enter through the shared ResetVKs branch and calls
; LLM_Bridge_FeedKeyDownIfActive(VK, true) there. This test verifies that live
; branch performs the bridge feed AND that
; LLM_Bridge_FeedKeyDownIfActive still routes 0x0D to a flush, so the Enter
; flush is wired end-to-end through the watcher.
;
; Meta-static because _OnPrefixKeyDown and LLM_Bridge_FeedKeyDownIfActive
; (ai/engine/bridge.ahk) are not both in the run_all include graph and
; have OS / tooltip side effects.
; ==============================================================================

#Requires AutoHotkey v2.0




; ==================================================
; ==================================================
; ======= 1/ Flush-on-nav wiring assertions ========
; ==================================================
; ==================================================

_PTLFG_EnterFlushReachesBridgeFromWatcher() {
	Seg := _DriverFuncBody("_OnPrefixKeyDown")
	ResetBranch := InStr(Seg, "else if KS_IsContextResetKey(VK)")
	KeyClass := _DriverFuncBody("KS_IsContextResetKey")
	Assert(KeyClass != "", "the canonical context-reset owner must exist")
	EnterEntry := InStr(KeyClass, "0x0D, true")
	; The branch leaves the word through its owner, which feeds the bridge.
	Leave := _DriverFuncBody("_PrefixLeaveOnKey")
	Assert(InStr(Leave, "LLM_Bridge_FeedKeyDownIfActive(VK, true)") > 0,
		"the owner of a key that leaves the word must feed the LLM bridge")
	BridgeFeed := InStr(Seg, "_PrefixLeaveOnKey(VK, IsArrow)", true, ResetBranch)
	CatchPos := InStr(Seg, "} catch", true, ResetBranch)
	Assert(ResetBranch > 0 and EnterEntry > 0 and KS_IsContextResetKey(0x0D),
		"Enter must remain enrolled in the live ResetVKs branch")
	Assert(BridgeFeed > ResetBranch and CatchPos > BridgeFeed,
		"Enter flush must preserve the I1-filtered physical provenance through the live ResetVKs branch; the dead trailing else-if can never run")
}
Test("PrefixWatcher: Enter flush reaches the LLM bridge via the watcher (prefix-onkeydown-tab-llm-feed-gap)", _PTLFG_EnterFlushReachesBridgeFromWatcher)

_PTLFG_BridgeMapsEnterToFlush() {
	Seg := _DriverFuncBody("LLM_Bridge_FeedKeyDownIfActive")
	Assert(Seg != "", "LLM_Bridge_FeedKeyDownIfActive must exist in llm_bridge.ahk")
	; The bridge entry point must still route Enter (0x0D) to a flush, otherwise
	; the watcher feeding it the VK would be a no-op.
	Assert(InStr(Seg, "0x0D") > 0 and InStr(Seg, "LLM_Bridge_OnFlush") > 0,
		"LLM_Bridge_FeedKeyDownIfActive must map 0x0D to LLM_Bridge_OnFlush so the Enter flush actually clears the rolling context")
}
Test("LLM bridge: FeedKeyDownIfActive maps Enter to a flush (prefix-onkeydown-tab-llm-feed-gap)", _PTLFG_BridgeMapsEnterToFlush)
