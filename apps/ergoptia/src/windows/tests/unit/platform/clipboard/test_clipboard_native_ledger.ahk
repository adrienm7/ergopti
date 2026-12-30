; tests/unit/platform/clipboard/test_clipboard_native_ledger.ahk

; ==============================================================================
; MODULE: Clipboard Native Ledger
; DESCRIPTION:
; Keeps the accounts of every native call the clipboard adapter makes while it
; publishes, clears, captures and searches: each call has the signature Windows
; declares, each block is handed over or freed once, each lock and each lease is
; given back, and no call touches what the adapter does not hold. Then every step
; is refused in turn, and the same accounts must still balance.
; ==============================================================================

#Requires AutoHotkey v2.0





; =============================
; =============================
; ======= 1/ The ledger =======
; =============================
; =============================

; Argument types, then the return type. A trailing « ? » marks an answer the
; adapter may leave out, which AutoHotkey then reads as an Int.
_CNL_Api() {
	static Api := Map(
		"user32\OpenClipboard", "ptr int", "user32\CloseClipboard", "int?", "user32\EmptyClipboard", "int",
		"user32\SetClipboardData", "uint ptr ptr", "user32\GetClipboardData", "uint ptr",
		"user32\GetClipboardOwner", "ptr", "user32\GetOpenClipboardWindow", "ptr",
		"user32\GetClipboardSequenceNumber", "uint", "user32\CountClipboardFormats", "int",
		"user32\IsClipboardFormatAvailable", "uint int?", "user32\RegisterClipboardFormatW", "str uint",
		"user32\GetWindowThreadProcessId", "ptr uint* uint?", "user32\LoadImageW", "ptr str uint int int uint ptr",
		"gdi32\DeleteObject", "ptr int?", "kernel32\GlobalAlloc", "uint uptr ptr", "kernel32\GlobalFree", "ptr ptr",
		"kernel32\GlobalLock", "ptr ptr", "kernel32\GlobalUnlock", "ptr int?", "kernel32\GlobalSize", "ptr uptr",
		"kernel32\SetLastError", "uint uint?", "kernel32\GetCurrentProcessId", "uint")
	return Api
}

class _CNL_Ledger {
	; The steps Windows may refuse, each answered 0 without being made.
	static Refusable := "OpenClipboard EmptyClipboard SetClipboardData GetClipboardData GlobalAlloc GlobalLock "
		. "GlobalSize LoadImageW GetClipboardSequenceNumber GetClipboardOwner RegisterClipboardFormatW"

