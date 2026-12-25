; tests/unit/menu/engine/manifest/test_manifest_menu_frame_withdrawal_behaviour.ahk

; ==============================================================================
; MODULE: Manifest Menu Frame Withdrawal Behaviour Tests
; DESCRIPTION:
; What a provider changes while its frame is being published makes the renderer
; publish nothing and keep no command of the staged leaf. The frame fixture is
; the data frames file's, the menu fixture the row data file's.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ Withdrawal =======
; =============================
; =============================

; Appends one frame whose provider runs Meddle, and returns "added:admitted:menu".
_MMFW_After(Meddle, Restore) {
	Target := Menu(), Target.Add("first", (*) => 0)
	Provider() {
		Meddle.Call(Target)
		return _MMFR_LeafRows()
	}
	Added := "unset", Admitted := "unset"
	try Added := MenuRenderer_AppendFrameData(Target, "m", "slot", _MMFR_Binding(Provider), , , &Admitted)
	finally Restore.Call(Target)
	Text := Added . ":" . Admitted . ":" . _MMFX_Native(Target)
	MenuDispatcher_PruneMenu(Target)
	return Text
}

_MMFW_Destination(Root) {
	Keep := (*) => 0
	Refused := "0:0:first|"
	AssertEqual("0:0:first/c|", _MMFW_After((T) => T.Check("first"), Keep), "a tick changed by the provider")
	AssertEqual("0:0:first/g|", _MMFW_After((T) => T.Disable("first"), Keep), "a greying changed by the provider")
	AssertEqual("0:0:renamed|", _MMFW_After((T) => T.Rename("first", "renamed"), Keep))
	for Name in ["Add", "SetIcon", "Handle"]
		AssertEqual(Refused, _MMFW_After(((N) => (T) => T.DefineProp(N, {Value: 1}))(Name),
			((N) => (T) => T.DeleteProp(N))(Name)), "a destination hiding its own " . Name)
}
Test("manifest withdrawal: a provider that touches the destination publishes nothing",
	() => _MMFX_With(_MMFR_Root(), _MMFX_Strings(), _MMFW_Destination))

_MMFW_Registries(Root) {
	global _MenuDispatchCallbacks, _MenuDispatchTokens, _MenuDispatchOwnerHandles
	global _MenuDispatchLastFire, _MenuDispatchClickSequences, _MenuDispatcherEpoch
	Keep := (*) => 0
	Saved := [_MenuDispatchCallbacks, _MenuDispatchLastFire, _MenuDispatcherEpoch]
	Refused := "0:0:first|"
	AssertEqual(Refused, _MMFW_After((*) => _MenuDispatchLastFire := Saved[2].Clone(),
		(*) => _MenuDispatchLastFire := Saved[2]), "a registry replaced by the provider")
	AssertEqual(Refused, _MMFW_After((*) => _MenuDispatcherEpoch += 1, (*) => _MenuDispatcherEpoch := Saved[3]),
		"a dispatcher reset by the provider")
	AssertEqual(Refused, _MMFW_After((*) => Saved[2].Extra := 1, (*) => Saved[2].DeleteProp("Extra")),
		"a registry that gained a property")
	AssertEqual(Refused, _MMFW_After((*) => Root.Extra := 1, (*) => Root.DeleteProp("Extra")),
		"a manifest root that gained a property")
	AssertEqual("1:1:first|-|R&&D/s|", _MMFW_After(Keep, Keep), "an untouched provider publishes")
}
Test("manifest withdrawal: a provider that replaces a dispatch owner publishes nothing",
	() => _MMFX_With(_MMFR_Root(), _MMFX_Strings(), _MMFW_Registries))

