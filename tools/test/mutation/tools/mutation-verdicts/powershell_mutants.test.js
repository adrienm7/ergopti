// tools/test/mutation/tools/mutation-verdicts/powershell_mutants.test.js

/**
 * ==============================================================================
 * MODULE: Mutants of a PowerShell Script
 * DESCRIPTION:
 * Which mutants the parser finds in a script, the statement each one names, and
 * the copy of a script that notes the statements it runs.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import powershell from '../../../../mutation/powershell_mutants.cjs';

const { listPowerShellMutants, parses, weave } = powershell;
const skip = spawnSync('pwsh', ['-Version']).status !== 0 && 'needs PowerShell 7';

/** « <statement> <operator>: <original> => <replacement> » of each mutant. */
const list = (source) =>
	listPowerShellMutants(source).map(
		(mutant) =>
			`${mutant.statement} ${mutant.operator}: ${mutant.original} => ${mutant.replacement}`
	);

test('conditions, comparisons and logic', { skip }, () => {
	assert.deepEqual(list('if ($a -ceq 1 -and -not $b) { f }'), [
		'0 condition: $a -ceq 1 -and -not $b => $true',
		'0 condition: $a -ceq 1 -and -not $b => $false',
		'0 comparison: -ceq => -cne',
		'0 number: 1 => 2',
		'0 logic: -and => -or',
		'0 negation: -not  => ',
		'1 statement: f => [void]0'
	]);
	assert.deepEqual(list('$x -lt $y'), [
		'0 return: $x -lt $y => $null',
		'0 comparison: -lt => -le',
		'0 comparison: -lt => -ge'
	]);
});

test('the letters of a case never hide the operator', { skip }, () => {
	const swap = (sign) => list(`$z = $x ${sign} $y`)[0]?.replace(/^.*=> /, '');
	assert.equal(swap('-in'), '-notin');
	assert.equal(swap('-cnotin'), '-cin');
	assert.equal(swap('-contains'), '-notcontains');
	assert.equal(swap('-ccontains'), '-cnotcontains');
	assert.equal(swap('-ine'), '-ieq');
	assert.equal(swap('-is'), '-isnot');
	assert.equal(swap('-IMATCH'), '-inotmatch');
	assert.equal(swap('-bor'), '-band');
	assert.equal(swap('-split'), undefined);
});

test('a loop is never forced to run for ever', { skip }, () => {
	const forced = (source) => list(source).filter((mutant) => mutant.includes('condition'));
	assert.deepEqual(forced('while ($a) { f }'), ['0 condition: $a => $false']);
	assert.deepEqual(forced('do { f } while ($a)'), ['0 condition: $a => $false']);
	assert.deepEqual(forced('do { f } until ($a)'), ['0 condition: $a => $true']);
	assert.deepEqual(forced('for (;;) { f }'), []);
	assert.deepEqual(forced('foreach ($a in $b) { f }'), []);
});

test('the first writing of a name stays, every other one can go', { skip }, () => {
	assert.deepEqual(list('$a = $b; $a = $c; $d.e = $a; $f += $a'), [
		'1 assignment: $a = $c => [void]0',
		'2 assignment: $d.e = $a => [void]0',
		'3 assignment: $f += $a => [void]0',
		'3 arithmetic: += => -='
	]);
	assert.deepEqual(list('function g($a) { $a = $b }'), ['1 assignment: $a = $b => [void]0']);
	assert.deepEqual(list('function g($a) { }; $a = $b'), [], 'a parameter stays in its function');
	assert.deepEqual(list('$i++'), ['0 assignment: $i++ => [void]0', '0 arithmetic: ++ => --']);
	assert.deepEqual(list('--$i'), ['0 assignment: --$i => [void]0', '0 arithmetic: -- => ++']);
});

test('calls, throws and jumps, and what a function gives back', { skip }, () => {
	assert.deepEqual(list('throw "no"'), [
		'0 statement: throw "no" => [void]0',
		'0 string: "no" => ""'
	]);
	assert.deepEqual(list('[void]$a.B()'), ['0 statement: [void]$a.B() => [void]0']);
	assert.deepEqual(list('$a | f'), ['0 statement: $a | f => [void]0']);
	assert.deepEqual(list('return $a'), ['0 return: $a => $null']);
	assert.deepEqual(list('return $null; $true; return'), ['1 boolean: $true => $false']);
	assert.deepEqual(list('while ($a) { break o; continue }'), [
		'0 condition: $a => $false',
		'1 jump: break => continue',
		'2 jump: continue => break'
	]);
});

