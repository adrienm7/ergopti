// tools/test/test-ahk-passed-functions.cjs

/**
 * ==============================================================================
 * MODULE: AHK Passed Functions Gate
 * DESCRIPTION:
 * A function given as a value must accept what it is called with. FSMove lost its
 * third argument while the pause's hand-over still gave three: AutoHotkey refused the
 * call at run time only, a catch took it for a file error, and every reload of a
 * paused driver started it awake (reload-command, run 52852179288). The tests used a
 * stand-in that took three arguments.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { filesUnder } = require('../lib/drivers/driver-files.cjs');
const { abs } = require('#paths');
const { wrongCalls } = require('./lib/ahk-passed-functions.cjs');

const judge = (...sources) =>
	wrongCalls(sources.map((source, index) => ({ path: `${index}.ahk`, source })));

const MOVE = 'Move(From, To) {\n\treturn 1\n}\n';
const ZERO = 'Zero() => 0\n';

const caught = [
	[
		'too many, as the lost pause',
		MOVE,
		'H(Fn) {\n\tFn.Call(1, 2, false)\n}\nG() {\n\tH(Move)\n}\n'
	],
	['too few', MOVE, 'H(Fn) {\n\tFn.Call(1)\n}\nG() {\n\tH(Move)\n}\n'],
	[
		'a call on several lines',
		MOVE,
		'H(A, Fn) {\n\tFn.Call(1,\n\t\t2,\n\t\t3)\n}\nG() {\n\tH(1,\n\t\tMove)\n}\n'
	],
	['what Bind adds', MOVE, 'H(Fn) {\n\tFn.Call(1)\n}\nG() {\n\tH(Move.Bind(1, 2))\n}\n'],
	[
		'a function handed on',
		MOVE,
		'H(Fn) {\n\tFn.Call()\n}\nK(Fn) {\n\tH(Fn)\n}\nG() {\n\tK(Move)\n}\n'
	],
	['an arrow', 'H(Fn) {\n\tFn.Call(1)\n}\nG() {\n\tH(() => 0)\n}\n'],
	['a function of one line', ZERO, 'H(Fn) => Fn.Call(1)\nG() {\n\tH(Zero)\n}\n']
];
for (const [label, ...sources] of caught)
	assert.equal(judge(...sources).wrong.length, 1, `caught: ${label}`);
assert.match(
	judge(caught[0][1], caught[0][2]).wrong[0],
	/^1\.ahk:5 gives Move to H, which calls it with 3 argument\(s\) \(1\.ahk:2\); it takes 2$/,
	'a fault names both places'
);

const accepted = [
	['the right count', MOVE, 'H(Fn) {\n\tFn.Call(1, 2)\n}\nG() {\n\tH(Move)\n}\n'],
	['a comma inside a text', MOVE, 'H(Fn) {\n\tFn.Call("a, b", 2)\n}\nG() {\n\tH(Move)\n}\n'],
	['an optional argument', 'M(A, B := 0) {\n}\n', 'H(Fn) {\n\tFn.Call(1)\n}\nG() {\n\tH(M)\n}\n'],
	['any number', 'M(*) {\n}\n', 'H(Fn) {\n\tFn.Call(1, 2, 3)\n}\nG() {\n\tH(M)\n}\n'],
	['a hole of Bind', MOVE, 'H(Fn) {\n\tFn.Call(1)\n}\nG() {\n\tH(Move.Bind(, 2))\n}\n'],
	[
		'a count chosen by a parameter',
		MOVE,
		'H(Fn, Both) {\n\tBoth ? Fn.Call(1, 2) : Fn.Call(1)\n}\nG() {\n\tH(Move, true)\n}\n'
	],
	[
		'a local of the same name',
		MOVE,
		'H(Fn) {\n\tFn.Call()\n}\nG() {\n\tMove := () => 0\n\tH(Move)\n}\n'
	],
	[
		'a parameter written again',
		MOVE,
		'H(Fn) {\n\tFn := Other()\n\tFn.Call()\n}\nG() {\n\tH(Move)\n}\n'
	],
	['a spread array', MOVE, 'H(Fn, List) {\n\tFn.Call(List*)\n}\nG() {\n\tH(Move, [])\n}\n'],
	['a comment', MOVE, 'H(Fn) {\n\t; Fn.Call(1)\n}\nG() {\n\tH(Move)\n}\n']
];
for (const [label, ...sources] of accepted)
	assert.deepEqual(judge(...sources).wrong, [], `accepted: ${label}`);

// Every system's folder: the shared one holds AutoHotkey files of the driver too.
const systems = path.dirname(abs('ergoptia.windows'));
const files = filesUnder(systems, (name) => name === 'tests')
	.filter((file) => file.endsWith('.ahk'))
	.map((file) => ({
		path: path.relative(systems, file).split(path.sep).join('/'),
		source: fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '')
	}));
const { wrong, judged } = wrongCalls(files);
assert.ok(judged > 300, `only ${judged} functions given as a value were judged`);
assert.deepEqual(wrong, [], `these calls fail when they run:\n${wrong.join('\n')}`);

console.log(
	`OK: ${judged} function(s) given as a value in ${files.length} files accept what they are called with.`
);
