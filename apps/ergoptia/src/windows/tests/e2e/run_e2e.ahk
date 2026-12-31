; apps/ergoptia/src/windows/tests/e2e/run_e2e.ahk

; ==============================================================================
; MODULE: E2E Virtual-Keyboard Test Harness (AutoHotkey)
; DESCRIPTION:
; End-to-end test harness for the ErgoptiPlus hotstring engine. Validates the
; full expansion pipeline using two complementary strategies:
;
;   Strategy A — Pure engine injection (headless):
;     Feeds characters one by one into HSE_FeedChar to drive the custom
;     hotstring engine, then inspects _Stub_RecordedSends to verify that
;     the correct backspace sequence and replacement text were dispatched.
;     This runs entirely in-process without any OS window and is safe in
;     headless CI (GitHub Actions windows-latest).
;
;   Strategy B — Owned native Windows Edit controls (mandatory):
;     Feeds the same production registration, matching and dispatch pipeline,
;     inserts literal text with native Edit messages and forwards actual emitted
;     atomic payloads to a private hidden Edit. The control's
;     text is observed independently after every input and expansion. This tier
;     covers native Unicode erasure and text storage. Physical InputHook and
;     SendInput delivery remain outside this isolated tier.
;
;   Strategy C — Actual TextSender output (mandatory):
;     Calls production TextSend and its real SendText builtin against a private
;     foreground Edit. Literal and JSON NUL requests must refuse exactly once
;     and preserve the receiver; a Unicode control must actually arrive. This
;     tier runs in Windows CI or a private Wine display and starts no physical
;     driver hotkeys or input hook.
;
; CORPUS:
; Every shared vector is replayed through the production registration factories,
; matching, dispatch and intercepted native sender. A virtual document applies
; the actual emitted deletions and text, proving retained context and casing.
; Explicit terminator consumption selects the end-character path, matching the
; macOS and Linux corpus consumers. The sender is the sole substituted boundary.
;
; USAGE (CI):
;   AutoHotkey64.exe run_e2e.ahk
; ==============================================================================

#Requires Autohotkey v2.0+
; The driver's own ceiling, as in run_all.ahk.
#MaxThreads 64
SetWorkingDir(A_ScriptDir)
#Warn All, StdOut
#Warn VarUnset, Off
; Reject malformed discovery options before loading any test or input seam.
_RejectE2eArguments(Message) {
	FileAppend("Invalid E2E runner arguments: " . Message . "`n", "**")
	ExitApp(2)
}

global _AHK_DRY_RUN := false
global _AHK_DUMP_PLAN := ""
for _E2eArg in A_Args {
	if _E2eArg == "--dry-run" {
		if _AHK_DRY_RUN
			_RejectE2eArguments("duplicate --dry-run")
		_AHK_DRY_RUN := true
	} else if SubStr(_E2eArg, 1, 12) == "--dump-plan=" {
		if _AHK_DUMP_PLAN != ""
			_RejectE2eArguments("duplicate --dump-plan")
		_AHK_DUMP_PLAN := SubStr(_E2eArg, 13)
		if Trim(_AHK_DUMP_PLAN) == ""
			_RejectE2eArguments("--dump-plan needs a nonempty path")
	} else
		_RejectE2eArguments("unknown option: " . _E2eArg)
}

; Load the test framework first so Assert / Test / RunTests are available.
#Include ../test_framework.ahk
; Explicit launch receipts remain private; ordinary CI keeps its sibling file.
global TEST_RESULTS_FILE := _TestResultsPath(A_ScriptDir . "\test_results.txt")
_TestResultsBeginRun()
; The shared app-context simulators publish into KLHook, just as the main
; runner does. Load the definition here so E2E never depends on ambient state.
#Include ../../metrics/engine/capture/hook.ahk
#Include ../test_stubs.ahk
; The stubs place the roots for tests/; this harness runs one folder deeper.
global _AppDir := A_ScriptDir . "\..\..\.."
global _StaticDir := _AppDir . "\..\.."
global _SharedDir := _AppDir . "\common"
global _DriverDir := _AppDir . "\windows"

