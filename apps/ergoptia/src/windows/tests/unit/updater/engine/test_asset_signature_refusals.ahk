; tests/unit/updater/engine/test_asset_signature_refusals.ahk

; ==============================================================================
; MODULE: Update Asset Signature Refusal Tests (Windows)
; DESCRIPTION:
; What the Windows verifier refuses one input at a time: a record that is not
; canonical, a signature or a key that only looks right, a policy missing any
; one of its fields. Each case starts from the admitted input and changes one
; thing, so no other check can answer for the one under test.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\updater\scripted_request.ahk





; =============================
; =============================
; ======= 1/ The record =======
; =============================
; =============================

_TASR_RecordInputs() {
	Digest := StrReplace(Format("{:064}", 0), "0", "a")
	Record(Header, Name, Size, Sha256) => AssetSignature_Record(Header, Name, Size, Sha256)
	AssertEqual("h`nx.exe`n0`n" . Digest . "`n", Record("h", "x.exe", 0, Digest), "an empty asset has a record")
	LongName := StrReplace(Format("{:0128}", 0), "0", "n")
	AssertTrue(Record("h", LongName, 1, Digest) != "", "a name of 128 characters is admitted")
	AssertEqual("", Record("h", LongName . "n", 1, Digest), "a longer name is refused")
	AssertEqual("", Record("", "x.exe", 1, Digest), "a record without a header is refused")
	AssertEqual("", Record(7, "x.exe", 1, Digest), "a header that is not text is refused")
	AssertEqual("", Record("h", 7, 1, Digest), "a name that is not text is refused")
	AssertEqual("", Record("h", "", 1, Digest), "an empty name is refused")
	AssertEqual("", Record("h", "x.exe", "1", Digest), "a size that is text is refused")
	AssertEqual("", Record("h", "x.exe", -1, Digest), "a negative size is refused")
	AssertEqual("", Record("h", "x.exe", 1, SubStr(Digest, 2)), "a short digest is refused")
	AssertEqual("", Record("h", "x.exe", 1, Digest . "a"), "a long digest is refused")
	Digits := 1111111111111111111
	AssertEqual("", Record("h", "x.exe", 1, Digits), "a digest that is a number is refused")
}

Test("AssetSignature: a record names one plain file, its size and its digest (asset-signature)", _TASR_RecordInputs)





; ============================================
; ============================================
; ======= 2/ The signature and the key =======
; ============================================
; ============================================

; The answer for the shared valid record with the signature or the key replaced.
_TASR_Reason(V, Signature := unset, Key := unset) {
	Result := AssetSignature_Verify(IsSet(Key) ? Key : V["public_key_spki_base64"], _TAS_Record(V, V["valid"]),
		IsSet(Signature) ? Signature : V["valid"]["signature_base64"])
	AssertEqual(Result["reason"] == "", Result["ok"], "only a signature without a reason verifies")
	return Result["reason"]
}

; The key with one byte replaced, or with one byte more, in base64.
_TASR_KeyWith(V, Offset, Value) {
	Key := CryptoBase64Decode(V["public_key_spki_base64"])
	Bytes := Buffer(Max(Key.Size, Offset + 1))
	DllCall("RtlMoveMemory", "Ptr", Bytes, "Ptr", Key, "UPtr", Key.Size)
	NumPut("UChar", Value, Bytes, Offset)
	return CryptoBase64Encode(Bytes)
}

_TASR_NearMisses() {
	V := _TAS_Vectors()
	Signature := V["valid"]["signature_base64"]
	AssertEqual("", _TASR_Reason(V))
	AssertEqual("no_signature", _TASR_Reason(V, 0), "a signature that is not text is no signature")
	; The system decoder skips blanks: only the published text itself is a signature.
	AssertEqual("malformed_signature", _TASR_Reason(V, SubStr(Signature, 1, 8) . " " . SubStr(Signature, 9)))
	AssertEqual("malformed_signature", _TASR_Reason(V, "`t" . Signature))
	Key := V["public_key_spki_base64"]
	AssertEqual("bad_key", _TASR_Reason(V, , SubStr(Key, 1, 8) . " " . SubStr(Key, 9)))
	AssertEqual("", _TASR_Reason(V, , _TASR_KeyWith(V, 0, 0x30)), "the rebuilt key is the same key")
	AssertEqual("bad_key", _TASR_Reason(V, , _TASR_KeyWith(V, 0, 0x31)), "another kind of key is refused")
	AssertEqual("bad_key", _TASR_Reason(V, , _TASR_KeyWith(V, 25, 0x01)), "a prefix is compared to its last byte")
	AssertEqual("bad_key", _TASR_Reason(V, , _TASR_KeyWith(V, 26, 0x02)), "a point that is not uncompressed is refused")
	AssertEqual("bad_key", _TASR_Reason(V, , _TASR_KeyWith(V, 91, 0x00)), "a key followed by another byte is refused")
}

Test("AssetSignature: a signature or a key that only looks right is refused (asset-signature)", _TASR_NearMisses)





; =============================
; =============================
; ======= 3/ The policy =======
; =============================
; =============================