	; RefusedStep is the ordinal of the step refused, 0 for none.
	__New(RefusedStep := 0) {
		this.RefusedStep := RefusedStep, this.Steps := 0, this.Refused := ""
		this.Faults := [], this.Names := [], this.Blocks := Map(), this.Locks := Map(), this.Bitmaps := Map()
		this.Lease := false, this.ByAddress := Map()
		for Name in _CNL_Api() {
			Parts := StrSplit(Name, "\")
			this.ByAddress[_MSC_Target(Parts[1], Parts[2]).Address] := Name
		}
	}

	; The declared function a call names, "" for one the ledger does not keep.
	NameOf(Target) {
		if Target is Integer
			return this.ByAddress.Get(Target, "")
		for Name in _CNL_Api()
			if Target = Name || Target = StrSplit(Name, "\")[2]
				return Name
		return ""
	}

	Answer(Args) {
		static Native := Func.Prototype.GetOwnPropDesc("Call").Call
		Name := this.NameOf(Args[1])
		if Name == ""
			return 0
		Short := StrSplit(Name, "\")[2]
		this.CheckTypes(Short, StrSplit(_CNL_Api()[Name], " "), Args)
		First := Args.Length >= 3 ? Args[3] : 0
		if InStr(" " . _CNL_Ledger.Refusable . " ", " " . Short . " ") {
			this.Steps += 1
			if this.Steps == this.RefusedStep {
				this.Refused := Short
				A_LastError := 5
				return { Value: 0 }
			}
		}
		this.Before(Short, Args, First)
		Result := Native(DllCall, Args*)
		LastError := A_LastError
		this.After(Short, Args, First, Result)
		A_LastError := LastError
		return { Value: Result }
	}

	CheckTypes(Name, Types, Args) {
		this.Names.Push(Name)
		Given := [], Index := 2
		while Index <= Args.Length
			Given.Push(StrLower(Args[Index])), Index += 2
		if SubStr(Types[Types.Length], -1) == "?" {
			if Args.Length == 2 * Types.Length - 1
				Types.Pop()
			else
				Types.Push(RTrim(Types.Pop(), "?"))
		}
		if _NIL_Join(Given) != _NIL_Join(Types)
			this.Faults.Push(Name . " was called with " . _NIL_Join(Given))
	}

	Before(Name, Args, First) {
		Fault := ""
		switch Name {
			case "GlobalAlloc":
				; GMEM_MOVEABLE | GMEM_ZEROINIT: the clipboard refuses any other block.
				if First != 0x42
					Fault := "a block that is neither movable nor zeroed"
			case "GlobalFree":
				if this.Blocks.Get(First, "") != "ours"
					Fault := "a block it does not own"
			case "GlobalUnlock":
				if !this.Locks.Get(First, 0)
					Fault := "a block it did not lock"
			case "SetClipboardData":
				if this.Locks.Get(Args[5], 0)
					Fault := "a block still locked"
			case "DeleteObject":
				if this.Bitmaps.Get(First, "") != "ours"
					Fault := "a bitmap it does not own"
			case "LoadImageW":
				if Args[13] != 0x10
					Fault := "a picture from elsewhere than its file"
			case "CloseClipboard":
				if !this.Lease
					Fault := "a lease it does not hold"
		}
		if Fault != ""
			this.Faults.Push(Name . " on " . Fault)
	}

	After(Name, Args, First, Result) {
		switch Name {
			case "GlobalAlloc": this.Blocks[Result] := "ours"
			case "GlobalFree": this.Blocks[First] := "freed"
			case "GlobalLock": this.Locks[First] := this.Locks.Get(First, 0) + 1
			case "GlobalUnlock": this.Locks[First] := this.Locks.Get(First, 0) - 1
			case "LoadImageW": this.Bitmaps[Result] := "ours"
			case "DeleteObject": this.Bitmaps[First] := "deleted"
			case "OpenClipboard": this.Lease := this.Lease || Result != 0
			case "CloseClipboard": this.Lease := false
			case "SetClipboardData":
				if Result {
					Owned := First == 2 ? this.Bitmaps : this.Blocks
					Owned[Args[5]] := "handed over"
				}
		}
	}

	; What is still held once the adapter has answered.
	Balance() {
		Told := this.Lease ? "the lease is kept. " : ""
		for Handle, State in this.Blocks
			Told .= Handle && State == "ours" ? "a block is neither handed over nor freed. " : ""
		for Handle, Count in this.Locks
			Told .= Count ? "a block stays locked " . Count . " time(s). " : ""
		for Handle, State in this.Bitmaps
			Told .= Handle && State == "ours" ? "a bitmap is neither handed over nor deleted. " : ""
		return Told . _NIL_Join(this.Faults)
	}
}

; Runs Body with the ledger open. @returns {Object} { Ledger, Value, Err }
_CNL_Run(Body, RefusedStep := 0) {
	Outcome := { Ledger: _CNL_Ledger(RefusedStep), Value: "", Err: 0 }
	_MWT_Logged(() => _MSC_Recorded(DllCall, Caught, (Args) => Outcome.Ledger.Answer(Args)))
	return Outcome
	Caught() {
		try Outcome.Value := Body()
		catch Any as Raised
			Outcome.Err := Raised
	}
}

; Refuses each step Body makes in turn, over the text "original"; Judge(Outcome)
; receives what the adapter answered then.
_CNL_RefuseEachStep(Body, Judge) {
	AssertTrue(CB_Write("original"))
	Whole := _CNL_Run(Body)
	AssertEqual(0, Whole.Err, "control: nothing is raised when nothing is refused")
	AssertEqual("", Whole.Ledger.Balance(), "control: the accounts balance")
	AssertTrue(Whole.Ledger.Steps > 1, "control: the case has steps to refuse")
	loop Whole.Ledger.Steps {
		AssertTrue(CB_Write("original"))
		Outcome := _CNL_Run(Body, A_Index)
		Step := "step " . A_Index . ", " . Outcome.Ledger.Refused . " refused"
		AssertEqual("", Outcome.Ledger.Balance(), Step)
		AssertFalse(DllCall("User32\GetOpenClipboardWindow", "Ptr") == A_ScriptHwnd, Step . ": the clipboard is free")
		Judge(Outcome, Step)
	}
	return Whole
}





; ==============================
; ==============================
; ======= 2/ The answers =======
; ==============================
; ==============================

_CNL_TextPublication() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Sequence := 0
		Publish() {
			Sequence := 77
			return CB_WriteTextWithReceipt("payload", &Sequence)
		}
		Judge(Outcome, Step) {
			AssertEqual(0, Outcome.Err, Step . ": a refusal is answered, not raised")
			if Sequence
				AssertEqual(CB_GetSequenceNumber(), Sequence, Step . ": a receipt names the present generation")
			if Outcome.Value
				AssertEqual("payload", CB_Read(), Step . ": a success published the text")
			else
				AssertEqual(0, Sequence, Step . ": a failure has no receipt")
		}
		Whole := _CNL_RefuseEachStep(Publish, Judge)
		AssertTrue(Whole.Value)
	}
}
Test("clipboard ledger: a text publication balances at every refusal (clipboard-ledger)", _CNL_TextPublication)

_CNL_Clear() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Judge(Outcome, Step) {
			AssertEqual(0, Outcome.Err, Step)
			AssertTrue(Outcome.Value is Map, Step . ": the clear itself was made")
			AssertEqual("", CB_Read(), Step)
			if Outcome.Value["sequence"]
				AssertEqual(CB_GetSequenceNumber(), Outcome.Value["sequence"], Step)
		}
		Whole := _CNL_RefuseEachStep(CB_ClearWithReceipt, Judge)
		AssertTrue(Whole.Value["sequence"] > 0)
	}
}
Test("clipboard ledger: a clear balances at every refusal (clipboard-ledger)", _CNL_Clear)

