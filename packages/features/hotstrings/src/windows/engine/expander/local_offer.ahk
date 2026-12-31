; hotstrings/engine/expander/local_offer.ahk

; ==============================================================================
; MODULE: Local Offer
; DESCRIPTION:
; One text the driver itself offers in the preview bubble, that a bare Tab types:
; the completion of a word (dictionary/engine/layer.ahk) and the result of a sum
; (typed_sum.ahk).
;
; FEATURES & RATIONALE:
; 1. Each owner keeps its offer in a holder of its own: { Offer, TabClaimed,
;    TabKeyDownSeen, SurfaceFn = (Token) → whether the bubble is still on screen }.
; 2. Only a painted offer that still describes the text can be taken: without the
;    bubble, Tab keeps its own action.
; 3. The Tab hotkey and the watcher's key-down see the same press in an order that
;    changes: whichever comes second must not reset the buffers the first one read.
; ==============================================================================

#Requires AutoHotkey v2.0





; ============================
; ============================
; ======= 1/ On Screen =======
; ============================
; ============================

/**
 * A holder without an offer.
 * @returns {Object}
 */
LocalOffer_NewHolder() {
	return { Offer: 0, TabClaimed: false, TabKeyDownSeen: false, SurfaceFn: TooltipSurfaceTokenIsCurrent }
}

/**
 * Keeps an offer about the text of now and gives the preview row that shows it.
 * @param {Object} Holder
 * @param {Object} Offer What its owner needs once it is taken.
 * @param {Object} Row { Text, Trigger, Category }.
 * @param {Integer} ContentGeneration The watcher's content generation the render read.
 * @param {Integer} InputGeneration The input-context generation it read.
 * @returns {Array} The rows for TooltipShow.
 */
LocalOffer_Row(Holder, Offer, Row, ContentGeneration, InputGeneration) {
	global HSE_Buffer, UI_LLM_HINT_ACCEPT_KEY
	Offer.Buffer := HSE_Buffer
	Offer.ContentGeneration := ContentGeneration, Offer.InputGeneration := InputGeneration
	Offer.Surface := 0
	Holder.Offer := Offer
	Holder.TabKeyDownSeen := false
	return [{ Text: Row.Text, TriggerLabel: KeyNameComboLabel(UI_LLM_HINT_ACCEPT_KEY), Glyph: "",
		GlyphNameKey: "", ColorHex: "", DurationSec: 0, Trigger: Row.Trigger, Category: Row.Category,
		IsDimmed: false, IsPrivate: false, LocalOffer: Offer }]
}

/**
 * Records that the bubble showing an offer reached the screen (the watcher's
 * post-present callback). Only a painted offer can be taken.
 * @param {Object} Holder
 * @param {Array} Items The presented rows.
 * @param {Object} SurfaceToken The renderer's surface.
 * @returns {Boolean} True when the rows were the holder's offer.
 */
LocalOffer_Presented(Holder, Items, SurfaceToken) {
	if !(Items is Array) || !Items.Length
		return false
	Item := Items[1]
	if !IsObject(Item) || !Item.HasOwnProp("LocalOffer") || Item.LocalOffer !== Holder.Offer
		return false
	Holder.Offer.Surface := SurfaceToken
	return true
}

/**
 * Whether the offer is on screen and still describes the text.
 * @param {Object} Holder
 * @returns {Boolean}
 */
LocalOffer_IsVisible(Holder) {
	global HSE_Buffer, _PrefixContentGeneration, _PrefixInputContextGeneration
	; The Tab #HotIf evaluates this from the first message pump, before the
	; hotstring engine's includes have assigned the buffers it compares
	; (hotif-globals-boot-safe): no offer can be on screen then.
	if A_IsSuspended || !IsSet(HSE_Buffer) || !IsSet(_PrefixContentGeneration) || !IsSet(_PrefixInputContextGeneration)
		return false
	Offer := Holder.Offer
	return IsObject(Offer) && IsObject(Offer.Surface) && Holder.SurfaceFn.Call(Offer.Surface)
		&& Offer.ContentGeneration == _PrefixContentGeneration
		&& Offer.InputGeneration == _PrefixInputContextGeneration
		&& Offer.Buffer == HSE_Buffer
}

/**
 * Forgets the offer the watcher is hiding.
 * @param {Object} Holder
 * @returns {Boolean} True when there was one to hide.
 */
LocalOffer_Drop(Holder) {
	if !IsObject(Holder.Offer)
		return false
	Holder.Offer := 0
	return true
}





; ==========================
; ==========================
; ======= 2/ The Tab =======
; ==========================
; ==========================

/**
 * The watcher's key-down for Tab: true when this press takes the offer, so the
 * watcher keeps the buffers the acceptance reads (or already updated).
 * @param {Object} Holder
 * @returns {Boolean}
 */
LocalOffer_ClaimTabKeyDown(Holder) {
	if Holder.TabClaimed {
		Holder.TabClaimed := false
		return true
	}
	if !LocalOffer_IsVisible(Holder)
		return false
	Holder.TabKeyDownSeen := true
	return true
}

/**
 * Takes the visible offer out of its holder for the Tab press.
 * @param {Object} Holder
 * @returns {Object} The offer.
 */
LocalOffer_BeginAccept(Holder) {
	Offer := Holder.Offer
	Holder.Offer := 0
	if Holder.TabKeyDownSeen
		Holder.TabKeyDownSeen := false
	else
		Holder.TabClaimed := true
	return Offer
}

/**
 * Types the offer taken. It goes through the hotstring dispatcher, so every host
 * (atomic, terminal, Notepad) and the buffers follow as for an expansion.
 * @param {Object} Holder
 * @param {Object} Spec The transient Spec to dispatch.
 * @param {String} HideTag What hides the bubble, for the log.
 * @param {Func} OnTyped () → what its owner records once the text is there.
 * @returns {Boolean} True when the press is consumed.
 */
LocalOffer_Type(Holder, Spec, HideTag, OnTyped) {
	PreviousCritical := Critical("On")
	try {
		_PrefixCancelRender()
		TooltipHide(HideTag, true)
		Effect := 0
		Fired := HSE_DispatchMatch(Spec, "", &Effect)
		if (Fired is Map) && Fired.Has("Pending")
			return true
		if !Fired {
			LoggerWarn("PrefixWatcher", "The text on offer could not be typed ({1}); Tab keeps its own action.", HideTag)
			Holder.TabClaimed := false
			return false
		}
		_PrefixCommitPostFireEffect(Effect)
		OnTyped.Call()
		return true
	} finally Critical(PreviousCritical)
}