test('literals change, but not names, attributes or the words of a log', { skip }, () => {
	assert.deepEqual(list("$a = @{ b = 'c'; 'd' = '' }"), [
		'0 string: \'c\' => ""',
		'0 string: \'d\' => ""',
		'0 string: \'\' => "mutated"'
	]);
	assert.deepEqual(list('$a = -1; $b = 0xFFFFFFFFFL; $c = 1.5; $d = - $a'), [
		'0 number: -1 => 0',
		'1 number: 0xFFFFFFFFFL => 68719476736L',
		'2 number: 1.5 => 2.5',
		'3 sign: - => '
	]);
	assert.deepEqual(list('f word -Name word # $true'), [
		'0 statement: f word -Name word # $true'.replace(' # $true', '') + ' => [void]0'
	]);
	assert.deepEqual(list('Write-Warning "w $a"'), ['0 statement: Write-Warning "w $a" => [void]0']);
	assert.deepEqual(list("param([ValidateSet('a')][Parameter(Mandatory = $true)]$b)"), []);
});

test('a default value belongs to the first statement of its body', { skip }, () => {
	assert.deepEqual(list('function g($a = { f }, $b = 2) { h }'), [
		'1 statement: f => [void]0',
		'2 number: 2 => 3',
		'2 statement: h => [void]0'
	]);
});

test('offsets and lines are those JavaScript reads', { skip }, () => {
	const source = '\uFEFF# 😀\r\n$a = "é\n"\n$b = 5\n';
	const mutants = listPowerShellMutants(source);
	assert.deepEqual(
		mutants.map(({ line, endLine, span }) => [line, endLine, span]),
		[
			[2, 3, [2, 3]],
			[4, 4, [4, 4]]
		]
	);
	for (const { start, end, original } of mutants) assert.equal(source.slice(start, end), original);
});

test('a source that does not parse has no list, and is told apart', { skip }, () => {
	assert.throws(() => listPowerShellMutants('if ('), /the source does not parse/);
	assert.deepEqual(parses(['f', 'if (', '2026-12-30T10:00:00Z', '']), [true, false, false, true]);
	assert.deepEqual(parses([]), []);
});

test('a woven script notes what it runs though a test took the short names', { skip }, () => {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-woven-'));
	try {
		const script = path.join(base, 's.ps1');
		fs.writeFileSync(script, weave('[IO.Directory]::Name\n', `${base}/0-`));
		const types =
			'namespace IO { public class Directory { public static string Name = "double"; } } public class AppDomain { }';
		const command = `Add-Type -TypeDefinition '${types}'; & '${script}'`;
		const run = spawnSync('pwsh', ['-NoProfile', '-Command', command], { encoding: 'utf8' });
		assert.equal(run.stdout.trim(), 'double', run.stderr);
		assert.equal(fs.existsSync(path.join(base, '0-0')), true);
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
});

test('a woven script says the same and notes each statement it ran', { skip }, () => {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), "ergopti-woven-'"));
	try {
		const source = `param($a = 3)
Set-StrictMode -Version Latest
function g($n) { if ($n -gt 1) { 'big' } else { 'small' } }
$x = if ($a -eq 3) { g $a } else { 'other' }
:out foreach ($i in 1, 2) { foreach ($j in 1, 2) { continue out } }
"$x $(g 2) $i$j"
`;
		const script = path.join(base, 's.ps1');
		const run = () =>
			spawnSync('pwsh', ['-NoProfile', '-File', script], { encoding: 'utf8' }).stdout;
		fs.writeFileSync(script, source);
		const plain = run();
		assert.equal(plain.trim(), 'big big 21');
		const woven = weave(source, `${base}/0-`);
		assert.equal(woven.split('\n').length, source.split('\n').length);
		fs.writeFileSync(script, woven);
		assert.equal(run(), plain);
		const seen = fs.readdirSync(base).filter((name) => name.startsWith('0-'));
		// 4 is « small » and 7 is « other », which this run never reaches.
		assert.deepEqual(seen.sort(), [
			'0-0',
			'0-1',
			'0-10',
			'0-11',
			'0-12',
			'0-2',
			'0-3',
			'0-5',
			'0-6',
			'0-8',
			'0-9'
		]);
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
});
