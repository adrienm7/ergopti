; platform/system/languages.ahk

; The languages the user of this computer reads and types, as Windows knows them.
#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\locale.ahk

; The languages this computer is set to, as ISO 639 codes: the one of Windows, then those of the keyboards the user
; added. The low word of a keyboard layout is the language it was added under in the settings of Windows.
NativeSystemLanguages() {
	Codes := [NativeSystemUiLanguageCode()]
	try {
		Count := DllCall("User32\GetKeyboardLayoutList", "Int", 0, "Ptr", 0, "Int")
		Layouts := Buffer(Max(Count, 1) * A_PtrSize, 0)
		Count := DllCall("User32\GetKeyboardLayoutList", "Int", Count, "Ptr", Layouts, "Int")
		loop Count
			Codes.Push(_NativeLanguageCode(NumGet(Layouts, (A_Index - 1) * A_PtrSize, "Ptr") & 0xFFFF))
	} catch as Err {
		LoggerWarn("SystemLanguages", "The keyboards of this computer could not be listed: {1}.", Err.Message)
	}
	return Codes
}
