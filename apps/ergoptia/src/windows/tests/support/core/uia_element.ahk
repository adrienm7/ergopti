; tests/support/core/uia_element.ahk

; ==============================================================================
; MODULE: Scripted UI Automation
; DESCRIPTION:
; What the probe worker's tests put in place of the UI Automation library: a
; focused field holding a text the test chose, a caret and a selection in it, and
; a box for each of its characters.
;
; FEATURES & RATIONALE:
; 1. The runner loads no UI Automation library, and no real field answers the
;    same way twice, so the field is a text with positions.
; 2. A collapsed range answers no box, as Chromium does, unless the test gives it
;    one: the worker's fallbacks are reached on their real condition.
; ==============================================================================

#Requires AutoHotkey v2.0

; A range of the field's text, with the calls the worker makes on it.
class ScriptedUiaRange {
	__New(Field, First, Last) {
		this.Field := Field, this.First := First, this.Last := Last
	}

	Clone() => ScriptedUiaRange(this.Field, this.First, this.Last)

	; Endpoint 0 is the start and 1 the end; the answer counts what was moved.
	MoveEndpointByUnit(Endpoint, Unit, Count) {
		if Unit != 0
			throw ValueError("only characters are counted", -1, Unit)
		Name := Endpoint == 0 ? "First" : "Last"
		Was := this.%Name%
		this.%Name% := Max(0, Min(StrLen(this.Field.Text), Was + Count))
		return this.%Name% - Was
	}

	MoveEndpointByRange(Endpoint, Other, OtherEndpoint) {
		this.%Endpoint == 0 ? "First" : "Last"% := OtherEndpoint == 0 ? Other.First : Other.Last
	}

	GetText(Limit) {
		Length := this.Last - this.First
		this.Field.Limits.Push(Limit)
		return SubStr(this.Field.Text, this.First + 1, Limit < 0 ? Length : Min(Limit, Length))
	}

	GetBoundingRectangles() {
		if this.First == this.Last
			return this.Field.CaretBoxes
		Boxes := []
		Loop this.Last - this.First
			Boxes.Push(this.Field.BoxOf(this.First + A_Index))
		return Boxes
	}
}

; A focused field. Every character is 9 pixels wide and 18 high, 10 pixels after
; the one before, from 400,300; a line feed starts the next line, 20 pixels lower.
class ScriptedUiaField {
	__New(Text := "", First := 0, Last := First) {
		this.Text := Text, this.First := First, this.Last := Last
		this.Caret := Last
		this.CaretBoxes := []
		this.Limits := []
		this.Asked := []
		this.HasText := true
		this.HasSelection := true
		this.IsSecret := false
		this.RuntimeId := "42.7"
	}

	IsTextPatternAvailable => this.HasText

	BoundingRectangle {
		get {
			this.Asked.Push("element")
			return {l: 10, t: 20, r: 1010, b: 820}
		}
	}

	BoxOf(Position) {
		Left := 400, Top := 300
		Loop Parse SubStr(this.Text, 1, Position - 1)
			if A_LoopField == "`n"
				Left := 400, Top += 20
			else
				Left += 10
		return {x: Left, y: Top, w: 9, h: 18}
	}

	GetCurrentPropertyValue(Property) {
		if Property != ScriptedUia.Property.IsPassword
			throw ValueError("only the password property is read", -1, Property)
		return this.IsSecret
	}

	; The library accepts a pattern's name or its number.
	GetPattern(Pattern) {
		if Pattern == ScriptedUia.Pattern.Text2 {
			this.Asked.Push("caret")
			return {GetCaretRange: (*) => ScriptedUiaRange(this, this.Caret, this.Caret)}
		}
		if Pattern != ScriptedUia.Pattern.Text && Pattern != "Text"
			throw ValueError("an unknown pattern", -1, Pattern)
		this.Asked.Push("selection")
		return {GetSelection: (*) => this.HasSelection ? [ScriptedUiaRange(this, this.First, this.Last)] : []}
	}
}

; The library's names, and the elements it answers.
class ScriptedUia {
	static Pattern := {Text: 10014, Text2: 10024}
	static TextUnit := {Character: 0}
	static TextPatternRangeEndpoint := {Start: 0, End: 1}
	static Property := {IsPassword: 30019, ClassName: 30012, AutomationId: 30011, ValueValue: 30045, ControlType: 30003}
	static Type := {Document: 50030}
	static CreatePropertyCondition(Property, Value) => Property . "=" . Value
	static CreateOrCondition(Left, Right) => Left . "|" . Right
}

; Runs Fn while the library answers the test's field.
; @param Field {ScriptedUiaField} The focused element, or a function returning it.
; @param Fn {Func}
; @returns {Any} What Fn returned.
ScriptedUia_With(Field, Fn) {
	global UIA
	Had := IsSet(UIA)
	if Had
		Saved := UIA
	ScriptedUia.DefineProp("GetFocusedElement", {Call: (*) => Field is Func ? Field() : Field})
	UIA := ScriptedUia
	try
		return Fn.Call()
	finally {
		ScriptedUia.DeleteProp("GetFocusedElement")
		UIA := Had ? Saved : unset
	}
}
