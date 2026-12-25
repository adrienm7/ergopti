; tests/unit/core/network/adapters/test_system_proxy_selection.ahk

; ==============================================================================
; MODULE: System Proxy Selection
; DESCRIPTION:
; Pins how one download picks its relay from the Windows settings: the endpoint
; forms, the per-scheme list, the bypass list, the loopback ranges of the shared
; policy and the answers of a native lookup. Every setting comes from the test, so
; no case reads this machine's configuration or reaches a host.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\fs\captured_log.ahk

_ProxSel_Config(Proxy := "", Bypass := "", PacUrl := "", AutoDetect := false) {
	return Map("auto_detect", AutoDetect, "pac_url", PacUrl, "proxy", Proxy, "bypass", Bypass)
}

; The type of what Fn throws over these arguments, or "" when it returns.
_ProxSel_Thrown(Fn, Args*) {
	try Fn.Call(Args*)
	catch as Err
		return Type(Err)
	return ""
}

; Keeps the selections this process already resolved.
_ProxSel_KeepCache(Body) {
	global _SYSTEM_PROXY_PAC_CACHE, _SYSTEM_PROXY_PAC_CONFIG, _SYSTEM_PROXY_PAC_PENDING
	Saved := [_SYSTEM_PROXY_PAC_CACHE, _SYSTEM_PROXY_PAC_CONFIG, _SYSTEM_PROXY_PAC_PENDING]
	try {
		_SYSTEM_PROXY_PAC_CACHE := Map(), _SYSTEM_PROXY_PAC_CONFIG := "", _SYSTEM_PROXY_PAC_PENDING := 0
		return Body.Call()
	} finally {
		_SYSTEM_PROXY_PAC_CACHE := Saved[1], _SYSTEM_PROXY_PAC_CONFIG := Saved[2]
		_SYSTEM_PROXY_PAC_PENDING := Saved[3]
	}
}





; ============================
; ============================
; ======= 1/ Endpoints =======
; ============================
; ============================

_ProxSel_ProxyUrls() {
	for Url in ["http://h", "https://h:1", "socks4://h:1080", "socks4a://h", "socks5://h", "socks5h://h",
			"HTTP://A.b-c_d:99999"]
		AssertTrue(SystemProxy_IsValidProxyUrl(Url), "accepted: " . Url)
	for Url in ["h:80", "ftp://h", "socks://h", "socks6://h", "http://", "http://h:", "http://h:123456",
			"http://h:8a", "http://h/", "http://u@h", "http://[::1]:80", " http://h", ""]
		AssertFalse(SystemProxy_IsValidProxyUrl(Url), "refused: <" . Url . ">")
	AssertFalse(SystemProxy_IsValidProxyUrl(80), "a number")
}
Test("proxy selection: the proxy URLs a request can carry", _ProxSel_ProxyUrls)

_ProxSel_UrlParts() {
	Parts := _SystemProxy_UrlParts("HTTPS://Host.Example:8443/Path?Q#F")
	AssertEqual("https", Parts["scheme"], "the scheme in lower case")
	AssertEqual("host.example", Parts["host"], "the host in lower case, without its port")
	AssertEqual("::ffff", _SystemProxy_UrlParts("http://[::FFFF]:80")["host"], "an IPv6 host without its brackets")
	for Url in ["http://h", "http://h?q", "http://h#f", "http://h/"]
		AssertEqual("h", _SystemProxy_UrlParts(Url)["host"], Url)
	for Url in ["ftp://h/", "h/", "http://", "http://h:80x/", "http://u@h/", "http://h_/", "", 5]
		AssertEqual("ValueError", _ProxSel_Thrown(_SystemProxy_UrlParts, Url), "refused: " . Url)
}
Test("proxy selection: the scheme and host of a destination", _ProxSel_UrlParts)

