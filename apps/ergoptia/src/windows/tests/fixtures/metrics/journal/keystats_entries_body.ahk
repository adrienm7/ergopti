; tests/fixtures/metrics/journal/keystats_entries_body.ahk

; ==============================================================================
; MODULE: Journal Entry Point Cases
; DESCRIPTION:
; The rows each public entry point writes, the marking of generated text, and the
; files of a journal: its paths, its atomic replacement and its first ledger lines.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include keystats_core.ahk

; A row as "key=value|", without its identity and time; a list gives its length.
Shown(Row) {
	Text := ""
	for Key, Value in Row
		if Key != "timestamp" && Key != "_event_id"
			Text .= Key . "=" . (IsObject(Value) ? "[" . Value.Length . "]" : Value) . "|"
	return Text
}

Last() => Shown(Keystats._pending_entries[-1])





; =======================
; =======================
; ======= 1/ Rows =======
; =======================
; =======================

Case_Switches() {
	Same(1, KL_LogAppSwitch("editor.exe", "mail.exe"))
	Same("duration_ms=0|next_app=mail.exe|prev_app=editor.exe|type=app_switch|", Last())
	Same(1, KL_LogAppSwitch("editor.exe", "mail.exe", 40, "Letter", , , , , , "2026-01-02 23:59:59.999"))
	Same("2026-01-02 23:59:59.999", Keystats._pending_entries[2]["timestamp"])
	Same("duration_ms=40|next_app=mail.exe|prev_app=editor.exe|type=app_switch|", Last())
	Same(1, KL_LogWindowSwitch("editor.exe", "Letter", "Bill"))
	Same("app=editor.exe|duration_ms=0|next_title=Bill|prev_title=Letter|type=window_switch|", Last())
	Same(1, KL_LogWindowSwitch("editor.exe", "Letter", "Bill", 41, , , , , , "2026-01-02 23:59:59.999"))
	Same("app=editor.exe|duration_ms=41|next_title=Bill|prev_title=Letter|type=window_switch|", Last())
	Same("2026-01-02 23:59:59.999", Keystats._pending_entries[4]["timestamp"])
}

; The writer a caller passes receives the owner's guards and says why it refused.
Case_SwitchPorts() {
	for Log in [KL_LogAppSwitch, KL_LogWindowSwitch] {
		Got := []
		Writer := (Row, &Later, Guard := 0, Commit := 0, Frozen := 0, Refuse := 0) => (Got.Push(Row, Guard, Commit, Refuse, IsObject(Frozen)),
			Later := true, "answer")
		Later := "stale"
		Same("answer", Log("editor.exe", "a", "b", 1, "guard", "commit", "refuse", &Later, Writer))
		Same("1 guard commit refuse 0", Later . " " . Got[2] . " " . Got[3] . " " . Got[4] . " " . Got[5])
		Same(false, Got[1].Has("timestamp"))
		Same("answer", Log("editor.exe", "a", "b", 1, , , , &Later, Writer))
		Later := "stale"
		Log("editor.exe", "a", "b", 1, , , , &Later, (*) => 0)
		Same(false, Later, "a writer that says nothing refused for good")
	}
}

Case_SwitchPrivacy() {
	MetricsFilters.private_browsing := true
	Seen := []
	Refuse := () => Seen.Push(A_IsCritical > 0)
	Later := "stale"
	Same(false, KL_LogAppSwitch("browser.exe", "mail.exe", 5, "News - Incognito", , , Refuse, &Later))
	Same("0 0 1 1", Later . " " . Keystats._pending_entries.Length . " " . Keystats.health_privacy_hits . " " . Seen[1])
	Same(false, KL_LogAppSwitch("browser.exe", "mail.exe", 5, "News - Incognito"))
	Same("2 0", Keystats.health_privacy_hits . " " . A_IsCritical)
	Same(1, KL_LogAppSwitch("browser.exe", "mail.exe", 5, "News"))
	Same(false, KL_LogAppSwitch([], "mail.exe", 5, "News"))
	Same(3, Keystats.health_privacy_hits, "an unreadable owner is private")
	Same(1, Logged("warn Keystats Outgoing app-switch privacy could not be classified: "))
}

