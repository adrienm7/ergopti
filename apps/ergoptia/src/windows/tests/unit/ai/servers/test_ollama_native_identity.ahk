; tests/unit/ai/servers/test_ollama_native_identity.ahk

; ==============================================================================
; MODULE: Managed Ollama Native Identity (Windows)
; DESCRIPTION:
; Whether the server about to receive a request is the very process this driver
; started: same number, same birth, same program, and the only listener of its
; port on this machine. Windows answers through a stand-in, so each fact can be
; changed alone.
;
; ROOT CAUSE ENCODED:
; A process number is reused and a port can be taken by another program. A
; request sent on a remembered number alone gives the user's text to a stranger.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ A stand-in for Windows =======
; =========================================
; =========================================

global LONI_HANDLE := 0x5151
global LONI_PID := 4242
global LONI_PORT := 11435
global LONI_BORN := 0x01D2030405060708

; A machine where the expected server runs, alone on its port.
_LONI_Machine() {
	global LONI_PID, LONI_PORT
	return { Alive: [0x102, 0x102], Opened: 0x5151, Times: 1, Born: 0x01D2030405060708, Named: 1, Image: "C:\Own\ollama.exe",
		Rows: [[0x0100007F, 80, 7], [0x0100007F, LONI_PORT, LONI_PID]], SizeStatus: 122, TableStatus: 0, Claims: 0, Told: 0, Closed: 1, Calls: "" }
}

_LONI_Expect(Args, Expected, Label) {
	AssertEqual(Expected.Length, Args.Length, Label . ": arguments")
	for Index, Value in Expected {
		if Value != "*"
			AssertEqual(Value, Args[Index], Label . ": argument " . Index)
	}
}

_LONI_Open(M, Args*) {
	global LONI_PID
	; Read the limited information and wait, never the right to end the process.
	_LONI_Expect(Args, ["UInt", 0x00101000, "Int", false, "UInt", LONI_PID, "Ptr"], "open")
	return M.Opened
}

_LONI_Wait(M, Args*) {
	global LONI_HANDLE
	_LONI_Expect(Args, ["Ptr", LONI_HANDLE, "UInt", 0, "UInt"], "wait")
	return M.Alive.RemoveAt(1)
}

_LONI_Times(M, Args*) {
	global LONI_HANDLE
	_LONI_Expect(Args, ["Ptr", LONI_HANDLE, "Ptr", "*", "Ptr", Args[4] + 8, "Ptr", Args[4] + 16, "Ptr", Args[4] + 24, "Int"], "times")
	; The four dates differ: only the first one is the birth.
	NumPut("Int64", M.Born, "Int64", 1, "Int64", 2, "Int64", 3, Args[4])
	return M.Times
}

_LONI_Image(M, Args*) {
	global LONI_HANDLE
	_LONI_Expect(Args, ["Ptr", LONI_HANDLE, "UInt", 0, "Ptr", "*", "UInt*", "*", "Int"], "image")
	Length := %Args[8]%
	AssertEqual(32768, Length, "the longest path Windows gives")
	AssertEqual(65536, Args[6].Size, "in two bytes a character")
	StrPut(M.Image . "tail", Args[6], "UTF-16")
	%Args[8]% := StrLen(M.Image)
	return M.Named
}

_LONI_Table(M, Args*) {
	_LONI_Expect(Args, ["Ptr", "*", "UInt*", "*", "Int", false, "UInt", 2, "UInt", 3, "UInt", 0, "UInt"], "listeners")
	Needed := 4 + 24 * M.Rows.Length
	if !(Args[2] is Buffer) {
		AssertEqual(0, Args[2], "the size is asked first")
		AssertEqual(0, %Args[4]%)
		%Args[4]% := M.HasOwnProp("Size") ? M.Size : Needed
		return M.SizeStatus
	}
	if (Args[2].Size >= Needed) {
		NumPut("UInt", M.Claims ? M.Claims : M.Rows.Length, Args[2])
		for Index, Row in M.Rows
			NumPut("UInt", 2, "UInt", Row[1], "UInt", ((Row[2] & 255) << 8) | (Row[2] >> 8), "UInt", 0, "UInt", 0, "UInt", Row[3],
				Args[2], 4 + (Index - 1) * 24)
	}
	if M.Told
		%Args[4]% := M.Told
	return M.TableStatus
}

_LONI_Close(M, Args*) {
	_LONI_Expect(Args, ["Ptr", "*", "Int"], "close")
	M.Calls .= " close " . Args[2]
	return M.Closed
}