_MMFW_Merged(Root) {
	global _MenuDispatchCallbacks
	Target := Menu(), Target.Add("first", (*) => 0)
	One := (*) => 1, Two := (*) => 2
	Rows := [Map("label", "a", "action", One), Map("label", "A", "action", Two)]
	AssertThrows(() => MenuRenderer_AppendFrameData(Target, "m", "slot", _MMFR_Binding(() => Rows), , , &Admitted),
		"two captions that share one native item")
	AssertEqual("first|", _MMFX_Native(Target))
	for _, Callback in _MenuDispatchCallbacks
		AssertFalse(Callback == One || Callback == Two, "no command of the staged leaf is kept")
}
Test("manifest withdrawal: a refused staged leaf releases its commands",
	() => _MMFX_With(_MMFR_Root(), _MMFX_Strings(), _MMFW_Merged))

_MMFW_Release(Root) {
	global _MenuDispatchCallbacks, _MenuDispatchTokens, _MenuDispatchOwnerHandles
	global _MenuDispatchLastFire, _MenuDispatchClickSequences
	Child := Menu(), Mine := (*) => 1, Other := (*) => 2
	RegisterMenuItem(Child, "mine", Mine), RegisterMenuItem(Child, "other", Other)
	Handle := Child.Handle
	MineId := TrayMenuHandleItemId(Handle, 0), OtherId := TrayMenuHandleItemId(Handle, 1)
	Held := [_MenuDispatchCallbacks.Clone(), _MenuDispatchTokens.Clone(), _MenuDispatchOwnerHandles.Clone(),
		_MenuDispatchLastFire.Clone(), _MenuDispatchClickSequences.Clone()]
	try {
		_MR_FrameReleaseChild(Child, Handle, Held, [Mine], TrayMenuFrameNative, MenuDispatcher_PruneMenu)
		AssertEqual(0, TrayMenuHandleItemCount(Handle), "the staged rows are gone")
		AssertFalse(Held[1].Has(MineId), "its own command is retired")
		AssertFalse(Held[2].Has(MineId))
		AssertTrue(Held[1].Has(OtherId), "a command it did not stage is left alone")
		Swapped := Held.Clone(), Swapped[4] := []
		AssertThrows(() => _MR_FrameReleaseChild(Child, Handle, Swapped, [Mine], TrayMenuFrameNative,
			MenuDispatcher_PruneMenu), "a registry that is no map")
		Held[4].Extra := 1
		AssertThrows(() => _MR_FrameReleaseChild(Child, Handle, Held, [Mine], TrayMenuFrameNative,
			MenuDispatcher_PruneMenu), "a registry that gained a property")
	} finally MenuDispatcher_PruneMenu(Child)
}
Test("manifest withdrawal: releasing a staged leaf retires only its own commands",
	() => _MMFX_With(Map(), _MMFX_Strings(), _MMFW_Release))





; ===============================
; ===============================
; ======= 2/ Capabilities =======
; ===============================
; ===============================

_MMFW_CapabilityLogs(Root) {
	Root["capabilities"] := Map("bare", Map(), "text", "x", "eng", Map("reason_key", "k.missing"))
	Root["m"] := [Map("type", "toggle", "id", "sw", "i18n", "k.title", "checked_when", ["on"],
		"requires", ["undeclared", "bare", "text", "eng"])]
	MenuCapability_Register("eng", "t", _MMRD_Throw)
	Built := ""
	Text := _MMDG_Lines(() => Built := _MMFX_Native(MenuRenderer_Build("m", "Cat", Map(), , ,
		Map("sw", (*) => 0), Map("on", () => 1))))
	AssertEqual("Title/c|", Built, "a probe without an answer leaves the rows live")
	for Name in ["undeclared", "bare", "text"]
		AssertContains(Text, "'m' requires the undeclared capability '" . Name . "'")
	AssertContains(Text, "The 'eng' capability probe gave no answer (the reader failed) — 'm' stays live.")
}
_MMFW_WithCapabilities() {
	Table := _MenuCapabilityTable(), Probes := Table["probes"], Owners := Table["owners"]
	MenuCapability_ResetForTest()
	try _MMFX_With(Map(), _MMFX_Strings(), _MMFW_CapabilityLogs)
	finally Table["probes"] := Probes, Table["owners"] := Owners
}
Test("manifest withdrawal: an unanswerable capability is logged and gates nothing", _MMFW_WithCapabilities)
