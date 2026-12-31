; tests/unit/hotstrings/engine/expander/test_typed_sum_offer.ahk

; ==============================================================================
; MODULE: Typed Sum On Offer
; DESCRIPTION:
; hotstrings.typed_sums at "offer": « = » after a sum types nothing, the bubble
; shows the result, Tab types it and Backspace takes it back. Anything else typed,
; a bubble gone, a private text or a prediction on screen leaves Tab alone.
; The screen is the one of test_typed_sum.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; Draws what is on offer now, as the watcher's render does.
_TSO_Draw() {
	global _PrefixContentGeneration, _PrefixInputContextGeneration, _TypedSumOffer
	Items := TypedSumOffer_Items(_PrefixContentGeneration, _PrefixInputContextGeneration)
	if IsObject(Items)
		AssertTrue(LocalOffer_Presented(_TypedSumOffer, Items, {}))
	return Items
}

; Runs Body(Screen) where the setting offers and the bubble stays on screen.
_TSO_With(Body, Options := Map()) {
	Run(Screen) {
		global _TypedSumOffer, UI_LLM_HINT_ACCEPT_KEY
		SavedKey := UI_LLM_HINT_ACCEPT_KEY
		UI_LLM_HINT_ACCEPT_KEY := "tab"
		_TypedSumOffer.SurfaceFn := (Token) => true
		try Body.Call(Screen)
		finally UI_LLM_HINT_ACCEPT_KEY := SavedKey
	}
	Options["mode"] := "offer"
	_TypedSumWith(Run, Options)
}

_TSO_Taken() {
	Check(Screen) {
		global HSE_Buffer, _HSE_FireLogQueue
		AssertEqual("12 + 30 =", Screen.Type("12 + 30 ="), "nothing is typed by itself")
		AssertFalse(TypedSumOffer_Visible(), "a result nobody drew yet cannot be taken")
		Items := _TSO_Draw()
		AssertEqual("42", Items[1].Text, "shown without the space it is typed with")
		AssertTrue(TypedSumOffer_Visible())
		AssertTrue(TypedSumOffer_TryAccept(), "the key press is consumed")
		AssertEqual("12 + 30 = 42", Screen.Apply())
		AssertEqual("12 + 30 = 42", HSE_Buffer)
		AssertEqual(0, _HSE_FireLogQueue.Length, "a result is no hotstring use")
		AssertFalse(TypedSumOffer_TryAccept(), "it is taken once")
		AssertEqual("", _TSO_Draw(), "nor shown again")
		AssertEqual("12 + 30 =", Screen.Backspace(), "Backspace takes it back")
	}
	_TSO_With(Check)
}
Test("(typed-sum-offer) Tab types the result on screen, once", _TSO_Taken)

_TSO_LetGo() {
	Check(Screen) {
		global HSE_Buffer, _TypedSumOffer, _PrefixContentGeneration, HSE_PrivateAncestry
		Screen.Type("12+30="), _TSO_Draw()
		Screen.Type("x")
		AssertFalse(TypedSumOffer_Visible(), "another key was typed")
		AssertEqual("", _TSO_Draw())
		HSE_Buffer := "1+1=", TypedSum_Spec("="), _TSO_Draw()
		AssertTrue(TypedSumOffer_Visible(), "control")
		_PrefixContentGeneration += 1
		AssertFalse(TypedSumOffer_Visible(), "the watched word changed")
		_TSO_Draw()
		_TypedSumOffer.SurfaceFn := (Token) => false
		AssertFalse(TypedSumOffer_Visible(), "the bubble left the screen")
		_TypedSumOffer.SurfaceFn := (Token) => true
		AssertTrue(LocalOffer_Drop(_TypedSumOffer), "the watcher hides it")
		AssertFalse(LocalOffer_Drop(_TypedSumOffer))
		AssertFalse(TypedSumOffer_Visible())
		HSE_PrivateAncestry := "1+1="
		AssertEqual("", _TSO_Draw(), "a private text shows no result")
		HSE_PrivateAncestry := ""
		_HUI_With([[LLM_TooltipOwnsSurface, () => true]], () => AssertEqual("", _TSO_Draw(), "a prediction is on screen"))
		AssertTrue(IsObject(_TSO_Draw()), "control")
	}
	_TSO_With(Check)
}
Test("(typed-sum-offer) anything else lets the result go", _TSO_LetGo)

_TSO_OneKeyPress() {
	Check(Screen) {
		global _TypedSumOffer
		AssertFalse(LocalOffer_ClaimTabKeyDown(_TypedSumOffer), "a plain Tab is the application's")
		Screen.Type("12+30="), _TSO_Draw()
		AssertTrue(LocalOffer_ClaimTabKeyDown(_TypedSumOffer), "the key-down before the hotkey")
		AssertTrue(TypedSumOffer_TryAccept())
		Screen.Apply()
		AssertFalse(LocalOffer_ClaimTabKeyDown(_TypedSumOffer), "that key-down was already claimed")
		Screen.Type(" et : 1+1="), _TSO_Draw()
		AssertTrue(TypedSumOffer_TryAccept(), "the hotkey before the key-down")
		AssertTrue(LocalOffer_ClaimTabKeyDown(_TypedSumOffer))
		AssertFalse(LocalOffer_ClaimTabKeyDown(_TypedSumOffer))
		AssertEqual("12+30=42 et : 1+1=2", Screen.Apply())
	}
	_TSO_With(Check)
}
Test("(typed-sum-offer) the watcher and the hotkey see one key press", _TSO_OneKeyPress)

_TSO_Refused() {
	Check(Screen) {
		global _TypedSumOffer
		Screen.Type("12+30="), _TSO_Draw()
		_HUI_With([[HSE_DispatchMatch, (Args*) => false]], () => AssertFalse(TypedSumOffer_TryAccept(), "Tab keeps its own action"))
		AssertFalse(_TypedSumOffer.TabClaimed)
		AssertEqual("12+30=", Screen.Apply())
		Screen.Type(" 1+1="), _TSO_Draw()
		_HUI_With([[HSE_DispatchMatch, (Args*) => Map("Pending", true)]], () => AssertTrue(TypedSumOffer_TryAccept(), "sent later"))
	}
	_TSO_With(Check)
}
Test("(typed-sum-offer) a result that cannot be typed", _TSO_Refused)