; Production engine dependencies (same order as run_all.ahk).
#Include ../../platform/input/created_hotkeys.ahk
#Include ../../core/text/engine/json.ahk
#Include ../../core/lifecycle/engine/app_state.ahk
#Include ../../_generated/window_titles.ahk
#Include ../../core/ui/engine/native_dialogs.ahk
#Include ../../core/ui/engine/style.ahk
#Include ../../_generated/app_dirs.ahk
#Include ../../core/fs/engine/app_folders.ahk
#Include ../../settings/engine/migration/legacy_folder_migration.ahk
#Include ../../core/logger/engine/wall_clock.ahk
#Include ../../core/logger/engine/logger.ahk
#Include ../../metrics/engine/perf/hotpath_profiler.ahk

#Include ../../core/ui/engine/window_utils.ahk
#Include ../../core/text/engine/utils.ahk
; The shared registry, as boot loads it: the engine reads its limits there.
#Include ../../core/text/engine/toml/helpers.ahk
#Include ../../core/timing/engine/config.ahk
#Include ../../core/events/timer_scheduler.ahk
TimingsLoadShared(_SharedDir)
#Include ../../hotstrings/engine/matcher/engine.ahk
#Include ../../hotstrings/engine/matcher/engine_main.ahk
; The dispatcher asks it for the space after the magic key, off by default.
#Include ../../hotstrings/engine/expander/magic_key_space.ahk
; The prefix watcher, the metrics and the field detector stay out of this
; harness: these are the parts of them every expansion calls.
global _PrefixInputContextGeneration := 0, _PrefixDeferredGeneration := 0, _PrefixContentGeneration := 0
global _PrefixFocusedControlToken := 0, _PrefixPrivateResidue := false
PrefixWatcherSuppress(Muted) => HSE_Suppress(Muted)
HotstringPrefixWatcherClaimVisibleDecision(Args*) => 0
HotstringPrefixWatcherInvalidateRegistryProjection() => 0
HotstringPrefixWatcherRefreshRegistryProjection() => 0
_PrefixCommitPostFireEffect(Effect) => 0
TypographyLayer_Hold(Text) => 0
_ResetPrefixBuffer(Args*) => 0
_HSE_QueueFireLog(Args*) => 0
_ResolveFireHType(Spec) => "star"
CapsWordAutoOffObserveOutput(Text) => 0
SFD_WithholdsExpansion(Args*) => false
; Project the same shipped terminator catalogue that production boot loads.
; The bare engine's parser defaults omit the configurable magic terminator.
#Include ../../_generated/terminators.ahk
#Include ../../hotstrings/engine/catalogue/catalogue.ahk
global HSE_Terminators := Terminators()
global HSE_WORD_TERMINATORS := HSE_TerminatorDefaultWordDelimiters()
global HSE_CONSUMED_DELIMITERS := HSE_TerminatorDefaultConsumedDelimiters()
; Every expansion is sent through the tap-hold owner, which lifts an AltGr a
; tap-hold holds around the output (_HSE_SendWithAltGrUp). Without these files
; the call failed, the dispatch logged it and sent nothing, so the harness saw
; an empty expansion. They load in run_all.ahk's order.
#Include ../../platform/input/text_sender.ahk
#Include ../../platform/input/key_state.ahk
#Include ../../keyboard/engine/keys/constants.ahk
#Include ../../tap_hold/engine/roll.ahk
#Include ../../tap_hold/engine/tap_dance.ahk
; The number row (test_e2e_number_row.ahk): the modules the number-row hotkeys
; of layouts/engine/layout.ahk read and run, in run_all.ahk's order. None of
; them registers a hotkey at load; layout.ahk itself, which does, stays out.
#Include ../../core/fs/adapters/file_system.ahk
#Include ../../core/lifecycle/engine/master_gates.ahk
#Include ../../_generated/features_manifest.ahk
#Include ../../menu/engine/manifest_reader.ahk
#Include ../../layouts/engine/registry/ergopti.ahk
#Include ../../layouts/engine/accented_shortcuts.ahk
#Include ../../layouts/engine/shortcut_layout.ahk
#Include ../../../common/settings/data/features/number_row_policy.ahk
#Include ../../../common/settings/data/features/layout_rows_policy.ahk
#Include ../../layouts/engine/registry/shift_caps.ahk
#Include ../../layouts/engine/registry/emulation_hotkeys.ahk
#Include ../../layouts/engine/emulation/number_row_send.ahk
#Include ../../layouts/engine/digit_row_bindings.ahk
#Include ../../layouts/engine/keylayout/parser.ahk
#Include ../../layouts/engine/keylayout/tables.ahk
#Include ../../layouts/engine/keylayout/emulation.ahk
#Include ../../core/crypto/crypto.ahk
#Include ../../layouts/engine/keylayout/registry.ahk
#Include ../../keyboard/engine/star_slot.ahk