_ProxSel_Endpoints() {
	AssertEqual("http://h:80", _SystemProxy_NormalizeEndpoint("  h:80// ", "http"), "blanks and slashes go")
	AssertEqual("socks4a://h:80", _SystemProxy_NormalizeEndpoint("h:80", "socks4a"), "the default scheme is added")
	AssertEqual("https://h:80", _SystemProxy_NormalizeEndpoint("https://h:80/", "http"), "a given scheme stays")
	Answers := []
	Lines := CoreCapturedLog(() => Answers.Push(_SystemProxy_NormalizeEndpoint("ftp://secret", "http")))
	AssertEqual("", Answers[1], "an endpoint no request can use")
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [HttpClient]", "Ignoring a system proxy entry"), "is logged")
	AssertEqual(0, CoreCapturedLogCount(Lines, "secret"), "without its address")
	Lines := CoreCapturedLog(() => _SystemProxy_NormalizeEndpoint("h", "http"))
	AssertEqual(0, Lines.Length, "a usable endpoint is not")
}
Test("proxy selection: an endpoint gets the scheme WinINet leaves out", _ProxSel_Endpoints)

_ProxSel_Lists() {
	for Row in [["one:80", "http", "http://one:80"], ["one:80", "https", "http://one:80"],
			["one:80;two:81", "http", "http://one:80"], [" one:80 two:81 ", "https", "http://one:80"],
			["http=a:1;https=b:2", "http", "http://a:1"], ["http=a:1;https=b:2", "https", "http://b:2"],
			["HTTPS=b:2;gen:3", "https", "http://b:2"], ["HTTPS=b:2;gen:3", "http", "http://gen:3"],
			["socks=s:9", "http", "socks4a://s:9"], ["socks=s:9;gen:3", "http", "http://gen:3"],
			["Socks=s:9;http=a:1", "http", "http://a:1"], ["http=https://a:1", "http", "https://a:1"],
			["ftp=f:4", "http", ""], ["http=a:1", "https", ""], ["", "http", ""], [" `; ", "http", ""]]
		AssertEqual(Row[3], SystemProxy_ParseProxyList(Row[1], Row[2]), "<" . Row[1] . "> for " . Row[2])
}
Test("proxy selection: a list answers its scheme, then its general entry, then SOCKS", _ProxSel_Lists)

_ProxSel_AbsentScheme() {
	for Row in [["https=b:2", "http", true], ["http=a:1", "https", true], ["; http=a:65535 `;", "https", true],
			["http=a:1", "http", false], ["a:1", "http", false], ["https=b:2;a:1", "http", false],
			["https=b:2;https=c:3", "http", false], ["https=b:65536", "http", false], ["https=b:0", "http", false],
			["https=ftp://b", "http", false], ["socks=b:2", "http", false], ["https=b", "http", true],
			["", "http", false]]
		AssertEqual(Row[3], _SystemProxy_StaticSchemeAbsent(Row[1], Row[2]) ? true : false, "<" . Row[1] . "> for " . Row[2])
}
Test("proxy selection: only a valid list of the other scheme explains an absent one", _ProxSel_AbsentScheme)





; ==============================
; ==============================
; ======= 2/ Bypass list =======
; ==============================
; ==============================

_ProxSel_Bypass() {
	for Row in [["host.example", "HOST.example"], ["*.example", "a.example"], ["10.*", "10.0.0.1"], ["*", "any.host"],
			["<local>", "intranet"], ["<LOCAL>", "intranet"], ["other;host", "host"], ["other,host", "host"],
			["other host", "host"], ["https://host", "host"], ["<local>;a.b", "a.b"], [";;host", "host"]]
		AssertTrue(SystemProxy_IsBypassed(Row[1], Row[2]), Row[1] . " covers " . Row[2])
	for Row in [["", "host"], ["host.example", "a.host.example"], ["host.example", "host.example.org"],
			["a.b", "axb"], ["*.example", "example"], ["<local>", "a.b"], ["a+b", "aab"], ["(host)", "host"],
			["h[ost]", "ho"], [";", "host"]]
		AssertFalse(SystemProxy_IsBypassed(Row[1], Row[2]), Row[1] . " leaves " . Row[2])
}
Test("proxy selection: the bypass list matches whole hosts, wildcards and local names", _ProxSel_Bypass)

