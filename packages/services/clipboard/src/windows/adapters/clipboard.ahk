; clipboard/adapters/clipboard.ahk

; ==============================================================================
; MODULE: Clipboard Adapter (AutoHotkey)
; DESCRIPTION:
; AHK v2 implementation of the Clipboard port contract. Wraps the AHK v2
; built-in A_Clipboard variable behind four stable functions so domain modules
; can read, write, snapshot, and restore clipboard content without coupling to
; AHK-specific global variable syntax.
;
; NAMING CONVENTION:
; Port method → AHK name mapping:
;   read()            → CB_Read()
;   write(text)       → CB_Write(Text)
;   save()            → CB_Save()      — text only
;   restore(data)     → CB_Restore(Saved)
;   save_all()        → CB_SaveAll()   — all formats (ClipboardAll)
;   restore_all(data) → CB_RestoreAll(Saved)
;
; SENTINEL VALUE:
; AHK v2 has no null type. The empty string serves as the null/empty
; sentinel for the text-only pair (CB_Read/CB_Save/CB_Restore): CB_Read
; returns "" for a non-text or empty clipboard, and CB_Restore("") explicitly
; clears the clipboard.
; CB_Save uses the distinct error sentinel "__CB_SAVE_ERROR__" when the clipboard
; is locked or otherwise inaccessible, so callers can distinguish a genuine
; read failure from a legitimately empty clipboard.
; CB_SaveAll/CB_RestoreAll use ClipboardAll() which round-trips ALL formats
; (CF_BITMAP, CF_HDROP, HTML, RTF). Use these whenever the caller may hold
; non-text content that must survive the snapshot/restore cycle.
;
; FAIL-SAFE:
; All A_Clipboard assignments are wrapped in try/catch. Any clipboard-access
; failure (locked clipboard, restricted context) returns false rather than throwing.
; Bitmap files are published through CB_WriteBitmapFile(), which transfers one
; Win32 HBITMAP to the clipboard only after its caller has validated ownership.
; ==============================================================================





; =====================================
; =====================================
; ======= 1/ Ownership Registry =======
; =====================================
; =====================================

; Clipboard notifications are delivered after the assignment which caused
; them, often after the producer has already returned (and, for clipboard
; paste transports, after a deferred restore).  Keyboard synthetic markers
; therefore cannot identify this traffic.  Keep the mutation ownership at the
; clipboard boundary itself: every adapter assignment reserves one FIFO
; notification record before touching the OS, and an explicit transaction can
; keep synthetic Ctrl+V owned until its delayed restore finishes.
class CBClipboardOwner {
	static generation := 0
	static mutation_id := 0
	static active := Map()
	static pending := []
	static paste_transaction := 0
	static restore_debt := 0
	static observer_active := false
	; The other observers of the driver's own changes: name => the mutations each
	; has not met yet. One queue each: a record met by one is still due to the others.
	static observers := Map()
	; Test seam: production never observes the internal settlement boundary.
	static settle_hook := 0
}
global CB_RESTORE_RETRY_MS := 50
; Readers such as the Windows clipboard history open the clipboard right after
; each change. AutoHotkey's own clipboard calls wait for them up to their default
; ClipboardTimeout of one second; raw native locks wait for the same bound.
global CB_NATIVE_OPEN_TIMEOUT_MS := 1000
global CB_NATIVE_OPEN_RETRY_MS := 10
; A paste transport waits at most this long for another process's reader to
; close the clipboard. Those readers (explorer.exe, clipboard history, the RDP
; and WSLg bridge) hold it for a few milliseconds after every change; a single
; refused open used to drop the expansion silently. The bound stays far below
; the one-second wait that would starve the keyboard hook of a Critical caller.
global CB_PASTE_READER_WAIT_MS := 100
; Registered formats that tell clipboard monitors a payload is transient: the
; Windows clipboard history, cloud clipboard sync and clipboard managers skip
; it, so a temporary paste payload never lands in Win+V or on another device.
; https://learn.microsoft.com/en-us/windows/win32/dataxchg/clipboard-formats#cloud-clipboard-and-clipboard-history-formats
global CB_TRANSIENT_FORMAT_NAMES := ["ExcludeClipboardContentFromMonitorProcessing",
	"CanIncludeInClipboardHistory", "CanUploadToCloudClipboard"]

; Claims the one process-wide temporary paste slot before its caller performs
; any blocking clipboard snapshot. The returned token is also the regular
; clipboard provenance owner, so one exact identity governs admission, paste
; suppression, and terminal release.
_CB_TryBeginOwnedTransaction(Source, SuppressPaste, PreserveProvenance,
		ClaimPasteSlot) {
	if !(Source is String) or (Trim(Source) == "")
		throw ValueError("A clipboard transaction source is required.")
	PreviousCritical := Critical("On")
	try {
		if CBClipboardOwner.active.Count or CBClipboardOwner.paste_transaction
				or CBClipboardOwner.restore_debt
			return 0
		Token := ++CBClipboardOwner.generation
		CBClipboardOwner.active[Token] := Map(
			"source", Source,
			"suppress_paste", SuppressPaste ? true : false,
			"preserve_provenance", PreserveProvenance ? true : false)
		if ClaimPasteSlot
			CBClipboardOwner.paste_transaction := Token
		return Token
	} finally {
		Critical(PreviousCritical)
	}
}

CB_TryBeginPasteTransaction(Source) {
	return _CB_TryBeginOwnedTransaction(Source, true, true, true)
}

CB_IsPasteTransactionActive() {
	PreviousCritical := Critical("On")
	try {
		Token := CBClipboardOwner.paste_transaction
		if !Token
			return false
		if !CBClipboardOwner.active.Has(Token)
			throw Error("Clipboard paste transaction ownership is inconsistent.")
		return true
	} finally {
		Critical(PreviousCritical)
	}
}

; Tries to start an out-of-order-safe clipboard transaction. PreserveProvenance is
; true for temporary save/write/paste/restore dances: their intermediate
; payloads must not replace the keystats's last genuine user-copy metadata.
; SuppressPaste is restricted to transactions which inject Ctrl+V; selection
; capture and screenshots do not hide unrelated physical paste actions merely
; because they also happen to own a clipboard snapshot. All snapshot-owning
; producers share this one admission authority so no caller can snapshot a
; synthetic payload from another family and later restore it as user content.
CB_TryBeginOwnedTransaction(Source, SuppressPaste := false,
		PreserveProvenance := true) {
	return _CB_TryBeginOwnedTransaction(Source, SuppressPaste,
		PreserveProvenance, false)
}

; Releases exactly the token returned by a successful begin operation. A Map of
; live tokens, rather than a single boolean, makes nested and out-of-order
; deferred completions safe.
CB_EndOwnedTransaction(Token) {
	PreviousCritical := Critical("On")
	try {
		if !CBClipboardOwner.active.Has(Token)
			return false
		CBClipboardOwner.active.Delete(Token)
		if (CBClipboardOwner.paste_transaction == Token)
			CBClipboardOwner.paste_transaction := 0
		return true
	} finally {
		Critical(PreviousCritical)
	}
}

; Does OwnerToken still own a snapshot whose OS restore is pending? Consumers
; with their own FIFO completion delay use this to retain their exact owner
; until the clipboard lock clears.
CB_HasRestoreDebtForOwner(OwnerToken) {
	PreviousCritical := Critical("On")
	try {
		Debt := CBClipboardOwner.restore_debt
		return Debt is Map and Debt["owner_token"] == OwnerToken
	} finally {
		Critical(PreviousCritical)
	}
}

; Registers the snapshot before attempting the fallible OS assignment. A failed
; restore therefore keeps both the opaque ClipboardAll value and its exact
; transaction owner alive. New adapter mutations are refused until a retry
; succeeds or the clipboard sequence proves that a newer user copy must win.
CB_RestoreOwnedAllEventually(Saved, ExpectedSequence, OwnerToken, Source,
		ReleaseOwner := true, Force := false, RestoreFn := 0, SequenceFn := 0) {
	if !(Source is String) or Trim(Source) == ""
		throw ValueError("A clipboard restore-debt source is required.")
	if !IsObject(RestoreFn)
		RestoreFn := CB_RestoreAll
	if !IsObject(SequenceFn)
		SequenceFn := CB_GetSequenceNumber
	if (Type(Saved) == "String" and Saved == "__CB_SAVE_ERROR__") {
		if ReleaseOwner and OwnerToken
			CB_EndOwnedTransaction(OwnerToken)
		try LoggerError("Clipboard",
			"Restore debt from {1} rejected an invalid snapshot sentinel.", Source)
		return false
	}
	PreviousCritical := Critical("On")
	try {
		if CBClipboardOwner.restore_debt
			throw Error("A clipboard restore debt is already active.")
		if OwnerToken and !CBClipboardOwner.active.Has(OwnerToken)
			throw Error("Clipboard restore debt requires a live transaction owner.")
		CBClipboardOwner.restore_debt := Map(
			"saved", Saved,
			"expected_sequence", ExpectedSequence,
			"owner_token", OwnerToken,
			"source", Source,
			"release_owner", ReleaseOwner ? true : false,
			"force", Force ? true : false,
			"restore_fn", RestoreFn,
			"sequence_fn", SequenceFn,
			"attempting", false,
			"attempts", 0)
	} finally {
		Critical(PreviousCritical)
	}
	return CB_RetryRestoreDebt()
}