_LONI_Kernel(Machine, Doors, Self, Target, Args*) {
	Name := Doors.Get(Target, Target)
	for Known, Door in Map("OpenProcess", _LONI_Open, "WaitForSingleObject", _LONI_Wait, "GetProcessTimes", _LONI_Times,
			"QueryFullProcessImageNameW", _LONI_Image, "Iphlpapi\GetExtendedTcpTable", _LONI_Table, "CloseHandle", _LONI_Close)
		if Known == Name
			return Door.Call(Machine, Args*)
	throw Error("a native call the test did not expect: " . Name)
}

; Asks for the identity on this machine and gives the answer, or the error.
_LONI_Ask(Machine, Receipt := 0, Target := 0) {
	global _OllamaIdentityPendingHandles, LONI_PID, LONI_PORT, LONI_BORN
	Receipt := Receipt ? Receipt : Map("child_pid", LONI_PID, "child_created_filetime", LONI_BORN)
	Target := Target ? Target : Map("port", LONI_PORT, "origin", "http://127.0.0.1:" . LONI_PORT, "executable", "C:/Own/ollama.exe")
	Doors := Map()
	for Name in ["OpenProcess", "WaitForSingleObject", "GetProcessTimes", "QueryFullProcessImageNameW", "CloseHandle"]
		Doors[_LCPC_Address("Kernel32\" . Name)] := Name
	Doors[DllCall("GetProcAddress", "Ptr", DllCall("LoadLibraryW", "Str", "Iphlpapi", "Ptr"), "AStr", "GetExtendedTcpTable", "Ptr")]
		:= "Iphlpapi\GetExtendedTcpTable"
	DllCall.DefineProp("Call", { Call: _LONI_Kernel.Bind(Machine, Doors) })
	try return OllamaNativeIdentityReady(Receipt, Target)
	catch as Err
		return Type(Err) . " " . Err.What . ": " . Err.Extra
	finally DllCall.DeleteProp("Call")
}

; Runs Body with no handle waiting to be closed.
_LONI_Clean(Body) {
	global _OllamaIdentityPendingHandles
	Saved := _OllamaIdentityPendingHandles
	try {
		_OllamaIdentityPendingHandles := Map()
		Body.Call()
	} finally _OllamaIdentityPendingHandles := Saved
}





; ===================================
; ===================================
; ======= 2/ The right server =======
; ===================================
; ===================================

_LONI_Right() {
	global LONI_PORT, LONI_PID
	Machine := _LONI_Machine()
	AssertEqual(true, _LONI_Ask(Machine), "the process started, alone on its port")
	AssertEqual(" close 20817", Machine.Calls, "its handle is closed once")
	Machine := _LONI_Machine()
	Machine.Rows := [[0x0200007F, LONI_PORT, 7], [0x0100007F, LONI_PORT, LONI_PID], [0, 80, 7]]
	AssertEqual(true, _LONI_Ask(Machine), "another address, or another port, is no rival")
	for Port in [1, 255, 256, 65535] {
		Machine := _LONI_Machine()
		Machine.Rows := [[0x0100007F, Port, LONI_PID]]
		AssertEqual(true, _LONI_Ask(Machine, , Map("port", Port, "origin", "http://127.0.0.1:" . Port, "executable", "C:\Own\ollama.exe")),
			"port " . Port)
	}
}
Test("Ollama identity: the process started and alone on its port is trusted", _LONI_Clean.Bind(_LONI_Right))

_LONI_Stranger() {
	global LONI_PORT, LONI_PID
	for Row in [
		["Opened", 0, "a process that cannot be opened"], ["Alive", [0, 0x102], "a process that ended"], ["Alive", [0x102, 0], "one that ends meanwhile"],
		["Times", 0, "an unknown birth"], ["Born", 0x01D2030405060709, "another birth"], ["Named", 0, "an unknown program"],
		["Image", "C:\Own\other.exe", "another program"], ["SizeStatus", 0, "a table without a size"], ["Size", 3, "a table too short"],
		["Size", 16777217, "a table too long"], ["TableStatus", 122, "a table that grew"], ["Told", 3, "a table cut short"],
		["Told", 100, "a table longer than its room"], ["Claims", 3, "more rows than the table holds"], ["Rows", [], "no listener"],
		["Rows", [[0x0100007F, LONI_PORT, 7]], "another process on the port"], ["Rows", [[0, LONI_PORT, LONI_PID]], "a listener open to the network"],
		["Rows", [[0x0200007F, LONI_PORT, LONI_PID]], "another address only"],
		["Rows", [[0x0100007F, LONI_PORT, LONI_PID], [0x0100007F, LONI_PORT, 7]], "a second process on the port"],
		["Rows", [[0x0100007F, LONI_PORT, LONI_PID], [0, LONI_PORT, LONI_PID]], "a second listener open to the network"],
	] {
		Machine := _LONI_Machine()
		Machine.%Row[1]% := Row[2]
		AssertEqual(false, _LONI_Ask(Machine), Row[3])
		AssertEqual(Row[1] == "Opened" ? "" : " close 20817", Machine.Calls, Row[3] . ": the handle is closed")
	}
}
_LONI_Absent() {
	global LONI_PID, LONI_PORT, LONI_BORN
	Receipt := Map("child_pid", LONI_PID, "child_created_filetime", LONI_BORN)
	Target := Map("port", LONI_PORT, "origin", "http://127.0.0.1:" . LONI_PORT, "executable", "C:/Own/ollama.exe")
	for Name in ["child_pid", "child_created_filetime", "port", "origin"] {
		Machine := _LONI_Machine(), Known := Receipt.Clone(), Asked := Target.Clone()
		(A_Index < 3 ? Known : Asked).Delete(Name)
		if (Name == "port")
			Asked["origin"] := "http://127.0.0.1:1"
		AssertEqual(false, _LONI_Ask(Machine, Known, Asked), "without " . Name)
		AssertEqual("", Machine.Calls, "without " . Name . " no process is opened")
	}
	Machine := _LONI_Machine(), Machine.Born := 1
	AssertEqual(true, _LONI_Ask(Machine, Map("child_pid", LONI_PID, "child_created_filetime", 1)), "the first date is a date")
}
Test("Ollama identity: a fact that is not told is refused before any process is opened", _LONI_Clean.Bind(_LONI_Absent))

_LONI_TableRoom() {
	Machine := _LONI_Machine(), Machine.Size := 16777216
	AssertEqual(true, _LONI_Ask(Machine), "the longest table accepted")
	Machine := _LONI_Machine(), Machine.Size := 72, Machine.Claims := 3
	AssertEqual(false, _LONI_Ask(Machine), "a last row cut short is no row")
}
Test("Ollama identity: the listeners are read within the table's room", _LONI_Clean.Bind(_LONI_TableRoom))

Test("Ollama identity: one fact that differs is enough to refuse", _LONI_Clean.Bind(_LONI_Stranger))

_LONI_Malformed() {
	Receipt := Map("child_pid", 4242, "child_created_filetime", 5), Target := Map("port", 11435, "origin", "http://127.0.0.1:11435")
	for Row in [[Receipt, "child_pid", [0, -1, "4242", 4242.0]], [Receipt, "child_created_filetime", [0, -1, "5"]],
			[Target, "port", [0, -1, 65536, "11435"]], [Target, "origin", ["http://127.0.0.1:1", "http://localhost:11435", ""]]] {
		for Value in Row[3] {
			Wrong := Row[1].Clone(), Wrong[Row[2]] := Value
			if (Row[2] == "port")
				Wrong["origin"] := "http://127.0.0.1:" . Value
			Machine := _LONI_Machine()
			AssertEqual(false, Row[1] == Receipt ? _LONI_Ask(Machine, Wrong, Target) : _LONI_Ask(Machine, Receipt, Wrong), Row[2] . " " . A_Index)
			AssertEqual("", Machine.Calls, "no process is opened for it")
		}
		Missing := Row[1].Clone(), Missing.Delete(Row[2])
		AssertEqual(false, Row[1] == Receipt ? _LONI_Ask(_LONI_Machine(), Missing, Target) : _LONI_Ask(_LONI_Machine(), Receipt, Missing), "without " . Row[2])
	}
	AssertEqual(false, _LONI_Ask(_LONI_Machine(), "no receipt", Target))
	AssertEqual(false, _LONI_Ask(_LONI_Machine(), Receipt, "no target"))
}
Test("Ollama identity: a malformed receipt or target opens no process", _LONI_Clean.Bind(_LONI_Malformed))





; =====================================
; =====================================
; ======= 3/ Closing the handle =======
; =====================================
; =====================================

_LONI_Debt() {
	global _OllamaIdentityPendingHandles
	AssertEqual(false, OllamaNativeIdentityHasDebt())
	Machine := _LONI_Machine()
	Machine.Closed := 0
	AssertEqual("OSError CloseHandle: Managed listener identity handle retirement failed.", _LONI_Ask(Machine))
	AssertEqual(1, _OllamaIdentityPendingHandles.Count, "a handle Windows kept is remembered")
	AssertEqual(true, OllamaNativeIdentityHasDebt())
	Again := _LONI_Machine()
	Again.Closed := 0
	AssertEqual(false, _LONI_Ask(Again), "nothing is trusted while it stays open")
	AssertEqual(" close 20817", Again.Calls, "closing it is tried again, and nothing else")
	Freed := _LONI_Machine()
	AssertEqual(true, _LONI_Ask(Freed), "once closed, the server is trusted again")
	AssertEqual(" close 20817 close 20817", Freed.Calls)
	AssertEqual(false, OllamaNativeIdentityHasDebt())
}
Test("Ollama identity: a handle that stays open blocks the next request", _LONI_Clean.Bind(_LONI_Debt))
