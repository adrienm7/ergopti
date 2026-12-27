; tests/unit/core/text/toml/steps/test_config_file_steps.ahk

; ==============================================================================
; MODULE: Configuration File Reads and Writes
; DESCRIPTION:
; A TOML file read and written in every mode over stand-ins of the files, of the
; lease and of the schema (config_file_body.ahk). A line is the answer and what
; stays cached and refused, then what was asked after the faulty step.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\core\report_child.ahk
#Include %A_LineFile%\..\..\..\..\..\..\unit\core\fs\scratch_folder.ahk

; Texts several lines share.
class ConfigFileStepPiece {
	static Kept := " cached {other.toml=2} failed {} unreadable {} twin '' refused '' |"
	static Same := " cached {c.toml=1,other.toml=2} failed {} unreadable {} twin '' refused '' |"
	static Failed := " cached {c.toml=1,other.toml=2} failed {c.toml=1} unreadable {c.toml=1} twin '' refused '' |"
	static Asked := " full(c.toml) exists(C:\full\c.toml) bytes(C:\full\c.toml)"
	static Leased := " lease(c.toml) owns(c.toml) acquire(c.toml,native-config-writer)"
	static Staged := " stage(C:\full,stage,0) rewind 21 stage text(21,0,0) same(C:\full\c.toml)"
	static Unchecked := " E<Refusing TOML write for 'c.toml': its exact source image could not be read. No file was changed.>"
	static Refused := " E<Owned staging/publication of 'c.toml' refused ("
	static Drifted := " E<Refusing TOML write for 'c.toml': the source changed during candidate preparation. No file was changed.>"
	static Uncaptured := " E<Cannot capture the native target for 'c.toml': no full1. No file was changed.>"
	static RenderFailed := "{content='',kind='render_failed',status='error'}"
	static Unterminated := " W<Unterminated multi-line array for key "
	static Unreadable := "Reported as unreadable so writers refuse to rebuild from it.>"
	; The former name of the product: the locator's comment still gives it.
	static Product := StrReplace(SecondLaunchEntryScripts()[2], ".ahk")
}

