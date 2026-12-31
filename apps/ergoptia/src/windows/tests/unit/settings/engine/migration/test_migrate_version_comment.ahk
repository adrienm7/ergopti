; tests/unit/settings/engine/migration/test_migrate_version_comment.ahk

; ==============================================================================
; MODULE: Config Migration Version Comment Tests
; DESCRIPTION:
; A migration that rewrites the records of config.toml stamps the new version on
; the line of the old one. A comment the user wrote beside it names the key, so it
; stays as it was written; the comment of any other changed value explained the
; value that leaves and goes with it, whatever its key is named.
; ==============================================================================

#Requires AutoHotkey v2.0

_CMVC_Stamp(Source) {
	return _ConfigMigrateRenderRecords(Source, [{ Section: "_meta", Key: "schema_version", Value: 2 }], [])["content"]
}

_CMVC_KeepsWhatStandsBeside() {
	for Beside in [" # mine", "  # mine  ", "`t#mine # twice", "#mine", " #"]
		AssertEqual("[_meta]`r`n`tschema_version = 2" . Beside . "`r`nkept = 1 # one`r`n",
			_CMVC_Stamp("[_meta]`r`n`tschema_version=1" . Beside . "`r`nkept = 1 # one`r`n"), Beside)
}
Test("config migrate records: the comment beside the version is kept as written (config-migrate-version-comment)",
	_CMVC_KeepsWhatStandsBeside)

_CMVC_AddsNothing() {
	AssertEqual("[_meta]`nschema_version = 2`n# below`n", _CMVC_Stamp("[_meta]`nschema_version = 1`n# below`n"))
	AssertEqual("[_meta]`nschema_version = 2", _CMVC_Stamp("[_meta]`nschema_version = 1"))
}
Test("config migrate records: a version without a comment gets none (config-migrate-version-comment)",
	_CMVC_AddsNothing)

_CMVC_OthersLoseTheirs() {
	AssertEqual("[_meta]`nschema_version = 1 # version`nkept = 2`n[a]`nschema_version = 2`n",
		_ConfigMigrateRenderRecords("[_meta]`nschema_version = 1 # version`nkept = 1 # one`n[a]`nschema_version = 1 # one`n", [
			{ Section: "_meta", Key: "kept", Value: 2 }, { Section: "a", Key: "schema_version", Value: 2 }], [])["content"])
}
Test("config migrate records: another changed value takes its comment away (config-migrate-version-comment)",
	_CMVC_OthersLoseTheirs)
