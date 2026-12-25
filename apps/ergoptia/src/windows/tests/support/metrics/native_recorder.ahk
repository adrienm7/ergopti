; tests/support/metrics/native_recorder.ahk

; ==============================================================================
; MODULE: Native Drawing Recorder
; DESCRIPTION:
; Stands for the GDI+ adapters of the WPM graph: writes down each call with its
; arguments, hands out numbered handles and refuses the call a test names.
; ==============================================================================

#Requires AutoHotkey v2.0

class NativeRecorder {
	; @param Refused {String} The call that answers status 7, "" for none. A create
	;   call that is refused still hands out its handle when KeepHandle is true.
	__New(Refused := "", KeepHandle := false) {
		this.Refused := Refused, this.KeepHandle := KeepHandle, this.Calls := [], this.Next := 100
	}

	__Call(Name, Params) {
		Refused := Name == this.Refused, Text := Name
		for Value in Params {
			if Value is VarRef {
				Handle := Refused && !this.KeepHandle ? 0 : ++this.Next
				%Value% := Handle
				Text .= " >" . Handle
			} else
				Text .= " " . NativeRecorder.Spell(Value)
		}
		this.Calls.Push(Text)
		return Refused ? 7 : 0
	}

	; Numbers in their shortest form, colours as they are, points as floats.
	static Spell(Value) {
		if Value is Buffer {
			Text := ""
			loop Value.Size // 4
				Text .= (A_Index > 1 ? "," : "") . Format("{:g}", NumGet(Value, (A_Index - 1) * 4, "Float"))
			return "[" . Text . "]"
		}
		return Value is Float ? Format("{:g}", Value) : IsObject(Value) ? Type(Value) : Value
	}

	; The calls since the last time, one a line.
	Take() {
		Text := ""
		for Call in this.Calls
			Text .= (A_Index > 1 ? "`n" : "") . Call
		this.Calls := []
		return Text
	}
}