; The generic writer.
_ConfigFileStep_Writes1() {
	P := ConfigFileStepPiece
	return ["write a new file", "1" . P.Kept . ' full(c.toml) exists(C:\full\c.toml) current?! exists(C:\full\c.toml) exists(C:\full\c.toml) reap publish(C:\full\c.toml,^[a]\nz = true\n\n\n\n[a.sub]\nn = 5\n\n\n\n\n\n[b]\n"two words" = "v"\n,.HWND-+1.tmp,0,0) stage(C:\full,stage,0) rewind 21 stage text(21,0,0) exists(C:\full\c.toml) admitted rename slow(Config.TomlWrite,7,6 update(s))',
		"write a new file without stage1", "1" . P.Kept . " rewind 0 stage text(0,0,0) exists(C:\full\c.toml) admitted rename slow(Config.TomlWrite,7,6 update(s))",
		"write a new file without stage text1", "0" . P.Kept . P.Refused . "not the text). No target was replaced.>",
		"write a new file without admitted1", "0" . P.Kept . P.Refused . "withdrawn). No target was replaced.>",
		"write a new file without rename1", "0" . P.Kept . P.Refused . "a detail). No target was replaced.>",
		"write a new file without full1 raising", "0" . P.Same . P.Uncaptured,
		"write a new file without stage1 raising", "raised Error no stage1 |",
		"write a new file without stage text1 raising", "0" . P.Kept . P.Refused . "not the text). No target was replaced.>",
		"write a new file without admitted1 raising", "raised Error no admitted1 |",
		"write a new file without rename1 raising", "raised Error no rename1 |",
		"write a flat file", "1" . P.Kept . P.Asked . " current?! +toml.flat_values=1 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^[a]\nx = 2\n,.HWND-+1.tmp,1,0)" . P.Staged . " admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write a flat file without bytes1", "0" . P.Failed . P.Unchecked,
		"write a flat file without same1", "0" . P.Kept . P.Drifted,
		"write a flat file without same2", "1" . P.Kept . " reap publish(C:\full\c.toml,^[a]\nx = 2\n,.HWND-+1.tmp,1,0)" . P.Staged . " admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write a flat file without stage1", "1" . P.Kept . " rewind 0 stage text(0,0,0) same(C:\full\c.toml) admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write a flat file without stage text1", "0" . P.Kept . P.Refused . "not the text). No target was replaced.>",
		"write a flat file without same3", "0" . P.Kept . P.Refused . "not the text). No target was replaced.>",
		"write a flat file without admitted1", "0" . P.Kept . P.Refused . "withdrawn). No target was replaced.>",
		"write a flat file without rename1", "0" . P.Kept . P.Refused . "a detail). No target was replaced.>",
		"write a flat file without full1 raising", "0" . P.Same . P.Uncaptured,
		"write a flat file without bytes1 raising", "raised Error no bytes1 |",
		"write a flat file without stage1 raising", "raised Error no stage1 |",
		"write a flat file without stage text1 raising", "0" . P.Kept . P.Refused . "not the text). No target was replaced.>",
		"write a flat file without admitted1 raising", "raised Error no admitted1 |",
		"write a flat file without rename1 raising", "raised Error no rename1 |",
		"write a file with comments", "1" . P.Kept . P.Asked . ' current?! +toml.flat_values=3 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^# mine\r\n[b]\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n,.HWND-+1.tmp,1,0)' . P.Staged . " admitted rename slow(Config.TomlWrite,7,2 update(s))",
		"write the same value", "1" . P.Kept . P.Asked . " current?! +toml.flat_values=1 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) acknowledge admitted slow(Config.TomlBuild,7,unchanged image; 1 operation(s))",
		"write the same value without bytes1", "0" . P.Failed . P.Unchecked,
		"write the same value without same1", "0" . P.Kept . P.Drifted,
		"write the same value without same2", "1" . P.Kept . " reap publish(C:\full\c.toml,^[a]\nx = 1\n,.HWND-+1.tmp,1,0)" . P.Staged . " admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write the same value without acknowledge1", "0" . P.Same . " E<Refusing unchanged-image acknowledgment: genuine native admission was withdrawn.>",
		"write the same value without admitted1", "0" . P.Same . " E<Refusing unchanged-image acknowledgment: genuine native admission was withdrawn.>",
		"write the same value without full1 raising", "0" . P.Same . P.Uncaptured,
		"write the same value without bytes1 raising", "raised Error no bytes1 |",
		"write the same value without acknowledge1 raising", "raised Error no acknowledge1 |",
		"write the same value without admitted1 raising", "raised Error no admitted1 |",
		"write nothing", "1" . P.Same . " acknowledge",
		"write one key", "1" . P.Kept . P.Asked . ' current?! +toml.flat_values=1 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^[a]\nx = 1\ny = "v"\n,.HWND-+1.tmp,1,0)' . P.Staged . " admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write the image already there", "1" . P.Kept . P.Asked . " current?! +toml.flat_values=1 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) acknowledge admitted slow(Config.TomlBuild,7,unchanged image; 1 operation(s))",
		"write the image already there without bytes1", "0" . P.Failed . P.Unchecked,
		"write the image already there without same1", "0" . P.Kept . P.Drifted,
		"write the image already there without same2", "1" . P.Kept . " reap publish(C:\full\c.toml,^[a]\nx = 2\n,.HWND-+1.tmp,1,0)" . P.Staged . " admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write the image already there without acknowledge1", "0" . P.Same . " E<Refusing unchanged-image acknowledgment: genuine native admission was withdrawn.>",
		"write the image already there without admitted1", "0" . P.Same . " E<Refusing unchanged-image acknowledgment: genuine native admission was withdrawn.>",
		"write the image already there without full1 raising", "0" . P.Same . P.Uncaptured,
		"write the image already there without bytes1 raising", "raised Error no bytes1 |",
		"write the image already there without acknowledge1 raising", "raised Error no acknowledge1 |",
		"write the image already there without admitted1 raising", "raised Error no admitted1 |",
		"write with an admission", "1" . P.Kept . P.Asked . " current?! +toml.flat_values=1 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^[a]\nx = 2\n,.HWND-+1.tmp,1,0)" . P.Staged . " mine admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write with an admission without bytes1", "0" . P.Failed . P.Unchecked,
		"write with an admission without same1", "0" . P.Kept . P.Drifted,
		"write with an admission without same2", "1" . P.Kept . " reap publish(C:\full\c.toml,^[a]\nx = 2\n,.HWND-+1.tmp,1,0)" . P.Staged . " mine admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write with an admission without stage1", "1" . P.Kept . " rewind 0 stage text(0,0,0) same(C:\full\c.toml) mine admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write with an admission without stage text1", "0" . P.Kept . P.Refused . "not the text). No target was replaced.>",
		"write with an admission without same3", "0" . P.Kept . P.Refused . "not the text). No target was replaced.>",
		"write with an admission without mine1", "0" . P.Kept . " admitted" . P.Refused . "withdrawn). No target was replaced.>",
		"write with an admission without admitted1", "0" . P.Kept . P.Refused . "withdrawn). No target was replaced.>",
		"write with an admission without rename1", "0" . P.Kept . P.Refused . "a detail). No target was replaced.>",
		"write with an admission without full1 raising", "0" . P.Same . P.Uncaptured,
		"write with an admission without bytes1 raising", "raised Error no bytes1 |",
		"write with an admission without stage1 raising", "raised Error no stage1 |",
		"write with an admission without stage text1 raising", "0" . P.Kept . P.Refused . "not the text). No target was replaced.>",
		"write with an admission without mine1 raising", "raised Error no mine1 |",
		"write with an admission without admitted1 raising", "raised Error no admitted1 |",
		"write with an admission without rename1 raising", "raised Error no rename1 |",
		"write nothing with an admission", "1" . P.Same . " acknowledge mine",
		"write nothing with an admission without acknowledge1", "0" . P.Same,
		"write nothing with an admission without mine1", "0" . P.Same,
		"write nothing with an admission without acknowledge1 raising", "raised Error no acknowledge1 |",
		"write nothing with an admission without mine1 raising", "raised Error no mine1 |"]
}

