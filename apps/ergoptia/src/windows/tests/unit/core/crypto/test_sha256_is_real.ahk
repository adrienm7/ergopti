; tests/unit/core/crypto/test_sha256_is_real.ahk

; ==============================================================================
; MODULE: CryptoSha256 Real-Digest Regression Test
; DESCRIPTION:
; CryptoSha256 could never once produce a SHA-256 digest. It built its byte array
; with ADODB.Stream, which only permits a Type switch while Position is 0 — and
; the code set `Position := 3` (to skip the UTF-8 BOM) BEFORE `Type := 1`, so
; every call raised 0x800A0C93 and fell through to the DJB2 fallback. Every
; "privacy hash" the product produced was therefore an 8-character, highly
; collision-prone value, not a 64-character digest.
;
; It survived because the contract vector accepted "64 OR 8" characters and hid
; the canonical-digest comparison behind `if (StrLen(Out) = 64)`, a branch that
; never ran. The suite certified the defect.
;
; FEATURES & RATIONALE:
; 1. Known-answer vectors, computed independently (verified against .NET's
;    SHA256 implementation), so the test pins the ALGORITHM rather than whatever
;    the adapter happens to return.
; 2. A multibyte vector ("é" = C3 A9) pins the UTF-8 encoding contract, and the
;    empty-string vector pins that the terminating NUL is not hashed — the two
;    ways a byte-marshalling rewrite silently changes every digest.
; 3. A source guard rejects the two COM dependencies that made the old path
;    unreachable, so a revert to ADODB/SHA256Managed fails here.
; ==============================================================================

#Requires AutoHotkey v2.0

; input -> canonical SHA-256, UTF-8 encoded, no trailing NUL.
global _SHA_VECTORS := Map(
	"",      "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
	"hello", "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824",
	"é",     "4a99557e4033c3539de2eb65472017cad5f9557f7a0625a09f1c3f6e2ba69c4c"
)

_SHA_KnownAnswerVectors() {
	global _SHA_VECTORS
	for Input, Expected in _SHA_VECTORS {
		Got := CryptoSha256(Input)
		Assert(StrLen(Got) = 64,
			"CryptoSha256('" . Input . "') must be 64 hex chars — 8 means the DJB2 fallback ran; got "
			. StrLen(Got) . " (" . Got . ")")
		Assert(Got = Expected,
			"CryptoSha256('" . Input . "') must equal the canonical SHA-256 digest`n  expected: "
			. Expected . "`n  got:      " . Got)
	}
}
Test("crypto: SHA-256 matches canonical known-answer vectors", _SHA_KnownAnswerVectors)

; The empty string is the vector that catches a marshalling rewrite hashing the
; terminating NUL: hashing one extra 0x00 byte changes the digest completely.
_SHA_EmptyStringDoesNotHashTheNul() {
	Got := CryptoSha256("")
	Assert(Got = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
		"CryptoSha256('') must equal the canonical digest of ZERO bytes — a different value means "
		. "the terminating NUL is being hashed, which shifts every digest the product produces")
}
Test("crypto: the empty string hashes zero bytes, not a NUL", _SHA_EmptyStringDoesNotHashTheNul)

_SHA_ThrowingProvider(Data) {
	throw Error("injected CNG failure")
}

_SHA_FailureReturnsTheContractSentinel() {
	AssertEqual("", _CryptoSha256WithProvider("private-network", _SHA_ThrowingProvider),
		"an unavailable cryptographic provider must return the shared empty-string failure sentinel")
}
Test("crypto: provider failure never returns a weaker digest (sha256-failure-sentinel)",
	_SHA_FailureReturnsTheContractSentinel)

; The failure must be visible: a silent "" would look like an empty input to
; whoever reads the log, and was how a weaker fallback once went unnoticed.
_SHA_FailureIsLogged() {
	global _LOGGER_TEST_SINK, _LOGGER_ERROR_ENABLED, _LOGGER_REPEAT_ENABLED
	global _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT, _LOGGER_DEDUP_LEVEL, _LastErrTime
	Saved := [_LOGGER_TEST_SINK, _LOGGER_ERROR_ENABLED, _LOGGER_REPEAT_ENABLED,
		_LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT, _LOGGER_DEDUP_LEVEL, _LastErrTime]
	Logs := []
	try {
		LoggerSetTestSink((Line) => Logs.Push(Line))
		_LOGGER_ERROR_ENABLED := true
		_LOGGER_REPEAT_ENABLED := false
		; The sentinel test above logged the same line; a fresh key keeps the
		; repeat collapser from swallowing this one.
		_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
		AssertEqual("", _CryptoSha256WithProvider("private-network", _SHA_ThrowingProvider))
	} finally {
		_LOGGER_TEST_SINK := Saved[1]
		_LOGGER_ERROR_ENABLED := Saved[2]
		_LOGGER_REPEAT_ENABLED := Saved[3]
		_LOGGER_DEDUP_KEY := Saved[4]
		_LOGGER_DEDUP_COUNT := Saved[5]
		_LOGGER_DEDUP_LEVEL := Saved[6]
		_LastErrTime := Saved[7]
	}
	Logged := 0
	for Line in Logs {
		if InStr(Line, "[ERROR] [Crypto]") && InStr(Line, "injected CNG failure")
			Logged += 1
	}
	AssertEqual(1, Logged, "a provider failure must log one error naming its cause")
}
Test("crypto: provider failure is logged as an error (sha256-failure-sentinel)", _SHA_FailureIsLogged)