_ProxSel_NativeBypass() {
	for Bypass in ["", "<local>", "*.example;10.0.0.*", "HTTP://a_b-c", "https://h,h2 h3"]
		AssertTrue(_SystemProxy_NativeBypassIsUsable(Bypass), "usable: " . Bypass)
	for Bypass in ["<-loopback>", "ftp://h", "h:80", "h;[::1]", "h/24"]
		AssertFalse(_SystemProxy_NativeBypassIsUsable(Bypass), "not usable: " . Bypass)
}
Test("proxy selection: a native bypass with another meaning is refused", _ProxSel_NativeBypass)





; ===================================
; ===================================
; ======= 3/ Static selection =======
; ===================================
; ===================================

_ProxSel_Static() {
	Chosen := SystemProxy_SelectStatic(_ProxSel_Config("p:80", "skip.example"), "http://go.example/")
	AssertEqual("http://p:80", Chosen["proxy"], "the setting's proxy")
	AssertFalse(Chosen["pac"], "no script")
	AssertEqual("", SystemProxy_SelectStatic(_ProxSel_Config("p:80", "skip.example"), "http://skip.example/")["proxy"],
		"a bypassed host connects directly")
	AssertEqual("", SystemProxy_SelectStatic(_ProxSel_Config(), "http://go.example/")["proxy"], "no proxy at all")
	AssertTrue(SystemProxy_SelectStatic(_ProxSel_Config("", "", "http://pac.invalid/p"), "http://h/")["pac"], "a script")
	Detecting := _ProxSel_Config("", "", "", true)
	AssertFalse(SystemProxy_SelectStatic(Detecting, "http://h/")["pac"], "detection is not asked for")
	AssertTrue(SystemProxy_SelectStatic(Detecting, "http://h/", true)["pac"], "detection is asked for")
	AssertFalse(SystemProxy_SelectStatic(_ProxSel_Config(), "http://h/", true)["pac"], "asked for, but off in the settings")
}
Test("proxy selection: one destination over the static settings", _ProxSel_Static)

_ProxSel_StaticRefusals() {
	Broken := _ProxSel_Config("ftp://p")
	AssertEqual("", SystemProxy_SelectStatic(Broken, "http://h/")["proxy"], "an unusable proxy connects directly")
	AssertEqual("ValueError", _ProxSel_Thrown(() => SystemProxy_SelectStatic(Broken, "http://h/", true)),
		"but a strict selection refuses it")
	AssertEqual("", SystemProxy_SelectStatic(_ProxSel_Config("https=p:80"), "http://h/", true)["proxy"],
		"a scheme the list leaves out is direct")
	AssertEqual("ValueError", _ProxSel_Thrown(() => SystemProxy_SelectStatic(_ProxSel_Config(), "file:///c", false)),
		"a destination without a host")
}
Test("proxy selection: a strict selection refuses a proxy it cannot use", _ProxSel_StaticRefusals)

_ProxSel_CacheIdentity() {
	global _SYSTEM_PROXY_PAC_CACHE
	First := _SystemProxy_RefreshCache(_ProxSel_Config("p", "b", "u", false))
	_SYSTEM_PROXY_PAC_CACHE["http://h/"] := "http://p"
	AssertEqual(First, _SystemProxy_RefreshCache(_ProxSel_Config("p", "b", "u", false)), "the same settings")
	AssertEqual(1, _SYSTEM_PROXY_PAC_CACHE.Count, "keep what they resolved")
	for Changed in [_ProxSel_Config("p2", "b", "u", false), _ProxSel_Config("p2", "b2", "u", false),
			_ProxSel_Config("p2", "b2", "u2", false), _ProxSel_Config("p2", "b2", "u2", true)] {
		_SYSTEM_PROXY_PAC_CACHE["http://h/"] := "http://p"
		AssertTrue(_SystemProxy_RefreshCache(Changed) !== First, "another identity, change " . A_Index)
		AssertEqual(0, _SYSTEM_PROXY_PAC_CACHE.Count, "forgets what was resolved, change " . A_Index)
	}
}
Test("proxy selection: any change of the settings forgets the resolved answers",
	() => _ProxSel_KeepCache(_ProxSel_CacheIdentity))

