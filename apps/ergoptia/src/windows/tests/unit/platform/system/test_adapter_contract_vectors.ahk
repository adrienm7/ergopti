; tests/unit/platform/system/test_adapter_contract_vectors.ahk

; ==============================================================================
; MODULE: Adapter Contract Behaviour Tests (AutoHotkey)
; DESCRIPTION:
; Executes the contractTestVectors() scenarios defined in each
; _shared/core/ports/*.spec.js — translated into AHK so they run under the
; standard run_all.ahk test runner without any external dependency.
;
; APPROACH:
; Each port section hard-codes the relevant contractTestVectors() inputs and
; expected outputs, mirroring the JS source. Side-effectful OS APIs
; (TrayTip, SendInput, ComObject) are exercised only through try/catch
; smoke tests to verify they do not throw — no real keyboard injection
; or notification display occurs in the CI environment.
;
; NOTE: Adapters that require OS state not available in the runner
; (e.g. a window in focus for KeyboardHook) are tested at the
; structural level only — the contractTestVectors assert "no_exception"
; and correct return types rather than observable side effects.
; ==============================================================================

; The site image folder the tray vectors draw from (RepoPaths.Abs), found from
; the checkout root as a source run finds it; standalone fixtures include this
; file without the runner's stubs.
#Include %A_LineFile%\..\..\..\..\..\_generated\repo_paths.ahk





; ====================================================
; ====================================================
; ======= 1/ Helpers: side-effect interceptors =======
; ====================================================
; ====================================================

; Records the most recent TrayTip call so we can assert without displaying UI.
global _ACV_TrayTipCalls := []
_ACV_RecordTrayTip(Body, Title, Flags) {
	global _ACV_TrayTipCalls
	_ACV_TrayTipCalls.Push(Map("title", Title, "body", Body, "flags", Flags))
}

; Records SendInput / SendText calls so we can assert key counts.
global _ACV_SendCalls := []
_ACV_RecordSend(Text) {
	global _ACV_SendCalls
	_ACV_SendCalls.Push(Text)
}

; Reset all recorders before each logical test group.
_ACV_ResetRecorders() {
	global _ACV_TrayTipCalls, _ACV_SendCalls
	_ACV_TrayTipCalls := []
	_ACV_SendCalls    := []
}




; =====================================================
; =====================================================
; ======= 2/ Notifier contract vectors ==============
; =====================================================
; =====================================================

_RunNotifierContractVectors() {
	; send_info — does not throw
	_Result_send_info() {
		Err := "", ContractThrew := false
		try {
			NotifierSend("Configuration loaded.", Map("level", "info"))
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "Notifier send_info must not throw: " . Err)
	}
	Test("Notifier: send_info does not throw", _Result_send_info)

	; send_warning — does not throw
	_Result_send_warning() {
		Err := "", ContractThrew := false
		try {
			NotifierSend("API key not set.", Map("level", "warning"))
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "Notifier send_warning must not throw: " . Err)
	}
	Test("Notifier: send_warning does not throw", _Result_send_warning)

	; send_error — does not throw
	_Result_send_error() {
		Err := "", ContractThrew := false
		try {
			NotifierSend("Config missing.", Map("level", "error"))
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "Notifier send_error must not throw: " . Err)
	}
	Test("Notifier: send_error does not throw", _Result_send_error)

	; send with no opts — does not throw
	_Result_send_no_opts() {
		Err := "", ContractThrew := false
		try {
			NotifierSend("Hello.", 0)
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "Notifier send with opts=0 must not throw: " . Err)
	}
	Test("Notifier: send with no opts does not throw", _Result_send_no_opts)
}
_RunNotifierContractVectors()




; =========================================================
; =========================================================
; ======= 3/ TimerScheduler contract vectors =============
; =========================================================
; =========================================================

_RunTimerSchedulerContractVectors() {
	; after returns a handle (non-zero)
	_Result_after_returns_handle() {
		Handle := TimerAfter(1.0, (*) => "")
		Assert(Handle != 0, "TimerAfter must return a non-zero handle")
		TimerCancel(Handle)
	}
	Test("TimerScheduler: after() returns a cancellable handle", _Result_after_returns_handle)

	; every returns a handle
	_Result_every_returns_handle() {
		Handle := TimerEvery(1.0, (*) => "")
		Assert(Handle != 0, "TimerEvery must return a non-zero handle")
		TimerCancel(Handle)
	}
	Test("TimerScheduler: every() returns a cancellable handle", _Result_every_returns_handle)

	; cancel on a valid handle does not throw
	_Result_cancel_valid() {
		Handle := TimerAfter(10.0, (*) => "")
		Err := "", ContractThrew := false
		try {
			TimerCancel(Handle)
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "TimerCancel on valid handle must not throw: " . Err)
	}
	Test("TimerScheduler: cancel(handle) does not throw", _Result_cancel_valid)

	; cancel on 0 (null handle) does not throw
	_Result_cancel_null() {
		Err := "", ContractThrew := false
		try {
			TimerCancel(0)
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "TimerCancel(0) must not throw: " . Err)
	}
	Test("TimerScheduler: cancel(0) is safe", _Result_cancel_null)

	; cancelAll does not throw
	_Result_cancel_all() {
		TimerAfter(10.0, (*) => "")
		TimerAfter(10.0, (*) => "")
		Err := "", ContractThrew := false
		try {
			TimerCancelAll()
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "TimerCancelAll must not throw: " . Err)
	}
	Test("TimerScheduler: cancelAll() does not throw", _Result_cancel_all)
}
_RunTimerSchedulerContractVectors()




; ===================================================
; ===================================================
; ======= 4/ FileSystem contract vectors ===========
; ===================================================
; ===================================================

_RunFileSystemContractVectors() {
	TmpPath := A_Temp . "\acv_fs_test_" . A_TickCount . ".txt"

	; read on missing file returns 0 (falsy)
	_Result_read_missing() {
		Result := FSRead(TmpPath . "_no_such_file")
		Assert(Result = 0 or Result = "", "FSRead on missing file must return falsy")
	}
	Test("FileSystem: read missing file returns falsy", _Result_read_missing)

	; write returns truthy and creates the file
	_Result_write_creates() {
		try FileDelete(TmpPath)
		Result := FSWrite(TmpPath, "hello world")
		Assert(Result != 0, "FSWrite must return truthy on success")
		Assert(FSExists(TmpPath) != 0, "file must exist after FSWrite")
		try FileDelete(TmpPath)
	}
	Test("FileSystem: write creates file and returns truthy", _Result_write_creates)

	; read after write returns the written content
	_Result_read_after_write() {
		FSWrite(TmpPath, "test content")
		Content := FSRead(TmpPath)
		Assert(Content = "test content", "FSRead must return what was written")
		try FileDelete(TmpPath)
	}
	Test("FileSystem: read after write returns correct content", _Result_read_after_write)

	; append adds content after existing data
	_Result_append() {
		FSWrite(TmpPath, "line1")
		FSAppend(TmpPath, "line2")
		Content := FSRead(TmpPath)
		Assert(InStr(Content, "line1") > 0, "append must preserve original content")
		Assert(InStr(Content, "line2") > 0, "append must add new content")
		try FileDelete(TmpPath)
	}
	Test("FileSystem: append preserves and adds content", _Result_append)

	; exists returns truthy for existing file
	_Result_exists_true() {
		FSWrite(TmpPath, "x")
		Result := FSExists(TmpPath)
		Assert(Result != 0, "FSExists must return truthy for existing file")
		try FileDelete(TmpPath)
	}
	Test("FileSystem: exists returns truthy for existing file", _Result_exists_true)

	; exists returns falsy for missing file
	_Result_exists_false() {
		try FileDelete(TmpPath)
		Result := FSExists(TmpPath)
		Assert(Result = 0 or Result = "", "FSExists must return falsy for missing file")
	}
	Test("FileSystem: exists returns falsy for missing file", _Result_exists_false)

	; delete removes the file
	_Result_delete() {
		FSWrite(TmpPath, "to delete")
		FSDelete(TmpPath)
		Result := FSExists(TmpPath)
		Assert(Result = 0 or Result = "", "file must not exist after FSDelete")
	}
	Test("FileSystem: delete removes the file", _Result_delete)

	; delete on missing file does not throw
	_Result_delete_missing() {
		try FileDelete(TmpPath)
		Err := "", ContractThrew := false
		try {
			FSDelete(TmpPath)
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "FSDelete on missing file must not throw: " . Err)
	}
	Test("FileSystem: delete missing file is a no-op", _Result_delete_missing)

	_Result_delete_classifies_native_receipt() {
		Deleted := (*) => Map("deleted", true, "error", 0)
		Missing := (*) => Map("deleted", false, "error", 2)
		MissingParent := (*) => Map("deleted", false, "error", 3)
		AccessDenied := (*) => Map("deleted", false, "error", 5)
		AssertTrue(_FSDeleteWith("C:\fixture", Deleted))
		AssertTrue(_FSDeleteWith("C:\fixture", Missing),
			"an already absent file is an idempotent delete success")
		AssertTrue(_FSDeleteWith("C:\fixture", MissingParent),
			"an absent parent proves the target file is absent")
		AssertFalse(_FSDeleteWith("C:\fixture", AccessDenied),
			"an access failure must not masquerade as absence")
	}
	Test("FileSystem: delete classifies one native receipt (fs-delete-native-receipt)",
		_Result_delete_classifies_native_receipt)
}
_RunFileSystemContractVectors()




; ===================================================
; ===================================================
; ======= 5/ WindowInfo contract vectors ===========
; ===================================================
; ===================================================

_RunWindowInfoContractVectors() {
	; WIGetFocused always returns a Map, never 0
	_Result_get_focused_returns_map() {
		Result := WIGetFocused()
		Assert(Result is Map, "WIGetFocused must return a Map — got: " . Type(Result))
	}
	Test("WindowInfo: WIGetFocused always returns a Map", _Result_get_focused_returns_map)

	; WIGetFocused result has the four required string fields
	_Result_get_focused_fields() {
		Info := WIGetFocused()
		for Field in ["appId", "windowTitle", "bundleId", "executablePath"] {
			Assert(Info.Has(Field), "WIGetFocused result must have field: " . Field)
			Assert(Info[Field] is String, "WIGetFocused[" . Field . "] must be a String")
		}
	}
	Test("WindowInfo: WIGetFocused result has four string fields", _Result_get_focused_fields)

	; WIGetFocused does not throw
	_Result_get_focused_no_throw() {
		Err := "", ContractThrew := false
		try {
			WIGetFocused()
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "WIGetFocused must not throw: " . Err)
	}
	Test("WindowInfo: WIGetFocused does not throw", _Result_get_focused_no_throw)

	; WIGetAll returns an Array
	_Result_get_all_returns_array() {
		Result := WIGetAll()
		Assert(Result is Array, "WIGetAll must return an Array — got: " . Type(Result))
	}
	Test("WindowInfo: WIGetAll returns an Array", _Result_get_all_returns_array)

	; WIGetAll does not throw
	_Result_get_all_no_throw() {
		Err := "", ContractThrew := false
		try {
			WIGetAll()
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "WIGetAll must not throw: " . Err)
	}
	Test("WindowInfo: WIGetAll does not throw", _Result_get_all_no_throw)
}
_RunWindowInfoContractVectors()




; ==============================================
; ==============================================
; ======= 6/ TrayMenu contract vectors =========
; ==============================================
; ==============================================

_RunTrayMenuContractVectors() {
	; setTooltip does not throw
	_Result_set_tooltip() {
		Err := "", ContractThrew := false
		try {
			TrayMenuSetTooltip("Test tooltip")
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "TrayMenuSetTooltip must not throw: " . Err)
	}
	Test("TrayMenu: setTooltip does not throw", _Result_set_tooltip)

	; setMenu with empty array does not throw
	_Result_set_menu_empty() {
		Err := "", ContractThrew := false
		try {
			TrayMenuSetMenu([])
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "TrayMenuSetMenu([]) must not throw: " . Err)
	}
	Test("TrayMenu: setMenu([]) does not throw", _Result_set_menu_empty)

	; destroy does not throw
	_Result_destroy() {
		Err := "", ContractThrew := false
		try {
			TrayMenuDestroy()
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "TrayMenuDestroy must not throw: " . Err)
	}
	Test("TrayMenu: destroy does not throw", _Result_destroy)

	; The setIcon vectors read A_IconFile, the icon AutoHotkey draws: the earlier
	; spec's setIcon('active') passed because the adapter ignored the string, so
	; nothing a setIcon did could fail (TRAY-04).
	Logo := RepoPaths.Abs("site_img", A_LineFile) . "\logo\logo_simple.ico"
	_Result_set_icon_draws_the_image() {
		try {
			Assert(FileExist(Logo) != "", "the fixture logo must exist: " . Logo)
			AssertTrue(TrayMenuSetIcon(Map("image", Logo)), "set_icon_draws_the_image: an existing file is drawn")
			AssertTrue(InStr(A_IconFile, "logo_simple.ico") > 0, "set_icon_draws_the_image: AutoHotkey draws that file, not " . A_IconFile)
		} finally TrayMenuDestroy()
	}
	Test("TrayMenu: set_icon_draws_the_image (tray-04-2026-11-21)", _Result_set_icon_draws_the_image)

	_Result_set_icon_refuses_a_missing_file() {
		try {
			AssertTrue(TrayMenuSetIcon(Map("image", Logo)))
			Before := A_IconFile
			Missing := A_Temp . "\tray-04-missing-" . A_TickCount . ".ico"
			AssertFalse(TrayMenuSetIcon(Map("image", Missing)), "set_icon_refuses_a_missing_file: a missing file is refused")
			AssertEqual(Before, A_IconFile, "set_icon_refuses_a_missing_file: the previous icon stays, nothing else is drawn")
		} finally TrayMenuDestroy()
	}
	Test("TrayMenu: set_icon_refuses_a_missing_file (tray-04-2026-11-21)", _Result_set_icon_refuses_a_missing_file)

	_Result_set_icon_refuses_a_state_name() {
		try {
			AssertTrue(TrayMenuSetIcon(Map("image", Logo)))
			Before := A_IconFile
			AssertFalse(TrayMenuSetIcon("active"), "set_icon_refuses_a_state_name: the old state string is refused")
			AssertFalse(TrayMenuSetIcon(Map("state", "paused")), "set_icon_refuses_a_state_name: a map without an image is refused")
			AssertEqual(Before, A_IconFile)
		} finally TrayMenuDestroy()
	}
	Test("TrayMenu: set_icon_refuses_a_state_name (tray-04-2026-11-21)", _Result_set_icon_refuses_a_state_name)

	_Result_destroy_then_set_icon_is_safe() {
		try {
			TrayMenuDestroy()
			AssertTrue(TrayMenuSetIcon(Map("image", Logo)), "destroy_then_set_icon_is_safe: the icon comes back")
		} finally TrayMenuDestroy()
	}
	Test("TrayMenu: destroy_then_set_icon_is_safe (tray-04-2026-11-21)", _Result_destroy_then_set_icon_is_safe)
}
_RunTrayMenuContractVectors()




; ===============================================
; ===============================================
; ======= 7/ TextSender contract vectors ========
; ===============================================
; ===============================================

_RunTextSenderContractVectors() {
	; eraseChars(0) is a no-op — does not throw (no keystroke emitted)
	_Result_erase_zero() {
		Err := "", ContractThrew := false, Erased := ""
		try {
			Erased := TextEraseChars(0)
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "TextEraseChars(0) must not throw: " . Err)
		AssertTrue(Erased is Integer && Erased == 1, "erasing nothing succeeded: a caller testing the result reads no failure")
	}
	Test("TextSender: eraseChars(0) is a no-op", _Result_erase_zero)

	; pressKey and send inject real keystrokes — skip in headless CI to avoid
	; accidentally forwarding keystrokes to whatever window has OS focus.
	; Tested manually on developer machines where a safe target window is open.
	InCI := EnvGet("GITHUB_ACTIONS") = "true"

	_Result_press_key() {
		if InCI {
			; Injecting a keystroke into whatever window has focus on a CI runner is
			; genuinely unsafe, so the BEHAVIOUR cannot be exercised here. Asserting
			; true was the wrong response: it reported a pass for something that never
			; ran. What CI can still check is that the entry point exists and routes
			; through the adapter — which is what actually breaks in a refactor.
			Assert(IsSet(TextPressKey), "TextPressKey must exist even where it cannot be exercised")
			Body := _DriverFuncBody("TextPressKey")
			Assert(InStr(Body, "Send") > 0 or InStr(Body, "ControlSend") > 0,
				"TextPressKey must reach a real send primitive — a stub that silently does "
				. "nothing would pass every other test in this file")
			return
		}
		Err := "", ContractThrew := false
		try {
			TextPressKey("Return", [])
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "TextPressKey must not throw: " . Err)
	}
	Test("TextSender: pressKey('Return', []) does not throw", _Result_press_key)

	_Result_send_short(ForceBehavior := false) {
		if InCI && !ForceBehavior {
			; Same reasoning as pressKey above: the injection cannot run here, but the
			; surface can still be held to its contract.
			Assert(IsSet(TextSend), "TextSend must exist even where it cannot be exercised")
			Body := _DriverFuncBody("TextSend")
			Assert(InStr(Body, "Send") > 0 or InStr(Body, "ControlSend") > 0,
				"TextSend must reach a real send primitive")
			return
		}
		Err := "", ContractThrew := false
		try {
			TextSend("hello", Map("mode", "direct"), 0)
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "TextSend short text must not throw: " . Err)
	}
	Test("TextSender: send short text does not throw", _Result_send_short)
}
_RunTextSenderContractVectors()




; ===============================================
; ===============================================
; ======= 8/ HttpClient contract vectors ========
; ===============================================
; ===============================================

_RunHttpClientContractVectors() {
	; isActive returns false when no request is in flight
	_Result_is_active_idle() {
		Result := HTTPIsActive()
		Assert(Result is Integer && Result == false,
			"HTTPIsActive must be false when idle")
	}
	Test("HttpClient: isActive returns false when idle", _Result_is_active_idle)

	; cancel is safe when idle
	_Result_cancel_idle() {
		Err := "", ContractThrew := false
		try {
			HTTPCancel()
		} catch as E {
			ContractThrew := true
			Err := E.Message
		}
		Assert(!ContractThrew, "HTTPCancel when idle must not throw: " . Err)
	}
	Test("HttpClient: cancel when idle does not throw", _Result_cancel_idle)
}
_RunHttpClientContractVectors()





; A short-text smoke fixture must not acquire an asynchronous clipboard owner
; merely because the user's foreground application is Notepad. The queue port
; refuses before scheduling, so this regression never touches the clipboard.
class _ACV_RefuseClipboardQueue extends Array {
	Attempts := 0
	Push(Values*) {
		this.Attempts += 1
		throw Error("short-text fixture unexpectedly queued clipboard output.")
	}
}

_ACV_ShortTextFixtureUsesDirectMode() {
	global TEST_REGISTRY, _TEXT_CLIPBOARD_QUEUE, _TEXT_CLIPBOARD_BUSY
	global _TEXT_CLIPBOARD_OWNER_TOKEN, _TEXT_CLIPBOARD_GENERATION
	global _AHK_SendText, _ACV_SendCalls
	global _OUTPUT_HOST_CACHE, _OUTPUT_HOST_IDENTITY_PROBE
	global _OUTPUT_HOST_METADATA_PROBE, _OUTPUT_HOST_TITLE_PROBE
	global _OUTPUT_HOST_RESOLVE_SERIAL
	AssertEqual(0, _TEXT_CLIPBOARD_QUEUE.Length, "the fixture requires an idle sender queue")
	AssertFalse(_TEXT_CLIPBOARD_BUSY, "the fixture must not adopt a busy sender")
	AssertEqual(0, CBClipboardOwner.active.Count, "the fixture requires no active clipboard owner")
	AssertEqual(0, CBClipboardOwner.paste_transaction, "the fixture requires an idle paste slot")
	AssertEqual(0, CBClipboardOwner.restore_debt, "the fixture must not adopt restore debt")
	Matches := []
	for Entry in TEST_REGISTRY
		if Entry.name == "TextSender: send short text does not throw"
			Matches.Push(Entry.callback)
	AssertEqual(1, Matches.Length, "the actual short-text fixture must be uniquely registered")
	OldQueue := _TEXT_CLIPBOARD_QUEUE
	OldSend := _AHK_SendText
	OldCalls := _ACV_SendCalls
	OldCache := _OUTPUT_HOST_CACHE
	OldIdentity := _OUTPUT_HOST_IDENTITY_PROBE
	OldMetadata := _OUTPUT_HOST_METADATA_PROBE
	OldTitle := _OUTPUT_HOST_TITLE_PROBE
	OldSerial := _OUTPUT_HOST_RESOLVE_SERIAL
	OldOwner := _TEXT_CLIPBOARD_OWNER_TOKEN
	OldGeneration := _TEXT_CLIPBOARD_GENERATION
	OldCbGeneration := CBClipboardOwner.generation
	OldMutation := CBClipboardOwner.mutation_id
	OldActive := CBClipboardOwner.active
	OldPending := CBClipboardOwner.pending
	OldPendingLength := OldPending.Length
	OldSendLevel := A_SendLevel
	Queue := _ACV_RefuseClipboardQueue()
	try {
		_TEXT_CLIPBOARD_QUEUE := Queue
		_ACV_SendCalls := []
		_AHK_SendText := _ACV_RecordSend
		OutputHostResolverConfigure(
			(*) => Map("Hwnd", 4242, "Pid", 4243),
			(*) => Map("Exe", "Notepad.exe", "Class", "RichEditD2DPT"),
			(*) => Map("Ok", true, "Title", "owned fixture", "TimedOut", false))
		AssertTrue(OutputHostTakesTextByPaste(OutputHostResolve()),
			"the actual host resolver must select Notepad's paste policy")
		; Force only this fixture's existing behavior branch under headless CI.
		Matches[1].Call(true)
		AssertEqual(0, Queue.Attempts, "the short-text fixture must never queue clipboard output")
		AssertEqual(1, _ACV_SendCalls.Length, "the direct fixture must emit exactly once")
		AssertEqual("hello", _ACV_SendCalls[1], "the recording primitive must receive the original text")
		AssertFalse(_TEXT_CLIPBOARD_BUSY, "direct output must leave the sender idle")
		AssertEqual(OldOwner, _TEXT_CLIPBOARD_OWNER_TOKEN, "direct output must not claim a sender owner")
		AssertEqual(OldGeneration, _TEXT_CLIPBOARD_GENERATION, "direct output must not change sender generation")
		AssertEqual(OldCbGeneration, CBClipboardOwner.generation, "direct output must not claim clipboard ownership")
		AssertEqual(OldMutation, CBClipboardOwner.mutation_id, "direct output must not publish a clipboard mutation")
		AssertTrue(CBClipboardOwner.active == OldActive, "the clipboard owner map must retain its identity")
		AssertEqual(0, OldActive.Count, "direct output must leave the owner map empty")
		AssertTrue(CBClipboardOwner.pending == OldPending, "the clipboard notification queue must retain its identity")
		AssertEqual(OldPendingLength, OldPending.Length, "direct output must not publish a notification")
		AssertEqual(0, CBClipboardOwner.paste_transaction, "direct output must leave the paste slot idle")
		AssertEqual(0, CBClipboardOwner.restore_debt, "direct output must leave restoration debt absent")
		AssertEqual(OldSendLevel, A_SendLevel, "the actual sender must restore its caller's send level")
	} finally {
		_TEXT_CLIPBOARD_QUEUE := OldQueue
		_AHK_SendText := OldSend
		_ACV_SendCalls := OldCalls
		_OUTPUT_HOST_CACHE := OldCache
		_OUTPUT_HOST_IDENTITY_PROBE := OldIdentity
		_OUTPUT_HOST_METADATA_PROBE := OldMetadata
		_OUTPUT_HOST_TITLE_PROBE := OldTitle
		_OUTPUT_HOST_RESOLVE_SERIAL := OldSerial
	}
}
Test("TextSender: short-text fixture stays direct under Notepad (short-text-fixture-direct)",
	_ACV_ShortTextFixtureUsesDirectMode)