; Root-cause guard: neither COM dependency may come back.
_SHA_NoUnreachableComPath() {
	PublicBody := _DriverFuncBody("CryptoSha256")
	NativeBody := _DriverFuncBody("_CryptoSha256Cng")
	Assert(PublicBody != "" && NativeBody != "",
		"CryptoSha256 and its CNG provider must be defined")
	Assert(InStr(NativeBody, "ADODB.Stream") = 0,
		"CryptoSha256 must not use ADODB.Stream — it only allows a Type switch at Position 0, so "
		. "the BOM-skipping order used before threw 0x800A0C93 on every call")
	Assert(InStr(NativeBody, "SHA256Managed") = 0,
		"CryptoSha256 must not depend on the .NET COM class SHA256Managed — it is absent unless "
		. ".NET 3.5 COM registration is enabled, so it degrades on a default Windows install")
	Assert(InStr(PublicBody, "_CryptoSha256WithProvider") > 0
		&& InStr(NativeBody, "BCryptFinishHash") > 0,
		"CryptoSha256 must compute the digest through Windows CNG (bcrypt), which ships with the OS")
}
Test("crypto: SHA-256 does not depend on an unreachable COM path", _SHA_NoUnreachableComPath)

; CNG handles are OS resources; hashing in a loop must not leak them.
_SHA_HandlesAreReleased() {
	Body := _DriverFuncBody("_CryptoSha256Cng")
	Assert(InStr(Body, "finally") > 0,
		"CryptoSha256 must release its CNG handles in a finally block, or every hash leaks two "
		. "OS handles")
	Assert(InStr(Body, "BCryptDestroyHash") > 0 && InStr(Body, "BCryptCloseAlgorithmProvider") > 0,
		"both the hash handle and the algorithm provider must be released")
	; Exercised for real: a leak would show up as a failure to keep hashing.
	loop 200
		Digest := CryptoSha256("ergopti-" . A_Index)
	Assert(StrLen(Digest) = 64, "the 200th consecutive digest must still be a real SHA-256")
}
Test("crypto: CNG handles are released on every path", _SHA_HandlesAreReleased)

; Regression: CryptoSha256 included the 3-byte UTF-8 BOM in the hash input (crypto.ahk)
; The original invariant here — "the BOM must not end up in the hash input" — is
; still exactly right, but it was expressed as a source assertion about the ADODB
; implementation, and that implementation was later PROVEN unable to run at all:
; ADODB.Stream only permits a Type switch while Position is 0, so the very line
; this test demanded (`Position := 3` before `Type := 1`) raised 0x800A0C93 on
; every call and the adapter always fell through to the 8-char DJB2 fallback. The
; source form could therefore be satisfied by code that never executed.
;
; Restated behaviourally against the real digest, which is strictly stronger: if
; anything — a BOM, a terminating NUL, the wrong text encoding — were prepended
; or appended to the hash input, the digest would not match the canonical value.
TestAuditV5_CryptoBomSkip() {
	Got := CryptoSha256("hello")
	AssertTrue(
		Got = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824",
		"CryptoSha256('hello') must hash the UTF-8 bytes ALONE — a leading BOM, a trailing NUL "
		. "or a UTF-16 encoding all change the digest; got: " . Got
	)
}
Test("crypto: CryptoSha256 hashes the bare UTF-8 bytes, with no BOM", TestAuditV5_CryptoBomSkip)

; DllCall unloads a library it had to load once it returns: every digest then
; loaded and unloaded bcrypt seven times, 14 ms instead of 0.03 in the Wine bench.
_SHA_LibrariesStayLoaded() {
	Loaded(Name) => DllCall("Kernel32\GetModuleHandleW", "Str", Name, "Ptr") != 0
	AssertEqual(64, StrLen(CryptoSha256("a")), "the digest is a real one")
	AssertTrue(Loaded("bcrypt.dll"), "bcrypt stays loaded between two digests")
	AssertTrue(Loaded("crypt32.dll"), "Crypt32 stays loaded between two Base64 texts")
}
Test("crypto: a digest does not load its library again (crypto-libraries-loaded)", _SHA_LibrariesStayLoaded)
