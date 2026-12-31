; tests/unit/updater/engine/test_config_backup_rules.ahk

; ==============================================================================
; MODULE: Configuration Backup Rule Tests
; DESCRIPTION:
; Which files a backup of the user's settings takes and under which name, and
; the rules, paths and stored lists that are refused before a file is touched.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/scripted_request.ahk





; ============================
; ============================
; ======= 1/ The rules =======
; ============================
; ============================

_UpdBkr_Block() => Map("folder", "saves", "manifest", "list.json", "unfinished", "cut.json", "kinds", Map("pre_install", "before", "pre_restore", "undo"),
	"include_extensions", [".TOML", ".json"], "exclude_dirs", ["saves", "Counts"],
	"personal_code", Map("extensions", Map("windows", [".json"], "linux", [".toml"]), "files", ["w.toml"], "settings_file", "a.toml", "switches", ["x.on"]))

; What reading the rules says after one change, "" when they are admitted.
_UpdBkr_Refusal(Change) {
	Block := _UpdBkr_Block()
	Defaults := Map("config_backup", Block)
	Change.Call(Block, Defaults)
	try ConfigBackup_Rules(Defaults)
	catch Error as Refusal
		return Refusal.Message
	return ""
}

_UpdBkr_Rules() {
	Rules := ConfigBackup_Rules(Map("config_backup", _UpdBkr_Block()))
	AssertEqual("saves list.json", Rules["folder"] . " " . Rules["manifest"])
	AssertEqual("before undo", Rules["kinds"]["pre_install"] . " " . Rules["kinds"]["pre_restore"])
	AssertEqual(".toml .json 2", Rules["extensions"][1] . " " . Rules["extensions"][2] . " " . Rules["extensions"].Length)
	AssertTrue(Rules["excluded"].Has("SAVES") && Rules["excluded"].Has("counts"), "a folder's case is not its name")
	AssertEqual(2, Rules["excluded"].Count)
	Shared := ConfigBackup_Rules()
	AssertTrue(Shared["excluded"].Has(Shared["folder"]), "the shared rules are admitted")
	NoBlock := "updater defaults declare no config_backup block", NoName := "config_backup needs a folder and a manifest name"
	NoKind := "config_backup needs two distinct kind prefixes", NoExtension := "config_backup lists no extension"
	BadExtension := "config_backup has an invalid extension", BadFolder := "config_backup has an invalid excluded folder"
	NoOwn := "config_backup must exclude its own folder"
	NoCode := "config_backup does not say what personal code is"
	AssertEqual(".json .toml w.toml a.toml x.on", Rules["code_extensions"]["windows"][1] . " " . Rules["code_extensions"]["linux"][1] . " " . Rules["code_files"][1] . " " . Rules["settings_file"] . " " . Rules["code_switches"][1])
	AssertEqual(ConfigKey.HOTSTRINGS_DYNAMIC_USER_CODE_ENABLED, Shared["code_switches"][1], "the switch that runs the person's code")
	AssertEqual("workflows.json workflow_approvals.json", Shared["code_files"][1] . " " . Shared["code_files"][2])
	AssertEqual("config.toml .ahk 1 3", Shared["settings_file"] . " " . Shared["code_extensions"]["windows"][1] . " " . Shared["code_extensions"]["windows"].Length . " " . Shared["code_extensions"].Count)
	Rows := [
		[(Block, All) => 0, ""],
		[(Block, All) => All.Delete("config_backup"), NoBlock],
		[(Block, All) => All["config_backup"] := [], NoBlock],
		[(Block, All) => Block.Delete("folder"), NoName],
		[(Block, All) => Block["folder"] := "a\b", NoName],
		[(Block, All) => Block.Delete("unfinished"), "config_backup does not name the file of an unfinished restore"],
		[(Block, All) => Block["unfinished"] := "a/b", "config_backup does not name the file of an unfinished restore"],
		[(Block, All) => Block.Delete("manifest"), NoName],
		[(Block, All) => Block["manifest"] := "", NoName],
		[(Block, All) => Block.Delete("kinds"), NoKind],
		[(Block, All) => Block["kinds"] := [], NoKind],
		[(Block, All) => Block["kinds"].Delete("pre_install"), NoKind],
		[(Block, All) => Block["kinds"].Delete("pre_restore"), NoKind],
		[(Block, All) => Block["kinds"]["pre_install"] := "a/b", NoKind],
		[(Block, All) => Block["kinds"]["pre_restore"] := "..", NoKind],
		[(Block, All) => Block["kinds"]["pre_restore"] := "before", NoKind],
		[(Block, All) => Block.Delete("include_extensions"), NoExtension],
		[(Block, All) => Block["include_extensions"] := ".toml", NoExtension],
		[(Block, All) => Block["include_extensions"] := [], NoExtension],
		[(Block, All) => Block["include_extensions"].Push(7), BadExtension],
		[(Block, All) => Block["include_extensions"].Push("toml"), BadExtension],
		[(Block, All) => Block["include_extensions"].Push(".a.b"), BadExtension],
		[(Block, All) => Block["include_extensions"].Push("."), BadExtension],
		[(Block, All) => Block["exclude_dirs"].Push(".."), BadFolder],
		[(Block, All) => Block["exclude_dirs"].Push(7), BadFolder],
		[(Block, All) => Block["exclude_dirs"].RemoveAt(1), NoOwn],
		[(Block, All) => Block.Delete("exclude_dirs"), NoOwn],
		[(Block, All) => Block["exclude_dirs"] := "saves", NoOwn],
		[(Block, All) => Block.Delete("personal_code"), NoCode],
		[(Block, All) => Block["personal_code"].Delete("extensions"), NoCode],
		[(Block, All) => Block["personal_code"]["extensions"] := [], NoCode],
		[(Block, All) => Block["personal_code"]["extensions"]["windows"] := [], NoCode],
		[(Block, All) => Block["personal_code"].Delete("switches"), NoCode],
		[(Block, All) => Block["personal_code"]["settings_file"] := "a/b", NoCode],
		[(Block, All) => Block["personal_code"].Delete("files"), NoCode],
		[(Block, All) => Block["personal_code"]["files"] := ["a/w.toml"], "config_backup copies no such file of personal code"],
		[(Block, All) => Block["personal_code"]["files"] := ["w.sh"], "config_backup copies no such file of personal code"],
		[(Block, All) => Block["personal_code"]["extensions"]["linux"] := [".sh"], "config_backup copies no file of a code extension"]]
	for Index, Row in Rows
		AssertEqual(Row[2], _UpdBkr_Refusal(Row[1]), "row " . Index)
	Refusal := ""
	try ConfigBackup_Rules([])
	catch Error as Err
		Refusal := Err.Message
	AssertEqual(NoBlock, Refusal)
}
Test("Backup rules: rules with one thing wrong are refused (config-backup-rules)", _UpdBkr_Rules)

