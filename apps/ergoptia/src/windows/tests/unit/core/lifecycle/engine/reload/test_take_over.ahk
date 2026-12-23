; tests/unit/core/lifecycle/engine/reload/test_take_over.ahk

; ==============================================================================
; MODULE: Reload Take-Over Tests
; DESCRIPTION:
; What only one driver may own starts at one instant of the boot, whichever step
; asks for it. These tests hold the order, the single take-over and a failure's way
; out; test-ahk-reload-prepared-boot.cjs holds what the real boot leaves behind the
; call.
; ==============================================================================

#Requires AutoHotkey v2.0

_RTO_OwnersWaitThenStartInTheirOrder() {
	State := ReloadTakeOverNew(), Started := []
	ReloadTakeOver_Own(() => Started.Push("mutex"), State)
	ReloadTakeOver_Own(() => (Started.Push("log"),
		ReloadTakeOver_Own(() => Started.Push("log purge"), State)), State)
	ReloadTakeOver_Own(() => Started.Push("tray"), State)
	AssertEqual(0, Started.Length, "nothing may start before the take-over")
	Assert(ReloadTakeOver("prepared", State), "the first call takes over")
	AssertEqual("mutex,log,tray,log purge", _RTO_Join(Started),
		"the owners must start in the order the boot named them")
	ReloadTakeOver_Own(() => Started.Push("hook"), State)
	AssertEqual("hook", Started[5], "after the take-over an owner starts where it is written")
}
Test("reload take-over: owners wait, then start in their order (reload-handover)",
	_RTO_OwnersWaitThenStartInTheirOrder)

_RTO_OnlyTheFirstCallCounts() {
	State := ReloadTakeOverNew(), Starts := 0, Nested := unset
	ReloadTakeOver_Own(() => (Starts += 1, Nested := ReloadTakeOver("inside", State)), State)
	Assert(ReloadTakeOver("migration", State), "the first call takes over")
	Assert(!Nested, "an owner that asks again must not start the owners twice")
	Assert(!ReloadTakeOver("prepared", State), "a later call does nothing")
	AssertEqual(1, Starts, "an owner starts once")
	AssertEqual("migration", State["reason"], "the log must name what ended the preparation")
}
Test("reload take-over: only the first call counts and names the reason (reload-handover)",
	_RTO_OnlyTheFirstCallCounts)

_RTO_AFailingOwnerEndsTheBoot() {
	State := ReloadTakeOverNew(), Started := []
	ReloadTakeOver_Own(_RTO_Refuse, State)
	ReloadTakeOver_Own(() => Started.Push("hook"), State)
	Message := ""
	try ReloadTakeOver("prepared", State)
	catch as Err
		Message := Err.Message
	AssertEqual("refused", Message, "the refusal must reach the boot")
	AssertEqual(0, Started.Length, "no later owner may start without the one before it")
}
Test("reload take-over: a failing owner stops the ones after it (reload-handover)",
	_RTO_AFailingOwnerEndsTheBoot)

_RTO_AnExemptHotkeyWaitsForTheTakeOver() {
	State := ReloadTakeOverNew(), Calls := []
	HotkeyFn := (Name, Callback, Options) => Calls.Push(Name . " " . Options)
	HotIfFn := (Criterion := "none") => Calls.Push("if " . Criterion)
	ReloadTakeOver_BindExempt("SC01C", (*) => 0, "I3", "paused", HotkeyFn, HotIfFn, State)
	AssertEqual("if paused,SC01C I3,if none", _RTO_Join(Calls),
		"beside the previous driver, no hotkey may work while suspended")
	Calls := []
	ReloadTakeOver("prepared", State)
	AssertEqual("if paused,SC01C I3 S,if none", _RTO_Join(Calls), "the take-over exempts the same hotkey")
	Calls := []
	ReloadTakeOver_BindExempt("SC01D", (*) => 0, "I2", "held", HotkeyFn, HotIfFn, State)
	AssertEqual("if held,SC01D I2 S,if none", _RTO_Join(Calls), "an ordinary boot exempts it at once")
}
Test("reload take-over: a hotkey that works while suspended waits for it (reload-handover-exempt-hotkeys)",
	_RTO_AnExemptHotkeyWaitsForTheTakeOver)

_RTO_Refuse() {
	throw Error("refused")
}

_RTO_Join(Items) {
	Text := ""
	for Item in Items
		Text .= (A_Index > 1 ? "," : "") . Item
	return Text
}
