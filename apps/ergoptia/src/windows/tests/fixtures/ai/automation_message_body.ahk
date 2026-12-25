; tests/fixtures/ai/automation_message_body.ahk

; ==============================================================================
; MODULE: Automation Message Case
; DESCRIPTION:
; Asks for the message number the first time, which one process does once: a
; private child holds the module while the system refuses to give one.
; ==============================================================================

#Requires AutoHotkey v2.0

_LAMB_Refused() {
	Real := (Func.Prototype.Call)
	; The registration alone is refused; its name may reach this as an address
	DllCall.DefineProp("Call", { Call: (Self, Name, Args*) => Args.Length == 3 && Args[1] == "Str"
		? (_LOCH_Note(Args[2]), 0) : Real(DllCall, Name, Args*) })
	Raised := 0
	try LLM_Automation_AcceptMessage()
	catch OSError as Err
		Raised := Err
	DllCall.DeleteProp("Call")
	_LOCH_Equal("Ergopti.LLM.AcceptPrediction.v1", _LOCH_Take(), "the name asked for")
	_LOCH_Equal("OSError", Type(Raised), "a refusal is an error")
	_LOCH_Equal("RegisterWindowMessage failed for the prediction-accept message", Raised.Extra, "which tells what failed")
	_LOCH_Equal("LLM_Automation_AcceptMessage", Raised.What, "and where")
}
_LOCH_Case("refused", _LAMB_Refused)

_LOCH_RunAll()