_UpdBkr_Paths() {
	for Name in ["a", "a.b", "..a", "..."]
		AssertTrue(_ConfigBackup_IsName(Name), "a name: " . Name)
	for Name in ["", ".", "..", "a/b", "a\b", "/", "\", 7, Map()]
		AssertEqual(false, _ConfigBackup_IsName(Name), "no name, case " . A_Index)
	for Path in ["a", "a/b.toml", "..a/b", "a/...", "a b/c"]
		AssertTrue(ConfigBackup_IsContained(Path), "inside: " . Path)
	for Path in ["", 7, Map(), "/", "/a", "a/", "a//b", "..", "../a", "a/..", "a/../b", ".", "./a", "a/.", "a/./b", "a\b", "..\a",
		"C:", "C:a", "a:b", "a/b:stream"]
		AssertEqual(false, ConfigBackup_IsContained(Path), "refused, case " . A_Index)
	AssertEqual("C:\x\a\b", _ConfigBackup_Join("C:\x", "a/b"))
	AssertEqual("C:\x\a", _ConfigBackup_Join("C:\x\/", "a"))
	for Dir, Root in Map("c:\", "c:\", "C:/", "C:\", "C:\\", "C:\", "C:\x\", "C:\x", "C:\x/", "C:\x", "C:", "C:", "\\pc\x\", "\\pc\x")
		AssertEqual(Root, _ConfigBackup_Root(Dir), "the folder " . Dir)
	Rules := Map("extensions", [".toml", ".json"])
	for Name in ["a.toml", "a.TOML", "a.b.json"]
		AssertTrue(_ConfigBackup_EndsWith(Rules["extensions"], Name), "saved: " . Name)
	for Name in ["", ".toml", ".json", "a.tomlx", "atoml", "a.exe"]
		AssertEqual(false, _ConfigBackup_EndsWith(Rules["extensions"], Name), "left out: " . Name)
}
Test("Backup rules: a path never leaves the settings folder (config-backup-rules)", _UpdBkr_Paths)

_UpdBkr_Clock() {
	Time := ConfigBackup_Clock()
	AssertTrue(RegExMatch(Time["stamp"], "^(\d{8})-(\d{6})$", &Stamp) > 0, Time["stamp"])
	AssertTrue(Abs(DateDiff(Stamp[1] . Stamp[2], A_NowUTC, "Seconds")) <= 5, "the time is now, in UTC")
	AssertEqual(FormatTime(Stamp[1] . Stamp[2], "yyyy-MM-dd'T'HH:mm:ss'Z'"), Time["iso"], "both name one moment")
}
Test("Backup rules: a backup is dated in universal time (config-backup-rules)", _UpdBkr_Clock)





; =======================================
; =======================================
; ======= 2/ The order of backups =======
; =======================================
; =======================================

_UpdBkr_Order() {
	Record(At, Tag, Id) => Map("created_at", At, "tag", Tag, "id", Id)
	Sign(Left, Right) {
		Order := _ConfigBackup_CompareOrder(Left, Right)
		return Order > 0 ? 1 : Order < 0 ? -1 : 0
	}
	Ladder := [Record("1", "", "z-9"), Record("2", "", "a"), Record("2", "", "a-2"), Record("2", "", "a-9"), Record("2", "", "a-10"),
		Record("2", "", "a-11"), Record("2", "", "a-99999999999999999999"), Record("2", "", "b-1"), Record("3", "", "a")]
	for Low, Older in Ladder
		for High, Newer in Ladder
			AssertEqual(Low == High ? 0 : Low < High ? -1 : 1, Sign(Older, Newer), Older["id"] . " and " . Newer["id"])
	AssertEqual(1, Sign(Record("2", "v-9", "a-v-9"), Record("2", "v-10", "a-v-10")), "the end of a tag is not a count")
	AssertEqual(1, Sign(Record("2", "", "a-9"), Record("2", "", "a-010")), "nor is a number with a zero before it")
}
Test("Backup rules: the last of the same second is the newest (config-backup-rules)", _UpdBkr_Order)