; The generic writer.
_ConfigFileStep_Writes2() {
	P := ConfigFileStepPiece
	return ["write, partly published", "'00' cached {other.toml=2} failed {} unreadable {} twin '' refused 'a native publication in this session was not fully acknowledged; restart before further writes' |" . P.Asked . " current?! +toml.flat_values=1 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^[a]\nx = 2\n,.HWND-+1.tmp,1,0)" . P.Staged . " admitted rename E<Native publication of 'c.toml' occurred but was not fully acknowledged (a detail). This session refuses further writes until restart.> E<Refusing TOML write for 'c.toml': writes to it are refused for this session (a native publication in this session was not fully acknowledged; restart before further writes). No file was changed.>",
		"write, published but refused", "0" . P.Kept . P.Asked . " current?! +toml.flat_values=1 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^[a]\nx = 2\n,.HWND-+1.tmp,1,0)" . P.Staged . " admitted rename" . P.Refused . "a detail). No target was replaced.>",
		"write, a text for an answer", "0" . P.Kept . P.Asked . " current?! +toml.flat_values=1 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^[a]\nx = 2\n,.HWND-+1.tmp,1,0)" . P.Staged . " admitted rename" . P.Refused . "a detail). No target was replaced.>",
		"write, a receipt that is none", "0" . P.Kept . P.Asked . " current?! +toml.flat_values=1 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^[a]\nx = 2\n,.HWND-+1.tmp,1,0)" . P.Staged . " admitted rename" . P.Refused . "a detail). No target was replaced.>",
		"write a namespace again", "1" . P.Kept . P.Asked . " current?! +toml.flat_values=3 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^[p_other]\nc = 1\n\n\n\n\n\n[p.two]\nd = 1\n,.HWND-+1.tmp,1,0)" . P.Staged . " admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write an unreadable file", "0" . P.Failed . P.Asked . P.Unchecked,
		"write a file that opens an array", "0" . P.Same . P.Asked . " current?! +toml.flat_values=0" . P.Unterminated . "'x' reached EOF in [a] - the value is lost.> E<Refusing TOML write for 'c.toml': parsing discarded 1 unterminated array(s). Repair the source before saving; no file was changed.>",
		"write a file changed meanwhile", "0" . P.Kept . P.Asked . " current?! +toml.flat_values=1 same(C:\full\c.toml)" . P.Drifted,
		"write beside an array of tables", "1" . P.Kept . P.Asked . " current?! +toml.flat_values=2 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^[a]\nx = 2\n[[t]]\nk = 1\n,.HWND-+1.tmp,1,0)" . P.Staged . " admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write into an array of tables", "0" . P.Same . P.Asked . " current?! +toml.flat_values=1 E<Refusing TOML write for 'c.toml': The canonical TOML writer cannot preserve the source namespaces. No file was changed.>",
		"write with a broken name", "raised ValueError The text source contains an unpaired UTF-16 surrogate. |",
		"write with a broken section", "raised ValueError The text source contains an unpaired UTF-16 surrogate. |",
		"write with a delete as text", "raised TypeError Delete must be the Integer 0 or 1 |" . P.Asked . " current?! +toml.flat_values=1",
		"write with a delete of 0", "1" . P.Kept . P.Asked . " current?! +toml.flat_values=1 same(C:\full\c.toml) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^[a]\nx = 8\n,.HWND-+1.tmp,1,0)" . P.Staged . " admitted rename slow(Config.TomlWrite,7,1 update(s))",
		"write with a wrong delete", "raised TypeError Delete must be the Integer 0 or 1 |" . P.Asked . " current?! +toml.flat_values=1",
		"write with a broken prefix of namespaces", "raised ValueError The text source contains an unpaired UTF-16 surrogate. |",
		"write with a number of namespaces", "raised ValueError ExactSectionPrefixes must contain non-empty strings |",
		"write with an empty prefix of namespaces", "raised ValueError ExactSectionPrefixes must contain non-empty strings |",
		"write with no list of namespaces", "raised TypeError ExactSectionPrefixes must be an Array |",
		"write in a wrong mode", "raised ValueError TOML_BatchWrite mode must be 'write' or 'build' |",
		"write in no mode", "raised ValueError TOML_BatchWrite mode must be 'write' or 'build' |",
		"write a refused file", "0 cached {c.toml=1,other.toml=2} failed {} unreadable {} twin '' refused 'too new' | E<Refusing TOML write for 'c.toml': writes to it are refused for this session (too new). No file was changed.>",
		"build a refused file", P.RenderFailed . " cached {c.toml=1,other.toml=2} failed {} unreadable {} twin '' refused 'too new' | exists(c.toml) bytes(c.toml) E<Refusing TOML build for 'c.toml': writes to it are refused for this session (too new). No file was changed.>"]
}

