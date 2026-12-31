; tests/unit/core/lifecycle/entry_boot/test_entry_boot_checks.ahk

; ==============================================================================
; MODULE: Entry File Function Expectations
; DESCRIPTION:
; What the functions the entry file declares answered in the booted driver of
; test_entry_boot.ahk: the personal shortcuts, the single owner gate and the
; small owners handed to the take-over and the layout poll.
; ==============================================================================

#Requires AutoHotkey v2.0

_EB_Facts(Boot, Expected) {
	for Name, Value in Expected
		_EB_Fact(Boot, Name, Value)
}

_EB_PersonalShortcuts(Boot) {
	_EB_Facts(Boot, Map("allow_reload", "1000", "allow_reload_refused", "type;type;type;type;type;type;type;type;",
		"create_reloads", "exit 0", "create_reload_said", "1", "create_bom", "239 187 191", "create_template", "1",
		"stub_bom", "239 187 191", "again", "1", "again_said", "0", "lost_stub_quiet", "1", "lost_stub_said", "0 1",
		"edited_stub", "exit 0", "empty_path", "0", "number_path", "0", "writer_refused", "0",
		"writer_refused_file", "0", "stub_refused", "0", "stub_refused_file", "0", "critical", "0 30"))
	_EB_Facts(Boot, Map("publish_two", "0 0 0", "publish_text", "0 0 0", "publish_mismatch", "0 0 0",
		"publish_unread", "0 0 0", "publish_replace_refused", "0 0 0", "publish_replace_text", "0 0 0",
		"publish_held", "0 0 0", "publish_lease_lost", "0 0 0", "publish_lease_free", "1",
		"publish_done", "1 1 0", "publish_create_flag", "0", "publish_replaced", "1 newer", "publish_real", "1 own",
		"publish_lost_race", "1 own 1 0", "publish_over_existing", "1 own", "publish_no_file_after_race", "0 0 0",
		"publish_stage_unique", "1", "publish_stage_shape", "1"))
	Stub := Boot["facts"]["stub_text"]
	for Line in ["; Auto-generated forwarding stub — do not edit.", ";     <personal>", "#Include *i <personal>"]
		AssertContains(Stub, Line, "the forwarding stub")
	_EB_ShortcutsTold(Boot)
	_EB_PublicationTold(Boot)
	_EB_CompiledTold(Boot)
}

; What the log says when the personal shortcuts file is made, kept or refused.
_EB_ShortcutsTold(Boot) {
	Made := "info Personal shortcuts file created from template at '<data>\told\mine.ahk'."
	Forwarded := "|info Personal shortcuts forwarding stub refreshed at '<stub>'."
		. "|info Personal shortcuts file/stub (re)created; skipping Reload (caller opted out)."
	Unwritten := "0|error Generated personal-shortcuts stage write was not durable at '"
	_EB_Facts(Boot, Map(
		"capability_refused", "personal-shortcuts compiled capability must be Boolean,"
			. "personal-shortcuts startup-smoke capability must be Boolean",
		"told_empty_path", "0|warn EnsurePersonalShortcutsFile called with empty Path — skipping.",
		"told_root", Unwritten . "\ergopti_entry_probe.ahk.<stage>' (status=0)."
			. "|warn Could not create personal shortcuts file at '\ergopti_entry_probe.ahk': "
			. "the personal shortcuts file could not be published atomically.",
		"told_created", "1|" . Made . Forwarded, "told_unchanged", "1", "told_marked_stub", "1",
		"told_file_lost", "exit 0|" . Made
			. "|info Reloading to pick up freshly-written personal shortcuts chain.",
		"told_stub_refused", Unwritten . "<stub>.<stage>' (status=0)."
			. "|warn Could not write forwarding stub at '<stub>': "
			. "the forwarding stub could not be published atomically.",
		"told_both", "1|" . Made . Forwarded))
	_EB_Facts(Boot, Map("stub_reads", "1", "both_reads", "2", "both_create_only", "10",
		"both_folders", "<driver>\_generated;",
		"stub_exact", "; Auto-generated forwarding stub — do not edit.\n"
			. "; Forwards to the user's personal shortcuts file located at:\n;     <personal>\n"
			. "; Edit that file (e.g. via the tray menu) rather than this stub.\n#Include *i <personal>\n"))
}