_CB_SettleRestoreDebt(Debt) {
	PreviousCritical := Critical("On")
	try {
		if !(CBClipboardOwner.restore_debt is Map)
			or CBClipboardOwner.restore_debt != Debt
			return false
		if Debt["release_owner"] and Debt["owner_token"] {
			OwnerToken := Debt["owner_token"]
			if !CBClipboardOwner.active.Has(OwnerToken)
				throw Error("Clipboard restore debt lost its transaction owner.")
			CBClipboardOwner.active.Delete(OwnerToken)
			if (CBClipboardOwner.paste_transaction == OwnerToken)
				CBClipboardOwner.paste_transaction := 0
		}
		CBClipboardOwner.restore_debt := 0
		try SetTimer(CB_RetryRestoreDebt, 0)
		if IsObject(CBClipboardOwner.settle_hook)
			CBClipboardOwner.settle_hook.Call()
	} finally {
		Critical(PreviousCritical)
	}
	return true
}

; One retry attempt. The debt remains published while the OS call can yield, so
; no producer can snapshot or publish over the temporary payload meanwhile.
CB_RetryRestoreDebt(ExpectedDebt := 0, *) {
	PreviousCritical := Critical("On")
	try {
		Debt := CBClipboardOwner.restore_debt
		if !(Debt is Map)
			return true
		; New exact handoffs must not borrow a successor after Critical restores.
		; Timers and all existing callers retain the default global retry service.
		if ExpectedDebt is Map && Debt != ExpectedDebt
			return false
		NativePlain := Debt.Get("kind", "") == "plain_native"
		if !NativePlain {
			if Debt["attempting"]
				return false
			Debt["attempting"] := true
			Debt["attempts"] += 1
		}
	} finally {
		Critical(PreviousCritical)
	}
	; The restore runs just when the readers woken by the payload arrive; a
	; single refused open would only re-arm the timer behind them.
	_CB_OutwaitForeignReader()
	if NativePlain
		return _CB_PlainRetryDebt(Debt)

	Settled := false
	; Critical excludes another script thread using the same native HWND. The
	; native lease excludes other processes until ClipboardAll closes its setter.
	RestoreLock := {Opened: false, Released: false, PreviousCritical: Critical("On")}
	try {
		; A same-HWND reopen is accepted by Windows, but a skipped attempt must
		; not close a lease borrowed from its caller. Only that caller may release it.
		if DllCall("User32\GetOpenClipboardWindow", "Ptr") == A_ScriptHwnd
			return false
		try RestoreLock.Opened := DllCall("User32\OpenClipboard", "Ptr", A_ScriptHwnd, "Int") != 0
		catch as Err {
			if !_CB_ReleaseRestoreLock(RestoreLock)
				return false
			try LoggerWarn("Clipboard", "Restore debt from {1} could not acquire its native lock: {2}.",
				Debt["source"], Err.Message)
			return false
		}
		if !RestoreLock.Opened {
			if !_CB_ReleaseRestoreLock(RestoreLock)
				return false
			if (Debt["attempts"] == 1 or Mod(Debt["attempts"], 20) == 0)
				try LoggerWarn("Clipboard",
					"Restore debt from {1} is still blocked after attempt {2}; retrying.",
					Debt["source"], Debt["attempts"])
			return false
		}
		try CurrentSequence := Debt["sequence_fn"].Call()
		catch as Err {
			if !_CB_ReleaseRestoreLock(RestoreLock)
				return false
			try LoggerWarn("Clipboard",
				"Restore debt from {1} could not read clipboard ownership: {2}.",
				Debt["source"], Err.Message)
			return false
		}
		if CBClipboardOwner.restore_debt != Debt
			return false
		; Without a recorded sequence, even the first rollback cannot prove that
		; observable clipboard content still belongs to this producer. A positive
		; sequence therefore wins before any restore attempt. The existing forced
		; zero-sequence path remains unfenced and provides no ownership guarantee.
		if (!Debt["expected_sequence"] and Debt["force"]
				and CurrentSequence) {
			if !_CB_ReleaseRestoreLock(RestoreLock)
				return false
			try LoggerWarn("Clipboard",
				"Unfenced restore debt from {1} yielded to observable clipboard content.",
				Debt["source"])
			Settled := _CB_SettleRestoreDebt(Debt)
			return Settled
		}
		if (Debt["expected_sequence"] and CurrentSequence
				and CurrentSequence != Debt["expected_sequence"]) {
			if !_CB_ReleaseRestoreLock(RestoreLock)
				return false
			try LoggerDebug("Clipboard",
				"Restore debt from {1} retired because a newer clipboard sequence won.",
				Debt["source"])
			Settled := _CB_SettleRestoreDebt(Debt)
			return Settled
		}
		if (Debt["expected_sequence"] and !CurrentSequence)
			return false
		if (!Debt["expected_sequence"] and !Debt["force"]) {
			if !_CB_ReleaseRestoreLock(RestoreLock)
				return false
			Settled := _CB_SettleRestoreDebt(Debt)
			return Settled
		}
		RestoreOk := false
		try RestoreOk := Debt["restore_fn"].Call(Debt["saved"])
		catch as Err {
			if !_CB_ReleaseRestoreLock(RestoreLock)
				return false
			try LoggerWarn("Clipboard", "Restore debt from {1} threw: {2}.",
				Debt["source"], Err.Message)
		}
		if !_CB_ReleaseRestoreLock(RestoreLock)
			return false
		; Do not sample a post-setter sequence as ownership. Its internal close
		; admits later user copies, which must survive this exact debt's retirement.
		if RestoreOk {
			Settled := _CB_SettleRestoreDebt(Debt)
			return Settled
		}
		if (Debt["attempts"] == 1 or Mod(Debt["attempts"], 20) == 0)
			try LoggerWarn("Clipboard",
				"Restore debt from {1} is still blocked after attempt {2}; retrying.",
				Debt["source"], Debt["attempts"])
		return false
	} finally {
		_CB_ReleaseRestoreLock(RestoreLock)
		if !Settled {
			PreviousCritical := Critical("On")
			try {
				if (CBClipboardOwner.restore_debt is Map)
						and CBClipboardOwner.restore_debt == Debt {
					Debt["attempting"] := false
					try SetTimer(CB_RetryRestoreDebt, -CB_RESTORE_RETRY_MS)
				}
			} finally {
				Critical(PreviousCritical)
			}
		}
	}
}

; The real ClipboardAll setter closes its internal open before returning.
; Never close a later foreign process's lease, or log while our lease remains.
_CB_ReleaseRestoreLock(Lock) {
	if Lock.Released
		return true
	Critical("On")
	try {
		if Lock.Opened && DllCall("User32\GetOpenClipboardWindow", "Ptr") == A_ScriptHwnd
			if !DllCall("User32\CloseClipboard", "Int")
				return false
		Lock.Opened := false
		Lock.Released := true
		return true
	} catch {
		return false
	} finally Critical(Lock.PreviousCritical)
}

; Binds one genuine opaque snapshot to its clipboard generation. A render or
; foreign copy during ClipboardAll is a refusal, never a reason to bless the
; older snapshot with a newer sequence. Callers may use the native paste path.
CB_SavePlainSnapshot(OwnerToken, &Capture) {
	Capture := 0
	PreviousCritical := Critical("On")
	try {
		if !OwnerToken || CBClipboardOwner.paste_transaction != OwnerToken
			|| !CBClipboardOwner.active.Has(OwnerToken) || CBClipboardOwner.restore_debt
			return false
		Before := DllCall("User32\GetClipboardSequenceNumber", "UInt")
		Mutation := CBClipboardOwner.mutation_id
		Source := CBClipboardOwner.active[OwnerToken]["source"]
	} finally Critical(PreviousCritical)
	if !Before
		return false
	Saved := CB_SaveAll()
	if Saved is String && Saved == "__CB_SAVE_ERROR__"
		return false
	PreviousCritical := Critical("On")
	try {
		if CBClipboardOwner.paste_transaction != OwnerToken || !CBClipboardOwner.active.Has(OwnerToken)
			|| CBClipboardOwner.restore_debt || CBClipboardOwner.mutation_id != Mutation
			|| DllCall("User32\GetClipboardSequenceNumber", "UInt") != Before
			return false
		Capture := Map("saved", Saved, "sequence", Before, "mutation_id", Mutation,
			"owner_token", OwnerToken, "source", Source)
		return true
	} finally Critical(PreviousCritical)
}

_CB_PlainRecordCurrent(Record) {
	return CBClipboardOwner.restore_debt == Record
		&& CBClipboardOwner.paste_transaction == Record["owner_token"]
		&& CBClipboardOwner.active.Has(Record["owner_token"])
}

; Every field used after EmptyClipboard already exists here. The one registry
; root retains the opaque snapshot and exact transaction through all failures;
; no timer closure points back at this record.
_CB_PlainRetain(Capture) {
	Record := Map("kind", "plain_native", "phase", "preparing", "saved", Capture["saved"],
		"owner_token", Capture["owner_token"], "source", Capture["source"], "release_owner", true,
		"expected_sequence", 0, "force", false, "restore_fn", CB_RestoreAll, "sequence_fn", CB_GetSequenceNumber,
		"attempting", false, "attempts", 0, "capture_sequence", Capture["sequence"],
		"capture_mutation", Capture["mutation_id"], "mutation_id", 0, "mutation_sequence", 0,
		"allocation", 0, "allocation_locked", false, "allocation_unknown", false, "expected_handle", 0, "bytes", 0,
		"changed", false, "published", false, "lease_unknown", false, "restoration_right", true,
		"auth_sequence", 0, "failure", 0, "retry_failure", 0, "reader_refused", false)
	PreviousCritical := Critical("On")
	try {
		if CBClipboardOwner.restore_debt || !CBClipboardOwner.active.Has(Capture["owner_token"])
			|| CBClipboardOwner.paste_transaction != Capture["owner_token"]
			|| CBClipboardOwner.mutation_id != Capture["mutation_id"]
			return 0
		CBClipboardOwner.restore_debt := Record
		return Record
	} finally Critical(PreviousCritical)
}

