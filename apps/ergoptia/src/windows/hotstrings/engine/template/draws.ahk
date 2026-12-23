; hotstrings/engine/template/draws.ahk

; ==============================================================================
; MODULE: Template Choices And Category Draws
; DESCRIPTION:
; Runs the template entries that do not render their own text: an entry with
; several results in choose mode shows them in a list at the caret,
; `{palette:#category}` opens the palette on a category, and `{random:#category}`
; draws one of its hotstrings at once. The category rules are those of
; _shared/hotstrings/engine/template/draws.lua, whose header explains them.
;
; FEATURES & RATIONALE:
; 1. The same gate as any template: a paused driver, a password field or a focus
;    that moved refuses before a window opens.
; 2. The trigger is erased only when the chosen text is typed; a window closed
;    without a choice types the held end key alone, so the line is what the user
;    typed. An Enter given to a chat at once would send the message too early.
; 3. The chosen result is then an ordinary run: its values are read once it is
;    chosen, in the field the trigger was typed in.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\results.ahk





; ===============================
; ===============================
; ======= 1/ The category =======
; ===============================
; ===============================

; The palette rows a category names: by its id, its name or a section, in any
; letter case.
; @param {Map} Catalogue { entries, records } from HotstringPalette_Catalogue.
; @param {String} Category The text after the #.
; @returns {Array} The matching rows, in the palette's order.
HsTplCategoryRows(Catalogue, Category) {
	Wanted := StrLower(Category)
	Rows := []
	for Entry in Catalogue["entries"] {
		for Name in [Entry["category"], Entry["category_label"], Catalogue["records"][Entry["id"]]["section"]] {
			if (StrLower(Name) == Wanted) {
				Rows.Push(Entry)
				break
			}
		}
	}
	return Rows
}

; Draws one row, never the last one drawn when there is another. The last is
; remembered by its trigger on the compiled entry, only when Typed is called.
; @param {Map} Compiled The compiled draw.
; @param {Array} Rows At least one row.
; @param {Func} RandomSource (Low, High) -> integer, inclusive.
; @param {Func} Typed Set to a Func to call once the text landed.
; @returns {Map}
HsTplTakeRow(Compiled, Rows, RandomSource, &Typed) {
	Last := 0
	for Index, Row in Rows {
		if (Row["trigger"] == Compiled.Get("last", ""))
			Last := Index
	}
	Drawn := Rows[HsTplDrawResult(Rows.Length, Last, RandomSource)]
	Typed := () => Compiled["last"] := Drawn["trigger"]
	return Drawn
}

; Whether an entry is run by this module.
; @param {Map} Compiled A compiled entry.
; @returns {Boolean}
HsTplAsks(Compiled) {
	return IsObject(Compiled["draw"]) || Compiled.Get("pick", "") == "choose"
}





; ==========================
; ==========================
; ======= 2/ The run =======
; ==========================
; ==========================

/**
 * One fired entry whose text is picked by the user or drawn from a category.
 * Ports, besides those of HsTplExpansion: "palette" (Map: catalogue, open,
 * choose) and "back" (Func(Capture) -> whether its field has the focus again).
 */
class HsTplChoiceRun extends HsTplExpansion {
	; The entry itself, until a result is picked.
	Take(Compiled) {
		this.Entry := Compiled
		return Compiled
	}

	; The gate is open: finds what to type, or asks for it.
	Admitted() {
		if !IsObject(this.Entry["draw"])
			return this.Prefetch(this.PreviewRequirements(), ObjBindMethod(this, "Choose"))
		Category := this.Entry["draw"].category
		Catalogue := this.Ports["palette"]["catalogue"].Call()
		Rows := HsTplCategoryRows(Catalogue, Category)
		if !Rows.Length
			return this.Refuse("empty_category", Category)
		if (this.Entry["draw"].from == "random") {
			Row := HsTplTakeRow(this.Entry, Rows, this.Ports["random"], &Typed)
			this.MarkTyped := Typed
			return this.TypeRecord(Catalogue["records"][Row["id"]])
		}
		this.Wait((Chosen, Cancelled) => this.Ports["palette"]["open"].Call(
			Map("entries", Rows, "records", Catalogue["records"]), Chosen, Cancelled), "TypeRecord")
	}

	; What the previews of every result read: only values already in memory.
	PreviewRequirements() {
		Requirements := []
		for Result in this.Entry["results"]
			Requirements.Push(HsTplPreviewRequirements(this.Registry, Result)*)
		return Requirements
	}

	; The previews' values are in: shows the results at the caret. One a preview
	; refuses (an empty clipboard) shows its own text: choosing it says why.
	Choose(Values) {
		Env := this.EnvOf(Values)
		Lines := []
		for Index, Result in this.Entry["results"] {
			Preview := HsTplPreview(this.Registry, Result, Env)
			Lines.Push(Preview["ok"] ? Preview["text"] : this.Entry["texts"][Index])
		}
		this.Wait((Chosen, Cancelled) => this.Ports["palette"]["choose"].Call(Lines, Chosen, Cancelled), "TypeResult")
	}

	; Opens a window, then hands its answer to a method once the field is back.
	Wait(Open, Answer) {
		if Open.Call(ObjBindMethod(this, "Chosen", Answer), ObjBindMethod(this, "Declined")) {
			this.Outcome := "waiting"
			; What the user types next is another word.
			this.Ports["reset"].Call()
			return
		}
		LoggerWarn("HsTemplate", "A template hotstring was not expanded: its list could not open.")
		this.Declined()
	}

	Chosen(Answer, Choice) {
		if !this.Resume()
			return this.Cancel()
		this.%Answer%(Choice)
	}

	; No choice: the held key alone.
	Declined() {
		this.Done := true
		this.Outcome := "declined"
		if (this.Options["held"] != "" && this.Resume())
			this.Ports["retype"].Call(this.Options["held"])
	}

	; Whether the field of the trigger has the focus again; the run is then held to
	; the input from now on.
	Resume() {
		if !this.Ports["back"].Call(this.Capture)
			return false
		this.Capture := this.Ports["capture"].Call()
		this.Started := this.Ports["now_ms"].Call()
		return true
	}

	; Types a result of the entry like any template.
	TypeResult(Index) {
		this.Compiled := this.Entry["results"][Index]
		super.Admitted()
	}

	; Types a hotstring of the palette: its text, or the keystrokes it sends.
	TypeRecord(Record) {
		if Record["private"]
			this.Options["private"] := true
		Operation := Record["only_text"] ? Map("text", Record["output"]) : Map("send", Record["send"])
		this.TypeOut(Map("ok", true, "ops", [Operation], "commits", []))
	}
}