_TASR_PolicyFields() {
	V := _TAS_Vectors()
	Wrong := Map("schema_version", 2, "algorithm", "ed25519", "signature_bytes", 65, "record_header", 1,
		"signature_suffix", 1, "public_key_spki_base64", 1, "enforcement", 1)
	AssertEqual(_TAS_Policy(V).Count, Wrong.Count, "every field of a policy has its case")
	for Key, Value in Wrong {
		Policy := _TAS_Policy(V)
		Policy[Key] := Value
		AssertEqual("bad_policy", AssetSignature_AdmitPolicy(Policy), "a wrong " . Key)
		Policy.Delete(Key)
		AssertEqual("bad_policy", AssetSignature_AdmitPolicy(Policy), "a policy without " . Key)
	}
}

Test("AssetSignature: a policy with one missing or wrong field is refused (asset-signature)", _TASR_PolicyFields)


; An asset nothing can sign and a missing key, whatever the enforcement.
_TASR_UnsignableAsset() {
	V := _TAS_Vectors()
	Asset := Map("name", V["valid"]["name"], "size", V["valid"]["size"], "sha256", V["valid"]["sha256"])
	Foreign := Map("name", "..\x.exe", "size", 1, "sha256", V["valid"]["sha256"])
	Signature := V["valid"]["signature_base64"]
	Verdict(Policy, Item, Text) {
		Result := AssetSignature_Evaluate(Policy, Item, Text)
		return Result["verdict"] . "/" . Result["reason"]
	}
	AssertEqual("refused/bad_asset", Verdict(_TAS_Policy(V), Foreign, Signature))
	AssertEqual("not_enforced/bad_asset", Verdict(_TAS_Policy(V, "off"), Foreign, Signature))
	AssertEqual("not_enforced/policy_off", Verdict(_TAS_Policy(V, "off", ""), Asset, Signature))
	AssertEqual("verified/", Verdict(_TAS_Policy(V), Asset, Signature))
	AssertEqual("refused/bad_key", Verdict(_TAS_Policy(V, "required", "AAAA"), Asset, Signature))
}

Test("AssetSignature: an asset nothing can sign is refused when a signature is required (asset-signature)", _TASR_UnsignableAsset)





; ====================================
; ====================================
; ======= 4/ What the log says =======
; ====================================
; ====================================

; The log is what a support request holds: it must say why an update stopped.
_TASR_GateLog() {
	V := _TAS_Vectors()
	Good := {Size: V["valid"]["size"], Digest: V["valid"]["sha256"]}
	Moved := {Size: V["valid"]["size"] + 1, Digest: V["valid"]["sha256"]}
	Valid := () => V["valid"]["signature_base64"]
	Offline() {
		throw Error("the network is down")
	}
	Said(Policy, Asset, Published, Fetch) => UpdaterLog_Of(() => _TAS_Gate(V, Policy, Asset, _TAS_Release(V, Published), Fetch))
	Required := _TAS_Policy(V), Off := _TAS_Policy(V, "off")
	AssertEqual("[INFO] [Updater] Update signature verified.`n", Said(Required, Good, true, Valid))
	Mismatch := "the signature does not match the executable's size and digest"
	AssertEqual("[ERROR] [Updater] Update refused: " . Mismatch . ".`n", Said(Required, Moved, true, Valid))
	AssertEqual("[WARNING] [Updater] Update signature not enforced: " . Mismatch . ".`n", Said(Off, Moved, true, Valid))
	AssertEqual("[ERROR] [Updater] Update refused: the release publishes no signature for the executable.`n",
		Said(Required, Good, false, Valid))
	Unfetched := Said(Required, Good, true, Offline)
	AssertContains(Unfetched, "[WARNING] [Updater] The update signature could not be downloaded: the network is down.`n")
	AssertContains(Unfetched, "[ERROR] [Updater] Update refused: the signature could not be downloaded.`n")
	AssertEqual("[ERROR] [Updater] Update refused: the signing policy file is invalid.`n",
		Said(Map("enforcement", "off"), Good, true, Valid))
	AssertEqual("[ERROR] [Updater] Update refused: the signing policy requires a signature but holds no key.`n",
		Said(_TAS_Policy(V, "required", ""), Good, true, Valid))
	AssertEqual("[WARNING] [Updater] Update signature not enforced: the signing policy is off.`n",
		Said(_TAS_Policy(V, "off", ""), Good, true, Valid))
	Unreadable := UpdaterLog_Of(() => AssetSignature_AllowsInstall(V["valid"]["name"], Good, _TAS_Release(V), 0, Offline, Valid))
	AssertContains(Unreadable, "[ERROR] [Updater] The update signing policy could not be read: the network is down.`n")
	AssertContains(Unreadable, "[ERROR] [Updater] Update refused: the signing policy file is invalid.`n")
}

Test("AssetSignature: the log says why an update was refused or let through (asset-signature)", _TASR_GateLog)


; Each reason the verifier can give has its own words.
_TASR_EveryReasonIsWorded() {
	global ASSET_SIGNATURE_REASON_TEXT
	Seen := Map()
	for Reason in ["policy_off", "no_signature", "malformed_signature", "bad_key", "no_native", "mismatch", "bad_policy",
		"required_without_key", "bad_asset", "fetch_failed", "feed_without_key", "asset_download_failed"] {
		Text := ASSET_SIGNATURE_REASON_TEXT[Reason]
		Assert(StrLen(Text) > 10 && !Seen.Has(Text), Reason . " is explained in its own words")
		Seen[Text] := true
	}
	AssertEqual(Seen.Count, ASSET_SIGNATURE_REASON_TEXT.Count, "no reason is worded for nothing")
}

Test("AssetSignature: every reason is explained in its own words (asset-signature)", _TASR_EveryReasonIsWorded)
