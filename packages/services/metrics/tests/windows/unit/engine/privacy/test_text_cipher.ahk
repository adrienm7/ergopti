; packages/services/metrics/tests/windows/unit/engine/privacy/test_text_cipher.ahk

; ==============================================================================
; MODULE: At-Rest Encryption Tests (Windows)
; DESCRIPTION:
; Regression coverage for the Windows half of the at-rest encryption: an open
; vault seals every text, a row is recorded in clear rather than lost when nothing
; can seal it, and the values a former version wrote still read.
;
; WHAT THIS ENCODES:
; 1. Real crypto, not a flag. Encrypt then decrypt must return the original
;    string — including non-ASCII, which exercises the UTF-8 path — and the
;    stored value must not contain the plaintext.
; 2. The envelope format matches the shared codec, so a row is portable in form
;    across the three drivers.
; 3. Each row gets its own IV: identical text in two rows must not produce
;    identical envelopes, or the storage would leak which rows share a prefix.
; 4. Without an open vault the text is stored as it is.
; 5. Raw typed text is sealed even when it already looks like an envelope.
; ==============================================================================





; =====================================================
; =====================================================
; ======= 1/ Round-Trip Through Real CNG Crypto =======
; =====================================================
; =====================================================

_KLEnc_RoundTrip_Ascii() {
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
	OpenVault_Attach()
	stored := KL_Enc_Encrypt("hello world")
	AssertTrue(KL_Enc_IsEncrypted(stored), "the stored value must be an envelope")
	AssertEqual("hello world", KL_Enc_Decrypt(stored), "decrypt must recover the plaintext")
	OpenVault_Detach()
}
Test("KL_Enc: round-trips an ASCII string through real CNG AES-256-CBC", _KLEnc_RoundTrip_Ascii)

_KLEnc_RoundTrip_Utf8() {
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
	OpenVault_Attach()
	; Accented Latin, a curly quote, a euro sign and CJK — the UTF-8 path must
	; survive all of them, since the keystats stores whatever the user typed.
	secret := "héllo — wörld € 世界"
	stored := KL_Enc_Encrypt(secret)
	AssertEqual(secret, KL_Enc_Decrypt(stored), "decrypt must recover multi-byte UTF-8 unchanged")
	OpenVault_Detach()
}
Test("KL_Enc: round-trips a multi-byte UTF-8 string", _KLEnc_RoundTrip_Utf8)

_KLEnc_StoresNoPlaintext() {
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
	OpenVault_Attach()
	stored := KL_Enc_Encrypt("my secret sentence")
	AssertTrue(!InStr(stored, "my secret sentence"), "the typed text must not survive in the stored value")
	OpenVault_Detach()
}
Test("KL_Enc: the plaintext does not appear in the stored envelope", _KLEnc_StoresNoPlaintext)





; ==========================================
; ==========================================
; ======= 2/ Envelope And Per-Row IV =======
; ==========================================
; ==========================================

_KLEnc_EnvelopeFormat() {
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
	OpenVault_Attach()
	stored := KL_Enc_Encrypt("text")
	AssertContains(stored, KL_VAULT_MARKER . ":", "the envelope must carry the shared version marker")
	OpenVault_Detach()
}
Test("KL_Enc: the envelope uses the shared marker", _KLEnc_EnvelopeFormat)

_KLEnc_PerRowIv() {
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
	OpenVault_Attach()
	a := KL_Enc_Encrypt("same text")
	b := KL_Enc_Encrypt("same text")
	AssertTrue(a != b, "identical text in two rows must not produce identical envelopes")
	OpenVault_Detach()
}
Test("KL_Enc: each row gets its own IV", _KLEnc_PerRowIv)