; The configuration writer.
_ConfigFileStep_Saves1() {
	P := ConfigFileStepPiece
	return ["save a new file", "1" . P.Kept . P.Leased . " full(c.toml) exists(C:\full\c.toml) exists(C:\full\c.toml) boot(capture_write,[_meta]\nschema_version = 12\n[a]\nx = 1\n) exists(C:\full\c.toml) reap publish(C:\full\c.toml,[_meta]\nschema_version = 12\n[a]\nx = 1\n,.HWND-+1.tmp,0,0) stage(C:\full,stage,0) rewind 21 stage text(21,0,0) exists(C:\full\c.toml) owns(c.toml) admitted admitted schema(,0,[_meta]\nschema_version = 12\n[a]\nx = 1\n) rename slow(Config.TomlWrite,7,1 update(s)) release",
		"save a new file without lease1", "1" . P.Kept . " owns(c.toml) acquire(c.toml,native-config-writer) full(c.toml) exists(C:\full\c.toml) exists(C:\full\c.toml) boot(capture_write,[_meta]\nschema_version = 12\n[a]\nx = 1\n) exists(C:\full\c.toml) reap publish(C:\full\c.toml,[_meta]\nschema_version = 12\n[a]\nx = 1\n,.HWND-+1.tmp,0,0) stage(C:\full,stage,0) rewind 21 stage text(21,0,0) exists(C:\full\c.toml) owns(c.toml) admitted admitted schema(,0,[_meta]\nschema_version = 12\n[a]\nx = 1\n) rename slow(Config.TomlWrite,7,1 update(s)) release",
		"save a new file without owns1", "1" . P.Kept . " acquire(c.toml,native-config-writer) full(c.toml) exists(C:\full\c.toml) exists(C:\full\c.toml) boot(capture_write,[_meta]\nschema_version = 12\n[a]\nx = 1\n) exists(C:\full\c.toml) reap publish(C:\full\c.toml,[_meta]\nschema_version = 12\n[a]\nx = 1\n,.HWND-+1.tmp,0,0) stage(C:\full,stage,0) rewind 21 stage text(21,0,0) exists(C:\full\c.toml) owns(c.toml) admitted admitted schema(,0,[_meta]\nschema_version = 12\n[a]\nx = 1\n) rename slow(Config.TomlWrite,7,1 update(s)) release",
		"save a new file without acquire1", "0" . P.Same,
		"save a new file without boot1", "0" . P.Same . " E<Refusing configuration writer: genuine source schema admission was not captured.> release",
		"save a new file without stage1", "1" . P.Kept . " rewind 0 stage text(0,0,0) exists(C:\full\c.toml) owns(c.toml) admitted admitted schema(,0,[_meta]\nschema_version = 12\n[a]\nx = 1\n) rename slow(Config.TomlWrite,7,1 update(s)) release",
		"save a new file without stage text1", "0" . P.Kept . P.Refused . "not the text). No target was replaced.> release",
		"save a new file without owns2", "0" . P.Kept . " admitted" . P.Refused . "withdrawn). No target was replaced.> release",
		"save a new file without admitted1", "0" . P.Kept . " admitted" . P.Refused . "withdrawn). No target was replaced.> release",
		"save a new file without admitted2", "0" . P.Kept . P.Refused . "withdrawn). No target was replaced.> release",
		"save a new file without schema1", "0" . P.Kept . P.Refused . "withdrawn). No target was replaced.> release",
		"save a new file without rename1", "0" . P.Kept . P.Refused . "a detail). No target was replaced.> release",
		"save a new file without lease1 raising", "raised Error no lease1 |",
		"save a new file without owns1 raising", "raised Error no owns1 |",
		"save a new file without acquire1 raising", "raised Error no acquire1 |",
		"save a new file without full1 raising", "0" . P.Same . P.Uncaptured . " release",
		"save a new file without boot1 raising", "raised Error no boot1 | release",
		"save a new file without stage1 raising", "raised Error no stage1 | release",
		"save a new file without stage text1 raising", "0" . P.Kept . P.Refused . "not the text). No target was replaced.> release",
		"save a new file without owns2 raising", "raised Error no owns2 | release",
		"save a new file without admitted1 raising", "raised Error no admitted1 | release",
		"save a new file without admitted2 raising", "raised Error no admitted2 | release",
		"save a new file without schema1 raising", "raised Error no schema1 | release",
		"save a new file without rename1 raising", "raised Error no rename1 | release",
		"save a file", "1" . P.Kept . P.Leased . P.Asked . ' same(C:\full\c.toml) boot(capture_write,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n,.HWND-+1.tmp,1,0)' . P.Staged . ' owns(c.toml) admitted admitted schema(^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,1,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n) rename slow(Config.TomlWrite,7,2 update(s)) release',
		"save a file without lease1", "1" . P.Kept . " owns(c.toml) acquire(c.toml,native-config-writer)" . P.Asked . ' same(C:\full\c.toml) boot(capture_write,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n,.HWND-+1.tmp,1,0)' . P.Staged . ' owns(c.toml) admitted admitted schema(^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,1,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n) rename slow(Config.TomlWrite,7,2 update(s)) release',
		"save a file without owns1", "1" . P.Kept . " acquire(c.toml,native-config-writer)" . P.Asked . ' same(C:\full\c.toml) boot(capture_write,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n,.HWND-+1.tmp,1,0)' . P.Staged . ' owns(c.toml) admitted admitted schema(^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,1,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n) rename slow(Config.TomlWrite,7,2 update(s)) release',
		"save a file without acquire1", "0" . P.Same,
		"save a file without bytes1", "0" . P.Failed . P.Unchecked . " release",
		"save a file without same1", "0" . P.Kept . P.Drifted . " release",
		"save a file without boot1", "0" . P.Same . " E<Refusing configuration writer: genuine source schema admission was not captured.> release",
		"save a file without same2", "1" . P.Kept . ' reap publish(C:\full\c.toml,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n,.HWND-+1.tmp,1,0)' . P.Staged . ' owns(c.toml) admitted admitted schema(^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,1,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n) rename slow(Config.TomlWrite,7,2 update(s)) release',
		"save a file without stage1", "1" . P.Kept . ' rewind 0 stage text(0,0,0) same(C:\full\c.toml) owns(c.toml) admitted admitted schema(^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,1,^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = false # why\r\n[n]\r\nk = "v"\r\n) rename slow(Config.TomlWrite,7,2 update(s)) release',
		"save a file without stage text1", "0" . P.Kept . P.Refused . "not the text). No target was replaced.> release",
		"save a file without same3", "0" . P.Kept . P.Refused . "not the text). No target was replaced.> release",
		"save a file without owns2", "0" . P.Kept . " admitted" . P.Refused . "withdrawn). No target was replaced.> release",
		"save a file without admitted1", "0" . P.Kept . " admitted" . P.Refused . "withdrawn). No target was replaced.> release",
		"save a file without admitted2", "0" . P.Kept . P.Refused . "withdrawn). No target was replaced.> release",
		"save a file without schema1", "0" . P.Kept . P.Refused . "withdrawn). No target was replaced.> release",
		"save a file without rename1", "0" . P.Kept . P.Refused . "a detail). No target was replaced.> release",
		"save a file without lease1 raising", "raised Error no lease1 |",
		"save a file without owns1 raising", "raised Error no owns1 |",
		"save a file without acquire1 raising", "raised Error no acquire1 |",
		"save a file without full1 raising", "0" . P.Same . P.Uncaptured . " release",
		"save a file without bytes1 raising", "raised Error no bytes1 | release",
		"save a file without boot1 raising", "raised Error no boot1 | release",
		"save a file without stage1 raising", "raised Error no stage1 | release",
		"save a file without stage text1 raising", "0" . P.Kept . P.Refused . "not the text). No target was replaced.> release",
		"save a file without owns2 raising", "raised Error no owns2 | release",
		"save a file without admitted1 raising", "raised Error no admitted1 | release",
		"save a file without admitted2 raising", "raised Error no admitted2 | release",
		"save a file without schema1 raising", "raised Error no schema1 | release",
		"save a file without rename1 raising", "raised Error no rename1 | release",
		"save the same", "1" . P.Kept . P.Leased . P.Asked . ' same(C:\full\c.toml) boot(capture_noop,) acknowledge owns(c.toml) admitted admitted schema(^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,1) slow(Config.TomlBuild,7,unchanged source namespaces; 1 operation(s)) release',
		"save the same without lease1", "1" . P.Kept . " owns(c.toml) acquire(c.toml,native-config-writer)" . P.Asked . ' same(C:\full\c.toml) boot(capture_noop,) acknowledge owns(c.toml) admitted admitted schema(^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,1) slow(Config.TomlBuild,7,unchanged source namespaces; 1 operation(s)) release',
		"save the same without owns1", "1" . P.Kept . " acquire(c.toml,native-config-writer)" . P.Asked . ' same(C:\full\c.toml) boot(capture_noop,) acknowledge owns(c.toml) admitted admitted schema(^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,1) slow(Config.TomlBuild,7,unchanged source namespaces; 1 operation(s)) release',
		"save the same without acquire1", "0" . P.Same,
		"save the same without bytes1", "0" . P.Failed . P.Unchecked . " release",
		"save the same without same1", "0" . P.Kept . P.Drifted . " release",
		"save the same without boot1", "0" . P.Same . " E<Refusing configuration writer: genuine source schema admission was not captured.> release",
		"save the same without acknowledge1", "0" . P.Same . " E<Refusing unchanged-source acknowledgment: genuine native admission was withdrawn.> release",
		"save the same without owns2", "0" . P.Same . " admitted E<Refusing unchanged-source acknowledgment: genuine native admission was withdrawn.> release",
		"save the same without admitted1", "0" . P.Same . " admitted E<Refusing unchanged-source acknowledgment: genuine native admission was withdrawn.> release",
		"save the same without admitted2", "0" . P.Same . " E<Refusing unchanged-source acknowledgment: genuine native admission was withdrawn.> release",
		"save the same without schema1", "0" . P.Same . " E<Refusing unchanged-source acknowledgment: genuine native admission was withdrawn.> release",
		"save the same without lease1 raising", "raised Error no lease1 |",
		"save the same without owns1 raising", "raised Error no owns1 |",
		"save the same without acquire1 raising", "raised Error no acquire1 |",
		"save the same without full1 raising", "0" . P.Same . P.Uncaptured . " release",
		"save the same without bytes1 raising", "raised Error no bytes1 | release"]
}