; Intercept all Send* calls so they are captured rather than typed to the OS.
InstallHotstringHooks()





; ============================
; ============================
; ======= 1/ Constants =======
; ============================
; ============================

; Magic sentinel used by the engine (mirrors Ergoptia.ahk).
global E2E_MAGIC_KEY := Chr(0x2605)  ; ★ U+2605

; Upper bound for a fired dispatch's deferred suppression release, in multiples
; of HSE_SUPPRESS_RELEASE_DELAY_MS: generous for a loaded CI runner, yet a
; release that never comes still fails the scenario instead of hanging it.
global E2E_SUPPRESSION_RELEASE_FACTOR := 20


; Load the canonical corpus; missing/empty data must fail instead of skipping.
global E2E_SCENARIOS := JsonParse(FileRead(A_ScriptDir
    . "\..\..\..\common\tests\corpus\hotstrings\matcher.cases.json", "UTF-8"))["vectors"]
if !(E2E_SCENARIOS is Array) or E2E_SCENARIOS.Length == 0
    throw Error("The shared hotstring corpus contains no E2E vectors.")
; What a typed sequence leaves on screen, over several mappings.
global E2E_SEQUENCES := JsonParse(FileRead(A_ScriptDir
    . "\..\..\..\common\tests\corpus\hotstrings\sequence.cases.json", "UTF-8"))["vectors"]
if !(E2E_SEQUENCES is Array) or E2E_SEQUENCES.Length == 0
    throw Error("The shared hotstring sequences contain no E2E vectors.")






; =====================================================
; =====================================================
; ======= 2/ Strategy A — Pure engine injection =======
; =====================================================
; =====================================================

; Registers one mapping of the corpus through the production factory.
_E2E_RegisterMapping(Mapping) {
    Flags := Mapping.Get("is_word", false) ? "" : "?"
    ; An explicit consumption policy describes the END path; STAR would fire
    ; before that future character exists. Both Lua E2E consumers do the same.
    if Mapping.Get("auto_expand", false) and !Mapping.Has("terminator_consumed")
        Flags .= "*"
    if Mapping.Get("is_case_sensitive_strict", false)
        Flags .= "C"
    HSE_RegisterFromTomlFlags(Mapping.Get("is_case_sensitive", false),
        Flags, Mapping["trigger"], Mapping["replacement"],
        Map("OnlyText", true, "Priority", HSE_PRIORITY_COMMON, "FinalResult", Mapping.Get("final_result", false)))
}