_EB_PublicationTold(Boot) {
	File := "<data>\told_publish\file.ahk"
	Stage := "0|error Generated personal-shortcuts stage "
	Differs := Stage . "verification failed at '" . File . ".<stage>' (expected=4 chars/U+98, observed="
	_EB_Facts(Boot, Map("lease_kind", "personal-shortcuts-publication",
		"told_held", "0|error Could not publish generated personal shortcuts at '" . File
			. "': another configuration transaction owns the target.",
		"told_not_written", Stage . "write was not durable at '" . File . ".<stage>' (status=0).",
		"told_other_text", Differs . "2 chars/U+88).", "told_no_text", Differs . "-1 chars/U+-1).",
		"told_empty_text", Differs . "0 chars/U+-1).",
		"told_not_moved", "0|error Generated personal-shortcuts atomic publication failed from '" . File
			. ".<stage>' to '" . File . "' (status=0).",
		"told_lease_lost", "0|error Generated personal-shortcuts publication lost its config lease for '" . File . "'."))
}

; A compiled driver forwards from the folder its #Include reads, below the user's
; application data, and says so when Windows gives it no such folder.
_EB_CompiledTold(Boot) {
	_EB_Facts(Boot, Map("compiled_source_stub_kept", "1",
		"told_compiled", "1|info Personal shortcuts forwarding stub refreshed at '<data>\"
			. AppDirsWindowsSupportRelative() . "\_generated\personal_shortcuts.ahk'."
			. "|info Personal shortcuts file/stub (re)created; skipping Reload (caller opted out).",
		"told_compiled_homeless", "0|warn EnsurePersonalShortcutsFile: cannot resolve LocalAppData — skipping stub creation."))
	Stub := Boot["root"] . "\" . AppDirsWindowsSupportRelative() . "\_generated\personal_shortcuts.ahk"
	AssertContains(FileRead(Stub, "UTF-8"), "#Include *i " . Boot["root"] . "\told\compiled.ahk", "the compiled stub")
}

_EB_Gate(Boot) {
	Taken := "|acquired|handle=1|suspended=0|"
	_EB_Facts(Boot, Map("gate_free", "kept" . Taken,
		"gate_taken_over", "kept" . Taken . "takeover takeover-budget suspended=1;",
		"gate_taken_over_former", "kept" . Taken . "takeover takeover-budget suspended=1;",
		"gate_recovery_free", "kept" . Taken,
		"gate_reload", "kept" . Taken . "await takeover-budget suspended=1;",
		"gate_reload_prepared", "kept" . Taken . "await takeover-budget suspended=0;",
		"gate_reload_keys", "kept" . Taken . "await takeover-budget suspended=0;",
		"gate_reload_paused", "kept|acquired|handle=1|suspended=1|await takeover-budget suspended=1;",
		"gate_recovery_waited", "1", "gate_free_waited", "0", "gate_taken_over_waited", "0"))
	_EB_GateRefusals(Boot)
}

