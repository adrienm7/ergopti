; tests/unit/diagnostics/engine/test_redact_sent_secrets.ahk

; ==============================================================================
; MODULE: Sent Secrets Masking (Windows)
; DESCRIPTION:
; Replays _shared/tests/corpus/diagnostics/sent_secret_vectors.json through
; Redact_MaskSent, as macOS and Linux replay it through mask_sent of redact.lua.
;
; ROOT CAUSE ENCODED:
; A token service refused a key by repeating it ("Provided API key ... could not
; be found"), and the sentence was written to the log as it came.
; ==============================================================================

#Requires AutoHotkey v2.0

_RSS_Corpus() {
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\diagnostics\sent_secret_vectors.json", "UTF-8"))
}

_RSS_Limits() {
	Corpus := _RSS_Corpus()
	Rules := JsonParse(FileRead(_SharedDir . "\diagnostics\data\redaction.json", "UTF-8"))
	Limits := SentSecretLimits()
	for Name in ["min_piece", "long_piece", "min_whole", "max_text"] {
		AssertEqual(Rules["sent_secrets"][Name], Limits[Name], Name)
		AssertEqual(Corpus[Name], Limits[Name], "the vectors were written for this " . Name)
	}
	AssertEqual(Rules["secret_placeholder"], Limits["placeholder"])
}
Test("redact: the sent-secret limits and placeholder are the shared ones", _RSS_Limits)

_RSS_Vectors() {
	Corpus := _RSS_Corpus()
	AssertTrue(Corpus["vectors"].Length >= 25, "the corpus lost its vectors")
	for Vector in Corpus["vectors"]
		AssertEqual(Vector["expected"], Redact_MaskSent(Vector["text"], Vector["secrets"]), Vector["name"])
}
Test("redact: what is kept of a service that repeats a sent secret", _RSS_Vectors)

_RSS_LongAnswer() {
	Key := "FAKEkeyABCDEFGHIJ1234567890", Lead := ""
	Loop SentSecretLimits()["max_text"] - 10
		Lead .= "x"
	AssertEqual(Lead . SentSecretLimits()["placeholder"], Redact_MaskSent(Lead . Key, [Key]))
}
Test("redact: only the first part of a very long answer is read", _RSS_LongAnswer)

_RSS_Refusals() {
	AssertThrows(() => Redact_MaskSent(5, []), "a text is required")
	AssertThrows(() => Redact_MaskSent("text", "key"), "a list is required")
}
Test("redact: masking takes a text and a list", _RSS_Refusals)
