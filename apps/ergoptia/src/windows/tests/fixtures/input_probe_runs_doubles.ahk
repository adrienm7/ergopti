; tests/fixtures/input_probe_runs_doubles.ahk

; ==============================================================================
; MODULE: Input Probe Runs Doubles
; DESCRIPTION:
; Every native boundary of the input probe (and of the console view
; adapter's opener) replaced by a recording double: no window, no key, no
; hook, no timer and no clipboard of the desktop is touched. The parent test
; composes these after a copy of the production module whose #Include lines
; are stripped, so each double stands for exactly one of its dependencies.
; ==============================================================================





; ==============================
; ==============================
; ======= 1/ Recorder ==========
; ==============================
; ==============================

_H_Reset() {
	global _H, _InputProbeBusy, _InputProbeHookSeen, _InputProbeHookFired, _AHK_SendBatch
	Suspend(false)
	_InputProbeBusy := false
	_InputProbeHookSeen := 0
	_InputProbeHookFired := 0
	_AHK_SendBatch := (Keys) => 0
	_H := {Log: [], Down: Map(), Caps: false, Boxes: [], Answers: [], WaitActive: 1, Waits: [], Presented: [],
		OnWait: 0, Owns: 0, OwnsCalls: 0, Gui: 0, Sends: [], Drop: "", Clipboard: "", ClipBusy: false, ClipImage: false,
		Token: 9, Saved: "snapshot", Published: true, Sequence: 41, Clip: [], Timers: [], Pending: 0,
		Clock: 0, ClockStep: 10000, Hotkeys: [], Installs: 0, Removes: [], RemoveFails: false, NextCalls: [],
		OnSend: 0, HookModel: _H_HookNominal, Views: [], Messages: []}
}

_H_Eq(Expected, Actual, Message) {
	if (Expected !== Actual)
		throw Error(Message . " - expected <" . String(Expected) . "> got <" . String(Actual) . ">")
}

_H_Ok(Value, Message) {
	if !Value
		throw Error(Message)
}

_H_Logged(Needle) {
	global _H
	Count := 0
	for Line in _H.Log {
		if InStr(Line, Needle, true)
			Count += 1
	}
	return Count
}





; ==============================
; ==============================
; ======= 2/ Doubles ===========
; ==============================
; ==============================

_H_Log(Level, Tag, Msg, Args) {
	global _H
	_H.Log.Push(Level . " " . Tag . " " . (Args.Length ? Format(Msg, Args*) : Msg))
}
LoggerInfo(Tag, Msg, Args*) => _H_Log("INFO", Tag, Msg, Args)
LoggerWarn(Tag, Msg, Args*) => _H_Log("WARN", Tag, Msg, Args)
LoggerStart(Tag, Msg, Args*) => _H_Log("START", Tag, Msg, Args)
LoggerSuccess(Tag, Msg, Args*) => _H_Log("SUCCESS", Tag, Msg, Args)
LoggerError(Tag, Msg, Args*) => _H_Log("ERROR", Tag, Msg, Args)
LoggerEvidence(Tag, Msg, Args*) => _H_Log("EVIDENCE", Tag, Msg, Args)

t(Key) {
	static Templates := Map("test_progress.step_left", "step {1}/{2} {3}s", "test_progress.left", "left {1}s",
		"input_probe.aborted", "aborted:{1}", "input_probe.confirm", "confirm {1}",
		"input_probe.send_line", "line {1} {2} {3}/{4} lost={5} int={6} med={7} max={8}",
		"input_probe.hook_line", "{1}={2}")
	return Templates.Has(Key) ? Templates[Key] : Key
}

TimingsGet(Section, Key) {
	static Values := Map("input_probe_send_estimate_ms", 10000, "input_probe_hook_estimate_ms", 5000,
		"input_probe_step_ms", 1, "input_probe_settle_ms", 1)
	if (Section != "adapters")
		throw Error("unexpected timing section " . Section)
	return Values[Key]
}

WindowTitle(Label := "") => "title:" . Label

Ui_MsgBox(Text := "", Title := "", Options := "") {
	global _H
	_H.Boxes.Push({Text: Text, Title: Title, Options: Options})
	return _H.Answers.Length ? _H.Answers.RemoveAt(1) : ""
}

KS_IsDown(Name) => _H.Down.Has(Name) ? 1 : 0
KS_CapsLockToggleState() => _H.Caps

class _H_Control {
	__New(Hwnd, Options, Text) {
		this.Hwnd := Hwnd
		this.Options := Options
		this.Value := Text
		this.Events := []
		this.Focused := 0
		this.Font := ""
	}
	Focus() => this.Focused += 1
	SetFont(Options) => this.Font := Options
	OnEvent(Name, Callback, AddRemove := 1) => this.Events.Push({Name: Name, Callback: Callback, Mode: AddRemove})
}

class _H_Gui {
	__New(Options, Title) {
		this.Title := Title
		this.Hwnd := 1000
		this.Texts := []
		this.Edit := 0
		this.Events := []
		this.Shown := []
		this.Hidden := 0
		this.Destroyed := 0
	}
	AddText(Options, Text) {
		Control := _H_Control(3000 + this.Texts.Length, Options, Text)
		this.Texts.Push(Control)
		return Control
	}
	AddEdit(Options) {
		this.Edit := _H_Control(2000, Options, "")
		return this.Edit
	}
	OnEvent(Name, Callback, AddRemove := 1) => this.Events.Push({Name: Name, Callback: Callback, Mode: AddRemove})
	Show(Options := "") => this.Shown.Push(Options)
	Hide() => this.Hidden += 1
	Destroy() => this.Destroyed += 1
}

_H_NewGui(Options, Title) {
	global _H
	_H.Gui := _H_Gui(Options, Title)
	return _H.Gui
}

WMPresentWindow(Window) {
	global _H
	_H.Presented.Push(Window)
	return true
}

InputProbeNativeWaitActive(Hwnd, Seconds) {
	global _H
	_H.Waits.Push([Hwnd, Seconds])
	if IsObject(_H.OnWait)
		_H.OnWait.Call()
	return _H.WaitActive
}

InputProbeNativeOwnsKeyboard(GuiHwnd, EditHwnd) {
	global _H
	_H.OwnsCalls += 1
	if (GuiHwnd != 1000 || EditHwnd != 2000)
		return false
	return IsObject(_H.Owns) ? _H.Owns.Call(_H.OwnsCalls) : true
}

SendMessage(Msg, WParam, LParam, Control) {
	global _H
	_H.Messages.Push([Msg, WParam, LParam, Control])
	return 0
}

PerfClockTicks() {
	global _H
	_H.Clock += _H.ClockStep
	return _H.Clock
}
PerfClockFrequency() => 1000000

TimerSetCallback(Callback, Period) {
	global _H
	_H.Timers.Push({Callback: Callback, Period: Period})
	_H.Pending := Period < 0 ? Callback : 0
	return true
}

; The Edit receives what the real primitive would type: backspaces, a literal
; text or a paste. The probe key is handed to the hook model instead.
_H_Deliver(Via, Keys) {
	global _H
	_H.Sends.Push({Via: Via, Keys: Keys, Level: A_SendLevel, Critical: A_IsCritical})
	if (Keys == "{vk87sc076}") {
		_H.HookModel.Call(_H.Sends.Length, Via)
		return
	}
	if IsObject(_H.OnSend)
		_H.OnSend.Call(Keys)
	if !IsObject(_H.Gui)
		return
	Field := _H.Gui.Edit
	if RegExMatch(Keys, "^\{Backspace (\d+)\}", &Found) {
		Field.Value := SubStr(Field.Value, 1, StrLen(Field.Value) - Integer(Found[1]))
		Keys := SubStr(Keys, Found.Len + 1)
	}
	Text := Keys == "^v" ? _H.Clipboard : SubStr(Keys, 1, 6) == "{Text}" ? SubStr(Keys, 7) : ""
	; The rival thread fires in the middle of the burst.
	if _H.Pending && Keys != "{Text}#" {
		Rival := _H.Pending
		_H.Pending := 0
		Half := StrLen(Text) // 2
		Field.Value .= SubStr(Text, 1, Half)
		Rival.Call()
		Text := SubStr(Text, Half + 1)
	}
	if (_H.Drop != "")
		Text := StrReplace(Text, _H.Drop, "", , , 1)
	Field.Value .= Text
}

SendEvent(Keys) => _H_Deliver("Event", Keys)
TextSender_SendBatch(Keys) => _H_Deliver("Input", Keys)

_TextSenderSendBatch(Keys, Operation := "", LogFailure := true) {
	global _AHK_SendBatch, _H
	_H.FunnelOperation := Operation
	_AHK_SendBatch.Bind(Keys).Call()
	return true
}

_H_Phase(Seen, Fired) {
	if Fired
		_IP_HookHotkey()
	if Seen {
		Info := Buffer(32, 0)
		NumPut("UInt", 0x87, Info)
		_IP_HookProc(0, 0x100, Info.Ptr)
	}
}

; The order the check expects on a normal PC: the test hook first, then nothing
; fires during SendInput, then AutoHotkey first, then the control sees the key.
_H_HookNominal(Index, Via) {
	switch Index {
		case 1: _H_Phase(true, true)
		case 2: _H_Phase(true, false)
		case 3: _H_Phase(false, true)
		default: _H_Phase(true, true)
	}
}

InputProbeNativeCallNext(Code, WParam, LParam) {
	global _H
	_H.NextCalls.Push([Code, WParam, LParam])
	return 77
}
InputProbeNativeHookInstall(Callback) {
	global _H
	_H.Installs += 1
	_H.InstalledCallback := Callback
	return 500 + _H.Installs
}
InputProbeNativeHookRemove(Hook) {
	global _H
	if _H.RemoveFails
		throw Error("refused")
	_H.Removes.Push(Hook)
}
InputProbeNativeHotkeyOn(Key, Callback) => _H.Hotkeys.Push("on " . Key . " " . Callback.Name)
InputProbeNativeHotkeyOff(Key) => _H.Hotkeys.Push("off " . Key)

CB_IsBusy() => _H.ClipBusy
CB_HasImage() => _H.ClipImage
CB_TryBeginPasteTransaction(Source) {
	global _H
	_H.Clip.Push("begin " . Source)
	return _H.Token
}
CB_SaveAll() => _H.Saved
CB_EndOwnedTransaction(Token) => _H.Clip.Push("end " . Token)
CB_WriteTextWithReceipt(Text, &OwnedSequence := 0) {
	global _H
	OwnedSequence := _H.Sequence
	if _H.Published
		_H.Clipboard := Text
	_H.Clip.Push("write")
	return _H.Published
}
CB_RestoreOwnedAllEventually(Saved, Sequence, Token, Source) {
	global _H
	_H.Clip.Push("restore " . Saved . " " . Sequence . " " . Token . " " . Source)
}

ListVars() => _H.Views.Push("list_vars")
KeyHistory() => _H.Views.Push("key_history")
