# Mutation lot: actions-workflows-windows

Actions and workflows. Branch `mutation/actions-workflows-windows`. Tests: windows. Rules: [README.md](README.md).

## Progress (28 December, 12:00 Paris): judged again with the repaired tool

Branch `mutation/actions-workflows-windows-end`, merged with `dev` `726a445b87`. Each file ran alone with the tool of
`dc04c85e66`, `--check-equivalents --rejudge-unnamed --workers=2 --budget=2400`. The configuration first named only the
tests that name two functions of the lot: 17 test files of the lot itself and 81 other unit tests that name its functions
were missing, so a mutant only they kill counted as a survivor (`79486510c9`, `856be87cd4`).

| File                | Mutants | Killed | Timeout | Equivalent | Not run | Left                               |
| ------------------- | ------: | -----: | ------: | ---------: | ------: | ---------------------------------- |
| `actions`           |     998 |    713 |       0 |          0 |     285 | 0                                  |
| `editor_host`       |     490 |    480 |       0 |         10 |       0 | 0                                  |
| `effects`           |     702 |    628 |       0 |          2 |      72 | 0                                  |
| `interpreter`       |     534 |    504 |       0 |          2 |      28 | 0                                  |
| `model`             |     903 |    860 |       0 |          2 |      41 | 0                                  |
| `mouse_control`     |      72 |     59 |       0 |          7 |       0 | 5, a real Windows only (1 invalid) |
| `ocr_capture`       |     150 |    149 |       0 |          1 |       0 | 0                                  |
| `open_target`       |     880 |    859 |      14 |          6 |       0 | 0 (1 invalid)                      |
| `power_actions`     |      57 |     54 |       0 |          2 |       0 | 0 (1 invalid)                      |
| `program_actions`   |     533 |    440 |       0 |          2 |      91 | 0                                  |
| `program_providers` |     878 |    838 |       5 |         35 |       0 | 0                                  |
| `radio_actions`     |      37 |     35 |       0 |          1 |       0 | 0 (1 invalid)                      |
| `runner`            |     703 |    663 |       5 |         31 |       0 | 4, since killed by `4aff00bb0e`    |
| `screen`            |     348 |    334 |       0 |         14 |       0 | 0                                  |
| `screen_brightness` |     282 |    241 |       0 |          2 |      39 | 0                                  |
| `speech_actions`    |      56 |     53 |       0 |          3 |       0 | 0                                  |
| `step_value`        |      22 |     21 |       0 |          1 |       0 | 0                                  |
| `system_actions`    |     738 |    668 |       0 |          2 |      68 | 0                                  |
| `take_note`         |     611 |    590 |       3 |         16 |       0 | 1, since killed by `2936fa87b9`    |
| `user_actions`      |     865 |    816 |       0 |          2 |      47 | 0                                  |
| `win`               |     651 |    646 |       0 |          5 |       0 | 0                                  |
| `window_placement`  |     145 |    140 |       0 |          4 |       0 | 0 (1 invalid); 2 equivalents added |

`brightness.ahk` and `ocr_capture_action.ahk` were not run again (100 % at the earlier final run). « Not run » are mutants
of code that runs as the script loads: each meets the whole suite, about ten minutes under Wine, and the time budget
left them. Of the 337 listed equivalents, the 187 this run did not judge are not in the table. `mouse_control.ahk`: line 104 (three
mutants, `GetPhysicalCursorPos` must fail) and lines 126-127 (two, a monitor away from the origin) need a real Windows.

Left: one run of every file without `--budget` (the 671 not run, 55 to 110 hours of this 4-core Wine host: a larger host
or the Windows CI), then this page and its TSV go.

## Progress (27 December, 08:25 UTC, work stopped before the end)

Branch `mutation/actions-workflows-windows-tests`. Tests written for every file, every
survivor then killed or listed as an equivalent in the configuration (335 entries, each
naming one mutant, challenged by a second reader). **100 % is not proven**: the final
run with `--check-equivalents` covered only two files.

| Final run (`--check-equivalents`) | Result                      |
| --------------------------------- | --------------------------- |
| `brightness.ahk`                  | 100 % (95 killed, 7 listed) |
| `ocr_capture_action.ahk`          | 100 % (43 killed)           |
| the 22 other files                | to run                      |

