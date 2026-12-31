; platform/system/raw_input_hub.ahk

; ==============================================================================
; MODULE: Raw Input Hub
; DESCRIPTION:
; The one owner of the script's Raw Input registrations. Windows keeps a single
; registration per HID collection and per process, so two readers registering
; the touchpad on their own would cut each other off when either stops. A reader
; subscribes to a digitizer collection; the hub registers it for the first
; subscriber, removes it after the last one, and hands each report to the
; subscribers of its device's collection.
;
; FEATURES & RATIONALE:
; 1. Nothing While Nobody Listens: no subscriber, no registration and no message
;    handler, so an idle touchpad costs nothing.
; 2. One Read per Message: WM_INPUT is read once, whatever the subscribers; the
;    payload is valid only during the call.
; 3. Paused Means Silent: raw input keeps arriving under Suspend, so the hub
;    drops it there for every subscriber.
; ==============================================================================

#Requires AutoHotkey v2.0

class RawInputHub {
	; Collection usage (digitizer page) -> Map(reader class -> {input, removed}).
	static _subscribers := Map()
	; Raw input device handle -> its collection usage, 0 for one that is no digitizer.
	static _usages := Map()
	static _receiver := ""
	; The registration and the device reading, replaced by the tests.
	static RegisterFn := RawInput_Register
	static UsageFn := RawInput_DigitizerUsage

	; Subscribes to every report of one digitizer collection.
	; @param Usage {Integer} Collection usage on the digitizer page (0x05 touchpad).
	; @param Reader {Class} The class that reads, once per collection.
	; @param InputFn {Func} Called with one payload {device, ptr, size, count}.
	; @param RemovedFn {Func} Called with the handle of a removed device.
	; @throws {Error} On a second subscription, or when Windows refuses the registration.
	static Subscribe(Usage, Reader, InputFn, RemovedFn) {
		global TOUCHPAD_HID, RAW_INPUT_RIDEV_INPUTSINK, RAW_INPUT_RIDEV_DEVNOTIFY
		if !HasMethod(InputFn, "Call") || !HasMethod(RemovedFn, "Call")
			throw TypeError("A raw input subscriber needs its two callbacks.")
		Named := RawInputHub._subscribers.Get(Usage, "")
		if (Named is Map) && Named.Has(Reader)
			throw Error(Reader.Prototype.__Class . " already reads the digitizer collection " . Usage . ".")
		if !(Named is Map) {
			RawInputHub.RegisterFn.Call(TOUCHPAD_HID.page_digitizer, Usage,
				RAW_INPUT_RIDEV_INPUTSINK | RAW_INPUT_RIDEV_DEVNOTIFY, A_ScriptHwnd)
			RawInputHub._subscribers[Usage] := Named := Map()
			if RawInputHub._subscribers.Count == 1
				RawInputHub._Listen(true)
		}
		Named[Reader] := {input: InputFn, removed: RemovedFn}
	}

	; Ends a subscription; a no-op for one that does not exist.
	; @returns {Boolean} False when Windows refused to remove the registration.
	static Unsubscribe(Usage, Reader) {
		global TOUCHPAD_HID, RAW_INPUT_RIDEV_REMOVE
		Named := RawInputHub._subscribers.Get(Usage, "")
		if !(Named is Map) || !Named.Has(Reader)
			return true
		Named.Delete(Reader)
		if Named.Count
			return true
		RawInputHub._subscribers.Delete(Usage)
		if !RawInputHub._subscribers.Count
			RawInputHub._Listen(false)
		try {
			RawInputHub.RegisterFn.Call(TOUCHPAD_HID.page_digitizer, Usage, RAW_INPUT_RIDEV_REMOVE, 0)
		} catch as Err {
			LoggerError("RawInput", "The digitizer collection {1} could not be released: {2}.", Usage, Err.Message)
			return false
		}
		return true
	}

	static _Listen(On) {
		global RAW_INPUT_WM_INPUT, RAW_INPUT_WM_INPUT_DEVICE_CHANGE
		static OnInput := ObjBindMethod(RawInputHub, "_OnInput"), OnChange := ObjBindMethod(RawInputHub, "_OnChange")
		RawInputHub._receiver := On ? RawInputReceiver() : ""
		OnMessage(RAW_INPUT_WM_INPUT, OnInput, On ? 1 : 0)
		OnMessage(RAW_INPUT_WM_INPUT_DEVICE_CHANGE, OnChange, On ? 1 : 0)
	}

	; WM_INPUT: reads the payload once and hands it on.
	static _OnInput(WParam, LParam, Msg, Hwnd) {
		if A_IsSuspended || !IsObject(RawInputHub._receiver)
			return
		try {
			Payload := RawInputHub._receiver.Read(LParam)
			if IsObject(Payload)
				RawInputHub.Deliver(Payload)
		} catch as Err {
			RawInputHub._ReportFailure(Err)
		}
	}

	; Hands one payload to the subscribers of its device's collection.
	; @param Payload {Object} {device, ptr, size, count}.
	static Deliver(Payload) {
		if !RawInputHub._usages.Has(Payload.device)
			RawInputHub._usages[Payload.device] := RawInputHub.UsageFn.Call(Payload.device)
		Named := RawInputHub._subscribers.Get(RawInputHub._usages[Payload.device], "")
		if !(Named is Map)
			return
		; A subscriber may end its own subscription from its callback.
		for , Subscriber in Named.Clone() {
			try Subscriber.input.Call(Payload)
			catch as Err
				RawInputHub._ReportFailure(Err)
		}
	}

	; WM_INPUT_DEVICE_CHANGE: a removed device is forgotten by everyone.
	static _OnChange(WParam, LParam, Msg, Hwnd) {
		global RAW_INPUT_GIDC_REMOVAL
		if (WParam = RAW_INPUT_GIDC_REMOVAL)
			RawInputHub.Removed(LParam)
	}

	; @param Handle {Integer} The removed device.
	static Removed(Handle) {
		if RawInputHub._usages.Has(Handle)
			RawInputHub._usages.Delete(Handle)
		for Usage, Named in RawInputHub._subscribers.Clone() {
			for , Subscriber in Named.Clone()
				Subscriber.removed.Call(Handle)
		}
	}

	; A failing report is logged once per message, not once per frame.
	static _ReportFailure(Err) {
		; Unset until the first one: a failure without a text is news too.
		static Last
		if IsSet(Last) && (Err.Message == Last)
			return
		Last := Err.Message
		LoggerError("RawInput", "A digitizer report was refused: {1}.", Err.Message)
	}
}
