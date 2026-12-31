; layouts/engine/keylayout/emulation_switch.ahk

; ==============================================================================
; MODULE: Emulated Layout Switch
; DESCRIPTION:
; Changes the emulated layout from a key, a gesture or a shortcut: the next or
; the previous one of the « Layout to emulate » menu, the one used before, or a
; given one. The Windows twin of common/layouts/engine/emulation/switch.lua,
; which says why it walks the catalogue's order: both replay
; common/tests/corpus/layouts/emulation_switch_vectors.json.
;
; The menu's own route makes the change: the choice is written, then the driver
; hands over to a successor that types the new layout, without losing a press.
; The notice is shown as the hand-over starts, in place of « Reloading… ».
; ==============================================================================

#Requires AutoHotkey v2.0




; The choice of an id the user can emulate now, "" when there is none.
_EmulationSwitch_Offered(Catalogue, Id) {
	for Choice in Catalogue
		if (Choice["value"] == Id)
			return Choice["download_first"] ? "" : Choice
	return ""
}

/**
 * The layouts « next » and « previous » walk.
 * @param {Array} Catalogue Maps { value, label, download_first }, « None » first.
 * @param {String} Current The choice in force, "none" when nothing is emulated.
 * @param {Array} Recents The layouts chosen last.
 * @returns {Array} « None » and the menu's quick choices, in the catalogue's order.
 */
EmulationSwitch_Ring(Catalogue, Current, Recents) {
	Kept := Map("none", true)
	for Id in EmulationRecents_Quick(Current == "none" ? "" : Current, Recents,
			(Id) => _EmulationSwitch_Offered(Catalogue, Id) is Map)
		Kept[Id] := true
	Choices := []
	for Choice in Catalogue
		if Kept.Has(Choice["value"])
			Choices.Push(Choice)
	return Choices
}

/**
 * The layout a request changes to.
 * @param {String} Request "next", "previous", "last" or "given".
 * @param {Array} Catalogue As EmulationSwitch_Ring takes it.
 * @param {String} Current The choice in force.
 * @param {Array} Recents The layouts chosen last.
 * @param {String} Id The layout a "given" request names.
 * @param {VarRef} Refusal Why nothing changes: "alone" when there is no other
 *   layout, "absent" when the given one cannot be emulated.
 * @returns {Map|String} The choice, "" when nothing changes.
 */
EmulationSwitch_Target(Request, Catalogue, Current, Recents, Id := "", &Refusal := "") {
	Refusal := ""
	switch Request, true {
		case "given":
			Choice := _EmulationSwitch_Offered(Catalogue, Id)
			Refusal := (Choice is Map) ? "" : "absent"
			return Choice
		case "last":
			for Recent in Recents {
				Choice := Recent == Current ? "" : _EmulationSwitch_Offered(Catalogue, Recent)
				if (Choice is Map)
					return Choice
			}
			if (Current !== "none")
				return _EmulationSwitch_Offered(Catalogue, "none")
			Refusal := "alone"
			return ""
		case "next", "previous":
			Ring := EmulationSwitch_Ring(Catalogue, Current, Recents)
			if (Ring.Length < 2) {
				Refusal := "alone"
				return ""
			}
			Step := Request == "next" ? 1 : Ring.Length - 1
			for Position, Choice in Ring
				if (Choice["value"] == Current)
					return Ring[Mod(Position - 1 + Step, Ring.Length) + 1]
			throw Error("The layout in force is missing from its own menu.", -1, Current)
	}
	throw ValueError("Unknown emulated layout request.", -1, Request)
}

/**
 * Whether a stored binding value names a layout: syntax only, an uninstalled
 * layout is refused when the action runs.
 * @param {Any} Value
 * @returns {Boolean}
 */
EmulationSwitch_IdIsValid(Value) => (Value is String) && (Value == "none" || LayoutRegistry_IsValidId(Value))

/**
 * Changes the emulated layout and says which one is now in force.
 * @param {String} Request "next", "previous", "last" or "given".
 * @param {String} Id The layout a "given" request names.
 * @param {Map} Ports "catalogue" () -> Array, "current" () -> String, "recents" () -> Array,
 *   "choose" (Id) -> Boolean and "notify" (Text, Level); the menu's own by default.
 * @returns {Boolean} Whether the asked layout is in force or on its way.
 */
EmulationSwitch_Run(Request, Id := "", Ports := 0) {
	if !(Ports is Map)
		Ports := _LAY_EmulationSwitchPorts()
	Current := Ports["current"].Call()
	Choice := EmulationSwitch_Target(Request, Ports["catalogue"].Call(), Current, Ports["recents"].Call(), Id, &Refusal)
	if !(Choice is Map) {
		Ports["notify"].Call(t(Refusal == "alone" ? "notify.emulated_layout_alone" : "notify.emulated_layout_absent"), "warning")
		return false
	}
	; The menu's route tells its own refusal.
	if (Choice["value"] !== Current) && !Ports["choose"].Call(Choice["value"])
		return false
	Ports["notify"].Call(LabelValue(t("onboarding.layout.emulated_layout"), Choice["label"]), "info")
	return true
}

/**
 * The action that changes to the layout its binding names.
 * @param {String} BindingId
 * @returns {Boolean}
 */
EmulationSwitch_RunBinding(BindingId) {
	Value := GestureGetActionParameter(BindingId, "emulated_layout_choose")
	if EmulationSwitch_IdIsValid(Value)
		return EmulationSwitch_Run("given", Value)
	LoggerWarn("Layout", "emulated_layout_choose ignored for binding '{1}': no valid layout is stored.", BindingId)
	return false
}