Known to be left after the last measurements of each file:

- `mouse_control.ahk`, not listed: line 104 (three mutants, `GetPhysicalCursorPos`
  must fail) and lines 126-127 (two, a monitor away from the origin).
- `radio_actions.ahk` line 41: eight mutants of the PowerShell text, killed by hand;
  the repaired tool should judge them.
- `open_target.ahk`: the seven `OPEN_TARGET_KINDS` strings, killed by hand; judged
  only without `--quick`.

Bugs fixed, each with a test seen red: `chcp` called without a path; the « New
workflow… » binding kept after the editor closed; a step stopped while announced still
performed; a port answering during the deadline's cancel let the run go on; an empty
front-application name raised; keep-awake took `-1` for « no previous move »; an
incomplete interpreter receipt accepted; a start that raises kept its listener and
nested records.

Seen, not fixed: the shared Lua owner (`common/engine/owner.lua`, lot
`actions-workflows-lua`) keeps `parents` and `children` when a nested start raises;
`WorkflowScreen.__New` raises « Item has no value » when `poll_ms` is missing.

Resume: from this branch, merge the latest `dev`, then take the repaired tool without
committing it
(`git checkout 56288bac93 -- tools/mutation ':!tools/mutation/modules'`) and run, one
file at a time:
`node tools/mutation/run.cjs tools/mutation/modules/actions-workflows-windows.mutation.json --file=<path> --check-equivalents --rejudge-unnamed --workers=3`.
Then remove this page and its TSV.

## Work to do

**No file of this lot is measured**: no mutant was judged, there is no score, and the TSV beside this page holds only its header. The coverage run was cut by the session's deadline: it recorded 159 of the 183 selected unit test files (those naming at least two functions defined in these files). The configuration is `actions-workflows-windows.mutation.json`.

Sources are edited under `{packages}/features/actions/` and `{packages}/features/workflows/`, not in the mounted copies under `{ergoptia.windows}/`.

### Probably untested

No recorded test entered these functions, and none of the 24 unrecorded files names them. A test outside the selection, or an unrecorded one reaching them indirectly, may still run them: search before writing.