Case_Rows() {
	KL_LogSystemEvent("lock")
	Same("action=lock|type=system_event|", Last())
	KL_LogSystemEvent("lock", Map("duration_ms", 5))
	Same("action=lock|duration_ms=5|type=system_event|", Last())
	KL_LogSystemEvent("lock", "text")
	Same("action=lock|type=system_event|", Last())
	KL_LogHotstringSuggested("tr", "text", "personal", "mail.exe")
	Family := KL_HotstringFamily("personal")
	Same("app=mail.exe|h_type=" . Family . "|replacement=text|trigger=tr|type=hotstring_suggested|", Last())
	KL_LogHotstringSuggested("tr", "text")
	Same("app=editor.exe|h_type=" . KL_HotstringFamily("unknown") . "|replacement=text|trigger=tr|type=hotstring_suggested|", Last())
	KL_LogHotstringDismissed("tr", "text", "personal", "mail.exe")
	Same("app=mail.exe|h_type=" . Family . "|replacement=text|trigger=tr|type=hotstring_dismissed|", Last())
	KL_LogHotstringDismissed("tr", "text")
	Same("app=editor.exe|h_type=" . KL_HotstringFamily("unknown") . "|replacement=text|trigger=tr|type=hotstring_dismissed|", Last())
	Done := 0
	Same(1, KL_LogHotstringSuggestedGuarded("tr", "text", "personal", () => true, () => Done += 1))
	Same("app=editor.exe|h_type=" . Family . "|replacement=text|trigger=tr|type=hotstring_suggested|", Last())
	Same(1, KL_LogHotstringSuggestedGuarded("tr", "text", "personal", () => true, () => Done += 1, "mail.exe"))
	Same("app=mail.exe|h_type=" . Family . "|replacement=text|trigger=tr|type=hotstring_suggested|", Last())
	Same(0, KL_LogHotstringSuggestedGuarded("tr", "text", "personal", () => false, () => Done += 1))
	Same("2 9", Done . " " . Keystats._pending_entries.Length)
	Keystats.initialized := false
	KL_LogHotstringSuggested("tr", "text"), KL_LogHotstringDismissed("tr", "text")
	Same(false, KL_LogHotstringSuggestedGuarded("tr", "text", "personal", () => true, () => Done += 1))
	Same("2 9", Done . " " . Keystats._pending_entries.Length)
}

Case_ModelRows() {
	KL_LogLlm("generated", Map("app", "mail.exe", "model", "m"))
	Same("app=mail.exe|model=m|type=llm_generated|", Last())
	KL_LogLlm("generated", 0)
	Same("type=llm_generated|", Last())
	KL_LogLlmFailed(Map("app", "mail.exe", "failure_reason", "timeout"))
	Same("app=mail.exe|failure_reason=timeout|predictions=[0]|type=llm_generation_failed|", Last())
	KL_LogLlmFailed(0)
	Same("predictions=[0]|type=llm_generation_failed|", Last())
	KL_LogLlmSuggested("mail.exe", 3)
	Same("app=mail.exe|count=3|type=llm_suggested|", Last())
	KL_LogLlmDismissed("mail.exe", ["a", "b"])
	Same("all_predictions=[2]|app=mail.exe|type=llm_dismissed|", Last())
	KL_LogLlmAccepted("hello", "mail.exe", ["a", "b"], 2)
	Same("all_predictions=[2]|app=mail.exe|chosen_index=2|net_saved_chars=5|prediction=hello|type=llm_accepted|", Last())
}





; =================================
; =================================
; ======= 2/ Generated text =======
; =================================
; =================================

Marks() => Keystats.synth_active . " " . Keystats.synth_type . " " . Keystats.synth_private . " " . Keystats.scalar_epoch . " "
	. Keystats.scalar_fragment