_CNL_BitmapPublication() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Path := _MWR_Bitmap(), Sequence := 0
		Publish() {
			Sequence := 77
			return CB_WriteBitmapFile(Path, &Sequence)
		}
		Judge(Outcome, Step) {
			AssertEqual(0, Outcome.Err, Step)
			AssertEqual(Outcome.Value, CB_HasImage(), Step . ": only a success leaves a picture")
			if Sequence
				AssertEqual(CB_GetSequenceNumber(), Sequence, Step . ": a receipt names the present generation")
		}
		try {
			Whole := _CNL_RefuseEachStep(Publish, Judge)
			AssertTrue(Whole.Value)
		} finally FileDelete(Path)
	}
}
Test("clipboard ledger: a picture publication balances at every refusal (clipboard-ledger)", _CNL_BitmapPublication)

_CNL_FormatSearch() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Data := Buffer(16, 0)
		StrPut("needle", Data, "UTF-16")
		_CBT_PublishRaw(A_ScriptHwnd, [[_CBT_Format("clipboard_ledger_field"), Data]])
		Search := () => CB_FormatContains("clipboard_ledger_field", "needle")
		Whole := _CNL_Run(Search)
		AssertTrue(Whole.Value, "control: the text is found")
		AssertEqual("", Whole.Ledger.Balance())
		loop Whole.Ledger.Steps {
			Outcome := _CNL_Run(Search, A_Index)
			Step := "step " . A_Index . ", " . Outcome.Ledger.Refused . " refused"
			AssertEqual(0, Outcome.Err, Step)
			AssertEqual("", Outcome.Ledger.Balance(), Step)
			AssertEqual(Outcome.Ledger.Refused == "OpenClipboard", Outcome.Value,
				Step . ": only a refused opening is asked again")
		}
	}
}
Test("clipboard ledger: a format search balances at every refusal (clipboard-ledger)", _CNL_FormatSearch)

