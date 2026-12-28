; tests/fixtures/core/network/network_info_fake_windows_body.ahk

; ==============================================================================
; MODULE: Network Information Over A Fake Windows
; DESCRIPTION:
; The Wi-Fi, internet and VPN readings and the Wi-Fi probe over a stand-in of the
; Windows calls they make. Each call is checked against its documented types and
; reserved values, each can be refused, and what Windows allocates is counted until
; it is given back. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Include ..\stand_ins\references.ahk

class NetOs {
	static Trace := "", Faults := "", Refused := Map(), Counts := Map(), Held := Map(), Kept := []
	static Interfaces := [], Adapters := [], Online := 1, Sample := [], Size := 0
	; The types of each call, its result last.
	static Types := Map("WlanOpenHandle", "UInt Ptr UInt* Ptr* UInt", "WlanEnumInterfaces", "Ptr Ptr Ptr* UInt",
		"WlanQueryInterface", "Ptr Ptr UInt Ptr UInt* Ptr* UInt* UInt", "WlanFreeMemory", "Ptr", "WlanCloseHandle", "Ptr Ptr",
		"RtlMoveMemory", "Ptr Ptr UPtr", "InternetGetConnectedState", "UInt* UInt Int",
		"GetAdaptersAddresses", "UInt UInt Ptr Ptr UInt* UInt", "LoadLibraryW", "Str Ptr", "GetProcAddress", "Ptr AStr Ptr",
		"Begin", "Int", "Collect", "Ptr Int")
	static Reset(Refused*) {
		this.Trace := "", this.Faults := "", this.Refused := Map(), this.Counts := Map(), this.Held := Map(), this.Kept := []
		this.Interfaces := [], this.Adapters := [], this.Online := 1, this.Sample := [], this.Size := 4096
		for Step in Refused
			this.Refused[Step] := true
	}
	static Fault(Text) => this.Faults .= " " . Text
	static Hold(Address, Name) {
		this.Held[Address] := Name
		return Address
	}
	static Release(Address, Name) {
		if this.Held.Get(Address, "") != Name
			return this.Fault("release of a " . Name . " nobody holds")
		this.Held.Delete(Address)
	}
	static Room(Bytes) {
		this.Kept.Push(Buffer(Bytes, 0))
		return this.Kept[this.Kept.Length]
	}
	static Text(Value) {
		Room := this.Room(StrPut(Value, "UTF-16"))
		StrPut(Value, Room, "UTF-16")
		return Room.Ptr
	}
	static Zero(Name, Value) {
		if IsObject(Value) || Value != 0
			this.Fault(Name . " reserved")
	}
	; One 532-byte row an interface: its identifier, then its state at 528.
	static List() {
		List := this.Room(8 + 532 * this.Interfaces.Length)
		NumPut("UInt", this.Interfaces.Length, "UInt", 9, List)
		for Index, Interface in this.Interfaces {
			loop 16
				NumPut("UChar", Index * 16 + A_Index - 1, List, 7 + 532 * (Index - 1) + A_Index)
			NumPut("UInt", Interface.State, List, 8 + 532 * (Index - 1) + 528)
		}
		return List.Ptr
	}
	; The attributes of the interface a 16-byte identifier names.
	static Query(Items) {
		Index := NumGet(Items[2], 0, "UChar") // 16, Interface := this.Interfaces[Index]
		if NumGet(Items[2], 15, "UChar") != Index * 16 + 15
			this.Fault("part of an identifier")
		this.Zero("query", Items[4]), this.Trace .= " #" . Index
		if Items[3] != 7
			this.Fault("another question")
		%Items[5]% := Interface.Size
		if !Interface.HasData {
			%Items[6]% := 0
			return Interface.Code
		}
		Data := this.Room(600)
		NumPut("UInt", Interface.Length, Data, 520), NumPut("UInt", Interface.Signal, Data, 576)
		loop Min(Interface.Length, 32)
			NumPut("UChar", 0xE0 + A_Index, Data, 523 + A_Index)
		%Items[6]% := Interface.Code ? Data.Ptr : this.Hold(Data.Ptr, "memory")
		return Interface.Code
	}
	static FillAdapters(Items) {
		if Items[1] != 0 || Items[2] != 15
			this.Fault("another adapter list")
		this.Zero("adapters", Items[3])
		if Items[4] == 0 {
			if %Items[5]% != 0
				this.Fault("a size without a buffer")
			%Items[5]% := this.Size
			return 111
		}
		if Items[4].Size != %Items[5]%
			this.Fault("a buffer of another size")
		for Index, Adapter in this.Adapters {
			Offset := (Index - 1) * 200
			NumPut("Ptr", Index < this.Adapters.Length ? Items[4].Ptr + Offset + 200 : 0, Items[4], Offset + 8)
			NumPut("Ptr", Adapter[2] == "" ? 0 : this.Text(Adapter[2]), Items[4], Offset + 72), NumPut("UInt", Adapter[1], Items[4], Offset + 104)
		}
		return 0
	}
	static Run(Name, Items) {
		switch Name {
			case "WlanOpenHandle":
				this.Zero("open", Items[2])
				if Items[1] != 2
					this.Fault("another version")
				%Items[4]% := this.Refused.Has("no handle") ? 0 : this.Hold(77, "client")
			case "WlanEnumInterfaces":
				this.Zero("list", Items[2])
				; Nobody can read the address 8.
				%Items[3]% := this.Refused.Has("no list") ? 0 : this.Hold(this.Refused.Has("bad list") ? 8 : this.List(), "memory")
			case "WlanQueryInterface": return this.Query(Items)
			case "WlanFreeMemory": this.Release(Items[1], "memory")
			case "WlanCloseHandle":
				this.Zero("close", Items[2]), this.Release(Items[1], "client")
			case "RtlMoveMemory":
				if Items[1].Size < Items[3]
					this.Fault("a copy past its buffer")
				loop Items[3]
					NumPut("UChar", NumGet(Items[2], A_Index - 1, "UChar"), Items[1], A_Index - 1)
			case "InternetGetConnectedState":
				this.Zero("internet", Items[2])
				return this.Online
			case "GetAdaptersAddresses": return this.FillAdapters(Items)
			case "LoadLibraryW":
				this.Trace .= " " . Items[1]
				return 500
			case "GetProcAddress":
				this.Trace .= " " . Items[1] . " " . Items[2]
				return Items[2] == "ErgoptiWlan_Begin" ? 501 : 502
			case "Begin": return this.Online
			case "Collect":
				for Index, Value in this.Sample
					NumPut("UInt", Value, Items[1], 4 * Index - 4)
				return this.Online
		}
		return 0
	}
}