_CB_PlainFailure(Record, Failure) {
	if !IsObject(Record["failure"])
		Record["failure"] := Failure
}

; This native allocation is still ours. A transferred SetClipboardData handle
; is removed from allocation before any later operation and is never freed here.
_CB_PlainFreeAllocation(Record) {
	Handle := Record["allocation"]
	if Record["allocation_unknown"]
		return false
	if !Handle
		return true
	if Record["allocation_locked"] {
		DllCall("Kernel32\SetLastError", "UInt", 0)
		Unlocked := DllCall("Kernel32\GlobalUnlock", "Ptr", Handle, "Int")
		NativeError := A_LastError
		if !Unlocked && NativeError
			throw OSError(NativeError, A_ThisFunc)
		Record["allocation_locked"] := false
	}
	Remaining := DllCall("Kernel32\GlobalFree", "Ptr", Handle, "Ptr")
	NativeError := A_LastError
	if Remaining
		throw OSError(NativeError, A_ThisFunc)
	Record["allocation"] := 0
	return true
}

; True while a window of another process holds the clipboard lock. A NULL-window
; holder is not counted: it may be this very thread's own borrowed lease.
_CB_ForeignReaderHolds() {
	Holder := DllCall("User32\GetOpenClipboardWindow", "Ptr")
	if !Holder
		return false
	HolderPid := 0
	DllCall("User32\GetWindowThreadProcessId", "Ptr", Holder, "UInt*", &HolderPid)
	return HolderPid != 0 && HolderPid != DllCall("Kernel32\GetCurrentProcessId", "UInt")
}

; After a refused native open: may a later attempt pass? Only a window of this
; process is refused for good, since it is a caller lower on this very stack. A
; windowless holder is retried too: some readers open without a window, and when
; it is this thread's own NULL lease the retry only spends the bound.
_CB_RefusalMayPass() {
	Holder := DllCall("User32\GetOpenClipboardWindow", "Ptr")
	if !Holder
		return true
	HolderPid := 0
	DllCall("User32\GetWindowThreadProcessId", "Ptr", Holder, "UInt*", &HolderPid)
	return HolderPid != DllCall("Kernel32\GetCurrentProcessId", "UInt")
}

; Waits, up to CB_PASTE_READER_WAIT_MS, while a reader of another process holds
; the clipboard. The caller still makes its own single attempt afterwards.
_CB_OutwaitForeignReader() {
	global CB_PASTE_READER_WAIT_MS, CB_NATIVE_OPEN_RETRY_MS
	Started := A_TickCount
	while _CB_ForeignReaderHolds() && A_TickCount - Started < CB_PASTE_READER_WAIT_MS
		Sleep(CB_NATIVE_OPEN_RETRY_MS)
}

; Gates the paste chord itself. The readers Windows wakes after the payload write
; (explorer.exe, cbdhsvc, msrdc.exe, clipboard managers) open the clipboard
; within about 140 ms of it, and most applications paste with one single
; OpenClipboard: a Ctrl+V sent while such a reader holds the lock loses the
; payload (the Edit control stays empty). Call this last before the chord, then
; recheck the target, since it may yield. A reader that opens after the return
; still races the target's open; no process can reserve the lock for another.
; @returns {Boolean} True once no window of another process holds the lock;
;   false when one held it past CB_PASTE_READER_WAIT_MS, so the caller refuses.
CB_AwaitPasteReaders() {
	_CB_OutwaitForeignReader()
	return !_CB_ForeignReaderHolds()
}

; Identifies who holds the native clipboard lock, for failure logs and notices.
; GetOpenClipboardWindow is 0 both when the lock is free again and when it was
; opened without a window (OpenClipboard(NULL)), which names no process; the
; summary says so instead of guessing. GetClipboardOwner is the window whose
; data the clipboard currently holds, which may differ from the lock holder.
; Windows-local diagnostics: not part of the cross-driver Clipboard port.
; @return {Map} hwnd, pid, process ("" when unknown), own, owner_process, summary.
CB_DescribeClipboardHolder() {
	Hwnd := DllCall("User32\GetOpenClipboardWindow", "Ptr")
	Holder := _CB_DescribeClipboardWindow(Hwnd)
	Owner := _CB_DescribeClipboardWindow(DllCall("User32\GetClipboardOwner", "Ptr"))
	if !Hwnd
		Summary := "no window holds the lock (released since, or opened without a window)"
	else
		Summary := Format("hwnd=0x{:X} pid={} process={} own_process={}", Hwnd,
			Holder["pid"], Holder["label"], Holder["own"] ? "yes" : "no")
	Summary .= "; data owner " . Owner["label"]
	return Map("hwnd", Hwnd, "pid", Holder["pid"], "process", Holder["process"],
		"own", Holder["own"], "owner_process", Owner["process"], "summary", Summary)
}

_CB_DescribeClipboardWindow(Hwnd) {
	Pid := 0, ProcName := "", Label := "none"
	if Hwnd {
		DllCall("User32\GetWindowThreadProcessId", "Ptr", Hwnd, "UInt*", &Pid)
		if Pid {
			try {
				ProcName := ProcessGetName(Pid)
				Label := ProcName
			} catch as Err {
				Label := "pid " . Pid . " (name unavailable: " . RTrim(Err.Message, ".") . ")"
			}
		} else {
			Label := "unknown (window gone)"
		}
	}
	return Map("pid", Pid, "process", ProcName, "label", Label,
		"own", Pid != 0 && Pid == DllCall("Kernel32\GetCurrentProcessId", "UInt"))
}

; The id of a registered clipboard format.
; @param Name {String}
; @returns {Integer}
_CB_FormatNamed(Name) {
	static Ids := Map()
	if !Ids.Has(Name) {
		Id := DllCall("User32\RegisterClipboardFormatW", "Str", Name, "UInt")
		if !Id
			throw OSError(A_LastError, A_ThisFunc, Name)
		Ids[Name] := Id
	}
	return Ids[Name]
}

; Marks the payload published under the caller's open lease as transient, so the
; monitors listed in CB_TRANSIENT_FORMAT_NAMES skip it. Each format carries the
; DWORD 0 that CanIncludeInClipboardHistory and CanUploadToCloudClipboard read
; as "no"; the exclusion format only needs to be present.
_CB_MarkTransientPublication() {
	global CB_TRANSIENT_FORMAT_NAMES
	Formats := []
	for Name in CB_TRANSIENT_FORMAT_NAMES
		Formats.Push(_CB_FormatNamed(Name))
	for MarkerFormat in Formats {
		Handle := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", 4, "Ptr")
		if !Handle
			throw MemoryError("The transient clipboard marker allocation failed.")
		; GMEM_ZEROINIT already holds the DWORD 0; ownership moves on success.
		if !DllCall("User32\SetClipboardData", "UInt", MarkerFormat, "Ptr", Handle, "Ptr") {
			NativeError := A_LastError
			DllCall("Kernel32\GlobalFree", "Ptr", Handle, "Ptr")
			throw OSError(NativeError, A_ThisFunc)
		}
	}
}

; The return is a real unlocked publisher boundary. It restores its inherited
; Critical before authentication, allowing an external copy to win there. No
; AHK clipboard getter/setter, callback, wait or logger runs inside the lease.
_CB_PlainNativeMutationCAS(Record, Text) {
	Opened := false, PreviousCritical := 0, InCritical := false
	Record["reader_refused"] := false
	try {
		; A retry after a reader refusal reuses the payload it already prepared.
		if !Record["allocation"] {
			Record["bytes"] := (StrLen(Text) + 1) * 2
			Record["allocation"] := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42,
				"UPtr", Record["bytes"], "Ptr")
			if !Record["allocation"]
				throw MemoryError("The native plain clipboard allocation failed.")
			Pointer := DllCall("Kernel32\GlobalLock", "Ptr", Record["allocation"], "Ptr")
			if !Pointer
				throw OSError(A_LastError, A_ThisFunc)
			Record["allocation_locked"] := true
			StrPut(Text, Pointer, StrLen(Text) + 1, "UTF-16")
			DllCall("Kernel32\SetLastError", "UInt", 0)
			Unlocked := DllCall("Kernel32\GlobalUnlock", "Ptr", Record["allocation"], "Int")
			NativeError := A_LastError
			if !Unlocked && NativeError
				throw OSError(NativeError, A_ThisFunc)
			Record["allocation_locked"] := false
		}

		PreviousCritical := Critical("On"), InCritical := true
		if !_CB_PlainRecordCurrent(Record)
			return Record
		; GetOpen=0 is ambiguous with Open(NULL). The real Windows control proves
		; that a same-thread NULL borrower refuses this different HWND. A held
		; own-HWND lease is refused BEFORE Open, since same-HWND reopen succeeds.
		if DllCall("User32\GetOpenClipboardWindow", "Ptr") != 0 {
			Record["reader_refused"] := _CB_RefusalMayPass()
			return Record
		}
		Opened := DllCall("User32\OpenClipboard", "Ptr", A_ScriptHwnd, "Int") != 0
		if !Opened {
			Record["reader_refused"] := _CB_RefusalMayPass()
			return Record
		}
		if !_CB_PlainRecordCurrent(Record) || CBClipboardOwner.mutation_id != Record["capture_mutation"]
			|| DllCall("User32\GetClipboardSequenceNumber", "UInt") != Record["capture_sequence"]
			return Record
		Record["mutation_id"] := _CB_BeginOwnedMutation()
		; A native exception with a lost return cannot turn a possibly changed
		; clipboard into an ordinary zero-sequence debt or free a transferred handle.
		Record["changed"] := true
		if !DllCall("User32\EmptyClipboard", "Int") {
			Record["changed"] := false
			_CB_CancelOwnedMutation(Record["mutation_id"])
			return Record
		}
		Record["expected_handle"] := Record["allocation"]
		Record["allocation_unknown"] := true
		Accepted := DllCall("User32\SetClipboardData", "UInt", 13,
			"Ptr", Record["allocation"], "Ptr")
		if Accepted {
			Record["allocation"] := 0
			Record["expected_handle"] := Accepted
			Record["published"] := true
		}
		Record["allocation_unknown"] := false
		; Inside the same lease, so no monitor is ever told about an unmarked payload.
		if Accepted
			_CB_MarkTransientPublication()
		Record["mutation_sequence"] := DllCall("User32\GetClipboardSequenceNumber", "UInt")
		return Record
	} catch Any as Failure {
		_CB_PlainFailure(Record, Failure)
		return Record
	} finally {
		if Opened {
			; A missing Close ACK is not permission to close a sampled later lease.
			Record["lease_unknown"] := true
			try {
				if DllCall("User32\CloseClipboard", "Int")
					Record["lease_unknown"] := false
			} catch Any as Failure {
				_CB_PlainFailure(Record, Failure)
			}
		}
		if InCritical
			Critical(PreviousCritical)
	}
}

