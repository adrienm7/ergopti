// tools/test/mutation/tools/mutation-lanes/c_mutants.test.js

/**
 * ==============================================================================
 * MODULE: C Mutant List
 * DESCRIPTION:
 * Which mutants a C source has. They come from the compiler's own tree, so what
 * a macro hides, what another system compiles and what a comment or a string
 * says must be told apart.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { listCMutants } from '../../../../mutation/c_mutants.cjs';
import { write } from './lib/repository.js';

const skip = spawnSync('clang', ['--version']).error && 'needs clang';

/** The mutants of some files' first one, as « line operator: original => replacement ». */
function listed(files, args = []) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-c-')));
	try {
		write(root, files);
		const [[file, source]] = Object.entries(files);
		const unit = Object.keys(files).at(-1).endsWith('.c') ? Object.keys(files).at(-1) : file;
		const found = listCMutants(source, file, root, () => ({ unit, args }));
		for (const { start, end, original } of found) assert.equal(source.slice(start, end), original);
		return found.map((m) => `${m.line} ${m.operator}: ${m.original} => ${m.replacement}`);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** The mutants of one function's body, on line 1. */
const body = (text, before = '') =>
	listed({ 'a.c': `${before}int f(int a, int b) { ${text} }` }).map((line) => line.slice(2));

test('conditions, comparisons and logic', { skip }, () => {
	assert.deepEqual(body('if (a < b && !a) b = 2; return 0;'), [
		'condition: a < b && !a => 1',
		'condition: a < b && !a => 0',
		'comparison: < => <=',
		'comparison: < => >=',
		'logic: && => ||',
		'negation: ! => ',
		'statement: b = 2 => ',
		'number: 2 => 3',
		'number: 0 => 1'
	]);
	assert.deepEqual(body('return a == b ? a : b;'), [
		'condition: a == b => 1',
		'condition: a == b => 0',
		'return: a == b ? a : b => 0',
		'comparison: == => !='
	]);
});

test('a loop is only forced to end, and a jump goes', { skip }, () => {
	assert.deepEqual(body('while (a) { --a; continue; } do b++; while (a > b); return a;'), [
		'condition: a => 0',
		'arithmetic: -- => ++',
		'statement: --a => ',
		'jump: continue => ',
		'statement: b++ => ',
		'arithmetic: ++ => --',
		'condition: a > b => 0',
		'comparison: > => >=',
		'comparison: > => <=',
		'return: a => 0'
	]);
	assert.deepEqual(body('for (;;) { break; } for (; a >= b;) f(a, b); return 0;'), [
		'jump: break => ',
		'condition: a >= b => 0',
		'comparison: >= => >',
		'comparison: >= => <',
		'statement: f(a, b) => ',
		'number: 0 => 1'
	]);
});

test('arithmetic, bits and literals', { skip }, () => {
	assert.deepEqual(body('a += b % 0x0F; a <<= 010; return -a | ~b;'), [
		'statement: a += b % 0x0F => ',
		'arithmetic: += => -=',
		'arithmetic: % => *',
		'number: 0x0F => 0x10',
		'statement: a <<= 010 => ',
		'bits: <<= => >>=',
		'number: 010 => 011',
		'sign: - => ',
		'return: -a | ~b => 0',
		'bits: | => &',
		'bits: ~ => '
	]);
	const strings = 'int g(const char *t); ';
	assert.deepEqual(
		body(`(void)g("a, b < c"); return g("") + '<' + 7u;`, strings).filter((line) =>
			/string|char|num/.test(line)
		),
		[
			'string: "a, b < c" => ""',
			'string: "" => "mutated"',
			"character: '<' => ('<' + 1)",
			'number: 7u => 8u'
		]
	);
});

test('a macro keeps its own text; its arguments and what surrounds it do not', { skip }, () => {
	const macros =
		'#define LIMIT 4\n#define TWICE(x) ((x) + (x))\n#define YES true\n#include <stdbool.h>\n';
	const found = listed({
		'a.c': `${macros}bool f(int a) {\n	if (TWICE(a * 2) /* > */ > (LIMIT)) return true;\n	return YES;\n}\n`
	});
	assert.deepEqual(found, [
		'6 condition: TWICE(a * 2) /* > */ > (LIMIT) => 1',
		'6 condition: TWICE(a * 2) /* > */ > (LIMIT) => 0',
		'6 arithmetic: * => /',
		'6 number: 2 => 3',
		'6 comparison: > => >=',
		'6 comparison: > => <=',
		'6 boolean: true => false',
		'7 return: YES => 0'
	]);
});

test('what a function reads from a « #define » stands on no line that runs', { skip }, () => {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-c-')));
	const source = [
		'#define NAME "a"',
		'int g(const char *);',
		'#define ASK(x) g((x))',
		'int f(void) { return ASK(NAME) + ASK("b"); }'
	].join('\n');
	try {
		write(root, { 'a.c': source });
		const texts = listCMutants(source, 'a.c', root, () => ({ unit: 'a.c', args: [] }));
		assert.deepEqual(
			texts.filter((m) => m.operator === 'string').map((m) => [m.line, m.original, m.global]),
			[
				[1, '"a"', true],
				[4, '"b"', false]
			]
		);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
});

test('a returned structure is emptied with its own type', { skip }, () => {
	const found = listed({ 'a.c': 'typedef struct { int x; } P;\nP f(P p) { return p; }\n' });
	assert.deepEqual(found, ['2 return: p => (P){0}']);
});

test('only the file itself, compiled as the release does', { skip }, () => {
	const header = 'static inline int g(int a) { return a + 1; }\n';
	const source =
		'#include "g.h"\n#ifdef SHIPPED\nint f(void) { return 5; }\n#else\nint f(void) { return 6; }\n#endif\n_Static_assert(4 > 3, "x");\n';
	assert.deepEqual(listed({ 'a.c': source, 'g.h': header }, ['-DSHIPPED']), [
		'3 return: 5 => 0',
		'3 number: 5 => 6'
	]);
	assert.deepEqual(listed({ 'g.h': header, 'a.c': source }), [
		'1 return: a + 1 => 0',
		'1 arithmetic: + => -',
		'1 number: 1 => 2'
	]);
});

test(
	'offsets count characters, not bytes, and a constant stands outside any function',
	{ skip },
	() => {
		const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-c-'));
		try {
			const source =
				'/* « été » */\nstatic const int LIMIT = 3;\nint f(void) { return LIMIT - 1; }\n';
			write(root, { 'a.c': source });
			const found = listCMutants(source, 'a.c', fs.realpathSync(root), () => ({
				unit: 'a.c',
				args: []
			}));
			assert.deepEqual(
				found.map(({ start, end, line, global }) => [source.slice(start, end), line, global]),
				[
					['3', 2, true],
					['LIMIT - 1', 3, false],
					['-', 3, false],
					['1', 3, false]
				]
			);
		} finally {
			fs.rmSync(root, { recursive: true, force: true });
		}
	}
);

test('a source clang refuses, or nobody said how to compile, stops the run', { skip }, () => {
	assert.throws(() => listed({ 'a.c': 'int f( {' }), /clang cannot read a\.c/);
	assert.throws(() => listCMutants('', 'nowhere/a.c'), /does not say how the release compiles it/);
});