; Stands for the built-in function in the whole script, the adapters included.
DllCall(Target, Parts*) {
	DllCallRefuseUnsetReferences(Parts)
	if Target is Integer
		Name := Target == 501 ? "Begin" : "Collect"
	else
		Name := RegExReplace(Target, "^.*\\")
	; The mutation coverage reports from here as well.
	if Name == "GetCurrentProcessId"
		return ProcessExist()
	Items := [], Types := ""
	loop Parts.Length // 2
		Types .= Parts[A_Index * 2 - 1] . " ", Items.Push(Parts[A_Index * 2])
	Types .= Mod(Parts.Length, 2) ? Parts[Parts.Length] : ""
	if NetOs.Types.Get(Name, "") != RTrim(Types)
		NetOs.Fault(Target . " with the types " . Types)
	NetOs.Counts[Name] := NetOs.Counts.Get(Name, 0) + 1, NetOs.Trace .= " " . Name
	Step := Name . NetOs.Counts[Name]
	if NetOs.Refused.Has(Step . " throws")
		throw Error("no such call")
	if NetOs.Refused.Has(Step) {
		A_LastError := 126
		return Name ~= "^(LoadLibraryW|GetProcAddress)$" ? 0 : 5
	}
	return NetOs.Run(Name, Items)
}
CryptoSha256(Text) => NetOs.Refused.Has("digest") ? "" : "digest of " . Text
LoggerWarn(*) => 0
LoggerError(*) => 0