; A successful fresh Open after GetOpen=0 witnesses that an old own-HWND lease
; ended. The entire acquisition/metadata/Close span is short Critical; failed
; acquisition never closes a NULL or foreign borrower and never sleeps here.
_CB_PlainAuthenticate(Record) {
	Opened := false, Matched := false, Closed := false
	Record["reader_refused"] := false
	PreviousCritical := Critical("On")
	try {
		if !_CB_PlainRecordCurrent(Record)
			return false
		if DllCall("User32\GetOpenClipboardWindow", "Ptr") != 0 {
			Record["reader_refused"] := _CB_RefusalMayPass()
			return false
		}
		Opened := DllCall("User32\OpenClipboard", "Ptr", A_ScriptHwnd, "Int") != 0
		if !Opened {
			Record["reader_refused"] := _CB_RefusalMayPass()
			return false
		}
		Record["lease_unknown"] := true
		if !_CB_PlainRecordCurrent(Record)
			return false
		Sequence := DllCall("User32\GetClipboardSequenceNumber", "UInt")
		Owner := DllCall("User32\GetClipboardOwner", "Ptr")
		if Record["changed"] && Sequence && Owner != A_ScriptHwnd
			&& Sequence != Record["capture_sequence"] {
			; Retire the restore RIGHT now, but retain this same record until
			; its NEW read lease has its own Close ACK too.
			Record["restoration_right"] := false
		} else if Record["changed"] && Sequence && Owner == A_ScriptHwnd
			&& CBClipboardOwner.mutation_id == Record["mutation_id"] {
			if Record["published"] || Record["allocation_unknown"] {
				Handle := DllCall("User32\GetClipboardData", "UInt", 13, "Ptr")
				Matched := Handle && Handle == Record["expected_handle"]
					&& DllCall("Kernel32\GlobalSize", "Ptr", Handle, "UPtr") >= Record["bytes"]
				if Matched && Record["allocation_unknown"] {
					Record["allocation"] := 0
					Record["published"] := true
					Record["allocation_unknown"] := false
				}
			} else {
				; A failed Set after Empty may restore only that exact owned empty
				; generation, never an unavailable/zero-sequence publication.
				Matched := Record["mutation_sequence"] && Sequence == Record["mutation_sequence"]
					&& DllCall("User32\CountClipboardFormats", "Int") == 0
			}
			if Matched
				Record["auth_sequence"] := Sequence
		}
	} catch Any as Failure {
		_CB_PlainFailure(Record, Failure)
	} finally {
		if Opened {
			try {
				Closed := DllCall("User32\CloseClipboard", "Int") != 0
				Record["lease_unknown"] := !Closed
			} catch Any as Failure {
				_CB_PlainFailure(Record, Failure)
			}
		}
		Critical(PreviousCritical)
	}
	return Matched && Closed && _CB_PlainRecordCurrent(Record)
}

; Writes only the generation captured by CB_SavePlainSnapshot. Positive output
; keeps a ready debt through native paste and timer arming; only the exact
; delayed callback (or its failure rollback) may turn it into an ordinary debt.
CB_WritePlainSnapshot(Capture, Text, &OwnedSequence) {
	OwnedSequence := 0
	if !(Capture is Map) || !(Text is String) || Text == "" || RegExMatch(Text, "\x00")
		return false
	Record := _CB_PlainRetain(Capture)
	if !(Record is Map)
		return false
	Admitted := false
	try {
		; Each native lease outwaits a passing reader within its own bound: the
		; publication itself wakes new readers just before authentication.
		Started := A_TickCount
		loop {
			_CB_PlainNativeMutationCAS(Record, Text)
			if !_CB_PlainReaderRetryAllowed(Record, Started)
				break
			Sleep(CB_NATIVE_OPEN_RETRY_MS)
		}
		Authenticated := false
		if Record["changed"] && Record["published"] && !Record["lease_unknown"] && !IsObject(Record["failure"]) {
			Started := A_TickCount
			loop {
				Authenticated := _CB_PlainAuthenticate(Record)
				if Authenticated || !_CB_PlainReaderRetryAllowed(Record, Started)
					break
				Sleep(CB_NATIVE_OPEN_RETRY_MS)
			}
		}
		if Authenticated {
			PreviousCritical := Critical("On")
			try {
				if _CB_PlainRecordCurrent(Record) && Record["restoration_right"] && Record["auth_sequence"] {
					Record["phase"] := "ready"
					OwnedSequence := Record["auth_sequence"]
					Admitted := true
				}
			} finally Critical(PreviousCritical)
		}
		if IsObject(Record["failure"])
			throw Record["failure"]
		return Admitted
	} catch Any as Failure {
		_CB_PlainFailure(Record, Failure)
		throw Failure
	} finally {
		if !Admitted {
			Record["phase"] := "recovering"
			_CB_PlainRetryDebt(Record)
		}
	}
}

; A lease refused by a holder that may let go (see _CB_RefusalMayPass) is
; retried until CB_PASTE_READER_WAIT_MS has passed since Started.
; The 64-bit A_TickCount cannot wrap, so this registry part of the adapter needs
; no tick helper from the logger.
_CB_PlainReaderRetryAllowed(Record, Started) {
	global CB_PASTE_READER_WAIT_MS
	return Record["reader_refused"] && !Record["lease_unknown"] && !IsObject(Record["failure"])
		&& _CB_PlainRecordCurrent(Record) && A_TickCount - Started < CB_PASTE_READER_WAIT_MS
}

; Native unknown debt must never fall through to the ordinary expected=0
; policy, which legitimately discards an unowned legacy snapshot. A single
; global retry function avoids record/timer bound-function retention cycles.
_CB_PlainRetryDebt(Record) {
	PreviousCritical := Critical("On")
	try {
		if !_CB_PlainRecordCurrent(Record)
			return true
		if Record["phase"] == "preparing" || Record["phase"] == "ready" || Record["attempting"]
			return false
		Record["attempting"] := true
		Record["attempts"] += 1
	} finally Critical(PreviousCritical)
	Settled := false, Ordinary := false
	try {
		if Record["lease_unknown"] || (Record["changed"] && Record["restoration_right"])
			_CB_PlainAuthenticate(Record)
		if !_CB_PlainRecordCurrent(Record)
			return true
		if Record["lease_unknown"]
			return false
		if !_CB_PlainFreeAllocation(Record)
			return false
		if !Record["changed"] || !Record["restoration_right"] {
			Settled := _CB_SettleRestoreDebt(Record)
			return Settled
		}
		if !Record["auth_sequence"]
			return false
		PreviousCritical := Critical("On")
		try {
			if !_CB_PlainRecordCurrent(Record)
				return true
			Record["expected_sequence"] := Record["auth_sequence"]
			Record["kind"] := "restore"
			Record["attempting"] := false
			Ordinary := true
		} finally Critical(PreviousCritical)
		return CB_RetryRestoreDebt(Record)
	} catch Any as Failure {
		_CB_PlainFailure(Record, Failure)
		throw Record["failure"]
	} finally {
		PreviousCritical := Critical("On")
		try {
			if !Settled && !Ordinary && CBClipboardOwner.restore_debt == Record {
				Record["attempting"] := false
				try SetTimer(CB_RetryRestoreDebt, -CB_RESTORE_RETRY_MS)
				catch Any as Failure {
					Record["retry_failure"] := Failure
					_CB_PlainFailure(Record, Failure)
					throw Record["failure"]
				}
			}
		} finally Critical(PreviousCritical)
	}
}

CB_RestorePlainSnapshotEventually(Saved, ExpectedSequence, OwnerToken, Source) {
	PreviousCritical := Critical("On")
	try {
		Record := CBClipboardOwner.restore_debt
		if !(Record is Map) || Record["owner_token"] != OwnerToken
			|| Record["saved"] != Saved || !_CB_PlainRecordCurrent(Record)
			return false
		if Record.Get("kind", "") == "plain_native" {
			if Record["phase"] != "ready" || !ExpectedSequence || Record["auth_sequence"] != ExpectedSequence
				return false
			Record["expected_sequence"] := ExpectedSequence
			Record["kind"] := "restore"
		}
	} finally Critical(PreviousCritical)
	return CB_RetryRestoreDebt(Record)
}

