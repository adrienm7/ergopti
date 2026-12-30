; packages/core/ergopti-core/src/windows/index.ahk

; ==============================================================================
; MODULE: Shared core sums, DllCall adapter (Windows driver)
; DESCRIPTION:
; Opens the shared core's DLL once and answers the sum a text ends with, from
; the one Rust implementation. The engine is not here: this file only passes
; UTF-8 bytes to ergopti_sum and back.
;
; FEATURES & RATIONALE:
; 1. The entry point's address is taken once, at construction: a lookup per
;    call costs more than the call (windows-ahk memory,
;    project-native-export-lookup-is-not-for-the-keystroke-path).
; 2. Fails fast: another interface version is refused at construction, and a
;    refused call throws instead of reading as no sum.
; ==============================================================================

#Requires AutoHotkey v2.0

class ErgoptiCoreSums {
	static ABI_VERSION := 1 ; system-api: the version of the core's C interface (lib.rs) this adapter speaks
	; Longer than any result the core gives (24 signs and a minus).
	static CAPACITY := 64 ; system-api: the core's C interface writes at most this many bytes (lib.rs)
	static NO_RESULT := -1 ; system-api: the core's C interface status for no sum (lib.rs)

	; DllPath: the full path of ergopti_core.dll.
	__New(DllPath) {
		this.Module := DllCall("LoadLibraryW", "WStr", DllPath, "Ptr")
		if !this.Module
			throw Error("the shared core did not load: " DllPath)
		Version := DllCall(this._Entry("ergopti_core_abi_version"), "UInt")
		if Version != ErgoptiCoreSums.ABI_VERSION
			throw Error("the shared core speaks interface " Version ", this adapter " ErgoptiCoreSums.ABI_VERSION)
		this.SumEntry := this._Entry("ergopti_sum")
		this.Out := Buffer(ErgoptiCoreSums.CAPACITY)
	}

	_Entry(Name) {
		Address := DllCall("GetProcAddress", "Ptr", this.Module, "AStr", Name, "Ptr")
		if !Address
			throw Error("the shared core has no " Name)
		return Address
	}

	; The result of the sum Text ends with; Found says whether it ends with one.
	Sum(Text, Separator, &Found) {
		Length := StrPut(Text, "UTF-8") - 1
		Bytes := Buffer(Length + 1)
		StrPut(Text, Bytes, "UTF-8")
		Written := DllCall(this.SumEntry, "Ptr", Bytes, "UPtr", Length, "UInt", Ord(Separator)
			, "Ptr", this.Out, "UPtr", ErgoptiCoreSums.CAPACITY, "Int")
		Found := Written != ErgoptiCoreSums.NO_RESULT
		if Written < ErgoptiCoreSums.NO_RESULT
			throw Error("the shared core refused the call: " Written)
		return Found ? StrGet(this.Out, Written, "UTF-8") : ""
	}
}