Case_Marks() {
	Same("0 none 0 1 0", Marks())
	Keystats.scalar_fragment := 5
	Critical(35)
	Outer := KL_MarkSynthetic("hotstring")
	Same(35, A_IsCritical)
	Same("1 hotstring 0 2 0", Marks())
	Same("roi-discard", Calls())
	Inner := KL_MarkSynthetic("llm", "yes")
	Same("2 llm 1 3 0", Marks())
	Same("llm 1 hotstring 0", Inner["source"] . " " . Inner["private"] . " " . Outer["source"] . " " . Outer["private"])
	Keystats.scalar_fragment := 5
	Same(true, KL_ClearSynthetic(Outer, "timer"))
	Same("1 llm 1 4 0", Marks(), "the private text is still being typed")
	for Stranger in [Outer, Map("source", "llm", "private", true), 0]
		Same(false, KL_ClearSynthetic(Stranger))
	Same("1 llm 1 4 0", Marks())
	Same(true, KL_ClearSynthetic(Inner))
	Same(35, A_IsCritical)
	Same("0 none 0 5 0", Marks())
	Critical("Off")
	First := KL_MarkSynthetic("hotstring", true), Second := KL_MarkSynthetic("llm")
	Same("2 llm 1 7 0", Marks())
	KL_ClearSynthetic(Second)
	Same("1 hotstring 1 8 0", Marks(), "the source falls back to the one still typing")
	KL_ClearSynthetic(First)
	Same("0 none 0 9 0", Marks())
	Held := [KL_MarkSynthetic("hotstring"), KL_MarkSynthetic("llm"), KL_MarkSynthetic("hotstring")]
	KL_ClearSynthetic(Held[3])
	Same("2 llm", Keystats.synth_active . " " . Keystats.synth_type, "the last one still typing")
}

Case_Session() {
	KL_SetSessionApp("a"), KL_SetSessionTitle("b"), KL_SetSessionLayout("c"), KL_SetSessionUrl("d"), KL_SetSessionFieldRole("e")
	Same("a b c d e", Keystats.session_app . " " . Keystats.session_title . " " . Keystats.session_layout . " " . Keystats.session_url
		. " " . Keystats.session_field_role)
	KL_BumpMouseClick(), KL_BumpMouseClick(), KL_BumpMouseScroll(), KL_BumpMouseDistance(5), KL_BumpMouseDistance(7)
	Same("2 1 12", Keystats.session_clicks . " " . Keystats.session_scrolls . " " . Keystats.mouse_distance)
	Same("01234567…", KL_GetDeviceShortId())
	Keystats.device_id := ""
	Same("", KL_GetDeviceShortId())
}





; ========================
; ========================
; ======= 3/ Files =======
; ========================
; ========================