; The plain paste: capture, publish, then the owned restore.
_CNL_PlainPaste() {
	_CBT_WithClipboard(_Body)
	_Body() {
		Paste() {
			Token := CB_TryBeginPasteTransaction("ledger_case"), Capture := 0, Sequence := 0
			if !CB_SavePlainSnapshot(Token, &Capture) {
				CB_EndOwnedTransaction(Token)
				return "no capture"
			}
			if !CB_WritePlainSnapshot(Capture, "payload", &Sequence)
				return "no publication"
			return CB_RestorePlainSnapshotEventually(Capture["saved"], Sequence, Token, "ledger_case")
				? "restored" : "owed"
		}
		AssertTrue(CB_Write("original"))
		Whole := _CNL_Run(Paste)
		AssertEqual("restored", Whole.Value, "control")
		; AutoHotkey's own setter closes the lease of the restore, unseen here: only
		; the calls are judged, and the clipboard is asked whether it is free.
		AssertEqual("", _NIL_Join(Whole.Ledger.Faults))
		loop Whole.Ledger.Steps {
			AssertTrue(CB_Write("original"))
			Outcome := _CNL_Run(Paste, A_Index)
			Step := "step " . A_Index . ", " . Outcome.Ledger.Refused . " refused"
			; A debt left by the refusal is paid by the retry that would run next.
			_CBT_Eventually(() => !(CBClipboardOwner.restore_debt is Map) || CB_RetryRestoreDebt())
			AssertFalse(CBClipboardOwner.restore_debt is Map, Step . ": nothing stays owed")
			AssertEqual(0, CBClipboardOwner.active.Count, Step . ": the paste owner is released")
			; A clipboard another program owns is left as that program made it.
			Foreign := Outcome.Ledger.Refused == "GetClipboardOwner"
			AssertEqual(Foreign ? "payload" : "original", CB_Read(), Step . ": the user's copy is back")
			AssertEqual("", _NIL_Join(Outcome.Ledger.Faults), Step)
			AssertFalse(DllCall("User32\GetOpenClipboardWindow", "Ptr") == A_ScriptHwnd, Step)
		}
	}
}
Test("clipboard ledger: a plain paste gives the user's copy back at every refusal (clipboard-ledger)", _CNL_PlainPaste)

_CNL_QueriesKeepTheirSignature() {
	_CBT_WithClipboard(_Body)
	_Body() {
		_CBT_WhileOtherWindowHolds(_Held)
		_Held(Hwnd) {
			for Query in [CB_DescribeClipboardHolder, _CB_ForeignReaderHolds, _CB_RefusalMayPass, CB_AwaitPasteReaders,
					CB_IsBusy, CB_HasImage, CB_GetSequenceNumber, _CB_IsConcealed]
				AssertEqual("", _CNL_Run(Query).Ledger.Balance(), Query.Name)
		}
		for Query in [CB_IsBusy, () => CB_ReadForDisplay()]
			AssertEqual("", _CNL_Run(Query).Ledger.Balance(), "free clipboard, query " . A_Index)
	}
}
Test("clipboard ledger: each query keeps Windows' signature and holds nothing (clipboard-ledger)",
	_CNL_QueriesKeepTheirSignature)
