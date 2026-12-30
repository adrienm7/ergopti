; tests/fixtures/diagnostics/notepad_fake_editor.ahk

; ==============================================================================
; MODULE: Fake Owned Editor
; DESCRIPTION:
; A real window of class « RichEditD2DPT » that answers the text and selection
; messages the Notepad diagnostic sends, holds a synthetic document and can lie
; about it on request, so each refusal of the diagnostic can be provoked.
; ==============================================================================

#Requires AutoHotkey v2.0

class FakeEditor {
	static Doc := "", First := 0, Last := 0, Sent := [], Hwnd := 0, Gui := 0
	; Scripted lies, each consumed in order: advertised lengths, copy counts, selections.
	static Lengths := [], Copies := [], Selections := []
	static IgnoreSelect := false, RefuseFocus := false, Silent := false

	static Reset(Doc := "") {
		this.Doc := Doc, this.First := 0, this.Last := 0, this.Sent := []
		this.Lengths := [], this.Copies := [], this.Selections := []
		this.IgnoreSelect := false, this.RefuseFocus := false, this.Silent := false
	}

	static Open(Title) {
		static Registered := false
		if !Registered {
			Info := Buffer(A_PtrSize == 8 ? 80 : 48, 0), Name := Buffer(64, 0)
			StrPut("RichEditD2DPT", Name, "UTF-16")
			NumPut("UInt", Info.Size, Info)
			NumPut("Ptr", CallbackCreate(FakeEditorProc, , 4), Info, 8)
			NumPut("Ptr", Name.Ptr, Info, A_PtrSize == 8 ? 64 : 40)
			if !DllCall("RegisterClassExW", "Ptr", Info)
				throw OSError(A_LastError, "RegisterClassEx")
			Registered := true
		}
		this.Gui := Gui("+AlwaysOnTop", Title)
		this.Hwnd := this.Child(this.Gui.Hwnd)
		this.Gui.Show("w300 h200")
	}

	static Child(Parent, Class := "RichEditD2DPT", Text := "") {
		Handle := DllCall("CreateWindowExW", "UInt", 0, "WStr", Class, "WStr", Text,
			"UInt", 0x50000000, "Int", 0, "Int", 0, "Int", 200, "Int", 100,
			"Ptr", Parent, "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr")
		if !Handle
			throw OSError(A_LastError, "CreateWindowEx " . Class)
		return Handle
	}
}

FakeEditorProc(Hwnd, Message, WParam, LParam) {
	Message &= 0xFFFFFFFF
	if Message == 0xE || Message == 0xD || Message == 0xB0 || Message == 0xB1 || Message == 0xC2
		FakeEditor.Sent.Push(Message . " " . (Message == 0xB1 || Message == 0xC2 ? WParam . (Message == 0xB1 ? " " . LParam : "") : "")
			. (Message == 0xE ? WParam . " " . LParam : Message == 0xD ? WParam : ""))
	switch Message {
		case 0xE:
			return FakeEditor.Lengths.Length ? FakeEditor.Lengths.RemoveAt(1) : StrLen(FakeEditor.Doc)
		case 0xD:
			Count := Min(StrLen(FakeEditor.Doc), WParam - 1)
			if FakeEditor.Silent
				return Count
			DllCall("RtlMoveMemory", "Ptr", LParam, "Ptr", StrPtr(FakeEditor.Doc), "UPtr", Count * 2)
			NumPut("UShort", 0, LParam, Count * 2)
			return FakeEditor.Copies.Length ? FakeEditor.Copies.RemoveAt(1) : Count
		case 0xB0:
			if FakeEditor.Silent
				return 0
			Answer := FakeEditor.Selections.Length ? FakeEditor.Selections.RemoveAt(1) : [FakeEditor.First, FakeEditor.Last]
			NumPut("UInt", Answer[1], WParam), NumPut("UInt", Answer[2], LParam)
			return 0
		case 0xB1:
			if !FakeEditor.IgnoreSelect {
				FakeEditor.First := WParam
				FakeEditor.Last := LParam == -1 ? StrLen(FakeEditor.Doc) : LParam
			}
			return 0
		case 0xC2:
			Text := StrGet(LParam, "UTF-16")
			FakeEditor.Doc := SubStr(FakeEditor.Doc, 1, FakeEditor.First) . Text . SubStr(FakeEditor.Doc, FakeEditor.Last + 1)
			FakeEditor.First := FakeEditor.Last := FakeEditor.First + StrLen(Text)
			return 0
		case 0x7:
			if FakeEditor.RefuseFocus {
				DllCall("SetFocus", "Ptr", 0)
				return 0
			}
	}
	return DllCall("DefWindowProcW", "Ptr", Hwnd, "UInt", Message, "Ptr", WParam, "Ptr", LParam, "Ptr")
}