_ProxSel_ThrowingReader(*) {
	throw Error("registry closed")
}

_ProxSel_UnreadableSettings() {
	Answers := []
	Lines := CoreCapturedLog(() => Answers.Push(_SystemProxy_Config(_ProxSel_ThrowingReader)))
	AssertEqual(4, Answers[1].Count)
	AssertFalse(Answers[1]["auto_detect"], "unreadable settings detect nothing")
	for Name in ["pac_url", "proxy", "bypass"]
		AssertEqual("", Answers[1][Name], "and name no " . Name)
	AssertEqual(1, CoreCapturedLogCount(Lines, "[WARNING] [HttpClient]", "registry closed"), "the reason is logged")
	Strict := ""
	Lines := CoreCapturedLog(() => Strict := _ProxSel_Thrown(() => _SystemProxy_Config(_ProxSel_ThrowingReader, true)))
	AssertEqual("Error", Strict, "a strict reader hears the refusal")
	AssertEqual(0, Lines.Length, "which is then its own to log")
	Given := _ProxSel_Config("p")
	AssertTrue(_SystemProxy_Config(() => Given) == Given, "readable settings are used as they are")
}
Test("proxy selection: unreadable settings connect directly, or refuse a strict caller", _ProxSel_UnreadableSettings)

_ProxSel_SystemSettings() {
	Settings := SystemProxy_ReadIEConfig()
	AssertEqual(4, Settings.Count, "four settings")
	AssertTrue(Settings["auto_detect"] is Integer && (Settings["auto_detect"] == 0 || Settings["auto_detect"] == 1),
		"detection is a Boolean")
	for Name in ["pac_url", "proxy", "bypass"]
		AssertTrue(Settings[Name] is String, Name . " is a text")
}
Test("proxy selection: the Windows settings read as four typed values", _ProxSel_SystemSettings)





; ==================================
; ==================================
; ======= 4/ One best answer =======
; ==================================
; ==================================

_ProxSel_NoSpawn(*) {
	throw Error("nothing may start")
}

_ProxSel_ForUrl() {
	global _SYSTEM_PROXY_PAC_CACHE
	Settings := _ProxSel_Config("p:80", "", "")
	for Url in ["ftp://h/", "file:///c", "", 5]
		AssertEqual("", SystemProxy_ForUrl(Url, _ProxSel_ThrowingReader), "no system proxy for: " . Url)
	AssertEqual("http://p:80", SystemProxy_ForUrl("http://h/", () => Settings, _ProxSel_NoSpawn), "the static proxy")
	AssertEqual("http://p:80", SystemProxy_ForUrl("HTTPS://h/", () => Settings, _ProxSel_NoSpawn), "in any case")
	Settings["pac_url"] := "http://pac.invalid/p"
	_SystemProxy_RefreshCache(Settings)
	_SYSTEM_PROXY_PAC_CACHE["http://h/a"] := "http://script:81"
	AssertEqual("http://script:81", SystemProxy_ForUrl("http://h/a", () => Settings, _ProxSel_NoSpawn),
		"an answer of the script wins")
	_SYSTEM_PROXY_PAC_CACHE["http://h/a"] := ""
	AssertEqual("", SystemProxy_ForUrl("http://h/a", () => Settings, _ProxSel_NoSpawn), "a direct answer too")
}
Test("proxy selection: the best answer known now", () => _ProxSel_KeepCache(_ProxSel_ForUrl))





; ===========================
; ===========================
; ======= 5/ Loopback =======
; ===========================
; ===========================

_ProxSel_Ipv4() {
	AssertEqual(2130706433, _SystemProxy_Ipv4Number("127.0.0.1"))
	AssertEqual(16909060, _SystemProxy_Ipv4Number("1.2.3.4"), "the first part weighs most")
	AssertEqual(4294967295, _SystemProxy_Ipv4Number("255.255.255.255"), "the last address")
	AssertEqual(0, _SystemProxy_Ipv4Number("0.0.0.0"), "the first address")
	for Text in ["256.0.0.0", "0.0.0.256", "1.2.3", "1.2.3.4.5", "01.2.3.4", "1.2.3.1000", "1.2.3.", "a.2.3.4", "", "-1.2.3.4"]
		AssertEqual(-1, _SystemProxy_Ipv4Number(Text), "no address: " . Text)
}
Test("loopback policy: dotted decimal addresses", _ProxSel_Ipv4)