; Drive real registration and dispatch while applying captured sends to a virtual
; document. Native input hooks and the OS sender are outside this headless tier.
E2E_RunScenarioPure(Scenario, NativeControl := unset) {
    global _HotstringRegistrar, HSE_CONSUMED_DELIMITERS, _SendHook, HSE_CascadeMaxArrows
    SavedSendHook := _SendHook
    SavedRegistrar := _HotstringRegistrar
    SavedConsumed := HSE_CONSUMED_DELIMITERS
    SavedArrows := HSE_CascadeMaxArrows
    HSE_RegistryClear()
    HSE_HardReset()
    ; Release before the reset: HSE_FeedReset ignores a suppressed feed, so a
    ; level still held here would leave the buffer start an unknown boundary.
    HSE_Suppress(false)
    HSE_FeedReset(true)
    ResetHotstringRecorders()
    SimulateRegularApp()
    ; A sequence types its whole text over several mappings; a vector types its
    ; buffer, then its terminator, over one.
    IsSequence := Scenario.Has("mappings")
    if IsSequence
        HSE_CascadeMaxArrows := HSE_CASCADE_MIN_ARROWS
    InputBuffer := IsSequence ? Scenario["typed"] : Scenario.Get("buffer", "")
    Term := IsSequence ? "" : Scenario.Get("terminator", " ")
    AssertTrue(_TextCodepointLength(Term) <= 1, "the corpus terminator must describe one physical character")
    HSE_CONSUMED_DELIMITERS := Scenario.Get("terminator_consumed", false) ? Term : ""
    Document := ""
    DispatchCount := 0
    LogicalBackspaces := 0
    NextSend := 1
    try {
        ; The production factory publishes to HSE directly; the optional
        ; registration recorder is unnecessary. Native output remains intercepted.
        _HotstringRegistrar := 0
        if IsSet(NativeControl)
            _SendHook := _E2E_SendToNativeEdit.Bind(NativeControl)
        for Mapping in IsSequence ? Scenario["mappings"] : [Scenario]
            _E2E_RegisterMapping(Mapping)
        for Char in _TextCodepoints(InputBuffer . Term) {
            Document .= Char
            if IsSet(NativeControl) {
                _E2E_InsertNativeText(NativeControl, Char)
                AssertEqual(Document, NativeControl.Value, "input must reach the owned native Edit")
            }
            Match := HSE_FeedChar(Char)
            if !IsObject(Match)
                continue
            EndChar := HSE_LastEndChar
            AssertTrue(HSE_DispatchMatch(Match, EndChar), "an admitted match must actually dispatch")
            DispatchCount += 1
            EmittedBackspaces := _E2E_ApplyRecordedEdit(&Document, &NextSend)
            if IsSet(NativeControl)
                AssertEqual(Document, NativeControl.Value, "native output must match the independently decoded edit")
            ; Windows deletes an already visible end character and replays it
            ; when retained. The shared count excludes only that physical replay.
            ReplayedEnd := EndChar != "" and !InStr(HSE_CONSUMED_DELIMITERS, EndChar)
            LogicalBackspaces += EmittedBackspaces - (ReplayedEnd ? _TextCodepointLength(EndChar) : 0)
            ; The next key of a sequence comes once the output is out.
            if IsSequence
                _E2E_AwaitSuppressionRelease()
        }
        if DispatchCount > 0
            _E2E_AwaitSuppressionRelease()
        return Map("matched", DispatchCount > 0, "document", Document,
            "backspace_count", LogicalBackspaces, "dispatch_count", DispatchCount)
    } finally {
        _SendHook := SavedSendHook
        _HotstringRegistrar := SavedRegistrar
        HSE_CONSUMED_DELIMITERS := SavedConsumed
        HSE_CascadeMaxArrows := SavedArrows
        HSE_RegistryClear()
        HSE_HardReset()
    }
}

; A fired dispatch releases its suppression on a timer, which only runs once
; this thread yields. Left pending, it made the next scenario's HSE_FeedReset a
; no-op, so a word trigger flush at the buffer start never fired there.
_E2E_AwaitSuppressionRelease() {
    global HSE_Suppressed, HSE_SUPPRESS_RELEASE_DELAY_MS, E2E_SUPPRESSION_RELEASE_FACTOR
    Deadline := A_TickCount + HSE_SUPPRESS_RELEASE_DELAY_MS * E2E_SUPPRESSION_RELEASE_FACTOR
    while HSE_Suppressed > 0 {
        AssertTrue(A_TickCount < Deadline, "a fired dispatch must release its deferred suppression")
        Sleep(HSE_SUPPRESS_RELEASE_DELAY_MS)
    }
}

; Decode the actual atomic edit, never the registry's desired replacement.
_E2E_ApplyRecordedEdit(&Document, &NextSend) {
    global _Stub_RecordedSends
    Deleted := 0
    Applied := 0
    while NextSend <= _Stub_RecordedSends.Length {
        Entry := _Stub_RecordedSends[NextSend++]
        AssertTrue(Entry.args.Length > 0, "a captured native send must carry its payload")
        Payload := Entry.args[1]
        AssertTrue(RegExMatch(Payload, "^\{BackSpace (\d+)\}\{Text\}([\s\S]*)$", &EditMatch),
            "the intercepted sender must emit a recognized atomic text edit: " . Payload)
        Count := Integer(EditMatch[1])
        AssertTrue(Count <= _TextCodepointLength(Document), "an expansion must never delete before the virtual document starts")
        Document := SubStr(Document, 1, StrLen(Document) - _TextTailCodeUnits(Document, Count)) . EditMatch[2]
        Deleted += Count
        Applied += 1
    }
    AssertTrue(Applied > 0, "successful dispatch must produce actual native output")
    return Deleted
}






; ==================================================
; ==================================================
; ======= 3/ Strategy B — Native Edit output =======
; ==================================================
; ==================================================

