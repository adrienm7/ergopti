; tests/unit/ai/servers/local_models/test_port_scan_edges.ahk

; ==============================================================================
; MODULE: Local Port Scan Edges (Windows)
; DESCRIPTION:
; What the scan reads of a listing with Windows line endings and foreign
; lines, and the lines it leaves when it starts, ends or cannot. The fixtures
; are those of test_local_server_scan_contract.ahk.
;
; ROOT CAUSE ENCODED:
; A line taken for a listener gives a server a port it does not have, and the
; menu then offers models that never answer.
; ==============================================================================

#Requires AutoHotkey v2.0

; Scans one server and answers with this output, unless Answer is 0.
_LPSE_Scan(World, Output := 0) {
	Scanner := LocalServerPortScan(World.Options())
	World.Start(Scanner, [_LSSC_Entry("alpha")])
	if Output
		World.Answer.Call(0, Output, "")
	return Scanner
}

_LPSE_Lines() {
	Read := []
	for Line in ["P 41 C:\bin\alpha-server.exe --port 8123", "L 41 127.0.0.1 9000", "X 41 127.0.0.1 9001"]
		_LTSO_With([[LocalServerPortsParseProcesses, (Self, Rows) => (Read.Push("P<" . Rows . ">"), [])],
			[LocalServerPortsParseListeners, (Self, Rows) => (Read.Push("L<" . Rows . ">"), Map())]],
			_LPSE_Scan.Bind(_LSSC_World(), Line . "`r`n"))
	AssertEqual("P<41 C:/bin/alpha-server.exe --port 8123`n>|L<>|P<>|L<41 127.0.0.1 9000`n>|P<>|L<>", _LMCT_Joined(Read),
		"each line goes to its own list without its ending, a foreign one to none")
}
Test("port scan edge: each line of the listing goes to its own list", _LPSE_Lines)

_LPSE_Told() {
	Lines := _LSSC_Logged(() => _LPSE_Scan(_LSSC_World(), "P 1 other.exe`n"))
	_LSSC_AssertLogged(Lines, "Scanning 1 local server process(es)…")
	_LSSC_AssertLogged(Lines, "Local server process scan settled.")
	World := _LSSC_World()
	Late := _LSSC_Logged(() => (_LPSE_Scan(World), World.Timers[1]["callback"].Call()))
	_LSSC_AssertLogged(Late, "The process scan outlived its " . -World.Timers[1]["period"] . " ms deadline; terminating it.")
	AssertTrue(World.Timers[1]["period"] < 0, "one deadline, once")
	AssertEqual(1, World.Child.Terminations)
	Options := World.Options()
	Options["spawn"] := (*) => _LRC_Raise("no PowerShell")
	_LSSC_AssertLogged(_LSSC_Logged(() => LocalServerPortScan(Options).Scan([], (*) => 0)), "The process scan could not start: no PowerShell")
}
Test("port scan edge: a scan tells its start, its end and its failure", _LPSE_Told)

_LPSE_MissingFile() {
	Options := _LSSC_World().Options()
	Options.Delete("read_file")
	Missing := LocalServerPortScan(Options)._ReadFile(A_Temp . "\no such file " . A_TickCount)
	AssertTrue(Missing is Integer && Missing == 0, "a missing file is no text, not an empty one")
}
Test("port scan edge: a missing settings file is no text", _LPSE_MissingFile)
