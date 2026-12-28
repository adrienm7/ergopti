; tests/unit/core/ui/windows/steps/test_layered_window_receipts.ahk

; ==============================================================================
; MODULE: Layered Window Receipts
; DESCRIPTION:
; What a frame owns: nothing when it begins, nothing once released, so nothing is
; given back twice; and the debts put back are not interrupted.
; ==============================================================================

#Requires AutoHotkey v2.0

_LWRC_Names := ["screen_dc", "memory_dc", "bitmap", "old_bitmap", "bitmap_selected"]

_LWRC_OwnsNothingAtFirst() {
	Receipt := _GRBitmapNewReceipt()
	for Name in _LWRC_Names
		AssertEqual(0, Receipt[Name], "a new frame holds no " . Name)
	AssertEqual(_LWRC_Names.Length, Receipt.Count)
}
Test("layered window: a new frame owns nothing (layered-window-receipts)", _LWRC_OwnsNothingAtFirst)

_LWRC_ReleasedOnce() {
	Native := _LWR_Native()
	Receipt := Map("screen_dc", 11, "memory_dc", 12, "bitmap", 13, "old_bitmap", 14, "bitmap_selected", true)
	AssertTrue(_GRBitmapRelease(Receipt, Native))
	AssertEqual("select:12:14 delete:13 deletedc:12 release:11", Native.Text())
	for Name in _LWRC_Names
		AssertEqual(0, Receipt[Name], "a released frame holds no " . Name)
	Native.Events := []
	AssertTrue(_GRBitmapRelease(Receipt, Native))
	AssertEqual("", Native.Text(), "nothing is given back twice")
}
Test("layered window: a frame is released once (layered-window-receipts)", _LWRC_ReleasedOnce)

; The list is watched while the refused debts go back to it.
_LWRC_DebtsPutBackWhole() {
	_LWR_NoDebt(_LWRC_DebtsPutBackWholeBody)
}
_LWRC_DebtsPutBackWholeBody() {
	global _GRBitmapCleanupDebt
	Kept := [], Uninterrupted := []
	Watched := { Length: 1, Push: (This, Receipt) => (Kept.Push(Receipt), Uninterrupted.Push(A_IsCritical != 0)) }
	Watch() {
		global _GRBitmapCleanupDebt := Watched
		return false
	}
	Receipt := _GRBitmapNewReceipt()
	Receipt["bitmap"] := 13
	_GRBitmapCleanupDebt := [Receipt]
	PreviousCritical := Critical("Off")
	try {
		AssertFalse(_GRBitmapDrainDebt({ DeleteObject: (*) => Watch() }), "a refused debt is still owed")
		AssertFalse(A_IsCritical, "the caller can be interrupted again")
	} finally Critical(PreviousCritical)
	AssertEqual(1, Kept.Length)
	AssertTrue(Kept[1] == Receipt)
	AssertTrue(Uninterrupted[1], "no other frame comes in between")
}
Test("layered window: refused debts are put back uninterrupted (layered-window-receipts)", _LWRC_DebtsPutBackWhole)