; Mutators call this before taking a new snapshot or publishing content. It
; gives an existing debt one immediate chance, then refuses the new mutation if
; the old user clipboard still cannot be restored.
_CB_ResolveRestoreDebtBeforeMutation() {
	if !(CBClipboardOwner.restore_debt is Map)
		return true
	CB_RetryRestoreDebt()
	return !(CBClipboardOwner.restore_debt is Map)
}

; OnExit calls this before its irreversible boundary. A still-locked clipboard
; is a refusal, because exiting would destroy the only ClipboardAll snapshot.
CB_PrepareShutdown() {
	CB_RetryRestoreDebt()
	PreviousCritical := Critical("On")
	try {
		return !(CBClipboardOwner.restore_debt is Map)
			&& !CBClipboardOwner.paste_transaction
			&& (CBClipboardOwner.active.Count == 0)
	} finally {
		Critical(PreviousCritical)
	}
}

; True only while a clipboard transaction which actually emits Ctrl+V is live.
; The keystats's pass-through hotkey uses this to discard the driver's paste
; without silencing physical pastes during non-paste clipboard jobs.
CB_IsDriverPasteActive() {
	PreviousCritical := Critical("On")
	try {
		for _, Owner in CBClipboardOwner.active {
			if Owner["suppress_paste"]
				return true
		}
		return false
	} finally {
		Critical(PreviousCritical)
	}
}

; Reserve before A_Clipboard is assigned, so even a callback which becomes
; runnable during the OS operation already has an ownership record to consume.
_CB_BeginOwnedMutation() {
	PreviousCritical := Critical("On")
	try {
		PreserveProvenance := CBClipboardOwner.active.Count > 0
		for _, Owner in CBClipboardOwner.active {
			if !Owner["preserve_provenance"] {
				PreserveProvenance := false
				break
			}
		}
		MutationId := ++CBClipboardOwner.mutation_id
		if CBClipboardOwner.observer_active
			CBClipboardOwner.pending.Push(Map(
				"id", MutationId,
				"kind", PreserveProvenance ? "temporary" : "replace"))
		for _, Due in CBClipboardOwner.observers
			Due.Push(MutationId)
		return MutationId
	} finally {
		Critical(PreviousCritical)
	}
}

; Reserves the next notification for a clipboard write performed by another
; process at the driver's request (Ctrl+C selection capture, Snipping Tool).
; The caller owns the returned id and must cancel it if the external producer
; never changes the clipboard.
CB_ExpectOwnedChange() {
	return _CB_BeginOwnedMutation()
}

CB_CancelExpectedChange(MutationId) {
	_CB_CancelOwnedMutation(MutationId)
}

_CB_CancelOwnedMutation(MutationId) {
	PreviousCritical := Critical("On")
	try {
		for Index, Mutation in CBClipboardOwner.pending {
			if (Mutation["id"] == MutationId) {
				CBClipboardOwner.pending.RemoveAt(Index)
				break
			}
		}
		for _, Due in CBClipboardOwner.observers {
			for Index, DueId in Due {
				if (DueId == MutationId) {
					Due.RemoveAt(Index)
					break
				}
			}
		}
	} finally {
		Critical(PreviousCritical)
	}
}

; Consumes one Windows clipboard notification in mutation order.  Returns a
; String classification for driver traffic and false for a genuine user
; change; callers must type-check because AHK v2 considers the String "0"
; equal to false.
CB_ConsumeOwnedChange() {
	PreviousCritical := Critical("On")
	try {
		if !CBClipboardOwner.pending.Length
			return false
		Mutation := CBClipboardOwner.pending.RemoveAt(1)
		return Mutation["kind"]
	} finally {
		Critical(PreviousCritical)
	}
}

; Opens one more observer of the driver's own clipboard changes, beside the
; keystats' one: each change is met once by each of them.
; @param Name {String} The observer's own name.
CB_OpenOwnedObserver(Name) {
	PreviousCritical := Critical("On")
	try {
		if CBClipboardOwner.observers.Has(Name)
			throw Error("The clipboard observer '" . Name . "' is already open.")
		CBClipboardOwner.observers[Name] := []
	} finally Critical(PreviousCritical)
}

; Closes an observer; one that is not open is left so.
; @param Name {String}
CB_CloseOwnedObserver(Name) {
	PreviousCritical := Critical("On")
	try {
		if CBClipboardOwner.observers.Has(Name)
			CBClipboardOwner.observers.Delete(Name)
	} finally Critical(PreviousCritical)
}

; Whether the clipboard notification this observer just received is one of
; The driver's own changes. Each is asked once per notification.
; @param Name {String}
; @returns {Boolean}
CB_ConsumeOwnedChangeFor(Name) {
	PreviousCritical := Critical("On")
	try {
		Due := CBClipboardOwner.observers.Get(Name, 0)
		if !Due || !Due.Length
			return false
		Due.RemoveAt(1)
		return true
	} finally Critical(PreviousCritical)
}

; The window that put its content on the clipboard, 0 when none did.
; @returns {Integer}
CB_OwnerWindow() {
	return DllCall("User32\GetClipboardOwner", "Ptr")
}

; Whether the clipboard holds something of the driver's now: a transaction borrows
; it, a restore is still due, or this process wrote it last (what is put back
; after a borrowed paste included).
; @returns {Boolean}
CB_IsOwnContent() {
	PreviousCritical := Critical("On")
	try {
		if CBClipboardOwner.active.Count || CBClipboardOwner.restore_debt
			return true
	} finally Critical(PreviousCritical)
	Owner := CB_OwnerWindow(), OwnerPid := 0
	if Owner
		DllCall("User32\GetWindowThreadProcessId", "Ptr", Owner, "UInt*", &OwnerPid)
	return OwnerPid == DllCall("Kernel32\GetCurrentProcessId", "UInt")
}

; Calls Handler(Kind) at each change of the clipboard, or no longer. Every listener
; of the driver goes through here: a script that names the listening function many
; times is what antivirus heuristics look for (windows-exe-av-surface.json).
; @param {Func}    Handler What to call; the same object stops it.
; @param {Integer} Order   1 to call it, 0 to call it no longer.
CB_Listen(Handler, Order := 1) => OnClipboardChange(Handler, Order)

; Drop notifications which predate observer registration.  Active transaction
; tokens deliberately survive: a deferred restore still owns its synthetic
; paste even if the keystats observer is restarted in the middle.
CB_DiscardOwnedNotifications() {
	PreviousCritical := Critical("On")
	try CBClipboardOwner.pending := []
	finally Critical(PreviousCritical)
}

; Clipboard mutation receipts exist only for the keystats observer. When that
; optional consumer is stopped, retaining one record per adapter assignment
; would grow a FIFO which no callback can ever drain.
CB_SetOwnershipObserverActive(Active) {
	PreviousCritical := Critical("On")
	try {
		CBClipboardOwner.pending := []
		CBClipboardOwner.observer_active := Active ? true : false
	} finally {
		Critical(PreviousCritical)
	}
	return true
}





; ====================================
; ====================================
; ======= 2/ Adapter Functions =======
; ====================================
; ====================================

; Returns the current clipboard content as a plain string.
; Non-text clipboard content (images, file lists) yields "" — A_Clipboard
; already coerces binary clipboard data to "" automatically in AHK v2.
; @return {String} Clipboard text, or "" if empty or non-text.
CB_Read() {
	try {
		return A_Clipboard
	} catch {
		return ""
	}
}

; Whether the clipboard carries one of the formats that keep a payload out of
; the clipboard history (CB_TRANSIENT_FORMAT_NAMES), as password managers mark
; what they copy. No lock is needed: the check reads the format list alone.
; @returns {Boolean}
_CB_IsConcealed() {
	global CB_TRANSIENT_FORMAT_NAMES
	for Name in CB_TRANSIENT_FORMAT_NAMES {
		MarkerFormat := DllCall("User32\RegisterClipboardFormatW", "Str", Name, "UInt")
		if !MarkerFormat
			throw OSError(A_LastError, A_ThisFunc, Name)
		if DllCall("User32\IsClipboardFormatAvailable", "UInt", MarkerFormat, "Int")
			return true
	}
	return false
}

; Reads the clipboard to show it to the user, never a password manager's. The
; formats are checked before the text, so a secret is never read, and again
; after it, since another application may have copied in between.
; @param {VarRef} Reason Receives "", "empty", "concealed" or "unreadable".
; @returns {String} The text, empty with its reason when there is none to show.
CB_ReadForDisplay(&Reason := "") {
	Reason := ""
	try {
		if _CB_IsConcealed() {
			Reason := "concealed"
			return ""
		}
		Text := A_Clipboard
		if _CB_IsConcealed() {
			Reason := "concealed"
			return ""
		}
	} catch {
		Reason := "unreadable"
		return ""
	}
	if Text == ""
		Reason := "empty"
	return Text
}

; The bytes of one format of the clipboard this thread holds open.
; @param Format {Integer}
; @param Most {Integer} The size past which nothing is copied.
; @param Before {Integer} The bytes left free before them.
; @returns {Buffer|Integer} 0 when it is absent, empty or too large.
_CB_FormatBytes(Format, Most, Before := 0) {
	Handle := DllCall("User32\GetClipboardData", "UInt", Format, "Ptr")
	Size := Handle ? DllCall("Kernel32\GlobalSize", "Ptr", Handle, "UPtr") : 0
	if !Size || Size > Most
		return 0
	Pointer := DllCall("Kernel32\GlobalLock", "Ptr", Handle, "Ptr")
	if !Pointer
		return 0
	try {
		Bytes := Buffer(Before + Size)
		DllCall("RtlMoveMemory", "Ptr", Bytes.Ptr + Before, "Ptr", Pointer, "UPtr", Size)
	} finally DllCall("Kernel32\GlobalUnlock", "Ptr", Handle)
	return Bytes
}