/** Rejects destroyed, visible or foreign controls before any native message. */
_E2E_AssertNativeControlOwner(EditControl) {
    AssertTrue(DllCall("IsWindow", "Ptr", EditControl.Hwnd), "the owned native Edit must remain alive")
    AssertFalse(DllCall("IsWindowVisible", "Ptr", EditControl.Hwnd), "the owned native Edit must remain hidden")
    AssertEqual(DllCall("GetCurrentProcessId", "UInt"), WinGetPID(EditControl.Hwnd),
        "the native Edit must belong to this test process")
}

/** Inserts literal text through the owned native Edit message boundary. */
_E2E_InsertNativeText(EditControl, Text) {
    _E2E_AssertNativeControlOwner(EditControl)
    SendMessage(0x00C2, 1, StrPtr(Text), EditControl)
}

/** Applies the production sender payload to one owned native control. */
_E2E_SendToNativeEdit(EditControl, FnName, Args*) {
    _E2E_AssertNativeControlOwner(EditControl)
    AssertEqual("SendFinalResult", FnName, "the native tier must receive the production final sender")
    AssertTrue(Args.Length == 2 and !Args[2], "the native sender must preserve its command payload")
    _HOOK_RecordSend(FnName, Args*)
    AssertTrue(RegExMatch(Args[1], "^\{BackSpace (\d+)\}\{Text\}([\s\S]*)$", &EditMatch),
        "the native tier must receive a recognized atomic edit")
    loop Integer(EditMatch[1])
        SendMessage(0x0102, 8, 1, EditControl)
    _E2E_InsertNativeText(EditControl, EditMatch[2])
    return true
}

/** Replays real registration, matching and output into a hidden Windows Edit. */
_E2E_RunNativeEditTest(Scenario) {
    Window := Gui()
    EditControl := Window.AddEdit("w400 h100 Multi WantTab", "")
    Window.Show("Hide")
    try {
        AssertFalse(DllCall("IsWindowVisible", "Ptr", Window.Hwnd),
            "the native fixture must remain hidden")
        AssertEqual(DllCall("GetCurrentProcessId", "UInt"),
            WinGetPID(Window.Hwnd), "the native fixture must belong to this test process")
        Result := E2E_RunScenarioPure(Scenario, EditControl)
        _E2E_AssertScenario(Scenario, Result)
        AssertEqual(Result["document"], EditControl.Value,
            "the owned native control must retain the exact final document")
        return Result
    } finally {
        Window.Destroy()
    }
}





; ====================================
; ====================================
; ======= 4/ Test registration =======
; ====================================
; ====================================

; Named helper used by the loop below — receives the scenario Map directly
; so each Test() callback is bound to a specific scenario via .Bind().
_E2E_RunPureTest(Sc) {
    Result := E2E_RunScenarioPure(Sc)
    _E2E_AssertScenario(Sc, Result)
    return Result
}

/** Shares verdict assertions while keeping native output independently observed. */
_E2E_AssertScenario(Sc, Result) {
    Expected := Sc["expected"]
    if Sc.Has("mappings") {
        AssertEqual(Expected["screen"], Result["document"], "the text left on screen")
        AssertEqual(Expected["expansions"], Result["dispatch_count"], "how many expansions fired")
        return
    }
    InputBuffer := Sc.Get("buffer", "")
    Term := Sc.Get("terminator", " ")
    AssertEqual(Expected["matched"], Result["matched"], "dispatch verdict must match the shared vector")
    if Expected["matched"] {
        AssertEqual(1, Result["dispatch_count"], "a single-trigger vector must dispatch exactly once")
        Prefix := SubStr(InputBuffer, 1, StrLen(InputBuffer) - StrLen(Sc.Get("typed_trigger", Sc["trigger"])))
        RetainedEnd := Sc.Get("terminator_consumed", false) ? "" : Term
        AssertEqual(Prefix . Expected["replacement"] . RetainedEnd, Result["document"],
            "actual emitted edits must preserve context and produce the exact replacement")
        AssertEqual(Expected["backspace_count"], Result["backspace_count"],
            "the real edit must replace the logical number of typed characters")
    } else {
        AssertEqual(0, Result["dispatch_count"], "a rejected mapping must emit no expansion")
        AssertEqual(InputBuffer . Term, Result["document"], "a non-match must leave physical input unchanged")
    }
}

; Register one Test() case per scenario for Strategy A (pure engine).
; .Bind(Sc) creates a new callable with Sc pre-filled as the first argument,
; avoiding the closure-over-loop-variable capture problem.
for _Sc in E2E_SCENARIOS {
    Test("e2e[pure] " . _Sc["id"], _E2E_RunPureTest.Bind(_Sc))
}
for _Sc in E2E_SEQUENCES
    Test("e2e[pure] sequence " . _Sc["id"], _E2E_RunPureTest.Bind(_Sc))