NFW_Show(Value) {
	if !(Value is Map)
		return Value
	Text := ""
	for Name, Field in Value
		Text .= (Text == "" ? "" : ",") . Name . "=" . Field
	return Text
}
NFW_With(Label, Work, Refused*) {
	global NI_WLAN_CACHE_AT := 0
	NetOs.Reset(Refused*)
	try Answer := "<" . NFW_Show(Work.Call()) . ">"
	catch as Err
		Answer := Type(Err) . ": " . RegExReplace(Err.Message, "^\((\d+)\).*", "$1") . " what=" . Err.What . " extra=" . Err.Extra
	FileAppend(Label . ": " . Answer . " held=" . NetOs.Held.Count . " faults=" . LTrim(NetOs.Faults) . " trace=" . LTrim(NetOs.Trace) . "`n",
		A_Args[1], "UTF-8-RAW")
}

#Include ..\..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\..\core\network\adapters\info.ahk
#Include ..\..\..\..\core\network\adapters\wifi_probe.ahk

global _VendorDir := "vendor"





; ===========================
; ===========================
; ======= 1/ Readings =======
; ===========================
; ===========================

; One interface: its state, then what the question about its connection gives.
NFW_Interface(State := 1, Length := 2, Signal := 60, Size := 600, Code := 0, HasData := true) =>
	{ State: State, Length: Length, Signal: Signal, Size: Size, Code: Code, HasData: HasData }
NFW_Wifi(Interfaces*) {
	NetOs.Interfaces := Interfaces
	return NI_GetWifiSnapshot()
}
; The query's own result, for each way it learns nothing.
NFW_Typed() {
	Text := ""
	for Step in ["WlanOpenHandle1", "WlanQueryInterface2", "WlanEnumInterfaces2 throws"] {
		global NI_WLAN_CACHE_AT := 0
		NetOs.Interfaces := [NFW_Interface(, A_Index == 1 ? 2 : 0)], NetOs.Refused[Step] := true
		Text .= _NI_QueryWlan()["status"] . " "
	}
	return Text
}
NFW_Vpn(Adapters*) {
	NetOs.Adapters := Adapters
	return NI_GetVpnStatus() . NI_IsVpnActive()
}
NFW_Port() {
	NetOs.Interfaces := [NFW_Interface()]
	Names := ""
	for Name, Method in ADAPTER_NETWORK_INFO
		Names .= Name . "=" . Method.Call() . " "
	return Names
}
NFW_Observed(Fields*) {
	global NI_WLAN_CACHE := Map(Fields*), NI_WLAN_CACHE_AT := A_TickCount
	return NI_GetWifiSnapshot()
}

