; core/fs/adapters/drive_type.ahk

; ==============================================================================
; MODULE: Drive Type Adapter
; DESCRIPTION:
; Answers GetDriveTypeW for a drive root, so the configuration volume check
; tells a network drive from a local one without a native call of its own.
; The query reads the local mount table only and never waits for the network.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================================
; ===================================================
; ======= 1/ Adapter Methods ========================
; ===================================================
; ===================================================

; Drive type of a drive root.
; @param Root {String} A drive root such as "D:\".
; @returns {Integer} The DRIVE_* constant; 4 is DRIVE_REMOTE.
; @throws {ValueError} An empty root.
FSDriveType(Root) {
	if !(Root is String) || Root == ""
		throw ValueError("A drive type query requires a drive root.")
	return DllCall("Kernel32\GetDriveTypeW", "Str", Root, "UInt")
}
