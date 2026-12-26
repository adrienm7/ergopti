// tools/dev/ahk/ahk-reload-scripts.cjs

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Scripts
 * DESCRIPTION:
 * The two AutoHotkey scripts bench-ahk-reload.cjs runs: the driver that reloads
 * itself, and the typist that presses a key meanwhile and writes what came out.
 * ==============================================================================
 */

'use strict';

// The letter S, which Ergopti makes another one. Neither letter, alone or beside the
// other, is a hotstring: with Q, « qè » became « què » and five characters too many came.
const PRESSED_KEY = 'sc01f';
// A reload is asked once the slices that follow a boot are over.
const SETTLE_MS = 4000;
// The last press comes out within this.
const LAST_PRESS_MS = 300;
const QUIT_POLL_MS = 20;
const QUIT_WAIT_S = 10;
// Longer than a reload's boot, shorter than the time the last driver stays.
const HOLD_MS = 3000;
const HOLD_SETTLE_MS = 300;
const RELOAD_TIMEOUT_MS = 30_000;
// Both scripts end themselves after this, whatever the driver refuses: a benchmark
// leaves no driver behind.
const LIFETIME_MS = (reloads) => (reloads + 2) * RELOAD_TIMEOUT_MS;

/**
 * The script that runs the driver and has it reload itself. The successor runs
 * the same script, so the count is kept in a file.
 * @param {string} entry The driver's entry file name.
 * @param {number} reloads How many reloads to ask for.
 * @returns {string}
 */
function driverScript(entry, reloads) {
	return `\uFEFF#Requires AutoHotkey v2.0+
SetTimer(_ReloadBenchTick, 100)
SetTimer(() => ProcessClose(ProcessExist()), -${LIFETIME_MS(reloads)})
#Include ${entry}
_ReloadBenchTick() {
	static ReadySince := 0
	if !(IsSet(_DriverReady) && _DriverReady)
		return
	if !ReadySince
		ReadySince := A_TickCount
	if A_TickCount - ReadySince < ${SETTLE_MS}
		return
	SetTimer(_ReloadBenchTick, 0)
	Ledger := EnvGet("ERGOPTI_RELOAD_BENCH_LEDGER")
	Done := FileExist(Ledger) ? StrLen(FileRead(Ledger)) : 0
	if Done >= ${reloads} {
		FileAppend(ProcessExist(), Ledger . ".end")
		; A quit waits for no key: the typist's last one is served first.
		SetTimer(() => FileExist(Ledger . ".typed") && ExitApp(), ${QUIT_POLL_MS})
		return
	}
	FileAppend("r", Ledger)
	ReloadPreservingSuspend()
}
`;
}

// The end of the typist: the last press comes out, then the driver quits. Its private copy
// is deleted once the typist ends, and a driver still closing would miss a file then.
const LAST_PRESS = `Sleep(${LAST_PRESS_MS})
Flush()
FileAppend("", Ledger . ".typed")
ProcessWaitClose(FileRead(End), ${QUIT_WAIT_S})`;

/**
 * The script that presses the key and writes each press and each character it
 * receives, with the system tick. It stops with the driver's last boot.
 * @param {number} reloads How many reloads it lives through.
 * @param {number} every The pause between two presses, in ms.
 * @param {string} held A key held down from the reload's request until the next driver
 *   serves, « sc02a »; "" for none. The modifiers still down after its release are
 *   written on a line « m tick names ».
 * @returns {string}
 */
function typistScript(reloads, every, held) {
	return `\uFEFF#Requires AutoHotkey v2.0+
#SingleInstance Off
; Above the input level of every hotkey of the driver, whose hook then sees the
; presses as it sees a keyboard's.
SendLevel(100)
SetKeyDelay(-1, -1)
ProcessSetPriority("High")
SetTimer(() => (Flush(), ProcessClose(ProcessExist())), -${LIFETIME_MS(reloads)})
Lines := []
Panel := Gui("+AlwaysOnTop")
Field := Panel.AddEdit("w300 h60")
OnMessage(0x102, (Char, *) => Lines.Push("c " . A_TickCount . " " . Char))
Panel.Show()
WinActivate(Panel)
WinWaitActive(Panel, , 5)
Field.Focus()
End := EnvGet("ERGOPTI_RELOAD_BENCH_LEDGER") . ".end"
Report := EnvGet("ERGOPTI_RELOAD_BENCH_REPORT")
Ledger := EnvGet("ERGOPTI_RELOAD_BENCH_LEDGER")
Presses := 0, Asked := 0
while !FileExist(End) {
	; The driver's script adds one character for each reload it asks for.
	if FileExist(Ledger) && FileGetSize(Ledger) > Asked {
		Asked := FileGetSize(Ledger)
		; The time of day too: the driver's log knows no tick.
		Lines.Push("r " . A_TickCount . " " . FormatTime(, "yyyy-MM-dd'T'HH:mm:ss.") . A_MSec . "Z")
		if "${held}" != "" {
			SendEvent("{${held} down}")
			Sleep(${HOLD_MS})
			SendEvent("{${held} up}")
			Sleep(${HOLD_SETTLE_MS})
			Down := ""
			for Name in ["LShift", "RShift", "LCtrl", "RCtrl", "LAlt", "RAlt", "LWin", "RWin"]
				Down .= GetKeyState(Name) ? Name . "," : ""
			Lines.Push("m " . A_TickCount . " " . Down)
		}
	}
	if Lines.Length > 500
		Flush()
	; AutoHotkey asks, after two seconds, whether to go on waiting for the previous
	; driver: nobody serves the keys until someone answers. Any other dialog is
	; named in the report and closed.
	if Dialog := WinExist("ahk_class #32770") {
		Text := RegExReplace(WinGetTitle(Dialog) . " " . WinGetText(Dialog), "\\s+", " ")
		Lines.Push((InStr(Text, "previous instance") ? "d " : "x ") . A_TickCount . " " . Text)
		if InStr(Text, "previous instance")
			ControlClick("Button1", Dialog)
		else
			WinClose(Dialog)
		Sleep(${every})
		continue
	}
	; A window the driver opens takes the focus: those presses reach nobody here.
	if !WinActive(Panel) {
		Lines.Push("b " . A_TickCount)
		WinActivate(Panel)
		Sleep(${every})
		continue
	}
	Lines.Push("p " . A_TickCount)
	SendEvent("{${PRESSED_KEY}}")
	if !Mod(++Presses, 200)
		Field.Value := ""
	Sleep(${every})
}
${LAST_PRESS}
Flush() {
	global Lines
	Text := ""
	for Line in Lines
		Text .= Line . "\`n"
	Lines := []
	FileAppend(Text, Report, "UTF-8-RAW")
}
ExitApp()
`;
}

module.exports = { driverScript, typistScript };