NFW_With("first observation", () => NI_WLAN_CACHE)
NFW_With("connected", () => NFW_Wifi(NFW_Interface()))
NFW_With("second interface", () => NFW_Wifi(NFW_Interface(4), NFW_Interface(), NFW_Interface()))
NFW_With("first one refused", () => NFW_Wifi(NFW_Interface(, , , , 5, false), NFW_Interface(, 1, 7)))
NFW_With("last one refused", () => NFW_Wifi(NFW_Interface(2), NFW_Interface(, , , , 5, false)))
NFW_With("refused with an address", () => NFW_Wifi(NFW_Interface(, , , , 5)))
NFW_With("accepted without an address", () => NFW_Wifi(NFW_Interface(, , , , 0, false)))
NFW_With("no interface", () => NFW_Wifi())
NFW_With("idle interfaces", () => NFW_Wifi(NFW_Interface(0), NFW_Interface(4)))
NFW_With("shortest attributes", () => NFW_Wifi(NFW_Interface(, , , 580)))
NFW_With("cut attributes", () => NFW_Wifi(NFW_Interface(, , , 579)))
NFW_With("name of 32 octets", () => StrLen(NFW_Wifi(NFW_Interface(, 32))["ssid_hash"]))
NFW_With("name of 33 octets", () => NFW_Wifi(NFW_Interface(, 33)))
NFW_With("name of no octet", () => NFW_Wifi(NFW_Interface(, 0)))
NFW_With("full signal", () => NFW_Wifi(NFW_Interface(, , 100)))
NFW_With("signal above full", () => NFW_Wifi(NFW_Interface(, , 101)))
NFW_With("service refused", () => NFW_Wifi(NFW_Interface()), "WlanOpenHandle1")
NFW_With("service refused, asked twice", () => NFW_Wifi(NFW_Interface())["status"] . " " . NI_GetWifiSnapshot()["status"], "WlanOpenHandle1")
NFW_With("service absent", () => NFW_Wifi(NFW_Interface()), "WlanOpenHandle1 throws")
NFW_With("no service handle", () => NFW_Wifi(NFW_Interface()), "no handle")
NFW_With("list refused", () => NFW_Wifi(NFW_Interface()), "WlanEnumInterfaces1")
NFW_With("no list", () => NFW_Wifi(NFW_Interface()), "no list")
NFW_With("list nobody can read", () => NFW_Wifi(NFW_Interface()), "bad list")
NFW_With("typed results", NFW_Typed)
NFW_With("signal of a name of no octet", () => (NetOs.Interfaces := [NFW_Interface(, 0)], NI_GetSignalStrength()))
NFW_With("connected without a name", () => NFW_Observed("status", "connected", "signal_pct", 5))
NFW_With("question that breaks", () => NFW_Wifi(NFW_Interface()), "WlanQueryInterface1 throws")
NFW_With("release that breaks", () => NFW_Wifi(NFW_Interface()), "WlanFreeMemory1 throws", "WlanFreeMemory2 throws", "WlanCloseHandle1 throws")
NFW_With("no digest", () => NFW_Wifi(NFW_Interface()), "digest")
NFW_With("unknown with a name", () => NFW_Observed("status", "unknown", "ssid", "61", "signal_pct", 5))
NFW_With("port methods", NFW_Port)

NFW_With("internet", () => NI_GetInternetStatus() . NI_IsInternetReachable())
NFW_With("no internet", () => (NetOs.Online := 0, NI_GetInternetStatus() . NI_IsInternetReachable()))
NFW_With("internet unknown", () => NI_GetInternetStatus(), "InternetGetConnectedState1 throws")
NFW_With("vpn up", () => NFW_Vpn([1, "Ethernet"], [2, "Contoso VPN"], [1, ""], [1, "My Contoso VPN"]))
NFW_With("vpn down", () => NFW_Vpn([1, "Ethernet"], [2, "Contoso VPN"], [1, ""]))
for Name in ["WireGuard Tunnel", "Fortinet Adapter", "Cisco AnyConnect Client", "GlobalProtect", "Zscaler", "Tailscale", "Mullvad"]
	NFW_With("vpn " . Name, NFW_Vpn.Bind([1, Name]))
NFW_With("vpn no size", () => (NetOs.Size := 0, NI_GetVpnStatus()))
NFW_With("vpn unsized", () => NI_GetVpnStatus(), "GetAdaptersAddresses1")
NFW_With("vpn refused", () => NI_GetVpnStatus(), "GetAdaptersAddresses2")
NFW_With("vpn absent", () => NI_GetVpnStatus(), "GetAdaptersAddresses1 throws")





; ========================
; ========================
; ======= 2/ Probe =======
; ========================
; ========================

NFW_Began(Result) {
	NetOs.Online := Result, NI_BeginWifiRead()
	return "began"
}
NFW_Collected(Result, Fields*) {
	NetOs.Online := Result, NetOs.Sample := Fields
	return NI_CollectWifiSnapshot()
}
NFW_With("probe without its library", () => NFW_Began(1), "LoadLibraryW1")
NFW_With("probe without a function", () => NFW_Began(1), "GetProcAddress2")
NFW_With("probe begins", () => NFW_Began(1))
NFW_With("probe under way", () => NFW_Began(0))
NFW_With("probe refused", () => NFW_Began(2))
NFW_With("probe answer", () => NFW_Collected(1, 2, 44, 10, 2, 0x6261))
NFW_With("probe without answer", () => NFW_Collected(0, 2, 44, 10, 2, 0x6261))
ExitApp(0)
