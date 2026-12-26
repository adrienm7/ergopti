; tests/unit/ai/servers/test_local_server_ports_ipv6.ahk

; ==============================================================================
; MODULE: Local Server Ports of IPv6 Addresses Tests
; DESCRIPTION:
; A bracketed IPv6 literal holds colons of its own: the port of a base URL is
; read and replaced after the closing bracket, never inside the address.
;
; ROOT CAUSE ENCODED:
; The default-port pattern took the first colon followed by a digit as the port
; separator, so "[::1]:8000" had port 1.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Reading ==================
; =====================================
; =====================================

_LSPV6_DefaultPort() {
	for Url, Port in Map(
		"http://[::1]:8000/v1", 8000,
		"https://[2001:db8::7]:65535", 65535,
		"http://[::ffff:127.0.0.1]:1/v1", 1,
		"http://127.0.0.1:1234/v1", 1234,
		"http://localhost:8080", 8080)
		AssertEqual(Port, LocalServerPortsDefaultPort(Url), Url)
}
Test("local server ports: the port of an IPv6 address follows its bracket (ipv6-default-port)", _LSPV6_DefaultPort)

_LSPV6_NoPort() {
	for Url in ["http://[::1]/v1", "http://[::1]", "http://[::1]/v1:80", "http://localhost/v1:80",
		"http://[::1]:0/v1", "http://[::1:8000/v1"] {
		Message := ""
		try LocalServerPortsDefaultPort(Url)
		catch ValueError as Err
			Message := Err.Message
		AssertEqual("Catalogue base_url names no port.", Message, Url)
	}
}
Test("local server ports: no digit of an address or path is a port (ipv6-default-port)", _LSPV6_NoPort)





; =====================================
; =====================================
; ======= 2/ Replacing ================
; =====================================
; =====================================

_LSPV6_WithPort() {
	for Row in [
		["http://[::1]/v1", "", "http://[::1]:9/v1"],
		["http://[::1]", "", "http://[::1]:9"],
		["http://[::1]:8000/v1", "", "http://[::1]:9/v1"],
		["https://[2001:db8::7]/v1", "", "https://[2001:db8::7]:9/v1"],
		["http://[::1]/v1", "127.0.0.1", "http://127.0.0.1:9/v1"],
		["http://127.0.0.1/v1", "[::1]", "http://[::1]:9/v1"],
		["http://localhost:8080/v1:80", "", "http://localhost:9/v1:80"]]
		AssertEqual(Row[3], LocalServerPortsWithPort(Row[1], 9, Row[2]), Row[1])
}
Test("local server ports: a new port follows the bracket of an IPv6 address (ipv6-with-port)", _LSPV6_WithPort)

_LSPV6_UnclosedBracket() {
	Message := ""
	try LocalServerPortsWithPort("http://[::1/v1", 9)
	catch ValueError as Err
		Message := Err.Message
	AssertEqual("Catalogue base_url has no host.", Message)
}
Test("local server ports: an address whose bracket never closes is refused (ipv6-with-port)", _LSPV6_UnclosedBracket)
