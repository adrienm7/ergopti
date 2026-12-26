; tests/support/long_temp.ahk

; ==============================================================================
; MODULE: Long Temporary Folder
; DESCRIPTION:
; Hosted runners give %TEMP% as a short name (RUNNER~1) while the driver's path
; owners answer long names, so a test comparing paths it built under the short
; one fails there only. Tests build their fixtures under the long name.
; ==============================================================================

#Requires AutoHotkey v2.0

; The user's temporary folder under its long name, without a trailing backslash.
TestLongTemp() {
	static Folder := ""
	if Folder != ""
		return Folder
	Size := DllCall("Kernel32\GetLongPathNameW", "Str", A_Temp, "Ptr", 0, "UInt", 0, "UInt")
	if !Size
		throw OSError()
	Long := Buffer(Size * 2)
	if !DllCall("Kernel32\GetLongPathNameW", "Str", A_Temp, "Ptr", Long, "UInt", Size, "UInt")
		throw OSError()
	Folder := RTrim(StrGet(Long), "\")
	return Folder
}
