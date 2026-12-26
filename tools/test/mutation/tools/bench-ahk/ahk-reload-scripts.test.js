// tools/test/mutation/tools/bench-ahk/ahk-reload-scripts.test.js

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Scripts Tests
 * DESCRIPTION:
 * The two AutoHotkey sources dev/ahk-reload-scripts.cjs writes, line by
 * line: the driver that reloads itself and the typist that records the keys.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import Scripts from '../../../../dev/ahk/ahk-reload-scripts.cjs';

test('the driver script reloads the asked number of times within its lifetime', () => {
	assert.equal(
		Scripts.driverScript('Entry.ahk', 5),
		[
			'\uFEFF#Requires AutoHotkey v2.0+',
			'SetTimer(_ReloadBenchTick, 100)',
			'SetTimer(() => ProcessClose(ProcessExist()), -210000)',
			'#Include Entry.ahk',
			'_ReloadBenchTick() {',
			'\tstatic ReadySince := 0',
			'\tif !(IsSet(_DriverReady) && _DriverReady)',
			'\t\treturn',
			'\tif !ReadySince',
			'\t\tReadySince := A_TickCount',
			'\tif A_TickCount - ReadySince < 4000',
			'\t\treturn',
			'\tSetTimer(_ReloadBenchTick, 0)',
			'\tLedger := EnvGet("ERGOPTI_RELOAD_BENCH_LEDGER")',
			'\tDone := FileExist(Ledger) ? StrLen(FileRead(Ledger)) : 0',
			'\tif Done >= 5 {',
			'\t\tFileAppend(ProcessExist(), Ledger . ".end")',
			"\t\t; A quit waits for no key: the typist's last one is served first.",
			'\t\tSetTimer(() => FileExist(Ledger . ".typed") && ExitApp(), 20)',
			'\t\treturn',
			'\t}',
			'\tFileAppend("r", Ledger)',
			'\tReloadPreservingSuspend()',
			'}',
			''
		].join('\n')
	);
});

/** The typist for 3 reloads, a press every 15 ms and sc02a held. */
const TYPIST_LINES = [
	'\uFEFF#Requires AutoHotkey v2.0+',
	'#SingleInstance Off',
	'; Above the input level of every hotkey of the driver, whose hook then sees the',
	"; presses as it sees a keyboard's.",
	'SendLevel(100)',
	'SetKeyDelay(-1, -1)',
	'ProcessSetPriority("High")',
	'SetTimer(() => (Flush(), ProcessClose(ProcessExist())), -150000)',
	'Lines := []',
	'Panel := Gui("+AlwaysOnTop")',
	'Field := Panel.AddEdit("w300 h60")',
	'OnMessage(0x102, (Char, *) => Lines.Push("c " . A_TickCount . " " . Char))',
	'Panel.Show()',
	'WinActivate(Panel)',
	'WinWaitActive(Panel, , 5)',
	'Field.Focus()',
	'End := EnvGet("ERGOPTI_RELOAD_BENCH_LEDGER") . ".end"',
	'Report := EnvGet("ERGOPTI_RELOAD_BENCH_REPORT")',
	'Ledger := EnvGet("ERGOPTI_RELOAD_BENCH_LEDGER")',
	'Presses := 0, Asked := 0',
	'while !FileExist(End) {',
	"\t; The driver's script adds one character for each reload it asks for.",
	'\tif FileExist(Ledger) && FileGetSize(Ledger) > Asked {',
	'\t\tAsked := FileGetSize(Ledger)',
	"\t\t; The time of day too: the driver's log knows no tick.",
	'\t\tLines.Push("r " . A_TickCount . " " . FormatTime(, "yyyy-MM-dd\'T\'HH:mm:ss.") . A_MSec . "Z")',
	'\t\tif "sc02a" != "" {',
	'\t\t\tSendEvent("{sc02a down}")',
	'\t\t\tSleep(3000)',
	'\t\t\tSendEvent("{sc02a up}")',
	'\t\t\tSleep(300)',
	'\t\t\tDown := ""',
	'\t\t\tfor Name in ["LShift", "RShift", "LCtrl", "RCtrl", "LAlt", "RAlt", "LWin", "RWin"]',
	'\t\t\t\tDown .= GetKeyState(Name) ? Name . "," : ""',
	'\t\t\tLines.Push("m " . A_TickCount . " " . Down)',
	'\t\t}',
	'\t}',
	'\tif Lines.Length > 500',
	'\t\tFlush()',
	'\t; AutoHotkey asks, after two seconds, whether to go on waiting for the previous',
	'\t; driver: nobody serves the keys until someone answers. Any other dialog is',
	'\t; named in the report and closed.',
	'\tif Dialog := WinExist("ahk_class #32770") {',
	'\t\tText := RegExReplace(WinGetTitle(Dialog) . " " . WinGetText(Dialog), "\\s+", " ")',
	'\t\tLines.Push((InStr(Text, "previous instance") ? "d " : "x ") . A_TickCount . " " . Text)',
	'\t\tif InStr(Text, "previous instance")',
	'\t\t\tControlClick("Button1", Dialog)',
	'\t\telse',
	'\t\t\tWinClose(Dialog)',
	'\t\tSleep(15)',
	'\t\tcontinue',
	'\t}',
	'\t; A window the driver opens takes the focus: those presses reach nobody here.',
	'\tif !WinActive(Panel) {',
	'\t\tLines.Push("b " . A_TickCount)',
	'\t\tWinActivate(Panel)',
	'\t\tSleep(15)',
	'\t\tcontinue',
	'\t}',
	'\tLines.Push("p " . A_TickCount)',
	'\tSendEvent("{sc01f}")',
	'\tif !Mod(++Presses, 200)',
	'\t\tField.Value := ""',
	'\tSleep(15)',
	'}',
	'Sleep(300)',
	'Flush()',
	'FileAppend("", Ledger . ".typed")',
	'ProcessWaitClose(FileRead(End), 10)',
	'Flush() {',
	'\tglobal Lines',
	'\tText := ""',
	'\tfor Line in Lines',
	'\t\tText .= Line . "`n"',
	'\tLines := []',
	'\tFileAppend(Text, Report, "UTF-8-RAW")',
	'}',
	'ExitApp()',
	''
];

test('the typist script presses the key at the asked pace and holds the asked key', () => {
	assert.equal(Scripts.typistScript(3, 15, 'sc02a'), TYPIST_LINES.join('\n'));
});

test('without a held key the typist compares an empty name and lives by the reload count', () => {
	const script = Scripts.typistScript(8, 25, '');
	assert.ok(script.includes('\n\t\tif "" != "" {\n'));
	assert.ok(script.includes('ProcessClose(ProcessExist())), -300000)\n'));
	assert.equal(script.split('Sleep(25)').length, 4);
});