; A word trigger flush at the buffer start must fire right after a scenario
; that fired, whatever order the corpus lists them in: the earlier fire's
; deferred suppression once swallowed the next scenario's feed reset.
_E2E_WordStartAfterFire(Runner := _E2E_RunPureTest) {
    Fired := Map("trigger", "btw", "buffer", "btw", "replacement", "by the way",
        "terminator", " ", "auto_expand", true,
        "expected", Map("matched", true, "replacement", "by the way", "backspace_count", 3))
    WordStart := Map("trigger", "coeur", "buffer", "coeur", "replacement", "c" . Chr(0x153) . "ur",
        "terminator", " ", "auto_expand", true, "is_word", true,
        "expected", Map("matched", true, "replacement", "c" . Chr(0x153) . "ur", "backspace_count", 5))
    _E2E_AssertScenario(Fired, Runner.Call(Fired))
    _E2E_AssertScenario(WordStart, Runner.Call(WordStart))
}
Test("e2e[pure] a word trigger at the buffer start fires right after a fired scenario",
    _E2E_WordStartAfterFire)


; Supplementary characters must exercise the same actual sender replay.
_E2E_UnicodeReplay(Runner := _E2E_RunPureTest) {
    global HSE_WORD_TERMINATORS
    Saved := HSE_WORD_TERMINATORS
    Emoji := Chr(0x1F600)
    try {
        Scenario := Map("trigger", Emoji . "x", "buffer", "A" . Emoji . "x",
            "replacement", "R", "terminator", "", "auto_expand", true,
            "is_case_sensitive", true, "is_case_sensitive_strict", true,
            "expected", Map("matched", true, "replacement", "R", "backspace_count", 2))
        _E2E_AssertScenario(Scenario, Runner.Call(Scenario))
        HSE_WORD_TERMINATORS .= Emoji
        Scenario := Map("trigger", "xy", "buffer", "Axy", "replacement", "R",
            "terminator", Emoji, "terminator_consumed", true,
            "is_case_sensitive", true, "is_case_sensitive_strict", true,
            "expected", Map("matched", true, "replacement", "R", "backspace_count", 3))
        _E2E_AssertScenario(Scenario, Runner.Call(Scenario))
    } finally {
        HSE_WORD_TERMINATORS := Saved
    }
}
Test("e2e[pure] supplementary trigger and completion preserve native edits (unicode-erase)",
    _E2E_UnicodeReplay)
Test("e2e[native-edit] supplementary trigger and completion preserve native edits (unicode-erase)",
    _E2E_UnicodeReplay.Bind(_E2E_RunNativeEditTest))

; The number row on the real layouts of the machine (number-row-e2e).
#Include test_e2e_number_row.ahk

; The native control tier is mandatory and never activates a user window.
for _Sc in E2E_SCENARIOS {
    Test("e2e[native-edit] " . _Sc["id"], _E2E_RunNativeEditTest.Bind(_Sc))
}
for _Sc in E2E_SEQUENCES
    Test("e2e[native-edit] sequence " . _Sc["id"], _E2E_RunNativeEditTest.Bind(_Sc))






/** Records completion without replacing the real TextSend or SendText boundary. */
_E2E_TextSenderComplete(State, Ok, Message) {
    State.Calls += 1
    State.Ok := Ok
    State.Message := Message
}