; The configuration writer.
_ConfigFileStep_Saves2() {
	P := ConfigFileStepPiece
	return ["save the same without boot1 raising", "raised Error no boot1 | release",
		"save the same without acknowledge1 raising", "raised Error no acknowledge1 | release",
		"save the same without owns2 raising", "raised Error no owns2 | release",
		"save the same without admitted1 raising", "raised Error no admitted1 | release",
		"save the same without admitted2 raising", "raised Error no admitted2 | release",
		"save the same without schema1 raising", "raised Error no schema1 | release",
		"save nothing", "1" . P.Kept . P.Leased . P.Asked . ' same(C:\full\c.toml) boot(capture_noop,) acknowledge owns(c.toml) admitted admitted schema(^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,1) slow(Config.TomlBuild,7,unchanged source namespaces; 0 operation(s)) release',
		"save a new file with its version", "1" . P.Kept . P.Leased . " full(c.toml) exists(C:\full\c.toml) exists(C:\full\c.toml) boot(capture_write,[_meta]\nschema_version = 3\n) exists(C:\full\c.toml) reap publish(C:\full\c.toml,[_meta]\nschema_version = 3\n,.HWND-+1.tmp,0,0) stage(C:\full,stage,0) rewind 21 stage text(21,0,0) exists(C:\full\c.toml) owns(c.toml) admitted admitted schema(,0,[_meta]\nschema_version = 3\n) rename slow(Config.TomlWrite,7,1 update(s)) release",
		"save a new file with its metadata", "1" . P.Kept . P.Leased . " full(c.toml) exists(C:\full\c.toml) exists(C:\full\c.toml) boot(capture_write,_meta = {schema_version = 4}\n) exists(C:\full\c.toml) reap publish(C:\full\c.toml,_meta = {schema_version = 4}\n,.HWND-+1.tmp,0,0) stage(C:\full,stage,0) rewind 21 stage text(21,0,0) exists(C:\full\c.toml) owns(c.toml) admitted admitted schema(,0,_meta = {schema_version = 4}\n) rename slow(Config.TomlWrite,7,1 update(s)) release",
		"save a version of another table", "1" . P.Kept . P.Leased . " full(c.toml) exists(C:\full\c.toml) exists(C:\full\c.toml) boot(capture_write,[_meta]\nschema_version = 12\nx = 1\n[a]\nschema_version = 3\n) exists(C:\full\c.toml) reap publish(C:\full\c.toml,[_meta]\nschema_version = 12\nx = 1\n[a]\nschema_version = 3\n,.HWND-+1.tmp,0,0) stage(C:\full,stage,0) rewind 21 stage text(21,0,0) exists(C:\full\c.toml) owns(c.toml) admitted admitted schema(,0,[_meta]\nschema_version = 12\nx = 1\n[a]\nschema_version = 3\n) rename slow(Config.TomlWrite,7,2 update(s)) release",
		"save a deletion alone in no file", "1" . P.Kept . P.Leased . " full(c.toml) exists(C:\full\c.toml) exists(C:\full\c.toml) boot(capture_noop,) acknowledge owns(c.toml) admitted admitted schema(,0) slow(Config.TomlBuild,7,unchanged source namespaces; 1 operation(s)) release",
		"save a deletion that is none in no file", "1" . P.Kept . P.Leased . " full(c.toml) exists(C:\full\c.toml) exists(C:\full\c.toml) boot(capture_write,[_meta]\nschema_version = 12\n[a]\nx = 1\n) exists(C:\full\c.toml) reap publish(C:\full\c.toml,[_meta]\nschema_version = 12\n[a]\nx = 1\n,.HWND-+1.tmp,0,0) stage(C:\full,stage,0) rewind 21 stage text(21,0,0) exists(C:\full\c.toml) owns(c.toml) admitted admitted schema(,0,[_meta]\nschema_version = 12\n[a]\nx = 1\n) rename slow(Config.TomlWrite,7,1 update(s)) release",
		"save under a lease", "1" . P.Kept . " lease(c.toml) owns(c.toml)" . P.Asked . ' same(C:\full\c.toml) boot(capture_write,^# mine\r\n[b]\r\ny = 2\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^# mine\r\n[b]\r\ny = 2\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,.HWND-+1.tmp,1,0)' . P.Staged . ' owns(c.toml) admitted admitted schema(^# mine\r\n[b]\r\ny = 1\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,1,^# mine\r\n[b]\r\ny = 2\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n) rename slow(Config.TomlWrite,7,1 update(s))',
		"save without the lease", "0" . P.Same . P.Leased,
		"save, the lease lost at the end", "0" . P.Kept . P.Leased . P.Asked . ' same(C:\full\c.toml) boot(capture_write,^# mine\r\n[b]\r\ny = 2\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,^# mine\r\n[b]\r\ny = 2\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n,.HWND-+1.tmp,1,0)' . P.Staged . " owns(c.toml) admitted" . P.Refused . "withdrawn). No target was replaced.> release",
		"save another spelling", "1" . P.Kept . P.Leased . P.Asked . " same(C:\full\c.toml) boot(capture_write,[a]\nKey = 2\n) exists(C:\full\c.toml) same(C:\full\c.toml) reap publish(C:\full\c.toml,[a]\nKey = 2\n,.HWND-+1.tmp,1,0)" . P.Staged . " owns(c.toml) admitted admitted schema([a]\nKey = 1\n,1,[a]\nKey = 2\n) rename slow(Config.TomlWrite,7,1 update(s)) release",
		"save a case twin", "0 cached {c.toml=1,other.toml=2} failed {} unreadable {} twin 'a.key' refused '' |" . P.Leased . P.Asked . " E<Refusing semantic configuration write for 'c.toml': Case twins in the source leave a.key without one destination. No file was changed.> release",
		"save without the schema", "0" . P.Same . P.Leased . P.Asked . ' same(C:\full\c.toml) boot(capture_write,^# mine\r\n[b]\r\ny = 2\r\n[a.sub]\r\nkeep = "k"\r\n[a]\r\nx = true # why\r\n) E<Refusing configuration writer: genuine source schema admission was not captured.> release',
		"save a given image", "0" . P.Kept . P.Leased . " full(c.toml) same(C:\full\c.toml)" . P.Drifted . " release",
		"save a given absence", "0" . P.Kept . P.Leased . " full(c.toml) exists(C:\full\c.toml)" . P.Drifted . " release",
		"save a given presence of 2", "raised TypeError Provided source presence must be Integer 0 or 1 |" . P.Leased . " full(c.toml) release",
		"save a given presence of 1 as text", "raised TypeError Provided source presence must be Integer 0 or 1 |" . P.Leased . " full(c.toml) release",
		"save a given presence of -1", "raised TypeError Provided source presence must be Integer 0 or 1 |" . P.Leased . " full(c.toml) release"]
}

