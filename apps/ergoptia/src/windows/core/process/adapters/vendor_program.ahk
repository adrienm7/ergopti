; core/process/adapters/vendor_program.ahk

; ==============================================================================
; MODULE: Vendored Program Identity
; DESCRIPTION:
; Finds a program the driver ships in its vendor folder beside its identity
; JSON, and checks it against that identity's SHA-256 before it is offered or
; run: a build whose CI executable is not committed yet has neither file, and a
; damaged or replaced one is never started.
; ==============================================================================

#Requires AutoHotkey v2.0

/**
 * The program of a vendor folder, once its identity is proven.
 * @param {String} VendorDir - The driver's vendor folder.
 * @param {String} ExeName - The program's file name.
 * @param {String} IdentityName - Its identity's file name.
 * @returns {Map|String} Map("exe", Path), or why the program is not offered.
 */
VendorProgram_Verified(VendorDir, ExeName, IdentityName) {
	try return Map("exe", _VendorProgram_Prove(VendorDir, ExeName, IdentityName))
	catch as Err
		return Err.Message
}

; The path of the program; throws what its identity does not prove.
_VendorProgram_Prove(VendorDir, ExeName, IdentityName) {
	IdentityPath := VendorDir . "\" . IdentityName
	ExePath := VendorDir . "\" . ExeName
	if !FileExist(IdentityPath)
		throw Error("this build ships no " . ExeName . " (" . IdentityName . " is absent)")
	Text := FSRead(IdentityPath)
	if !(Text is String)
		throw Error(IdentityName . " cannot be read")
	try Identity := JsonParse(Text)
	catch as Err
		throw Error(IdentityName . " is not JSON: " . Err.Message)
	Digest := Identity is Map ? Identity.Get("exe_sha256", "") : ""
	; As many hexadecimal digits as any SHA-256 has.
	if !(Digest is String) || !IsXDigit(Digest) || StrLen(Digest) != StrLen(CryptoSha256(""))
		throw Error(IdentityName . " names no executable digest")
	if !FileExist(ExePath)
		throw Error(ExeName . " is missing")
	try Actual := CryptoSha256Bytes(FSReadBytesStrict(ExePath))
	catch as Err
		throw Error(ExeName . " cannot be read: " . Err.Message)
	if (Actual !== Digest)
		throw Error(ExeName . " does not match its identity")
	return ExePath
}