/** Genuine Unicode keyboard delivery into one exact private Windows Edit. */
_E2E_TextSenderNulReceiver(Position, FromJson := false) {
    Legal := Position == "legal-unicode"
    Left := Position == "head" ? "" : "private_head"
    Right := Position == "tail" ? "" : "private_tail"
    Text := Legal ? Chr(0xE9) . Chr(0x1F642) . " accepted"
        : FromJson ? JsonParse('"' . Left . '\u0000' . Right . '"') : Left . Chr(0) . Right
    Before := "retained "
    Window := Gui()
    Control := Window.AddEdit("w400 h100 Multi", Before)
    State := {Calls: 0, Ok: false, Message: ""}
    PreviousCritical := Critical("Off")
    try {
        ; These real keyboard sends run only in Windows CI or our private Wine
        ; display. No physical driver hotkey module or output seam is installed.
        Window.Show()
        Control.Focus()
        AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000), "the private receiver must become foreground")
        AssertEqual(Window.Hwnd, DllCall("GetForegroundWindow", "Ptr"), "the exact private window must own the foreground")
        AssertEqual(Control.Hwnd, DllCall("GetFocus", "Ptr"), "the exact private Edit must own keyboard focus")
        AssertEqual(DllCall("GetCurrentProcessId", "UInt"), WinGetPID(Control.Hwnd), "the receiver must belong to this runner")
        SendMessage(0x00B1, StrLen(Before), StrLen(Before), Control)
        AssertEqual(Before, Control.Value, "setup must preserve the independent receiver text")
        if !Legal {
            AssertTrue(RegExMatch(Text, "\x00") > 0, "the actual public request must retain its NUL")
            AssertEqual(StrLen(Left) + 1 + StrLen(Right), StrLen(Text), "both sides of the NUL must survive construction")
        }
        TextSend(Text, Map("mode", "direct"), _E2E_TextSenderComplete.Bind(State))
        if Legal {
            Started := A_TickCount
            while Control.Value != Before . Text && A_TickCount - Started < TEST_NATIVE_SETTLE_TIMEOUT_MS
                Sleep(10)
        } else
            Sleep(50)
        _TestPrint("# native-text-receiver position=" . Position . " json=" . FromJson
            . " callback_ok=" . State.Ok . " callbacks=" . State.Calls . " unchanged=" . (Before == Control.Value))
        AssertEqual(1, State.Calls, "the actual sender must complete exactly once")
        if Legal {
            AssertTrue(State.Ok, "real Unicode output must be accepted: " . State.Message)
            AssertEqual("", State.Message, "accepted output must retain no error")
            AssertEqual(Before . Text, Control.Value, "the real Windows receiver must retain every Unicode code unit")
        } else {
            AssertFalse(State.Ok, "unrepresentable NUL text must be refused by the genuine sender")
            AssertTrue(InStr(State.Message, "NUL") > 0, "the generic refusal must explain the unsupported code unit")
            AssertEqual(Before, Control.Value, "refused NUL output must leave the actual native receiver unchanged")
        }
        Sleep(30)
        AssertEqual(1, State.Calls, "late input processing must not repeat completion")
        AssertEqual(Legal ? Before . Text : Before, Control.Value, "no late output may alter the settled receiver")
    } finally {
        Window.Destroy()
        Critical(PreviousCritical)
    }
}

for _E2E_NulPosition in ["head", "middle", "tail"] {
    for _E2E_NulJson in [false, true]
        Test("e2e[native-text] " . _E2E_NulPosition . " NUL from "
            . (_E2E_NulJson ? "JSON" : "literal") . " preserves the actual receiver (native-text-nul-receiver)",
            _E2E_TextSenderNulReceiver.Bind(_E2E_NulPosition, _E2E_NulJson))
}
Test("e2e[native-text] legal Unicode reaches the actual receiver (native-text-nul-receiver)",
    _E2E_TextSenderNulReceiver.Bind("legal-unicode"))





; ==============================
; ==============================
; ======= 5/ Entry point =======
; ==============================
; ==============================

; Safety watchdog: kill the process if RunTests does not exit in time. The corpus
; itself takes 28 s under Wine, so the limit stands well above a whole run.
; This prevents the CI job from hanging indefinitely if AHK's message loop
; stays alive after ExitApp (e.g. a pending one-shot SetTimer keeps the
; process persistent on some CI runners).
global _E2E_WATCHDOG_MS := 90000
SetTimer(_E2E_Watchdog, -_E2E_WATCHDOG_MS)

; E2E owns its two registering files without joining the unit shard inventory.
_E2E_PlanModuleOf(File) {
    Normalized := StrLower(StrReplace(File, "/", "\"))
    for Name in ["run_e2e.ahk", "test_e2e_number_row.ahk"] {
        if Normalized == StrLower(A_ScriptDir . "\" . Name)
            return "e2e"
    }
    throw Error("The E2E plan does not own the registering file: " . File)
}

_E2E_Watchdog() {
    global _E2E_WATCHDOG_MS
    try FileAppend("WATCHDOG: forced exit after " . _E2E_WATCHDOG_MS . " ms`r`n", "*")
    ExitApp(2)
}

RunTests(_E2E_PlanModuleOf)
