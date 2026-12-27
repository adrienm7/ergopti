; shortcuts/engine/capsword_touch.ahk

; ==============================================================================
; MODULE: Shortcuts — CapsWord Touch
; DESCRIPTION:
; Tells CapsWord that a finger or a pen landed on a touchpad or a touch screen:
; a light touch, a finger at rest, a swipe of three fingers the system keeps to
; itself, none of which moves the cursor or clicks. The contacts come from the
; Raw Input hub, whether or not the gestures feature reads them too.
;
; FEATURES & RATIONALE:
; 1. Only While CapsWord Is On: Listen and Release follow one activation.
; 2. A New Contact: a device repeats its report while a finger rests, so the
;    shared CapsWordContactWatch tells a landing from a finger already there.
; 3. Palms: a Precision Touchpad must report each contact's confidence, and a
;    contact without it is a palm. A touch screen may leave the bit out: it counts
;    there only once the screen has used it.
; ==============================================================================

#Requires AutoHotkey v2.0

class CapsWordTouch {
	; The digitizer collections read: touchpad, touch screen, pen.
	static TOUCH_PAD := 0x05
	static TOUCH_SCREEN := 0x04
	static PEN := 0x02
	; The contacts of the running activation, "" while CapsWord is off.
	static _watch := ""
	static _on_land := ""
	; Device handle -> what its reports need, kept for the driver's life.
	static _devices := Map()
	; Reads a device's descriptor into a device record; replaced by the tests.
	static LearnFn := _CapsWordTouchLearn
	static NowFn := () => A_TickCount

	; Reads the contacts of one CapsWord.
	; @param OnLand {Func} Called when a finger or a pen lands.
	static Listen(OnLand) {
		CapsWordTouch.Release()
		CapsWordTouch._watch := CapsWordContactWatch(CapsWordTouch.NowFn.Call(),
			TimingsGet("ui", "capsword_resting_contact_ms"))
		CapsWordTouch._on_land := OnLand
		for Usage in [CapsWordTouch.TOUCH_PAD, CapsWordTouch.TOUCH_SCREEN, CapsWordTouch.PEN] {
			try RawInputHub.Subscribe(Usage, CapsWordTouch,
				ObjBindMethod(CapsWordTouch, "Feed", Usage), ObjBindMethod(CapsWordTouch, "Forget"))
			catch as Err
				LoggerWarn("CapsWord", "The digitizer collection {1} cannot be read: {2}. A light touch there will not end CapsWord.",
					Usage, Err.Message)
		}
	}

	static Release() {
		if !IsObject(CapsWordTouch._watch)
			return
		CapsWordTouch._watch := "", CapsWordTouch._on_land := ""
		for Usage in [CapsWordTouch.TOUCH_PAD, CapsWordTouch.TOUCH_SCREEN, CapsWordTouch.PEN]
			RawInputHub.Unsubscribe(Usage, CapsWordTouch)
	}

	static Forget(Handle) {
		if CapsWordTouch._devices.Has(Handle)
			CapsWordTouch._devices.Delete(Handle)
	}

	; Reads every report of one payload.
	; @param Usage {Integer} The device's collection.
	; @param Payload {Object} {device, ptr, size, count}.
	static Feed(Usage, Payload) {
		if !CapsWordTouch._devices.Has(Payload.device) {
			CapsWordTouch._devices[Payload.device] := ""
			CapsWordTouch._devices[Payload.device] := CapsWordTouch.LearnFn.Call(Payload.device, Usage)
		}
		Device := CapsWordTouch._devices[Payload.device]
		loop Payload.count {
			; A key may end CapsWord while a report is read: go on with this watch,
			; and tell its listener only while it is still the one that listens.
			Watch := CapsWordTouch._watch, OnLand := CapsWordTouch._on_land
			if !IsObject(Device) || !IsObject(Watch)
				return
			Device.reader.Point(Payload.ptr + (A_Index - 1) * Payload.size, Payload.size)
			Contacts := _CapsWordTouchContacts(Device)
			if (Contacts is Array) && Watch.Observe(Payload.device, Contacts, CapsWordTouch.NowFn.Call())
					&& Watch == CapsWordTouch._watch
				OnLand.Call()
		}
	}
}

; What a device's reports need: its reader, its finger collections and, for a
; device that splits a frame over several reports, the frame in progress.
; @throws {Error} For a descriptor without contacts; the hub logs it once and the
;   device stays unread.
_CapsWordTouchLearn(Handle, Usage) {
	Preparsed := RawInput_PreparsedData(Handle)
	Caps := RawInput_HidCaps(Preparsed)
	Raw := RawInput_HidValueCaps(Preparsed, Caps["input_value_caps"], &Got)
	return CapsWordTouchDevice(Usage, TouchpadHidDecodeValueCaps(Raw, Got), RawInputHidReader(Preparsed))
}

; @param Usage {Integer} The device's collection.
; @param ValueCaps {Array} TouchpadHidDecodeValueCaps output.
; @param Reader {Object} Its report reader (Point, Value, Tip, Confident).
; @returns {Object} The device record.
CapsWordTouchDevice(Usage, ValueCaps, Reader) {
	global TOUCHPAD_HID
	Device := {reader: Reader, layout: "", pens: [], assembler: "", names_palms: Usage == CapsWordTouch.TOUCH_PAD}
	if (Usage == CapsWordTouch.PEN) {
		; A pen is one contact with no count: every collection that has a position.
		for Cap in ValueCaps {
			if _TouchpadHidCapHas(Cap, TOUCHPAD_HID.page_desktop, TOUCHPAD_HID.x)
				Device.pens.Push(Cap["link_collection"])
		}
		if !Device.pens.Length
			throw ValueError("The pen descriptor reports no position.")
		return Device
	}
	Device.layout := TouchpadHidBuildLayout(ValueCaps)
	Device.assembler := TouchpadHidFrameAssembler()
	return Device
}

; The contacts down in the report under the reader.
; @returns {Array|String} Maps with "id" and "palm", "" until the frame is complete.
_CapsWordTouchContacts(Device) {
	Contacts := []
	if !IsObject(Device.layout) {
		for Link in Device.pens {
			if Device.reader.Tip(Link)
				Contacts.Push(Map("id", Link, "palm", false))
		}
		return Contacts
	}
	Report := TouchpadHidReadReport(Device.layout, Device.reader, Device.assembler.Wanted())
	for Contact in Report.contacts {
		Contact.confident := Contact.tip ? Device.reader.Confident(Contact.link) : false
		if Contact.confident
			Device.names_palms := true
	}
	Frame := Device.assembler.Feed(Report)
	if !(Frame is Array)
		return ""
	for Contact in Frame {
		if Contact.tip
			Contacts.Push(Map("id", Contact.id, "palm", Device.names_palms && !Contact.confident))
	}
	return Contacts
}