| File                                     | Count | Functions                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        |
| ---------------------------------------- | ----: | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `actions/catalog/program_providers.ahk`  |     7 | `_Route`, `_Identity`, `_Guard`, `_Discover`, `ProgramProviderRawStrings`, `ProgramProviderClean`, `ProgramProviderArrayJson`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `actions/adapters/mouse_control.ahk`     |     6 | `_MCZeroPos`, `_MCZeroBounds`, `MCSetPos`, `MCGetPosStrict`, `MCGetMonitorCount`, `MCGetMonitorBounds`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `actions/adapters/screen_brightness.ahk` |     2 | `ScreenBrightnessData`, `_ScreenBrightnessNotifyUnsupported`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `actions/engine/actions.ahk`             |    35 | `_GestureWithPasteAdmission`, `GestureScreenshotInstant`, `GesturePromptPrediction`, `GestureTranslateContext`, `GestureRunMenuCommand`, `GestureOpenConfiguredURL`, `GestureOpenChatGpt`, `GestureRunShellTarget`, `GesturePickColor`, `GestureTakeNote`, `GestureSearchWeb`, `_GestureSearchWebSelectionReady`, `GestureTeleportMouse`, `GestureDisplayMirrorToggle`, `_GestureMakeWrapTransform`, `GestureWrapSelection`, `GestureSendKeys`, `_GesturePastePlainSend`, `_GesturePastePlainRestore`, `GesturePastePlain`, `GestureOpenIfExists`, `GestureToggleOrFocusUI`, `_GestureToggleUIPage`, `_GestureGuiHwnd`, `GestureGenericToggleUI`, `_GestureGenericToggleUIWith`, `_GestureIsTerminalForeground`, `GestureSaveAndReload`, `GestureEditPersonalShortcuts`, `GestureActionPickerIds`, `GestureActionPickerItems`, `GestureHotstringActionChoices`, `_GesturePickerActionItem`, `_GestureActionRequirementHint`, `_GestureHeadingText`               |
| `actions/engine/ocr_capture.ahk`         |     5 | `OcrCaptureNotices`, `OcrCaptureText`, `_OcrCaptureFinish`, `_OcrCaptureSelected`, `_OcrCaptureRecognised`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `actions/engine/ocr_capture_action.ahk`  |     6 | `OcrCaptureSetPorts`, `_OcrCaptureDefaultPorts`, `_OcrCaptureSelect`, `_OcrCaptureNotify`, `_OcrCaptureLog`, `OcrCaptureAction`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  |
| `actions/engine/open_target.ahk`         |    21 | `_OpenTarget_Result`, `_OpenTarget_ListHas`, `_OpenTarget_HasControl`, `_OpenTarget_Count`, `_OpenTarget_Balanced`, `_OpenTarget_Unwrap`, `_OpenTarget_StripTrailing`, `_OpenTarget_ValidTail`, `_OpenTarget_ValidIPv6`, `_OpenTarget_DomainTld`, `_OpenTarget_ExpandVariables`, `_OpenTarget_WindowsPath`, `_OpenTarget_Registry`, `_OpenTarget_FileUri`, `_OpenTarget_DrivePath`, `_OpenTarget_HomePath`, `_OpenTarget_SchemeUrl`, `_OpenTarget_Address`, `_OpenTarget_BareFileName`, `_OpenTarget_Token`, `OpenTarget_Classify`                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `actions/engine/power_actions.ahk`       |     4 | `GestureSysSleepComputer`, `_GestureSysSuspend`, `GestureSysEndSession`, `_GestureSysEndSessionDone`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| `actions/engine/program_actions.ahk`     |     3 | `ProgramActions_Available`, `ProgramActions_BindingSupported`, `_ProgramActions_StoredAction`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `actions/engine/radio_actions.ahk`       |     3 | `GestureRadioScript`, `GestureSysRadioToggle`, `_GestureSysRadioDone`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| `actions/engine/speech_actions.ahk`      |     4 | `_SpeechActionStop`, `GestureSpeakSelection`, `_SpeechActionNothingSelected`, `_SpeechActionSpeak`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `actions/engine/system_actions.ahk`      |    32 | `_GestureSys`, `_GestureRunSystemAction`, `_GestureScheduleConfirmedSystemAction`, `_GestureRunConfirmedSystemAction`, `_GestureInvokeConfirmedSystemAction`, `GestureSysSleepDisplays`, `_GestureSysPowerOffDisplays`, `GestureSysToggleDarkMode`, `GestureSysToggleHiddenFiles`, `GestureSysMicMuteToggle`, `GestureSysClearClipboard`, `GestureSysMonitorCenter`, `GestureSysCenterMouse`, `GestureSysOpenApp`, `GestureSysQuitRefusal`, `GestureSysIsSharedHost`, `GestureSysQuitFrontmostApp`, `GestureSysForceQuitTarget`, `GestureSysForceQuitFrontmost`, `GestureSysEmptyTrash`, `_GestureSysEmptyTrashDone`, `GestureSysEjectAllDisks`, `GestureSysIsFileSystemPath`, `GestureSysExplorerWindowFor`, `GestureSysExplorerSelectedPaths`, `GestureSysExplorerFolderPath`, `_GestureSysActiveExplorer`, `_GestureSysActiveFolder`, `GestureSysUnblockFileSelection`, `GestureSysOpenTerminalHere`, `GestureSysCreateTextFile`, `GestureSysNewTextFileHere` |
| `actions/engine/take_note.ahk`           |    30 | `_TakeNoteTitleMatchesFile`, `_HasNativeNul`, `NowTick`, `IsSuspended`, `FileExists`, `CreateEmptyFile`, `FindWindow`, `SelectedTab`, `SelectTab`, `IsActive`, `IsExactWindow`, `Maximize`, `SendFinal`, `Schedule`, `WarnTimeout`, `ReportError`, `_TakeNoteDocumentKey`, `_TakeNoteWindowAdmits`, `_TakeNoteBoundDocument`, `_TakeNoteBindWindow`, `_TakeNoteQueueFromFeatures`, `TakeNoteRequest`, `_TakeNoteQueueFinalize`, `TakeNoteRevokePending`, `_TakeNoteCurrent`, `_TakeNoteFinish`, `_TakeNoteExpire`, `_TakeNoteReschedule`, `_TakeNoteAbortIfUnavailable`, `_TakeNotePoll`                                                                                                                                                                                                                                                                                                                                                                         |
| `actions/engine/user_actions.ahk`        |     5 | `_UserActionDefaultPorts`, `_UserActionOpenTerminal`, `_UserActionShellOpen`, `UserActionHiddenShell`, `UserActionReadCapture`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `actions/engine/win.ahk`                 |    10 | `AwakeCreditSession`, `ToggleActivitySimulation`, `AwakeReturnToOrigin`, `AwakeIsIgnoredModifierKey`, `Search`, `_SearchSelectionReady`, `_GetPathCopyCurrent`, `_GetPathRenameCurrent`, `ChangeButtonNames`, `OpenDownloads`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    |
| `actions/engine/window_placement.ahk`    |     8 | `GestureWindowZoneRect`, `GestureWindowCentered`, `_GestureActiveUserWindow`, `_GesturePlaceWindow`, `GestureSysSnapWindow`, `GestureSysCenterWindow`, `GestureSysMinimizeWindow`, `GestureSysAlwaysOnTopToggle`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `workflows/engine/editor_host.ahk`       |     9 | `_WorkflowEditorStrings`, `_WorkflowEditorPickParameter`, `_WorkflowEditorMenuItems`, `_WorkflowEditorPickPath`, `_WorkflowEditorReadText`, `_WorkflowEditorReadBytes`, `_WorkflowEditorPorts`, `WorkflowsEditorOpenForBinding`, `WorkflowsEditorOpen`                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| `workflows/engine/effects.ahk`           |    35 | `_WorkflowAfter`, `_WorkflowSendShortcut`, `_WorkflowTypeText`, `_WorkflowOpen`, `_WorkflowProcessName`, `_WorkflowFocusApp`, `_WorkflowAppFront`, `_WorkflowClipboardGet`, `_WorkflowClipboardSet`, `_WorkflowMouseMove`, `_WorkflowMouseClick`, `_WorkflowRunAction`, `_WorkflowMenuCommand`, `_WorkflowNotify`, `_WorkflowShell`, `_WorkflowShellDone`, `_WorkflowShellSettle`, `_WorkflowShellCancel`, `_WorkflowVisionReady`, `_WorkflowWindowImage`, `_WorkflowCapture`, `_WorkflowTemplate`, `_WorkflowMatch`, `_WorkflowRecognize`, `_WorkflowSave`, `_WorkflowConfigPath`, `_WorkflowReadConfigFile`, `_WorkflowWriteConfigFile`, `_WorkflowWatchEscape`, `_WorkflowNotice`, `_WorkflowOnKeyDown`, `WorkflowsRun`, `WorkflowsChoices`, `WorkflowsRunEntryAction`, `WorkflowsRunBinding`                                                                                                                                                                 |

