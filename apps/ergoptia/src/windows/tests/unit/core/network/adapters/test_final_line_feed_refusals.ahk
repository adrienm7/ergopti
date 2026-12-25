; tests/unit/core/network/adapters/test_final_line_feed_refusals.ahk

; ==============================================================================
; MODULE: Final Line Feed Refusals
; DESCRIPTION:
; A value with a line feed at its end is not the value without it. The pattern
; anchor $ also matches before a final line feed, so a proxy address, an IP
; address, a web address and an integer were accepted with one, while the Lua and
; JavaScript twins refuse them; the integer then failed to convert and threw.
; ==============================================================================

#Requires AutoHotkey v2.0

_TFLF_Proxies() {
	for Url in ["http://proxy.invalid:3128", "socks5://proxy.invalid"] {
		AssertTrue(SystemProxy_IsValidProxyUrl(Url), Url)
		AssertFalse(SystemProxy_IsValidProxyUrl(Url . "`n"), Url . " with a line feed")
	}
	for Relay in ["http://proxy.invalid:3128", "http://user:pw@proxy.invalid:3128", "http://[::1]:3128"] {
		AssertTrue(ProxyOverride_IsValidRelay(Relay), Relay)
		AssertFalse(ProxyOverride_IsValidRelay(Relay . "`n"), Relay . " with a line feed")
	}
	; A typed or stored value is trimmed first, so its own final line feed is harmless.
	AssertEqual("http://proxy.invalid:3128", ProxyOverride_Parse("http://proxy.invalid:3128`n")["relay"])
}
Test("network values: a proxy address with a final line feed is refused (final-line-feed)", _TFLF_Proxies)

_TFLF_Addresses() {
	AssertEqual(2130706433, _SystemProxy_Ipv4Number("127.0.0.1"))
	AssertEqual(-1, _SystemProxy_Ipv4Number("127.0.0.1`n"))
	AssertEqual("0:0:0:0:0:0:0:1:", _SystemProxy_Ipv6Key("::1"))
	AssertEqual("", _SystemProxy_Ipv6Key("::1`n"))
	AssertTrue(_SystemProxy_NativeBypassIsUsable("*.corp.invalid"))
	AssertFalse(_SystemProxy_NativeBypassIsUsable("*.corp.invalid`n"))
}
Test("network values: an IP address or a bypass name with a final line feed is refused (final-line-feed)", _TFLF_Addresses)

_TFLF_Integers() {
	AssertTrue(NumberTryParseSignedInteger("-12", &Value))
	AssertEqual(-12, Value)
	for Raw in ["1`n", "-12`n", "`n"] {
		AssertFalse(NumberTryParseSignedInteger(Raw, &Value), "an integer with a line feed")
		AssertEqual("", Value)
	}
}
Test("network values: an integer with a final line feed is refused, not thrown at (final-line-feed)", _TFLF_Integers)

_TFLF_WebAddress() {
	Entry := Map("type", "url")
	AssertTrue(ValueCheckValue(Entry, "https://example.invalid/a")["ok"])
	Refused := ValueCheckValue(Entry, "https://example.invalid/a`n")
	AssertFalse(Refused["ok"])
	AssertEqual("not_url", Refused["reason"])
}
Test("network values: a web address with a final line feed is refused (final-line-feed)", _TFLF_WebAddress)
