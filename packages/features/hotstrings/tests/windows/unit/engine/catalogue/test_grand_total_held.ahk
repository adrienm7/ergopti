; tests/unit/hotstrings/engine/catalogue/test_grand_total_held.ahk

; ==============================================================================
; MODULE: The Total Of The Menu Is Kept Without Interruption
; DESCRIPTION:
; The total is kept only when nothing changed the hotstrings during the count. A change
; between that check and the write would be followed by the old total, shown until the
; next one: no other thread may run there.
; ==============================================================================

#Requires AutoHotkey v2.0

; Notes, as it is replaced, whether another thread could have run.
class _GTH_Replaced {
	static Held := []
	__Delete() => _GTH_Replaced.Held.Push(A_IsCritical ? 1 : 0)
}

_GTH_HeldWhileKept() {
	Body() {
		global Features, HotstringCategoriesStd, HotstringCategoriesErgopti, ScriptInformation, _HS_GrandTotalCache
		HotstringCategoriesStd := [], HotstringCategoriesErgopti := []
		Features := Map("hotstrings", Map()), ScriptInformation := Map()
		_GTH_Replaced.Held := []
		; The last count of the total leaves in its place a value that notes its end.
		Count(*) {
			global _HS_GrandTotalCache
			_HS_GrandTotalCache := _GTH_Replaced()
			return 5
		}
		Fakes := _HMF_Fakes(Map())
		Fakes.Push([HotstringsLanguageCategories, () => []], [PersonalFileControls, "ActiveCount", () => 100], [HotstringExtensions_Count, Count])
		_HS_InvalidateCaches()
		AssertEqual(105, _HUI_With(Fakes, _HS_ComputeGrandTotal))
		AssertEqual(105, _HS_GrandTotalCache, "the total is kept")
		AssertExact("1", _HUI_Join(_GTH_Replaced.Held), "no other thread runs while it is kept")
		AssertEqual(0, A_IsCritical, "the hold is given back")
	}
	_HMF_WithMenu(Body)
}
Test("hotstrings total: no thread runs between its check and its keeping (total-held)", _GTH_HeldWhileKept)