Unrecorded test files (under `tests/unit/`): `ai/nav_event_owner/test_terminal_output_custody.ahk`, `ai/nav_event_owner/test_terminal_route_metadata.ahk`, `ai/navigation/test_accept_claim_dispatch.ahk`, `ai/navigation/test_accept_injects_exact_text.ahk`, `ai/navigation/test_nav_hotkey_native_transaction.ahk`, `ai/navigation/test_nav_hotkey_transaction.ahk`, `ai/navigation/test_offer_withdrawal.ahk`, `ai/navigation/test_tab_accept_policy.ahk`, `ai/navigation/test_tab_accepts_visible_prediction.ahk`, `ai/prediction/test_bridge_buffer_cap.ahk`, `ai/prediction/test_engine_pointer_dismiss.ahk`, `ai/prediction/test_failed_prediction_owner.ahk`, `settings/engine/persistence/test_unused_keys.ahk`, `settings/engine/scope/test_personal_editor_menu_scope.ahk`, `settings/engine/transition/test_temporal_custody.ahk`, `shortcuts/adapters/test_screen_brightness.ahk`, `shortcuts/engine/take_note/test_takenote_native_probe_decisions.ahk`, `shortcuts/engine/test_keepawake_session_parity.ahk`, `shortcuts/engine/test_keepawake_timer_owner.ahk`, `shortcuts/engine/test_ocr_capture.ahk`, `shortcuts/engine/test_program_providers.ahk`, `shortcuts/engine/test_run_program_actions.ahk`, `shortcuts/engine/test_shortcuts.ahk`, `shortcuts/engine/test_wrap_selection_action.ahk`.

