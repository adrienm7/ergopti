; packages/features/keyboard/tests/windows/unit/engine/layers/test_layer_two_holders.ahk

; ==============================================================================
; MODULE: Layer Held by Two Keys
; DESCRIPTION:
; A pair whose hold is the navigation layer can be struck under a first key that
; holds the layer itself. The layer then ends with the last of the two keys.
;
; ROOT CAUSE ENCODED:
; The second key replaced the first as the layer's holder, and its release turned
; the layer off while the first key was still down: the next keys typed letters
; in the text instead of moving in it.
; ==============================================================================

#Requires AutoHotkey v2.0

; The layer as the driver reads it, then who holds it among Keys.
_LTH_State(Keys*) {
	global LayerEnabled, _TH_LayerOwner
	Holder := "nobody"
	for Index, Key in Keys
		if _TH_LayerOwner == Key
			Holder := "key " . Index
	return (LayerEnabled ? "on" : "off") . ", " . Holder
}

_LTH_Take(Count) {
	Keys := []
	loop Count {
		Keys.Push(TapHoldNewOwner())
		AssertTrue(ActivateLayer(Keys[A_Index]), "key " . A_Index . " takes the layer")
	}
	return Keys
}

_LTH_SecondReleasedFirst() {
	Body() {
		Keys := _LTH_Take(2)
		AssertTrue(DisableLayer(Keys[2]), "the second key's release is acknowledged")
		AssertEqual("on, key 1", _LTH_State(Keys*), "the first key still holds the layer")
		AssertTrue(DisableLayer(Keys[1]))
		AssertEqual("off, nobody", _LTH_State(Keys*), "its release ends it")
	}
	_NLH_With(Body)
}
Test("layer: a second key's release leaves the layer to the first (layer-two-holders)", _LTH_SecondReleasedFirst)

_LTH_FirstReleasedFirst() {
	Body() {
		Keys := _LTH_Take(2)
		AssertFalse(DisableLayer(Keys[1]), "a key under another one ends nothing")
		AssertEqual("on, key 2", _LTH_State(Keys*))
		AssertFalse(DisableLayer(Keys[1]), "nor when it answers again")
		AssertTrue(DisableLayer(Keys[2]))
		AssertEqual("off, nobody", _LTH_State(Keys*), "the layer is not given back to a released key")
	}
	_NLH_With(Body)
}
Test("layer: a first key released before the second is not given the layer back (layer-two-holders)", _LTH_FirstReleasedFirst)

_LTH_ThreeKeys() {
	Body() {
		Keys := _LTH_Take(3)
		DisableLayer(Keys[2])
		AssertTrue(DisableLayer(Keys[3]))
		AssertEqual("on, key 1", _LTH_State(Keys*), "the layer goes past a released key to the one that holds it")
		DisableLayer(Keys[1])
		Keys := _LTH_Take(2)
		Keys[1].Epoch -= 1
		AssertTrue(DisableLayer(Keys[2]))
		AssertEqual("off, nobody", _LTH_State(Keys*), "a key from before a teardown gets nothing back")
	}
	_NLH_With(Body)
}
Test("layer: only a key that still holds the layer gets it back (layer-two-holders)", _LTH_ThreeKeys)

_LTH_NothingBelow() {
	Body() {
		ActivateLayer()
		Keys := _LTH_Take(1)
		AssertTrue(DisableLayer(Keys[1]))
		AssertEqual("off, nobody", _LTH_State(Keys*), "a layer nobody held ends with the key")
	}
	_NLH_With(Body)
}
Test("layer: a layer without a first holder ends with the key (layer-two-holders)", _LTH_NothingBelow)

; A pair's action runs out of the layer, which comes back once it ends.
_LTH_ReleasedDuringAnAction() {
	Body() {
		Keys := _LTH_Take(2)
		_KeyCombinationRunOutOfLayer(() => (DisableLayer(Keys[2]),
			AssertEqual("off, key 1", _LTH_State(Keys*), "the action still runs out of the layer")))
		AssertEqual("on, key 1", _LTH_State(Keys*), "the layer comes back for the key that still holds it")
		_KeyCombinationRunOutOfLayer(() => DisableLayer(Keys[1]))
		AssertEqual("off, nobody", _LTH_State(Keys*), "and stays off when that one is released too")
	}
	_NLH_With(Body)
}
Test("layer: a key released during a pair's action leaves the layer to the first (layer-two-holders)", _LTH_ReleasedDuringAnAction)