; Raw typed text is never trusted as a stored envelope, whatever its bytes look
; like (WCR-001). Not double-wrapping STORED envelopes is the migration's rule,
; pinned by test_text_migration.ahk.
_KLEnc_SealsRawEnvelopeLookalike(Kind) {
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
	OpenVault_Attach()
	try {
		canary := "SENTINEL-PRIVATE-CONTENT"
		switch Kind {
			case "malformed":
				literal := KL_ENC_MARKER . KL_ENC_SEPARATOR . canary
			case "shaped":
				literal := KL_ENC_MARKER . KL_ENC_SEPARATOR . "00000000000000000000000000000000"
					. KL_ENC_SEPARATOR . canary
			case "genuine":
				literal := KL_Enc_Encrypt(canary)
			default:
				literal := KL_ENC_MARKER . KL_ENC_SEPARATOR . "'`n" . Chr(0xE9) . canary
		}
		stored := KL_Enc_Encrypt(literal)
		AssertTrue(stored !== literal, "raw text resembling an envelope must still be sealed")
		AssertTrue(KL_Enc_IsEncrypted(stored), "the sealed value must be an envelope")
		AssertTrue(!InStr(stored, canary), "the protected canary must not survive in the stored value")
		AssertEqual(literal, KL_Enc_Decrypt(stored), "decrypt must recover the literal typed text")
	} finally {
		OpenVault_Detach()
	}
}
Test("cipher-raw-ingress: seals a malformed marker prefix", _KLEnc_SealsRawEnvelopeLookalike.Bind("malformed"))
Test("cipher-raw-ingress: seals a valid-IV envelope lookalike", _KLEnc_SealsRawEnvelopeLookalike.Bind("shaped"))
Test("cipher-raw-ingress: seals a byte copy of a genuine envelope", _KLEnc_SealsRawEnvelopeLookalike.Bind("genuine"))
Test("cipher-raw-ingress: seals quotes, newline and non-ASCII after the marker",
	_KLEnc_SealsRawEnvelopeLookalike.Bind("mixed"))

; The actual typing SQL builder must not carry a marker-prefixed literal in clear.
_KLEnc_WriterSealsMarkerPrefixedText() {
	Keystats.next_event_id := 1
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
	OpenVault_Attach()
	try {
		literal := KL_ENC_MARKER . KL_ENC_SEPARATOR . "SENTINEL-PRIVATE-CONTENT"
		entry := Map("type", "typing", "timestamp", "2026-07-02 10:00:00.000", "app", "TestApp", "text", literal)
		rows := KL_BuildInserts(entry)
		AssertEqual(1, rows.Length, "an encryptable typing row must still be written")
		AssertTrue(!InStr(rows[1], "SENTINEL-PRIVATE-CONTENT"), "the literal must not appear in the INSERT")
		recovered := false
		pos := 1
		while (pos := RegExMatch(rows[1], KL_VAULT_MARKER . ":[0-9a-f]{16}:[0-9a-f]{32}:[A-Za-z0-9+/=]+:[0-9a-f]{64}", &found, pos)) {
			if (KL_Enc_Decrypt(found[0]) == literal)
				recovered := true
			pos += found.Len
		}
		AssertTrue(recovered, "one stored envelope must decrypt to the literal typed text")
	} finally {
		OpenVault_Detach()
	}
}
Test("cipher-raw-ingress: KL_BuildInserts seals marker-prefixed typed text", _KLEnc_WriterSealsMarkerPrefixedText)





; =======================================================
; =======================================================
; ======= 3/ Without An Open Vault, Former Values =======
; =======================================================
; =======================================================

_KLEnc_DisabledPassthrough() {
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
	OpenVault_Detach()
	AssertEqual("hello", KL_Enc_Encrypt("hello"), "nothing is refused, so nothing is lost")
}
Test("KL_Enc: without a vault the text is stored as it is (vault-always)", _KLEnc_DisabledPassthrough)

_KLEnc_DecryptPassthrough() {
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
	; A value written before the feature existed is not an envelope and must read
	; back unchanged.
	AssertEqual("plain from before", KL_Enc_Decrypt("plain from before"),
		"a non-envelope value must pass through decryption unchanged")
}
Test("KL_Enc: decrypt passes a non-envelope value through", _KLEnc_DecryptPassthrough)

_KLEnc_ReadsFormerValues() {
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
	Former := OpenVault_FormerSeal(9, "héllo 世界")
	AssertTrue(KL_Enc_IsVersion1(Former))
	AssertEqual("héllo 世界", KL_Enc_Decrypt(Former), "a value a former version stored still reads")
	KL_Enc_SetMachineIdOverride("")
	AssertFalse(KL_Enc_LegacyAvailable(), "no machine id must mean no key")
	AssertEqual("", KL_Enc_Decrypt(Former))
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
}
Test("KL_Enc: reads what a former version sealed with the machine's key", _KLEnc_ReadsFormerValues)