### Tasks

Imitate the unit tests that already drive these modules through injected ports (search `tests/unit` for the function prefix); each test states what the user sees. New files only, included by `run_all.ahk`.

- **Agent 1, targets and search** (`open_target.ahk`, `win.ahk`): a URL, path, registry key, address or bare file name is classified as such, a malformed one is not; search and copy path act on the current selection only; the activity simulation stops on a key or the mouse.
- **Agent 2, notes and programs** (`take_note.ahk`, `program_actions.ahk`, `program_providers.ahk`): the note goes only into its own window and tab, a late or withdrawn request types nothing; a program action runs only when admitted; a provider list is discovered, invalidated and resolved.
- **Agent 3, system actions** (`system_actions.ahk`, `power_actions.ahk`, `radio_actions.ahk`, `window_placement.ahk`): nothing destructive (empty trash, force quit, end session) runs before its confirmation; a shared host process is never killed; each window zone gives its rectangle.
- **Agent 4, selection actions** (`actions.ahk`, `user_actions.ahk`, `ocr_capture*.ahk`, `speech_actions.ahk`): paste plain restores the clipboard; a wrap or transform keeps the selection's text; a user command's output, overflow, timeout and cancellation are reported; OCR and speech say when nothing can be done.
- **Agent 5, workflow effects and editor** (`effects.ahk`, `editor_host.ahk`): each step kind drives its port once with its values; Escape cancels a running workflow and its shell; a config file that cannot be read or written is reported; the editor answers its page.
- **Agent 6, devices** (`mouse_control.ahk`, `screen_brightness.ahk`, `brightness.ahk`): positions and monitor bounds; an unsupported screen says so once; a canceled request reports nothing.

### Suspected bugs

None: the code was not reviewed.

## Files and number of mutants

The number of possible changes the tool lists in each file; nothing says yet how
many the tests notice.

| File                                                                        | Mutants |
| --------------------------------------------------------------------------- | ------: |
| `packages/features/actions/src/windows/engine/actions.ahk`                  |     998 |
| `packages/features/workflows/src/windows/engine/model.ahk`                  |     903 |
| `packages/features/actions/src/windows/engine/open_target.ahk`              |     902 |
| `packages/features/actions/catalog/platforms/windows/program_providers.ahk` |     876 |
| `packages/features/actions/src/windows/engine/user_actions.ahk`             |     862 |
| `packages/features/actions/src/windows/engine/system_actions.ahk`           |     738 |
| `packages/features/workflows/src/windows/engine/effects.ahk`                |     703 |
| `packages/features/workflows/src/windows/engine/runner.ahk`                 |     683 |
| `packages/features/actions/src/windows/engine/win.ahk`                      |     663 |
| `packages/features/actions/src/windows/engine/take_note.ahk`                |     611 |
| `packages/features/actions/src/windows/engine/program_actions.ahk`          |     534 |
| `packages/features/workflows/src/windows/engine/interpreter.ahk`            |     534 |
| `packages/features/workflows/src/windows/engine/editor_host.ahk`            |     479 |
| `packages/features/workflows/src/windows/engine/screen.ahk`                 |     348 |
| `packages/features/actions/src/windows/adapters/screen_brightness.ahk`      |     282 |
| `packages/features/actions/src/windows/engine/ocr_capture.ahk`              |     150 |
| `packages/features/actions/src/windows/engine/window_placement.ahk`         |     145 |
| `packages/features/actions/catalog/platforms/windows/brightness.ahk`        |     102 |
| `packages/features/actions/src/windows/engine/radio_actions.ahk`            |      95 |
| `packages/features/actions/src/windows/adapters/mouse_control.ahk`          |      72 |
| `packages/features/actions/src/windows/engine/power_actions.ahk`            |      57 |
| `packages/features/actions/src/windows/engine/speech_actions.ahk`           |      56 |
| `packages/features/actions/src/windows/engine/ocr_capture_action.ahk`       |      43 |
| `packages/features/workflows/src/windows/engine/step_value.ahk`             |      22 |