; The images a transition publishes itself.
_ConfigFileStep_Builds() {
	P := ConfigFileStepPiece
	return ["build", "{content='^[a]\nx = 2\n',kind='rendered',preserve_source=0,source_content='^[a]\nx = 1\n',source_present=1,status='ok'}" . P.Same . " exists(c.toml) bytes(c.toml) current?! +toml.flat_values=1 same(c.toml) slow(Config.TomlBuild,7,1 update(s))",
		"build of a new file", "{content='^[a]\nx = 2\n',kind='rendered',preserve_source=0,source_content='',source_present=0,status='ok'}" . P.Same . " exists(c.toml) current?! exists(c.toml) slow(Config.TomlBuild,7,1 update(s))",
		"build of an unreadable file", "{content='',kind='source_unreadable',status='error'}" . P.Same . " exists(c.toml) bytes(c.toml)",
		"build with nothing", "{content='^[a]\nx = 1\n',kind='rendered',preserve_source=0,source_content='^[a]\nx = 1\n',source_present=1,status='ok'}" . P.Same . " exists(c.toml) bytes(c.toml) current?! +toml.flat_values=1 same(c.toml) slow(Config.TomlBuild,7,0 update(s))",
		"build of a broken file", P.RenderFailed . P.Same . " exists(c.toml) bytes(c.toml) current?! +toml.flat_values=0 E<Refusing TOML build: source rendering admission failed. No file was changed.>",
		"build of a file changed meanwhile", P.RenderFailed . P.Same . " exists(c.toml) bytes(c.toml) current?! +toml.flat_values=1 same(c.toml) E<Refusing TOML build for 'c.toml': the source changed during candidate preparation. No file was changed.>",
		"build without a namespace", "{content='^[q]\ny = 1\n',kind='rendered',preserve_source=0,source_content='[p.a]\nx = 1\n[q]\ny = 1\n',source_present=1,status='ok'}" . P.Same . " exists(c.toml) bytes(c.toml) current?! +toml.flat_values=2 same(c.toml) slow(Config.TomlBuild,7,0 update(s))",
		"build a configuration", "{content='^[a]\nx = 2\n',kind='rendered',preserve_source=0,source_content='^[a]\nx = 1\n',source_present=1,status='ok'}" . P.Same . " exists(c.toml) bytes(c.toml) same(c.toml) slow(Config.TomlBuild,7,1 update(s))",
		"build a configuration of a new file", "{content='[_meta]\nschema_version = 12\n[a]\nx = 2\n',kind='rendered',preserve_source=0,source_content='',source_present=0,status='ok'}" . P.Same . " exists(c.toml) exists(c.toml) slow(Config.TomlBuild,7,1 update(s))",
		"build a configuration of an unreadable file", "{content='',kind='source_unreadable',status='error'}" . P.Same . " exists(c.toml) bytes(c.toml)",
		"build a configuration with nothing", "{content='^[a]\nx = 1\n',kind='rendered',preserve_source=1,source_content='^[a]\nx = 1\n',source_present=1,status='ok'}" . P.Same . " exists(c.toml) bytes(c.toml) same(c.toml) slow(Config.TomlBuild,7,0 update(s))",
		"build a configuration of a broken file", P.RenderFailed . P.Same . " exists(c.toml) bytes(c.toml) E<Refusing semantic configuration build for 'c.toml': Unterminated TOML document record. No file was changed.>",
		"build a configuration of a file changed meanwhile", P.RenderFailed . P.Same . " exists(c.toml) bytes(c.toml) same(c.toml) E<Refusing TOML build for 'c.toml': the source changed during candidate preparation. No file was changed.>",
		"build a configuration without a namespace", "{content='[q]\ny = 1\n',kind='rendered',preserve_source=0,source_content='[p.a]\nx = 1\n[q]\ny = 1\n',source_present=1,status='ok'}" . P.Same . " exists(c.toml) bytes(c.toml) same(c.toml) slow(Config.TomlBuild,7,0 update(s))",
		"finished", "{content='c',kind='rendered',source_content='s',source_present=1,status='ok'} |",
		"finished as no map", P.RenderFailed . " |",
		"finished without status", P.RenderFailed . " |",
		"finished with another status", P.RenderFailed . " |",
		"finished with a text for status", P.RenderFailed . " |",
		"finished without kind", P.RenderFailed . " |",
		"finished with another kind", P.RenderFailed . " |",
		"finished with a text for kind", P.RenderFailed . " |",
		"finished without content", P.RenderFailed . " |",
		"finished with another content", P.RenderFailed . " |",
		"finished with a text for content", "{content='x',kind='rendered',source_content='s',source_present=1,status='ok'} |"]
}

