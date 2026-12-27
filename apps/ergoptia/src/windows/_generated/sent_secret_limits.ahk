; _generated/sent_secret_limits.ahk
; AUTO-GENERATED from _shared/diagnostics/data/redaction.json (sent_secrets, secret_placeholder).
; DO NOT EDIT BY HAND — run `npm run codegen:sent-secret-limits` to refresh.
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Sent Secrets Masking Limits (Windows)
; DESCRIPTION:
; What Redact_MaskSent (diagnostics/engine/reports/redact.ahk) masks of a secret a
; service repeats, and by what. A function, so include order cannot matter.
; ==============================================================================

; @returns {Map} long_piece, max_text, min_piece, min_whole and placeholder.
SentSecretLimits() {
	static Limits := Map("long_piece", 16, "max_text", 4096, "min_piece", 8, "min_whole", 4, "placeholder", "<secret>")
	return Limits
}