_ProxSel_Ipv6() {
	Loopback := _SystemProxy_Ipv6Key("::1")
	AssertTrue(Loopback != "", "an address")
	for Text in ["0:0:0:0:0:0:0:1", "0::1", "0000:0::0001", "::0:1", "0:0:0:0:0:0::1"]
		AssertEqual(Loopback, _SystemProxy_Ipv6Key(Text), "another spelling: " . Text)
	AssertEqual(_SystemProxy_Ipv6Key("2001:db8:0:0:0:0:0:ab"), _SystemProxy_Ipv6Key("2001:DB8::AB"), "in any case")
	AssertEqual(_SystemProxy_Ipv6Key("1:0:0:0:0:0:0:0"), _SystemProxy_Ipv6Key("1::"), "zeroes at the end")
	AssertEqual(_SystemProxy_Ipv6Key("0:0:0:0:0:0:0:0"), _SystemProxy_Ipv6Key("::"), "zeroes only")
	for Text in ["::2", "1::", "1::1", "::1:1", "::", "::10"]
		AssertTrue(_SystemProxy_Ipv6Key(Text) != Loopback && _SystemProxy_Ipv6Key(Text) != "", "another address: " . Text)
	for Text in ["", ":", "1", "1:2:3:4:5:6:7", "1:2:3:4:5:6:7:8:9", ":::", "1::2::3", "1:2:3:4:5:6:7::8", "12345::",
			"g::1", "1:2:3:4:5:6:7:", "::1%1", "127.0.0.1"]
		AssertEqual("", _SystemProxy_Ipv6Key(Text), "no address: " . Text)
}
Test("loopback policy: one IPv6 address has one key", _ProxSel_Ipv6)

; Runs Body over another shared policy, read afresh, and puts everything back.
_ProxSel_WithPolicy(Text, Body) {
	global _SharedDir, _SYSTEM_PROXY_LOOPBACK, _SYSTEM_PROXY_ENV_PRECEDENCE
	Saved := [_SharedDir, _SYSTEM_PROXY_LOOPBACK, _SYSTEM_PROXY_ENV_PRECEDENCE]
	Root := A_Temp . "\ergopti_proxsel_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	try {
		DirCreate(Root . "\core\network\data")
		FileAppend(Text, Root . "\core\network\data\proxy_policy.json", "UTF-8-RAW")
		_SharedDir := Root, _SYSTEM_PROXY_LOOPBACK := 0, _SYSTEM_PROXY_ENV_PRECEDENCE := 0
		return Body.Call()
	} finally {
		_SharedDir := Saved[1], _SYSTEM_PROXY_LOOPBACK := Saved[2], _SYSTEM_PROXY_ENV_PRECEDENCE := Saved[3]
		DirDelete(Root, true)
	}
}

_ProxSel_LoopbackJson(Cidrs, Addresses) {
	return '{"loopback":{"dns_hosts":["me"],"dns_suffixes":[".here"],"ipv4_cidrs":[' . Cidrs
		. '],"ipv6_addresses":[' . Addresses . ']}}'
}

_ProxSel_PolicyRows() {
	Body() {
		for Host in ["me", "a.here", "10.0.0.0", "10.0.0.15", "192.168.7.9", "fe::1", "fe:0::1"]
			AssertTrue(_SystemProxy_IsLoopbackHost(Host), "a row names: " . Host)
		for Host in ["you", ".here", "here", "9.255.255.255", "10.0.0.16", "192.168.7.8", "192.168.7.10", "127.0.0.1",
				"localhost", "::1", "fe::2"]
			AssertFalse(_SystemProxy_IsLoopbackHost(Host), "no row names: " . Host)
		return _SystemProxy_LoopbackPolicy() == _SystemProxy_LoopbackPolicy()
	}
	AssertTrue(_ProxSel_WithPolicy(_ProxSel_LoopbackJson('"10.0.0.0/28","192.168.7.9/32"', '"fe::1"'), Body),
		"the policy is read once")
	Every := () => _SystemProxy_IsLoopbackHost("8.8.8.8")
	AssertTrue(_ProxSel_WithPolicy(_ProxSel_LoopbackJson('"0.0.0.0/0"', ''), Every), "a range of every address")
}
Test("loopback policy: the hosts, suffixes and ranges come from the shared rows", _ProxSel_PolicyRows)