; A locked or unreachable vault never costs a row.
_KLEnc_LockedVaultStoresInClear() {
	OpenVault_Attach()
	try {
		for Reason in ["needs-recovery", "store-corrupt"] {
			_KL_Vault_Lock(Reason)
			AssertFalse(KL_Enc_IsEnabled())
			AssertEqual("typed", KL_Enc_Encrypt("typed"), Reason)
			Entry := Map("type", "typing", "timestamp", "2026-07-02 10:00:00.000", "app", "TestApp", "text", "typed")
			AssertContains(KL_BuildInserts(Entry)[1], "'typed'")
		}
	} finally OpenVault_Detach()
}
Test("KL_Enc: a locked vault stores rows in clear rather than losing them (vault-always)", _KLEnc_LockedVaultStoresInClear)

_KLEnc_WriterEncryptsText() {
	Keystats.next_event_id := 1
	KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-000000000001")
	OpenVault_Attach()
	entry := Map("type", "typing", "timestamp", "2026-07-02 10:00:00.000", "app", "TestApp", "text", "confidential")
	rows := KL_BuildInserts(entry)
	AssertEqual(1, rows.Length, "an encryptable typing row must still be written")
	AssertContains(rows[1], KL_VAULT_MARKER . ":", "the text column must be stored as an envelope")
	AssertTrue(!InStr(rows[1], "confidential"), "the plaintext must not appear in the INSERT")
	OpenVault_Detach()
}
Test("KL_BuildInserts: encrypts the text column when encryption is on", _KLEnc_WriterEncryptsText)

_KLEnc_WriterPlaintextWhenOff() {
	Keystats.next_event_id := 1
	OpenVault_Detach()
	entry := Map("type", "typing", "timestamp", "2026-07-02 10:00:00.000", "app", "TestApp", "text", "visible")
	rows := KL_BuildInserts(entry)
	AssertEqual(1, rows.Length, "with encryption off the row is written")
	AssertContains(rows[1], "visible", "with encryption off the text is stored in clear, as before")
}
Test("KL_BuildInserts: stores plaintext without a vault", _KLEnc_WriterPlaintextWhenOff)


; A value whose IV is not one is no envelope but a text that looks like one: it
; reads back as it is, as on macOS and Linux (text_crypto.unwrap). A cached key
; would reach hex conversion directly, without a missing-key shortcut.
_KLEnc_MalformedIv(IvHex) {
	global KL_ENC_KeyBuffer, KL_ENC_DerivationFailed
	SavedKey := KL_ENC_KeyBuffer
	SavedFailed := KL_ENC_DerivationFailed
	try {
		KL_ENC_KeyBuffer := Buffer(KL_ENC_KEY_BYTES, 0)
		KL_ENC_DerivationFailed := false
		Envelope := KL_ENC_MARKER . KL_ENC_SEPARATOR . IvHex . KL_ENC_SEPARATOR
			. "AAAAAAAAAAAAAAAAAAAAAA=="
		AssertEqual(Envelope, KL_Enc_Decrypt(Envelope), "a text is never emptied, and no hex conversion throws")
	} finally {
		KL_ENC_KeyBuffer := SavedKey
		KL_ENC_DerivationFailed := SavedFailed
	}
}
Test("cipher-malformed-iv: reads nonhex letters as text", _KLEnc_MalformedIv.Bind("gggggggggggggggggggggggggggggggg"))
Test("cipher-malformed-iv: reads a nonhex final byte as text", _KLEnc_MalformedIv.Bind("0000000000000000000000000000000g"))
Test("cipher-malformed-iv: reads embedded punctuation as text", _KLEnc_MalformedIv.Bind("000000000000000000000000000000-1"))
Test("cipher-malformed-iv: reads a wrong length as text", _KLEnc_MalformedIv.Bind("000000000000000000000000000000"))