; The reader, and what a read keeps when the file changes during it.
_ConfigFileStep_Reads() {
	P := ConfigFileStepPiece
	return ["read", "{next={e='x'},s={=[4],a=2,b=[1,']',3]},t={c=1}} cached {c.toml={next={e='x'},s={=[4],a=2,b=[1,']',3]},t={c=1}},other.toml=2} failed {} unreadable {} twin '' refused '' | exists(c.toml) read(c.toml,UTF-8) current?!" . P.Unterminated . "'d' in [t] - aborting array, resuming section parse.> +toml.flat_values=6" . P.Unterminated . "'z' reached EOF in [s] - the value is lost.> current?! closed!",
		"read twice", "{a={x=1}} cached {c.toml={a={x=1}},other.toml=2} failed {} unreadable {} twin '' refused '' | exists(c.toml) read(c.toml,UTF-8) current?! +toml.flat_values=1 current?! closed!",
		"read fresh", "{a={x=1}}" . P.Kept . " exists(c.toml) read(c.toml,UTF-8) current?! +toml.flat_values=1 closed!",
		"read typed", "[{next={e='x'},s={=[4],a=2,b=[1,']',3]},t={c=yes}},2]" . P.Kept . " exists(c.toml) read(c.toml,UTF-8) current?!" . P.Unterminated . "'d' in [t] - aborting array, resuming section parse.> +toml.flat_values=6" . P.Unterminated . "'z' reached EOF in [s] - the value is lost.> closed!",
		"read none", "{}" . P.Kept . " exists(c.toml) closed!",
		"read empty", "{}" . P.Kept . " exists(c.toml) read(c.toml,UTF-8) current?! closed!",
		"read only a mark", "{}" . P.Kept . " exists(c.toml) read(c.toml,UTF-8) current?! closed!",
		"read one section", "{next={e='x'},s={},t={}}" . P.Kept . " exists(c.toml) read(c.toml,UTF-8) current?!" . P.Unterminated . "'d' in [t] - aborting array, resuming section parse.> +toml.flat_values=1" . P.Unterminated . "'z' reached EOF in [s] - the value is lost.> closed!",
		"read a given text", "{next={e='x'},s={=[4],a=2,b=[1,']',3]},t={c=1}}" . P.Kept . " current?!" . P.Unterminated . "'d' in [t] - aborting array, resuming section parse.> +toml.flat_values=6" . P.Unterminated . "'z' reached EOF in [s] - the value is lost.>",
		"read a given number", "{}" . P.Kept,
		"read a given text, kept", "{a={x=1}} cached {c.toml={a={x=1}},other.toml=2} failed {} unreadable {} twin '' refused '' | current?! +toml.flat_values=1 current?! closed!",
		"read a given text beside a reader", "{a={x=1}} cached {c.toml={a={x=1}},other.toml=2} failed {} unreadable {} twin '' refused '' | current?! +toml.flat_values=0 exists(c.toml) read(c.toml,UTF-8) current?! +toml.flat_values=1 current?! closed!",
		"read typed through the cache", "raised ValueError Writer Boolean sentinels cannot use the reader cache |",
		"read typed into the cache", "raised ValueError Writer Boolean sentinels cannot use the reader cache |",
		"read a section through the cache", "raised ValueError A section-filtered parse cannot use the reader cache |",
		"read a section into the cache", "raised ValueError A section-filtered parse cannot use the reader cache |",
		"read locked", "{} cached {other.toml=2} failed {c.toml=1} unreadable {c.toml=1} twin '' refused '' | exists(c.toml) read(c.toml,UTF-8) exists(c.toml) current?! E<Cannot read 'c.toml': locked. " . P.Unreadable . " closed!",
		"read gone meanwhile", "{} cached {other.toml=2} failed {c.toml=1} unreadable {} twin '' refused '' | exists(c.toml) read(c.toml,UTF-8) exists(c.toml) current?! E<Cannot read 'c.toml': gone. " . P.Unreadable . " closed!",
		"read after failures", "{a={x=1}} cached {c.toml={a={x=1}},other.toml=2} failed {} unreadable {} twin '' refused '' | exists(c.toml) read(c.toml,UTF-8) current?! +toml.flat_values=1 current?! closed!",
		"read a list whose text was cut", "{a={},b={y=[1,2],z=3}}" . P.Kept . " current?!" . P.Unterminated . "'x' in [a] - aborting array, resuming section parse.> +toml.flat_values=2",
		"read a list whose text is cut by an empty line", "{a={x=['a b',[]],y=[]}}" . P.Kept . " current?! +toml.flat_values=2",
		"read, forgotten meanwhile", "{a={x=1}} cached {other.toml=2} failed {} unreadable {c.toml=1} twin '' refused '' | exists(c.toml) read(c.toml,UTF-8) closed! current?! +toml.flat_values=1 current?!",
		"read locked, forgotten meanwhile", "{}" . P.Kept . " exists(c.toml) read(c.toml,UTF-8) closed! exists(c.toml) current?! E<Cannot read 'c.toml': Invalid index.. " . P.Unreadable,
		"owners after forgotten", "0 |",
		"read, read again meanwhile", "{a={x=1}} cached {other.toml=2} failed {} unreadable {c.toml=1} twin '' refused '' | exists(c.toml) read(c.toml,UTF-8) current?! +toml.flat_values=1 current?!",
		"read locked, read again meanwhile", "{}" . P.Kept . " exists(c.toml) read(c.toml,UTF-8) exists(c.toml) current?! E<Cannot read 'c.toml': Invalid index.. " . P.Unreadable,
		"owners after read again", "1 |",
		"read, renewed meanwhile", "{a={x=1}} cached {} failed {} unreadable {c.toml=1} twin '' refused '' | exists(c.toml) read(c.toml,UTF-8) current?! +toml.flat_values=1 current?! closed!",
		"read locked, renewed meanwhile", "{} cached {} failed {} unreadable {} twin '' refused '' | exists(c.toml) read(c.toml,UTF-8) exists(c.toml) current?! E<Cannot read 'c.toml': Invalid index.. " . P.Unreadable . " closed!",
		"owners after renewed", "0 |",
		"read, left alone meanwhile", "{a={x=1}} cached {c.toml={a={x=1}},other.toml=2} failed {} unreadable {} twin '' refused '' | exists(c.toml) read(c.toml,UTF-8) current?! +toml.flat_values=1 current?! closed!",
		"read locked, left alone meanwhile", "{} cached {other.toml=2} failed {c.toml=1} unreadable {c.toml=1} twin '' refused '' | exists(c.toml) read(c.toml,UTF-8) exists(c.toml) current?! E<Cannot read 'c.toml': Invalid index.. " . P.Unreadable . " closed!",
		"owners after left alone", "0 |"]
}