_EB_GateRefusals(Boot) {
	Refused := Boot["facts"]["gate_refused"]
	Former := Boot["facts"]["gate_refused_former"]
	AssertContains(Refused, "owns the single-owner mutex after 4321 ms", "the log names the lock and the wait")
	AssertContains(Former, "owns the former single-owner mutex after 4321 ms", "the former name is told apart")
	AssertContains(Boot["facts"]["gate_recovery"], "mutex after 300 ms", "a recovery copy only waits its own time")
	AssertContains(Boot["facts"]["gate_reload_refused"], "mutex after 4321 ms", "a successor waits as long as a launch")
	for Text in [Refused, Former] {
		Assert(InStr(Text, "exit 0|yield|") == 1, "a refused takeover yields: " . Text)
		AssertContains(Text, "line WARNING ", "the refusal is logged as a warning")
		AssertContains(Text, "window asked no after=0 suspended=1;", "the user is told why")
		Assert(!InStr(Text, "relaunch"), "no relaunch unasked")
	}
	AssertContains(Boot["facts"]["gate_refused_retry"], "relaunch;", "asking to retry relaunches")
	for Name, Code in Map("updating", "exit 0|yield|", "recovery", "exit 0|yield|") {
		Text := Boot["facts"]["gate_" . Name]
		Assert(InStr(Text, Code) == 1 && !InStr(Text, "window"), Name . " leaves without a window: " . Text)
		AssertContains(Text, "line WARNING ", Name)
	}
	AssertContains(Boot["facts"]["gate_updating"], "|suspended=1|", "a refused copy keeps its hotkeys released")
	After := Boot["facts"]["gate_reload_refused"]
	Assert(InStr(After, "exit 0|yield|") == 1, "a successor whose predecessor stays leaves: " . After)
	AssertContains(After, "window still there after=1 suspended=1;", "a failed reload is told")
	Lock := Boot["facts"]["gate_lock_failed"]
	Assert(InStr(Lock, "exit 1|fatal|handle=0|") == 1, "a lock that cannot be made ends the process: " . Lock)
	AssertContains(Lock, "line ERROR ", "it is logged as an error")
	AssertContains(Lock, "window lock-failed after=0 suspended=1", "and told, the keys released")
	AssertContains(Lock, "(wait=0xFFFFFFFF, error=", "the log says no wait was made")
	Assert(!InStr(Lock, "error=0)") && !InStr(Lock, "error=6)"), "the error is the lock's own, not a later one: " . Lock)
	AssertContains(Boot["facts"]["gate_wait_unknown"], "(wait=0x00000005, error=0)", "an unknown answer is logged as it is")
	AssertContains(Boot["facts"]["gate_wait_failed"], "(wait=0xFFFFFFFF, error=1234)", "a failed wait gives its error")
}

_EB_Tail(Boot) {
	_EB_Facts(Boot, Map("update_checks", "poll;notify;", "reveal", "0", "replay", "0001 clicked",
		"boot_save_saved", "[queue boot-delay 0 0;]", "boot_save_ending", "[]", "boot_save_frozen", "[]",
		"boot_save_refused", "[queue boot-delay 0 0;report the boot full-configuration save wake-up;]",
		"boot_save_refused_ending", "[queue boot-delay 0 0;]",
		"hook_started", "kept begin keyboard hook;start;end keyboard hook: unified hook armed;",
		"port_missing", "", "port_same", "1", "port_owners", "1111", "port_now", "1",
		"port_reload", "reload 0 0 1 1;", "port_number_row", "row 1234;menu;",
		"poll_quiet", "follow 4321;4321 0 0 3 4 1 0 1;",
		"poll_listed", "follow 4321;4321 1 1 3 4 1 0 1;follow 4321;4321 0 0 3 4 1 0 1;"))
	Assert(InStr(Boot["facts"]["hook_refused"], "exit 1 ") == 1, "a hook that cannot start ends the driver: "
		. Boot["facts"]["hook_refused"])
	_EB_Fact(Boot, "poll_busy", "follow 4321;4321 0 0 3 4 1 1 1;follow 4321;4321 0 0 3 4 1 1 1;"
		. "follow 4321;4321 0 0 3 4 1 0 1;follow 4321;4321 0 0 3 4 1 1 1;")
	; A driver that followed the new layout under a held key would leave that key down.
	_EB_Fact(Boot, "poll_held_keys", "follow 4321;4321 0 0 3 4 1 1 1;follow 4321;4321 0 0 3 4 1 1 1;"
		. "follow 4321;4321 0 0 3 4 1 1 1;follow 4321;4321 0 0 3 4 1 0 1;")
}