; Embedded NUL is data in an AHK string, not an empty-value or decode terminator.
_KLEnc_NulRoundTrip(Text, ExpectedHex) {
	OpenVault_Attach()
	try {
		ExpectedBytes := _KL_Enc_HexToBuffer(ExpectedHex)
		Encoded := _KL_Enc_Utf8Buffer(Text)
		AssertEqual(ExpectedBytes.Size, Encoded.UsedSize, "UTF-8 sizing must include every byte after NUL")
		loop ExpectedBytes.Size
			AssertEqual(NumGet(ExpectedBytes, A_Index - 1, "UChar"), NumGet(Encoded, A_Index - 1, "UChar"),
				"UTF-8 conversion must preserve byte " . A_Index)
		Stored := KL_Enc_Encrypt(Text)
		AssertTrue(KL_Enc_IsEncrypted(Stored), "a leading NUL must never bypass requested encryption")
		Actual := KL_Enc_Decrypt(Stored)
		AssertEqual(StrLen(Text), StrLen(Actual), "decryption must retain the complete string length")
		loop StrLen(Text)
			AssertEqual(NumGet(StrPtr(Text), (A_Index - 1) * 2, "UShort"),
				NumGet(StrPtr(Actual), (A_Index - 1) * 2, "UShort"),
				"decryption must preserve UTF-16 unit " . A_Index)
	} finally OpenVault_Detach()
}
Test("cipher-nul-roundtrip: encrypts a NUL-only string", _KLEnc_NulRoundTrip.Bind(Chr(0), "00"))
Test("cipher-nul-roundtrip: encrypts after a leading NUL", _KLEnc_NulRoundTrip.Bind(Chr(0) . "hidden", "0068696464656e"))
Test("cipher-nul-roundtrip: preserves the suffix after NUL", _KLEnc_NulRoundTrip.Bind("before" . Chr(0) . "after", "6265666f7265006166746572"))
Test("cipher-nul-roundtrip: preserves a trailing NUL", _KLEnc_NulRoundTrip.Bind("suffix" . Chr(0), "73756666697800"))
Test("cipher-nul-roundtrip: retains multibyte Unicode around NUL", _KLEnc_NulRoundTrip.Bind("é" . Chr(0) . "界" . Chr(0x1F642), "c3a900e7958cf09f9982"))


; Whoever had turned encryption on before the vault existed never ends up in clear:
; while the vault cannot open, texts are sealed under the former key.
_KLEnc_NeverClear() {
	Saved := MetricsFilters.never_clear
	OpenVault_Attach()
	try {
		_KL_Vault_Lock("the device key cannot be opened")
		Entry := Map("type", "typing", "_event_id", 1, "text", "secret")
		AssertEqual("secret", KL_Enc_Encrypt("secret"), "nobody asked for it")
		MetricsFilters.never_clear := true
		KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-0000000000AA")
		AssertFalse(KL_Enc_IsEnabled(), "the vault is still closed: the ledger waits for its pass")
		Lines := []
		LoggerSetTestSink((Line) => Lines.Push(Line))
		try Stored := KL_Enc_Encrypt("secret")
		finally LoggerClearTestSink()
		AssertTrue(KL_Enc_IsVersion1(Stored))
		AssertEqual(0, Lines.Length, "a vault that is closed is not asked, so it fails nothing")
		AssertTrue(Stored !== KL_Enc_Encrypt("secret"), "each value has its own random IV")
		AssertEqual("secret", KL_Enc_Decrypt(Stored))
		Journaled := KL_JournalSealEntry(Entry)
		AssertTrue(KL_Enc_IsVersion1(Journaled["text"]), "the journal too")
		AssertEqual("secret", KL_JournalUnsealEntry(Journaled)["text"])
		AssertEqual("former", KL_VaultMenu_Notice(), "the menu says so")
		KL_Enc_SetMachineIdOverride("")
		AssertThrows(() => KL_Enc_Encrypt("secret"), "without the former key the text is refused, not written")
		AssertThrows(() => KL_JournalSealEntry(Entry), "the journal keeps its rows")
	} finally {
		MetricsFilters.never_clear := Saved
		KL_Enc_SetMachineIdOverride("00000000-0000-0000-0000-0000000000AA")
		OpenVault_Detach()
	}
}
Test("cipher: what may never be written in clear goes on under the former key (never-clear)", _KLEnc_NeverClear)
