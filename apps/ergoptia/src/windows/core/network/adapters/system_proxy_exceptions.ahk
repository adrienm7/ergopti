; core/network/adapters/system_proxy_exceptions.ahk

; ==============================================================================
; MODULE: Exceptions of the Windows Proxy
; DESCRIPTION:
; Reads the addresses Windows must reach without its proxy (Internet Options,
; « Exceptions »), for the requests of this process. The PowerShell workers read
; the same list (vendor/ergopti_network_routes.ps1), and both replay the shared
; cases of tests/corpus/network/system_proxy_exception_vectors.json.
;
; FEATURES & RATIONALE:
; 1. The user writes the list for every application, so it can hold anything. An
;    entry nothing can read is left out and counted: refusing it stopped every
;    request of the driver, over a list that says nothing of their addresses.
; 2. A port and a range are applied, although Windows documents no range: an
;    address the user excluded must not reach the proxy.
; 3. The text of an entry is never logged: it can name a private host.
; ==============================================================================

; How many exceptions the last warning said were left out: a list is read again for
; every request, and said once.
global _SYSTEM_PROXY_LEFT_OUT_SAID := 0

/**
 * Whether the list sends an address direct.
 * @param {String} Bypass - The exceptions, separated by « ; », a comma or a blank.
 * @param {String} Host - The host, an IPv6 address without its brackets.
 * @param {Integer} Port - The port; 0 when it is not known.
 * @returns {Boolean}
 */
SystemProxy_IsBypassed(Bypass, Host, Port := 0) {
	Host := StrLower(Host)
	Bypassed := false
	LeftOut := 0
	for Entry in StrSplit(Bypass, [";", " ", ","]) {
		Entry := StrLower(Trim(Entry))
		if Entry == ""
			continue
		Covers := _SystemProxy_ExceptionCovers(Entry, Host, Port)
		if Covers == ""
			LeftOut += 1
		else if Covers
			Bypassed := true
	}
	_SystemProxy_SayLeftOut(LeftOut)
	return Bypassed
}

; Says how many exceptions are left out, unless the same number was said last.
_SystemProxy_SayLeftOut(Count) {
	global _SYSTEM_PROXY_LEFT_OUT_SAID
	if Count == 0 || Count == _SYSTEM_PROXY_LEFT_OUT_SAID
		return
	_SYSTEM_PROXY_LEFT_OUT_SAID := Count
	LoggerWarn("HttpClient", "{1} exception(s) of the Windows proxy settings cannot be read and are left out; the others apply.", Count)
}

; Whether one lower-case exception covers an address; "" when it cannot be read. Its
; scheme is not looked at: an address excluded for one scheme is direct for both.
_SystemProxy_ExceptionCovers(Entry, Host, Port) {
	if Entry == "<local>"
		return !InStr(Host, ".")
	Entry := RegExReplace(Entry, "^[a-z]+://|/$") ; system-api: the list of Internet Options
	if InStr(Entry, "/")
		return _SystemProxy_RangeCovers(Entry, Host)
	if RegExMatch(Entry, "^([a-z0-9.*_-]+)(?::(\d{1,5}|\*))?$", &Named) ; system-api: the list of Internet Options
		Covers := RegExMatch(Host, "^" . StrReplace(StrReplace(Named[1], ".", "\."), "*", ".*") . "$") > 0 ; system-api: the list of Internet Options
	else if RegExMatch(Entry, "^\[([0-9a-f:]+)\](?::(\d{1,5}|\*))?$", &Named) || RegExMatch(Entry, "^([0-9a-f:]+)()$", &Named) { ; system-api: the list of Internet Options
		Address := _SystemProxy_Ipv6Key(Named[1])
		if Address == ""
			return ""
		Covers := Address == _SystemProxy_Ipv6Key(Host)
	} else
		return ""
	return Covers && (Named[2] == "" || Named[2] == "*" || Integer(Named[2]) == Port)
}

; Whether a range such as 10.0.0.0/8 or 2001:db8::/32 holds a host written as an
; address; "" when it is no range. A name is not looked up, so no range covers it.
_SystemProxy_RangeCovers(Range, Host) {
	if !RegExMatch(Range, "^([0-9a-f.:]+)/(\d{1,3})$", &Parts) ; system-api: the list of Internet Options
		return ""
	Bits := Integer(Parts[2])
	Base := _SystemProxy_Ipv4Number(Parts[1])
	if Base >= 0 {
		Address := _SystemProxy_Ipv4Number(Host)
		return Bits > 32 ? "" : Address >= 0 && (Address >> (32 - Bits)) == (Base >> (32 - Bits))
	}
	Base := _SystemProxy_Ipv6Key(Parts[1])
	if Base == "" || Bits > 128
		return ""
	Address := _SystemProxy_Ipv6Key(Host)
	return Address != "" && _SystemProxy_FirstBits(Address, Bits) == _SystemProxy_FirstBits(Base, Bits)
}

; The first bits of an IPv6 key, as text.
_SystemProxy_FirstBits(Key, Bits) {
	First := ""
	for Group in StrSplit(RTrim(Key, ":"), ":") {
		Kept := Min(16, Max(0, Bits - (A_Index - 1) * 16))
		First .= (Integer(Group) >> (16 - Kept)) . ":"
	}
	return First
}
