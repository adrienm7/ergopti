; core/ui/adapters/terminal_output_sendinput.ahk

; ==============================================================================
; MODULE: Explicit Terminal SendInput Primitive
; DESCRIPTION:
; Receives only an authenticated INPUT40 attempt and reports one exact inserted
; prefix to the existing packet consumer. There is no default backend, native
; cohort activation, automatic sender, independent ACK or retirement policy.
; Native receiving and backend selection remain Windows qualification work.
; ==============================================================================

#Requires AutoHotkey v2.0

/** Creates an explicit callback retaining the original holder and chosen sender. */
LLM_NavEventOwner_TerminalOutputPacketEmitter(Handle, EmitFn) {
	if !HasMethod(EmitFn, "Call")
		throw ValueError("The terminal key packets requires an explicitly selected sender callback.")
	Record := _LLM_TerminalOutputRecord(Handle)
	if !IsObject(Record) || Record["unknown"]
		throw ValueError("The terminal key packets requires an existing original custody record.")
	Authority := _LLM_TerminalOutputCaptureAuthority(Handle, Record)
	return _LLM_TerminalOutputPacketOwned.Bind(Handle, Record, EmitFn, Authority)
}

/** Uses detached bytes without granting the sender access to its private witness. */
_LLM_TerminalOutputPacketOwned(Handle, Record, EmitFn, Authority, Receipt) {
	try {
		_LLM_TerminalOutputRequireRecord(Handle, Record, Authority)
		LLM_NavEventOwner_ValidateTerminalOutputPackets(Handle, Receipt, Authority)
		Attempt := Record["owned_attempt"]
		Count := Record["attempt_count"]
		if !(Count is Integer) || Count < 1 || Count > 2048
			throw ValueError("The terminal key packets requires a bounded nonempty owned suffix.")
		ByteCount := Count * 40
		Key := _LLM_TerminalOutputKey(Record)
		Witness := Buffer(ByteCount, 0)
		_LLM_TerminalOutputPacketIdentity(Handle, Record, Attempt, Receipt, Key, Count, ByteCount, Authority)
		; No callback observes the copy boundary or private witness. Still validate
		; the detached canonical bytes after the first copy, before publication.
		DllCall("RtlMoveMemory", "Ptr", Witness.Ptr, "Ptr", Record["packet_private"].Ptr, "UPtr", ByteCount)
		_LLM_TerminalOutputPacketIdentity(Handle, Record, Attempt, Receipt, Key, Count, ByteCount, Authority)
		_LLM_TerminalOutputValidateNativePackets(Witness, Record)
		EmittedBytes := Buffer(ByteCount, 0)
		DllCall("RtlMoveMemory", "Ptr", EmittedBytes.Ptr, "Ptr", Witness.Ptr, "UPtr", ByteCount)
		_LLM_TerminalOutputPacketBytes(Handle, Record, Attempt, Receipt, Key, Count, ByteCount, Witness, EmittedBytes, Authority)
		Accepted := EmitFn.Call(Count, EmittedBytes, 40)
		_LLM_TerminalOutputPacketBytes(Handle, Record, Attempt, Receipt, Key, Count, ByteCount, Witness, EmittedBytes, Authority)
		if !(Accepted is Integer) || Accepted < 0 || Accepted > Count
			throw ValueError("The terminal key packets did not return an exact inserted prefix.")
		return Accepted
	} catch Any as Err {
		; The original packet consumer owns uncertain output and cancellation.
		; Preserve its original holder even if the callback removed the registry.
		_LLM_TerminalOutputMarkUnknown(Record, Authority)
		throw Err
	}
}

/** Pins custody and copy bounds before every use of retained packet memory. */
_LLM_TerminalOutputPacketIdentity(Handle, Record, Attempt, Receipt, Key, Count, ByteCount, Authority) {
	if Record.Get("handle", 0) != Handle
		throw ValueError("The terminal key packets changed its retained original handle.")
	_LLM_TerminalOutputRequireRecord(Handle, Record, Authority)
	_LLM_TerminalOutputValidateCopyIdentity(Handle, Record, Attempt, Key, ByteCount, Authority)
	LLM_NavEventOwner_ValidateTerminalOutputPackets(Handle, Receipt, Authority)
	if !(Record["attempt_count"] is Integer) || Record["attempt_count"] != Count
			|| Record["packet_private"].Size != ByteCount || Record["packet_public"].Size != ByteCount
		throw ValueError("The terminal key packets changed the original attempt bounds.")
}

/** The sender cannot change any byte, identity or bound and still authorize ACK. */
_LLM_TerminalOutputPacketBytes(Handle, Record, Attempt, Receipt, Key, Count, ByteCount, Witness, EmittedBytes, Authority) {
	_LLM_TerminalOutputPacketIdentity(Handle, Record, Attempt, Receipt, Key, Count, ByteCount, Authority)
	if Witness.Size != ByteCount || EmittedBytes.Size != ByteCount
		throw ValueError("The terminal key packets changed detached buffer bounds.")
	_LLM_TerminalOutputValidateNativePackets(Witness, Record)
	_LLM_TerminalOutputValidateNativePackets(EmittedBytes, Record)
	Loop ByteCount {
		Byte := NumGet(Witness, A_Index - 1, "UChar")
		if NumGet(EmittedBytes, A_Index - 1, "UChar") != Byte
				|| NumGet(Record["packet_private"], A_Index - 1, "UChar") != Byte
			throw ValueError("The terminal key packets changed an immutable detached packet byte.")
	}
}

/**
 * A caller must explicitly select this native primitive after target admission.
 * The one direct Win32 SendInput call of the driver: the terminal emitter needs
 * the exact count of packets the system inserted, which Send does not return.
 */
_LLM_TerminalOutputPacketNative(Count, Packets, PacketSize) {
	if A_PtrSize != 8 || !(Count is Integer) || Count < 0 || Count > 2048
			|| !(PacketSize is Integer) || PacketSize != 40
			|| !(Packets is Buffer) || Packets.Size != Count * PacketSize
		throw ValueError("The native key packet call requires exact bounded 64-bit INPUT40 arguments.")
	if Count == 0
		return 0
	return DllCall("User32\SendInput", "UInt", Count, "Ptr", Packets.Ptr, "Int", PacketSize, "UInt")
}
