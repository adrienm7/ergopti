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
 * @param {String} What - What the program is called in a sentence.
 * @returns {Map|String} Map("exe", Path), or why the program is not offered.
 */
VendorProgram_Verified(VendorDir, ExeName, IdentityName, What) {
	IdentityPath := VendorDir . "\" . IdentityName
	if !FileExist(IdentityPath)
		return "this build ships no " . What . " (" . IdentityName . " is absent)"
	Text := FSRead(IdentityPath)
	if !(Text is String)
		return "the " . What . " identity cannot be read"
	try Identity := JsonParse(Text)
	catch as Err
		return "the " . What . " identity is not JSON: " . Err.Message
	Digest := Identity is Map ? Identity.Get("exe_sha256", "") : ""
	if !(Digest is String) || !RegExMatch(Digest, "D)^[0-9a-f]{64}$")
		return "the " . What . " identity names no executable digest"
	ExePath := VendorDir . "\" . ExeName
	if !FileExist(ExePath)
		return "the " . What . " executable is missing"
	try Actual := CryptoSha256Bytes(FSReadBytesStrict(ExePath))
	catch as Err
		return "the " . What . " executable cannot be read: " . Err.Message
	if (Actual !== Digest)
		return "the " . What . " executable does not match its identity"
	return Map("exe", ExePath)
}