Case_Paths() {
	for Folder in ["C:\m", "C:\m\", "C:/m/"] {
		KL_ResolvePaths(Folder, "dev")
		Root := A_Index == 3 ? "C:/m/" : "C:\m\"
		Same(Root . "|" . Root . "by_device\dev\|" . Root . ".gitignore", Keystats.metrics_dir . "|" . Keystats.by_device_dir . "|"
			. Keystats.gitignore_path)
		Text := ""
		for Name in ["device_json_path", "data_sql_path", "today_log_path", "state_json_path"]
			Text .= SubStr(Keystats.%Name%, StrLen(Keystats.by_device_dir) + 1) . " "
		Same("device.json data.sql today.log state.json ", Text)
	}
	Kept := Map("TMP", EnvGet("TMP"), "TEMP", EnvGet("TEMP"))
	try {
		EnvSet("TMP", "C:\one\/"), EnvSet("TEMP", "C:\two")
		Same("C:\one\", KL_ResolveTmpdir())
		Keystats.device_id := "dev"
		Same("C:\one\ergopti_metrics\dev\db.sqlite", KL_GetSqlitePath())
		EnvSet("TMP", "")
		Same("C:\two\", KL_ResolveTmpdir())
		; Neither variable: Windows answers the profile. Set but empty, it answers
		; noise, and no session has them so.
		EnvSet("TMP"), EnvSet("TEMP")
		Same(RTrim(A_Temp, "\/") . "\", KL_ResolveTmpdir())
	} finally {
		for Name, Value in Kept
			EnvSet(Name, Value)
	}
}

Case_Ignore() {
	Keystats.gitignore_path := Child.root . "\.gitignore"
	KL_EnsureGitignore()
	Text := FileRead(Keystats.gitignore_path, "UTF-8")
	Same("today.log", StrSplit(Trim(Text, "`n"), "`n")[-1])
	Same(1, InStr(Text, "#"))
	FileDelete(Keystats.gitignore_path)
	FileAppend("mine", Keystats.gitignore_path)
	KL_EnsureGitignore()
	Same("mine", FileRead(Keystats.gitignore_path), "a person's own file stays")
}

; The names of the files of the case's folder.
Files() {
	Text := ""
	loop files Child.root . "\*"
		Text .= A_LoopFileName . " "
	return Text
}

Case_Replace() {
	Path := Child.root . "\kept.json"
	Old := Path . ".1-1.tmp", New := Path . ".1-2.tmp"
	FileAppend("x", Old), FileAppend("x", New)
	FileSetTime(DateAdd(A_Now, -3, "Days"), Old)
	KL_WriteAtomic(Path, "é1")
	Same("é1 kept.json kept.json.1-2.tmp ", FileRead(Path, "UTF-8") . " " . Files(), "only a run long gone is swept")
	FileSetTime(DateAdd(A_Now, -3, "Days"), New)
	KL_WriteAtomic(Path, "é2")
	Same("é2 kept.json kept.json.1-2.tmp ", FileRead(Path, "UTF-8") . " " . Files(), "swept once in a process")
	Same(3, FileGetSize(Path), "no byte order mark")
	; Nothing to sweep in a bare name
	_KL_ReapStaleTemps("kept.json", 0)
	_KL_ReapStaleTemps(Child.root . "\", 0)
	Same("kept.json kept.json.1-2.tmp ", Files())
}

Case_ReplaceRefused() {
	Path := Child.root . "\kept.json"
	KL_WriteAtomic(Path, "old")
	Holder := FileOpen(Path, "r-rwd")
	Failure := 0, Started := A_TickCount
	try KL_WriteAtomic(Path, "new")
	catch Any as Err
		Failure := Err
	finally Holder.Close()
	Same("OSError KL_WriteAtomic", Type(Failure) . " " . Failure.What)
	Same(1, InStr(Failure.Message, "MoveFileExW failed for '" . Path) > 0 || InStr(Failure.Extra, "MoveFileExW failed for '" . Path) > 0)
	Same(true, A_TickCount - Started >= TimingsGet("keystats", "state_rename_retry_ms") - 16, "it waits once before it gives up")
	Same("old kept.json ", FileRead(Path) . " " . Files(), "no stage is left behind")
	; A file held a moment is replaced by the second try
	Holder := FileOpen(Path, "r-rwd")
	SetTimer(() => Holder.Close(), -1)
	KL_WriteAtomic(Path, "new")
	Same("new", FileRead(Path))
	Failure := 0
	try KL_WriteAtomic(Child.root . "\absent\kept.json", "x")
	catch Any as Err
		Failure := Err
	Same("Atomic state stage write was incomplete.", Failure.Message)
}

Case_Line() {
	Path := Child.root . "\lines"
	KL_AppendLine(Path, "é"), KL_AppendLine(Path, "b")
	Same("é`nb`n", FileRead(Path, "UTF-8"))
	KL_MkdirP(Child.root . "\a\b")
	Same("D", FileExist(Child.root . "\a\b"))
	KL_MkdirP(Path)
	Same("é`nb`n", FileRead(Path, "UTF-8"), "a file in the way stays")
}

Child_Main([Case_Switches, Case_SwitchPorts, Case_SwitchPrivacy, Case_Rows, Case_ModelRows, Case_Marks, Case_Session, Case_Paths,
	Case_Ignore, Case_Replace, Case_ReplaceRefused, Case_Line])
ExitApp(0)
