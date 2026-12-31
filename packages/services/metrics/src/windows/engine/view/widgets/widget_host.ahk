; metrics/engine/view/widgets/widget_host.ahk

; ==============================================================================
; MODULE: Desktop Widgets, What AutoHotkey Provides
; DESCRIPTION:
; What the engine of the widgets, generated from the Lua of the same names in
; common/metrics/engine/view/widgets/, takes from the language. Each function answers as
; the one of the same name in widget_host.lua. A list counts from 1.
; ==============================================================================

#Requires AutoHotkey v2.0

; Where the texts come from and what only the system knows; the tests give their own.
class WidgetHostPorts {
	static Texts := 0
	static Shortcut := 0
	static Application := 0
}

; @param {Func} Texts (Key) -> text of the interface.
; @param {Func} Shortcut (Stored) -> a shortcut as this system writes it.
; @param {Func} Application (Stored) -> the name of an application.
WidgetHost_SetPorts(Texts, Shortcut, Application) {
	WidgetHostPorts.Texts := Texts
	WidgetHostPorts.Shortcut := Shortcut
	WidgetHostPorts.Application := Application
}

_WidgetHost_Divide(Amount, By) {
	return Amount // By
}

_WidgetHost_Digits(Amount) {
	return String(Amount)
}

_WidgetHost_Shortcut(Stored) {
	return WidgetHostPorts.Shortcut.Call(Stored)
}

_WidgetHost_Application(Stored) {
	return WidgetHostPorts.Application.Call(Stored)
}

_WidgetHost_Text(Key) {
	return WidgetHostPorts.Texts.Call(Key)
}

_WidgetHost_Fill(Text, PairsOf) {
	loop PairsOf.Length // 2
		Text := StrReplace(Text, "{" . PairsOf[2 * A_Index - 1] . "}", PairsOf[2 * A_Index], true)
	return Text
}

_WidgetHost_ToNumber(Text) {
	return StrLen(Text) <= 15 && IsDigit(Text) ? Integer(Text) : -1
}

_WidgetHost_Split(Text, Separator) {
	; StrSplit answers no part at all for an empty text.
	return Text == "" ? [""] : StrSplit(Text, Separator)
}

_WidgetHost_Join(Parts, Separator) {
	Out := ""
	for Index, Part in Parts
		Out .= (Index == 1 ? "" : Separator) . Part
	return Out
}

_WidgetHost_Quote(Text) {
	Out := ""
	loop parse Text {
		Code := Ord(A_LoopField)
		Out .= Code < 32 || Code == 34 || Code == 92 || Code == 127 ? Format("\u{:04x}", Code) : A_LoopField
	}
	return '"' . Out . '"'
}

; Thousand: 1000 as the language writes it; what is between its 1 and its zeros separates.
_WidgetHost_Grouped(Amount, Thousand) {
	Text := String(Amount), Out := "", Separator := SubStr(Thousand, 2, -3)
	while StrLen(Text) > 3 {
		Out := Separator . SubStr(Text, -3) . Out
		Text := SubStr(Text, 1, -3)
	}
	return Text . Out
}

_WidgetHost_Item(List, At) {
	return List[At]
}

_WidgetHost_Remove(List, At) {
	List.RemoveAt(At)
}

_WidgetHost_Add(List, Item) {
	List.Push(Item)
}
