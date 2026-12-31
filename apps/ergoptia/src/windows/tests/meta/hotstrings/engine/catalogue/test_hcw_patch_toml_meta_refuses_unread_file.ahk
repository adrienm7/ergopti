; tests/meta/hotstrings/engine/catalogue/test_hcw_patch_toml_meta_refuses_unread_file.ahk

; ==============================================================================
; MODULE: HCW personal TOML metadata transaction guard
; DESCRIPTION:
; Verifies that _HCW_PatchTomlMeta delegates its complete read-modify-publish
; lifetime to the path-owned personal TOML transaction helper. The helper must
; reject unreadable source state before publishing through the atomic writer.
;
; ROOT CAUSE ENCODED: a lease acquired after ReadTomlFile cannot protect the
; snapshot it is meant to serialize, while FileOpen(Path, "w") destroys the old
; target before any later failure can be rolled back. Keeping the read,
; unreadable-file guard and same-directory atomic publication in one shared
; helper removes both failure windows.
;
; SCOPE: this source-level delegation guard complements behavioural tests in
; test_personal_toml_io.ahk, where the shared helper is in the headless include
; graph and injected failures prove byte preservation and lease ordering.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================================================
; ==========================================================
; ======= 1/ Owned transaction delegation ================
; ==========================================================
; ==========================================================

_PTMU_PatcherDelegatesWithoutDirectIo() {
	PatcherBody := _DriverFuncBody("_HCW_PatchTomlMeta")
	Assert(InStr(PatcherBody, "_PersonalTomlCommitPatch(") > 0,
		"_HCW_PatchTomlMeta must delegate the whole read-modify-publish lifetime to the path-owned helper")
	Assert(InStr(PatcherBody, "ReadTomlFile(") == 0,
		"the HCW wrapper must not read before the shared helper acquires ownership")
	Assert(InStr(PatcherBody, "FileOpen(") == 0,
		"the HCW wrapper must never truncate the durable target in place")
	Assert(InStr(PatcherBody, "_PersonalTomlWriteAtomic(") == 0,
		"only the owned transaction helper may invoke the atomic publisher")
}
Test("meta hcw-personal-meta-transaction: patcher delegates without direct file I/O",
	_PTMU_PatcherDelegatesWithoutDirectIo)