; The locator of the configuration folder, and the stages.
_ConfigFileStep_Others() {
	P := ConfigFileStepPiece
	return ['comment cut from "x""y # z" # c', '"x""y # z" |',
		'comment cut from ""' . '""a""' . '"" # c', '""' . '""a""' . '"" |',
		'comment cut from ""' . '"a""' . '""' . '" # c', '""' . '"a""' . '""' . '" |',
		"comment cut from 'a''b # c' # d", "'a''b |",
		'comment cut from "" # c', '"" |',
		'comment cut from "a\" # b" # c', '"a\" # b" |',
		"comment cut from 'a\' # c", "'a\' |",
		"paths", "{ConfigDirPath='C:\é\x',other key='a'}" . P.Same . " exists(c.toml) read(c.toml,RAW)",
		"paths marked", "{a='b'}" . P.Same . " exists(c.toml) read(c.toml,RAW)",
		"paths broken", "{a='b'}" . P.Same . " exists(c.toml) read(c.toml,RAW)",
		"paths locked", "{}" . P.Same . " exists(c.toml) read(c.toml,RAW) E<Cannot read 'c.toml': locked. Falling back to the default configuration directory for this session.>",
		"paths absent", "{}" . P.Same . " exists(C:\conf\c.toml) folder(C:\conf) exists(C:\conf\c.toml) create(C:\conf\c.toml,^# Custom paths — auto-generated by " . P.Product . '.\r\n# Edit this file to point to your personal configuration folder.\r\n# If absent or commented out, files are looked up in: C:/Users/me/conf\r\n\r\n# ConfigDirPath = "C:/Users/me/conf"\r\n)',
		"paths absent without folder1", "{}" . P.Same . " exists(C:\conf\c.toml) create(C:\conf\c.toml,^# Custom paths — auto-generated by " . P.Product . '.\r\n# Edit this file to point to your personal configuration folder.\r\n# If absent or commented out, files are looked up in: C:/Users/me/conf\r\n\r\n# ConfigDirPath = "C:/Users/me/conf"\r\n)',
		"paths absent without create1", "{}" . P.Same . " exists(C:\conf\c.toml)",
		"paths absent without folder1 raising", "{}" . P.Same . " exists(C:\conf\c.toml) create(C:\conf\c.toml,^# Custom paths — auto-generated by " . P.Product . '.\r\n# Edit this file to point to your personal configuration folder.\r\n# If absent or commented out, files are looked up in: C:/Users/me/conf\r\n\r\n# ConfigDirPath = "C:/Users/me/conf"\r\n)',
		"paths absent without create1 raising", "{}" . P.Same . " exists(C:\conf\c.toml)",
		"paths made meanwhile", "{a='won'}" . P.Same . " exists(C:\conf\c.toml) folder(C:\conf) exists(C:\conf\c.toml) read(C:\conf\c.toml,RAW)",
		"paths made at the end", "{a='won'}" . P.Same . " exists(C:\conf\c.toml) folder(C:\conf) exists(C:\conf\c.toml) create(C:\conf\c.toml,^# Custom paths — auto-generated by " . P.Product . '.\r\n# Edit this file to point to your personal configuration folder.\r\n# If absent or commented out, files are looked up in: C:/Users/me/conf\r\n\r\n# ConfigDirPath = "C:/Users/me/conf"\r\n) exists(C:\conf\c.toml) read(C:\conf\c.toml,RAW)',
		"reap", " | reap gone(c.toml.1-1.tmp,c.toml) delete c.toml.1-1.tmp gone(c.toml.live-2.tmp,c.toml)",
		"reap without a folder", " | reap",
		"reap without a name", " | reap",
		"stage matches", "1 |",
		"stage of another case", "0 |",
		"stage of a number", "0 |",
		"stage unread", "0 |",
		"stage read as a file", "1" . P.Same . " read(c.toml,UTF-8)"]
}

_ConfigFileStep_In(Folder) {
	Expected := _ConfigFileStep_Writes1()
	Expected.Push(_ConfigFileStep_Writes2()*)
	Expected.Push(_ConfigFileStep_Saves1()*)
	Expected.Push(_ConfigFileStep_Saves2()*)
	Expected.Push(_ConfigFileStep_Builds()*)
	Expected.Push(_ConfigFileStep_Reads()*)
	Expected.Push(_ConfigFileStep_Others()*)
	AssertChildReport(Expected, TestReportOfChild("fixtures\core\text\config_file_body.ahk", '"' . Folder . '"'))
}
_ConfigFileStep_All() => CoreScratchFolder(_ConfigFileStep_In)
Test("config file: every refusal on the way of a write leaves the file as it was (config-file-steps)", _ConfigFileStep_All)