; Whether the application asked clipboard monitors to leave this copy alone, as
; password managers do. The clipboard must be open: one of the marks says so by
; its value.
; https://learn.microsoft.com/en-us/windows/win32/dataxchg/clipboard-formats#cloud-clipboard-and-clipboard-history-formats
; @returns {Boolean}
_CB_IsExcludedFromHistory() {
	for Name in ["ExcludeClipboardContentFromMonitorProcessing", "Clipboard Viewer Ignore"] { ; system-api: clipboard formats
		if DllCall("User32\IsClipboardFormatAvailable", "UInt", _CB_FormatNamed(Name), "Int")
			return true
	}
	Mark := _CB_FormatNamed("CanIncludeInClipboardHistory")
	if !DllCall("User32\IsClipboardFormatAvailable", "UInt", Mark, "Int")
		return false
	Allowed := _CB_FormatBytes(Mark, 64)
	; A mark that cannot be read is taken for a refusal.
	return !Allowed || Allowed.Size < 4 || NumGet(Allowed, "UInt") == 0
}

; Reads what the user copied, for the clipboard history: its text, or its picture
; when it has no text. One attempt under one lock, so that the marks and the
; content are those of the same copy; a busy clipboard is the caller's to retry.
; @param MostUnits {Integer} The longest text read, in UTF-16 units.
; @param MostBytes {Integer} The largest picture read, 0 for none.
; @returns {Map|Integer} kind "excluded", "none", "text" (text), "png" (bytes) or
;   "bitmap" (bytes: 14 free ones, then a CF_DIB); 0 when the clipboard is busy.
CB_TakeCopied(MostUnits, MostBytes) {
	static CF_DIB := 8, CF_UNICODETEXT := 13, BMP_FILE_HEADER := 14
	PreviousCritical := Critical("On"), Opened := false
	try {
		Opened := CB_TryOpenClipboard(A_ScriptHwnd)
		if !Opened
			return 0
		if _CB_IsExcludedFromHistory()
			return Map("kind", "excluded")
		if DllCall("User32\IsClipboardFormatAvailable", "UInt", CF_UNICODETEXT, "Int") {
			Bytes := _CB_FormatBytes(CF_UNICODETEXT, MostUnits * 2)
			; Too long: a picture beside it is not what the user copied.
			if !Bytes
				return Map("kind", "none")
			Text := StrGet(Bytes, Bytes.Size // 2, "UTF-16")
			if Trim(Text, " `t`r`n") != ""
				return Map("kind", "text", "text", Text)
		}
		for Name in ["PNG", "image/png"] {
			Bytes := MostBytes ? _CB_FormatBytes(_CB_FormatNamed(Name), MostBytes) : 0
			if Bytes
				return Map("kind", "png", "bytes", Bytes)
		}
		Bytes := MostBytes ? _CB_FormatBytes(CF_DIB, MostBytes, BMP_FILE_HEADER) : 0
		return Bytes ? Map("kind", "bitmap", "bytes", Bytes) : Map("kind", "none")
	} finally {
		if Opened
			DllCall("User32\CloseClipboard")
		Critical(PreviousCritical)
	}
}

; Adds one format to the clipboard this thread holds open.
; @param Format {Integer}
; @param Bytes {Buffer}
_CB_PutBytes(Format, Bytes) {
	static GMEM_MOVEABLE := 2 ; system-api: GlobalAlloc
	Handle := DllCall("Kernel32\GlobalAlloc", "UInt", GMEM_MOVEABLE, "UPtr", Bytes.Size, "Ptr")
	try {
		Pointer := Handle ? DllCall("Kernel32\GlobalLock", "Ptr", Handle, "Ptr") : 0
		if !Pointer
			throw MemoryError("no room for the picture")
		DllCall("RtlMoveMemory", "Ptr", Pointer, "Ptr", Bytes, "UPtr", Bytes.Size)
		DllCall("Kernel32\GlobalUnlock", "Ptr", Handle)
		if !DllCall("User32\SetClipboardData", "UInt", Format, "Ptr", Handle, "Ptr")
			throw OSError(A_LastError)
		; Once accepted, the memory is the system's.
		Handle := 0
	} finally {
		if Handle
			DllCall("Kernel32\GlobalFree", "Ptr", Handle, "Ptr")
	}
}

; Puts a picture on the clipboard, as a PNG and as the bitmap older applications
; read.
; @param Png {Buffer}
; @param Dib {Buffer} The same picture as a CF_DIB.
; @returns {Boolean}
CB_WritePicture(Png, Dib) {
	static CF_DIB := 8 ; system-api: clipboard format
	if !_CB_ResolveRestoreDebtBeforeMutation()
		return false
	PreviousCritical := Critical("On"), Opened := false, Changed := false, MutationId := 0
	try {
		Opened := CB_OpenClipboardWithin(A_ScriptHwnd)
		if !Opened
			throw Error("the clipboard stayed busy")
		MutationId := _CB_BeginOwnedMutation()
		if !DllCall("User32\EmptyClipboard", "Int")
			throw OSError(A_LastError)
		Changed := true
		_CB_PutBytes(_CB_FormatNamed("PNG"), Png)
		_CB_PutBytes(CF_DIB, Dib)
		return true
	} catch as Err {
		if MutationId && !Changed
			_CB_CancelOwnedMutation(MutationId)
		LoggerError("Clipboard", "A picture could not be put on the clipboard: {1}.", Err.Message)
		return false
	} finally {
		if Opened
			DllCall("User32\CloseClipboard")
		Critical(PreviousCritical)
	}
}

; Writes Text to the clipboard, replacing any previous content.
; @param Text {String} The text to place on the clipboard.
; @return {Boolean} True on success, false on error.
CB_Write(Text) {
	if !_CB_ResolveRestoreDebtBeforeMutation()
		return false
	MutationId := _CB_BeginOwnedMutation()
	try {
		A_Clipboard := Text
		return true
	} catch {
		_CB_CancelOwnedMutation(MutationId)
		return false
	}
}

; Publishes Text as CF_UNICODETEXT, with the transient formats, under one native
; lease. A_Clipboard cannot add formats to its own write, so a TextSend payload
; published through it landed in Win+V and the cloud clipboard. The ownership
; reservation precedes the change exactly as in CB_Write; once EmptyClipboard
; has run the change is real and is never cancelled.
; @param {String} Text Nonempty payload.
; @returns {Boolean} True once the text and its markers are published.
_CB_WriteTransientText(Text) {
	if !_CB_ResolveRestoreDebtBeforeMutation()
		return false
	Handle := DllCall("Kernel32\GlobalAlloc", "UInt", 0x42, "UPtr", (StrLen(Text) + 1) * 2, "Ptr")
	if !Handle
		return false
	Opened := false, MutationId := 0, Changed := false, Failure := ""
	PreviousCritical := 0, InCritical := false
	try {
		Pointer := DllCall("Kernel32\GlobalLock", "Ptr", Handle, "Ptr")
		if !Pointer
			return false
		StrPut(Text, Pointer, StrLen(Text) + 1, "UTF-16")
		DllCall("Kernel32\GlobalUnlock", "Ptr", Handle)
		Opened := CB_OpenClipboardWithin(A_ScriptHwnd)
		if !Opened
			return false
		; No AHK thread may touch the clipboard while this lease is held.
		PreviousCritical := Critical("On"), InCritical := true
		MutationId := _CB_BeginOwnedMutation()
		if !DllCall("User32\EmptyClipboard", "Int")
			return false
		Changed := true
		if !DllCall("User32\SetClipboardData", "UInt", 13, "Ptr", Handle, "Ptr")
			return false
		; The clipboard owns the text now.
		Handle := 0
		_CB_MarkTransientPublication()
		return true
	} catch Any as Err {
		Failure := Err
		return false
	} finally {
		if Handle
			DllCall("Kernel32\GlobalFree", "Ptr", Handle, "Ptr")
		if MutationId && !Changed
			_CB_CancelOwnedMutation(MutationId)
		if Opened
			DllCall("User32\CloseClipboard", "Int")
		if InCritical
			Critical(PreviousCritical)
		; Logged once the lease is closed, never inside it.
		if IsObject(Failure)
			try LoggerError("Clipboard", "The transient text publication failed: {1}.", RTrim(Failure.Message, "."))
	}
}

; Windows-only publication receipt; the shared write port remains Boolean-only.
; A successful setter may already have been replaced when it returns. Authenticate
; this exact mutation under a new native read lease before lending its sequence.
; Empty/truncated text, native failures and lost ownership have no receipt; the
; Boolean still reports the genuine setter result, never a promise of rollback.
CB_WriteTextWithReceipt(Text, &OwnedSequence := 0) {
	OwnedSequence := 0
	PreviousCritical := Critical("On")
	try BeforeMutation := CBClipboardOwner.mutation_id
	finally Critical(PreviousCritical)
	Length := StrLen(Text)
	; Only a nonempty payload is published, so only it carries the transient formats.
	Published := Length ? _CB_WriteTransientText(Text) : CB_Write(Text)
	if !Published
		return false
	if !Length
		return true
	Opened := false
	try {
		Opened := CB_OpenClipboardWithin(A_ScriptHwnd)
		if !Opened || DllCall("User32\GetClipboardOwner", "Ptr") != A_ScriptHwnd
			return true
		Data := DllCall("User32\GetClipboardData", "UInt", 13, "Ptr")
		if !Data || DllCall("Kernel32\GlobalSize", "Ptr", Data, "UPtr") < (Length + 1) * 2
			return true
		Pointer := DllCall("Kernel32\GlobalLock", "Ptr", Data, "Ptr")
		if !Pointer
			return true
		try {
			; An AHK reader may close the raw lease without changing the mutation.
			; These HWND-only queries cannot render data; acquisition stays outside
			; Critical. Refuse the lost lease before touching its retained pointer.
			PreviousCritical := Critical("On")
			try {
				Matches := CBClipboardOwner.mutation_id == BeforeMutation + 1
					&& DllCall("User32\GetOpenClipboardWindow", "Ptr") == A_ScriptHwnd
					&& DllCall("User32\GetClipboardOwner", "Ptr") == A_ScriptHwnd
					&& NumGet(Pointer, Length * 2, "UShort") == 0
					&& StrLen(StrGet(Pointer, Length, "UTF-16")) == Length
					&& StrGet(Pointer, -Length, "UTF-16") == Text
			} finally Critical(PreviousCritical)
		} finally DllCall("Kernel32\GlobalUnlock", "Ptr", Data)
		if !Matches
			return true
		Sequence := CB_GetSequenceNumber()
		if !Sequence || DllCall("User32\GetOpenClipboardWindow", "Ptr") != A_ScriptHwnd
				|| DllCall("User32\GetClipboardOwner", "Ptr") != A_ScriptHwnd
			return true
		; Only RAM is inspected in this transaction. The still-open native lease
		; excludes external writes; an extra driver mutation also invalidates it.
		PreviousCritical := Critical("On")
		try {
			if CBClipboardOwner.mutation_id == BeforeMutation + 1
				OwnedSequence := Sequence
		} finally Critical(PreviousCritical)
	} catch {
		OwnedSequence := 0
	} finally {
		if Opened {
			try {
				if DllCall("User32\GetOpenClipboardWindow", "Ptr") != A_ScriptHwnd
						|| !DllCall("User32\CloseClipboard", "Int")
					OwnedSequence := 0
			} catch {
				OwnedSequence := 0
			}
		}
	}
	return true
}

; Empties the clipboard and authenticates that exact clear under a native read
; lease, so a copy another program makes right after it can never be adopted as
; the clear's own generation by a caller that samples the sequence later.
; @return {Map|Boolean} False when the clear failed. Otherwise a Map whose
;   "sequence" is the clear's generation, or 0 when it could not be proven
;   (lost ownership, a lease refused or another mutation); 0 means "not owned".
CB_ClearWithReceipt() {
	PreviousCritical := Critical("On")
	try BeforeMutation := CBClipboardOwner.mutation_id
	finally Critical(PreviousCritical)
	if !CB_Write("")
		return false
	Receipt := Map("sequence", 0)
	Opened := false
	try {
		Opened := CB_OpenClipboardWithin(A_ScriptHwnd)
		if !Opened || DllCall("User32\GetClipboardOwner", "Ptr") != A_ScriptHwnd
				|| DllCall("User32\CountClipboardFormats", "Int") != 0
			return Receipt
		Sequence := CB_GetSequenceNumber()
		if !Sequence || DllCall("User32\GetOpenClipboardWindow", "Ptr") != A_ScriptHwnd
				|| DllCall("User32\GetClipboardOwner", "Ptr") != A_ScriptHwnd
			return Receipt
		; The still-open lease excludes external writers; an extra driver
		; mutation would have advanced the counter and invalidates the receipt.
		PreviousCritical := Critical("On")
		try {
			if CBClipboardOwner.mutation_id == BeforeMutation + 1
				Receipt["sequence"] := Sequence
		} finally Critical(PreviousCritical)
	} catch {
		Receipt["sequence"] := 0
	} finally {
		if Opened {
			try {
				if DllCall("User32\GetOpenClipboardWindow", "Ptr") != A_ScriptHwnd
						|| !DllCall("User32\CloseClipboard", "Int")
					Receipt["sequence"] := 0
			} catch {
				Receipt["sequence"] := 0
			}
		}
	}
	return Receipt
}

; Snapshots the current clipboard and returns it for later restoration.
; Returns "__CB_SAVE_ERROR__" when the clipboard is locked so callers can
; distinguish a read failure from a legitimately empty clipboard.
; The caller is responsible for passing the returned value to CB_Restore.
; @return {String} Current clipboard text, "" if empty/non-text, or "__CB_SAVE_ERROR__" on failure.
CB_Save() {
	try {
		return A_Clipboard
	} catch as Err {
		try LoggerWarn("Clipboard", "CB_Save failed: {1}.", Err.Message)
		return "__CB_SAVE_ERROR__"
	}
}

; Restores a previously saved clipboard snapshot.
; Skips the restore when Saved is the error sentinel "__CB_SAVE_ERROR__" so a
; failed CB_Save never overwrites the clipboard with a garbage value.
; Passing "" explicitly clears the clipboard rather than leaving stale content.
; @param Saved {String} Value previously returned by CB_Save(), or "" to clear.
; @return {Boolean} True on success, false on error or when Saved is the error sentinel.
CB_Restore(Saved) {
	if (Saved == "__CB_SAVE_ERROR__")
		return false
	MutationId := _CB_BeginOwnedMutation()
	try {
		A_Clipboard := Saved
		return true
	} catch {
		_CB_CancelOwnedMutation(MutationId)
		return false
	}
}

; Snapshots ALL clipboard formats (text, images, files, RTF, HTML …) for later
; restoration. Use instead of CB_Save when the caller may hold non-text content.
; Returns "__CB_SAVE_ERROR__" when the clipboard is locked so callers (and
; CB_RestoreAll) can distinguish a read failure from a legitimately empty
; clipboard — same sentinel contract as CB_Save.
; @return {ClipboardAll|String} Opaque all-formats snapshot, or "__CB_SAVE_ERROR__" on failure.
CB_SaveAll() {
	if !_CB_ResolveRestoreDebtBeforeMutation() {
		try LoggerWarn("Clipboard",
			"CB_SaveAll refused while an earlier clipboard restore remains blocked.")
		return "__CB_SAVE_ERROR__"
	}
	try {
		return ClipboardAll()
	} catch as Err {
		try LoggerWarn("Clipboard", "CB_SaveAll failed: {1} (holder: {2}).",
			RTrim(Err.Message, "."), CB_DescribeClipboardHolder()["summary"])
		return "__CB_SAVE_ERROR__"
	}
}

; Restores a previously saved all-formats clipboard snapshot.
; Skips the restore when Saved is the error sentinel "__CB_SAVE_ERROR__" so a
; failed CB_SaveAll never wipes the clipboard (a bare A_Clipboard := "" would
; be indistinguishable from "clipboard was legitimately empty").
; @param Saved {ClipboardAll|String} Value previously returned by CB_SaveAll().
; @return {Boolean} True on success, false on error or when Saved is the error sentinel.
CB_RestoreAll(Saved) {
	if (Type(Saved) == "String" and Saved == "__CB_SAVE_ERROR__") {
		try LoggerWarn("Clipboard", "CB_RestoreAll: skipping restore — Saved is the __CB_SAVE_ERROR__ sentinel from a failed CB_SaveAll.")
		return false
	}
	MutationId := _CB_BeginOwnedMutation()
	try {
		A_Clipboard := Saved
		return true
	} catch {
		_CB_CancelOwnedMutation(MutationId)
		return false
	}
}

; Returns the Win32 clipboard change sequence. Consumers use it as an ownership
; fence: a delayed restore must not overwrite content copied by the user after
; the transaction released the clipboard. Zero is an unavailable/error sentinel.
CB_GetSequenceNumber() {
	try return DllCall("GetClipboardSequenceNumber", "UInt")
	return 0
}

; True only when a bitmap/DIB clipboard format is available. This is deliberately
; kept in the Clipboard adapter: a domain feature must not make raw Win32 calls
; merely to distinguish a screenshot from a later text copy.
CB_HasImage() {
	try return DllCall("IsClipboardFormatAvailable", "UInt", 2)
		|| DllCall("IsClipboardFormatAvailable", "UInt", 8)
		|| DllCall("IsClipboardFormatAvailable", "UInt", 17)
	return false
}

; Publishes a staged BMP file as CF_BITMAP. Screenshot workers write only the
; private file; the owning AHK generation calls this function after completion,
; so a canceled or orphaned child process cannot mutate the clipboard by itself.
; The HBITMAP ownership transfers to Windows only when SetClipboardData succeeds.
; CloseClipboard materializes synthesized DIB formats, so the optional receipt
; authenticates the exact publication under a new read lock after that close.
; A sequence sampled after return cannot establish ownership.
CB_WriteBitmapFile(Path, &MutationSequence := 0, AdmissionFn := 0) {
	MutationSequence := 0
	if !_CB_ResolveRestoreDebtBeforeMutation()
		return false
	BitmapHandle := 0
	try {
		if !(AdmissionFn is Integer && AdmissionFn == 0) && !HasMethod(AdmissionFn, "Call")
			throw TypeError("Bitmap admission must be a callable or Integer0.")
		; Load before final admission and keep file I/O outside the short claim.
		; CF_BITMAP needs a DDB usable by another process, without LR_CREATEDIBSECTION.
		BitmapHandle := DllCall("User32\LoadImageW", "Ptr", 0, "Str", Path,
			"UInt", 0, "Int", 0, "Int", 0, "UInt", 0x10, "Ptr")
		if !BitmapHandle
			throw Error("LoadImageW could not load the staged bitmap")
		return _CB_PublishLoadedBitmap(&BitmapHandle, &MutationSequence, AdmissionFn)
	} catch as Err {
		if BitmapHandle {
			try DllCall("Gdi32\DeleteObject", "Ptr", BitmapHandle)
			BitmapHandle := 0
		}
		; The native helper has closed its lock and restored Critical before logging.
		try LoggerError("Clipboard", "CB_WriteBitmapFile failed for '{1}': {2}.", Path, Err.Message)
		return false
	} finally {
		if BitmapHandle
			try DllCall("Gdi32\DeleteObject", "Ptr", BitmapHandle)
	}
}

; Admission is a pure, zero-argument predicate. Only Integer1 authorizes the
; mutation; its callback cannot yield to UI or perform clipboard/file I/O.
; The caller still owns the loaded bitmap until SetClipboardData transfers it.
_CB_PublishLoadedBitmap(&BitmapHandle, &MutationSequence, AdmissionFn) {
	PreviousCritical := Critical("On")
	ClipboardOpened := false, ClipboardMutated := false
	MutationId := 0, TransferredBitmap := 0
	try {
		ClipboardOpened := CB_OpenClipboardWithin(A_ScriptHwnd)
		if !ClipboardOpened
			throw Error("OpenClipboard failed")
		if HasMethod(AdmissionFn, "Call") {
			Admitted := AdmissionFn.Call()
			if !(Admitted is Integer && Admitted == 1)
				return false
		}
		; Reserve only after the loaded bitmap, native lock and caller admission
		; are current. Refusal must never consume a foreign clipboard notification.
		MutationId := _CB_BeginOwnedMutation()
		if !DllCall("User32\EmptyClipboard", "Int")
			throw Error("EmptyClipboard failed")
		ClipboardMutated := true
		TransferredBitmap := DllCall("User32\SetClipboardData", "UInt", 2, "Ptr", BitmapHandle, "Ptr")
		if !TransferredBitmap
			throw Error("SetClipboardData(CF_BITMAP) failed")
		BitmapHandle := 0
		return true
	} catch as Err {
		if MutationId && !ClipboardMutated
			_CB_CancelOwnedMutation(MutationId)
		throw Err
	} finally {
		if ClipboardOpened
			MutationSequence := _CB_CloseBitmapPublication(&ClipboardOpened, ClipboardMutated, TransferredBitmap)
		Critical(PreviousCritical)
	}
}

; Windows synthesizes CF_DIB/CF_DIBV5 when a CF_BITMAP publication closes. Only
; a reopened lock and the exact native owner/bitmap can authenticate its final
; sequence. Critical excludes same-HWND AHK writes across the close/reopen gap;
; another process may win that gap, in which case no receipt is returned.
_CB_CloseBitmapPublication(&ClipboardOpened, ClipboardMutated, TransferredBitmap) {
	PreviousCritical := Critical("On")
	try {
		if !DllCall("User32\CloseClipboard", "Int")
			return 0
		ClipboardOpened := false
		if !ClipboardMutated
			return 0
		; Readers notified by the close race this reopen; the owner check below
		; still refuses a receipt if another process replaced the content meanwhile.
		ClipboardOpened := CB_OpenClipboardWithin(A_ScriptHwnd)
		if !ClipboardOpened || DllCall("User32\GetClipboardOwner", "Ptr") != A_ScriptHwnd
			return 0
		if TransferredBitmap {
			if DllCall("User32\GetClipboardData", "UInt", 2, "Ptr") != TransferredBitmap
				return 0
		} else {
			; EmptyClipboard succeeded but SetClipboardData failed. The local bitmap
			; never transferred, so only our still-empty clipboard can be owned.
			DllCall("Kernel32\SetLastError", "UInt", 0)
			FormatCount := DllCall("User32\CountClipboardFormats", "Int")
			if FormatCount != 0 || A_LastError != 0
				return 0
		}
		Sequence := CB_GetSequenceNumber()
		if !DllCall("User32\CloseClipboard", "Int")
			return 0
		ClipboardOpened := false
		return Sequence
	} catch {
		return 0
	} finally {
		if ClipboardOpened
			try DllCall("User32\CloseClipboard", "Int")
		ClipboardOpened := false
		Critical(PreviousCritical)
	}
}

; True when an earlier caller holds the clipboard open, i.e. reading or
; writing it now would contend with that native lock.
;
; OpenClipboard is the only honest test for this: it returns 0 immediately when
; someone else owns the handle, it does NOT wait. GetClipboardSequenceNumber
; cannot answer the question at all — it is a monotonic counter of past changes
; and says nothing about the current owner.
;
; The probe closes the clipboard again straight away when it succeeds. Leaving it
; open would make THIS process the blocker, which is the exact failure the probe
; exists to avoid.
;
; A window of another process holding the lock is usually a reader woken by the
; previous change (explorer.exe, clipboard history), gone within milliseconds.
; The probe outwaits it for CB_PASTE_READER_WAIT_MS before answering busy; an
; own-process or windowless holder is answered at once.
CB_IsBusy() {
	_CB_OutwaitForeignReader()
	PreviousCritical := Critical("On")
	try {
		; A distinct nonzero HWND refuses a NULL caller's borrowed lock. Keep
		; the probe's genuine Open/Close pair on the same noninterruptible stack.
		Opened := CB_TryOpenClipboard(A_ScriptHwnd)
		if !Opened
			return true
		try DllCall("User32\CloseClipboard")
		return false
	} catch {
		return true
	} finally Critical(PreviousCritical)
}

/**
 * Try one independent native acquisition without waiting or borrowing a lock.
 * @param {Integer} Hwnd Nonzero window handle that will own the new lock.
 * @param {VarRef} Borrowed Receives true when this HWND already owns the lock.
 * @returns {Boolean} True grants one new Close right; false grants none.
 */
CB_TryOpenClipboard(Hwnd, &Borrowed := false) {
	if !(Hwnd is Integer) || !Hwnd
		throw ValueError("An independent clipboard lock requires a nonzero HWND.")
	Borrowed := false
	PreviousCritical := Critical("On")
	try {
		; Windows accepts a same-HWND reopen without nesting the native lock.
		; Granting another Close right would release the interrupted caller's
		; lease. That caller cannot finish while this stack waits, so refuse now.
		if DllCall("User32\GetOpenClipboardWindow", "Ptr") == Hwnd {
			Borrowed := true
			return false
		}
		return DllCall("User32\OpenClipboard", "Ptr", Hwnd, "Int") != 0
	} finally Critical(PreviousCritical)
}

; Opens the native clipboard lock for Hwnd, waiting up to CB_NATIVE_OPEN_TIMEOUT_MS
; while another process holds it. A single attempt loses to the readers that open
; the clipboard just after every change, which is exactly when callers need it.
; @param {Integer} Hwnd Nonzero window handle that will own the new lock.
; @param {Func} OnRefused Optional; called once, at the first refused attempt.
; @returns {Boolean} True for a new lock; false for a borrowed lock or expired bound.
CB_OpenClipboardWithin(Hwnd, OnRefused := 0) {
	global CB_NATIVE_OPEN_TIMEOUT_MS, CB_NATIVE_OPEN_RETRY_MS
	Started := A_TickCount
	Refused := false
	Loop {
		if CB_TryOpenClipboard(Hwnd, &Borrowed)
			return true
		if !Refused {
			Refused := true
			if HasMethod(OnRefused, "Call")
				OnRefused.Call()
		}
		if Borrowed
			return false
		if TickElapsed(Started) >= CB_NATIVE_OPEN_TIMEOUT_MS
			return false
		Sleep(CB_NATIVE_OPEN_RETRY_MS)
	}
}

; Whether a named clipboard format holds a UTF-16 text, such as a field an
; application writes in its own format beside the text. The format may hold
; binary data: each run between two zero characters is searched.
; @param {String} Name The registered format name.
; @param {String} Needle
; @returns {Boolean} False too when the format is absent or cannot be read.
CB_FormatContains(Name, Needle) {
	PreviousCritical := Critical("On")
	Opened := false, Handle := 0, Pointer := 0
	try {
		FormatId := DllCall("User32\RegisterClipboardFormatW", "Str", Name, "UInt")
		if !FormatId || !DllCall("User32\IsClipboardFormatAvailable", "UInt", FormatId, "Int")
			return false
		Opened := CB_OpenClipboardWithin(A_ScriptHwnd)
		if !Opened
			return false
		Handle := DllCall("User32\GetClipboardData", "UInt", FormatId, "Ptr")
		Pointer := Handle ? DllCall("Kernel32\GlobalLock", "Ptr", Handle, "Ptr") : 0
		if !Pointer
			return false
		Units := DllCall("Kernel32\GlobalSize", "Ptr", Handle, "UPtr") // 2, At := 0
		while At < Units {
			Piece := StrGet(Pointer + 2 * At, Units - At, "UTF-16")
			if InStr(Piece, Needle, true)
				return true
			At += StrLen(Piece) + 1
		}
		return false
	} finally {
		if Pointer
			DllCall("Kernel32\GlobalUnlock", "Ptr", Handle)
		if Opened
			DllCall("User32\CloseClipboard")
		Critical(PreviousCritical)
	}
}


; Machine-readable contract map - consumed by the generic adapter compliance test
; (tests/unit/platform/system/test_adapter_compliance.ahk) to verify every required method exists
; and is callable without manually listing functions per-adapter.
global ADAPTER_CLIPBOARD := Map(
    "read",        CB_Read,
    "write",       CB_Write,
    "save",        CB_Save,
    "restore",     CB_Restore,
    "save_all",    CB_SaveAll,
    "restore_all", CB_RestoreAll,
	"sequence_number", CB_GetSequenceNumber,
	"has_image", CB_HasImage,
)
; CB_IsBusy is deliberately absent from the contract map above. That map declares
; the CROSS-DRIVER Clipboard port, and every name in it must exist in
; common/core/ports/Clipboard.spec.js — adding one here would oblige the macOS
; adapter to implement a contention probe that only the Windows Critical path
; needs. It stays a Windows-local helper: still in the adapter, because a domain
; module must not make raw Win32 calls itself, just not part of the port.