_ProxSel_PolicyRefusals() {
	for Text in ["{}", '{"loopback":[]}']
		AssertEqual("ValueError", _ProxSel_Thrown(_ProxSel_WithPolicy, Text, _SystemProxy_LoopbackPolicy),
			"a policy without rows: " . Text)
	for Cidr in ['"10.0.0.0"', '"10.0.0.0/33"', '"10.0.0/8"', '"10.0.0.0/x"', '"10.0.0.0/8/8"']
		AssertEqual("ValueError", _ProxSel_Thrown(_ProxSel_WithPolicy, _ProxSel_LoopbackJson(Cidr, ""),
			_SystemProxy_LoopbackPolicy), "a damaged range: " . Cidr)
	AssertEqual("ValueError", _ProxSel_Thrown(_ProxSel_WithPolicy, _ProxSel_LoopbackJson("", '"1:2"'),
		_SystemProxy_LoopbackPolicy), "a damaged address")
}
Test("loopback policy: a damaged row is refused", _ProxSel_PolicyRefusals)

_ProxSel_EnvironmentOrder() {
	Body() {
		Http := _SystemProxy_EnvironmentPrecedence("http"), Https := _SystemProxy_EnvironmentPrecedence("https")
		AssertEqual(1, Http.Length)
		AssertEqual("only_http", Http[1])
		AssertEqual(2, Https.Length)
		AssertEqual("B", Https[1])
		AssertEqual("a_c", Https[2])
		return _SystemProxy_EnvironmentPrecedence("http") == Http
	}
	AssertTrue(_ProxSel_WithPolicy('{"environment_precedence":{"http":["only_http"],"https":["B","a_c"]}}', Body),
		"the policy is read once")
	for Text in ["{}", '{"environment_precedence":[]}', '{"environment_precedence":{"http":["a"]}}',
			'{"environment_precedence":{"http":[],"https":["a"]}}', '{"environment_precedence":{"http":["a"],"https":"a"}}',
			'{"environment_precedence":{"http":["a b"],"https":["a"]}}', '{"environment_precedence":{"http":["a"],"https":[1]}}']
		AssertEqual("ValueError", _ProxSel_Thrown(_ProxSel_WithPolicy, Text,
			_SystemProxy_EnvironmentPrecedence.Bind("http")), "a damaged policy: " . Text)
}
Test("proxy selection: the environment variables come from the shared policy in order", _ProxSel_EnvironmentOrder)





; =====================================
; =====================================
; ======= 6/ Native named proxy =======
; =====================================
; =====================================

_ProxSel_NativeProxy() {
	for Row in [["p:80", "http", "http://p:80"], ["http=a:1;https=b:2", "https", "http://b:2"],
			["HTTP=a:65535", "http", "http://a:65535"], [" `; p `; ", "http", "http://p"], ["https=b:2 a:1", "http", "http://a:1"]]
		AssertEqual(Row[3], _SystemProxy_UsableNativeProxy(Row[1], Row[2]), "<" . Row[1] . "> for " . Row[2])
	for Row in [["a:1;b:2", "http"], ["a:1;http=b:2", "http"], ["https=b:2", "http"], ["ftp=f:1;a:1", "http"], ["", "http"],
			["a:0", "http"], ["a:65536", "http"], ["ftp://a:1", "http"], ["socks=s:1", "http"]]
		AssertEqual("ValueError", _ProxSel_Thrown(_SystemProxy_UsableNativeProxy, Row[1], Row[2]),
			"not one relay: <" . Row[1] . "> for " . Row[2])
}
Test("proxy selection: a native answer must name exactly one relay", _ProxSel_NativeProxy)
