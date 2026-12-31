// tools/test/mutation/tools/structure/repin.test.js

/**
 * ==============================================================================
 * MODULE: Pins That Follow The File They Name
 * DESCRIPTION:
 * A step moves and rewrites files whose SHA-256 other files hold. Each pin must
 * follow its file, no other value may change, and a pin nobody can attribute
 * stops the step instead of being guessed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import {
	changedPairs,
	deriveAll,
	repin,
	requalificationSection
} from '../../../../audit/structure/repin.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { plant, sha256 } from '../lib/structure-tree.cjs';

const HISTORY = repoPaths.rel('docs.audits', 'old.md');
const none = { derived: [], requalify: [] };

test('the changed files are paired with their new place, from the list of moves alone', (t) => {
	const repo = plant(t, { a: 'a\n', gone: 'g\n', left: 'l\n', link: 'x\n', same: 's\n' });
	repo.write('a', 'changed\n');
	repo.move('left', 'right');
	repo.git('rm', '-q', 'gone');
	fs.rmSync(repo.at('link'));
	fs.symlinkSync('a', repo.at('link'));
	repo.write('born', 'b\n');
	repo.git('add', '-A');
	const moves = new Map([['left', 'right']]);
	assert.deepEqual(changedPairs(repo.root, 'HEAD', moves), [
		['a', 'a'],
		['gone', null],
		['left', 'right'],
		['link', 'link']
	]);
	assert.deepEqual(changedPairs(repo.root, 'HEAD').at(2), ['left', null]);
});

test('every pin of a changed file follows it, and is reported once per file', (t) => {
	const repo = plant(t, {
		'é/a.txt': 'alpha\n',
		'b.txt': 'beta\n',
		'same.txt': 'same\n',
		'pins.txt': `${sha256('alpha\n')} ${sha256('beta\n')} ${sha256('same\n')} ${'0'.repeat(64)}\n`,
		'glued.txt': `x${sha256('alpha\n')}\n`,
		[HISTORY]: sha256('alpha\n')
	});
	repo.write('é/a.txt', 'alpha 2\n');
	repo.move('b.txt', 'c/b.txt', 'beta 2\n');
	const edits = repin({ root: repo.root, moves: new Map([['b.txt', 'c/b.txt']]), ...none });
	const [a, b] = [sha256('alpha 2\n'), sha256('beta 2\n')];
	assert.equal(repo.read('pins.txt'), `${a} ${b} ${sha256('same\n')} ${'0'.repeat(64)}\n`);
	assert.equal(repo.read('glued.txt'), `x${sha256('alpha\n')}\n`, 'part of a longer word');
	assert.equal(repo.read(HISTORY), sha256('alpha\n'), 'history keeps its hashes');
	assert.deepEqual(edits, [
		{
			file: 'pins.txt',
			pins: [
				[sha256('alpha\n'), a],
				[sha256('beta\n'), b]
			]
		}
	]);
});

test('the pins of an earlier commit are followed from that commit', (t) => {
	const repo = plant(t, { a: 'one\n', pin: `${sha256('one\n')}\n` });
	repo.write('a', 'two\n');
	repo.commit('step');
	assert.deepEqual(repin({ root: repo.root, ...none }), []);
	assert.equal(repin({ root: repo.root, base: 'HEAD~1', ...none }).length, 1);
	assert.equal(repo.read('pin'), `${sha256('two\n')}\n`);
});

test('a new file is read too, a link, a deleted file and a binary file are not', (t) => {
	const old = sha256('one\n');
	const text = (zeroAt) => Buffer.from(`${old}\n`.padEnd(zeroAt, ' ') + '\0');
	const repo = plant(t, {
		a: 'one\n',
		'gone.txt': `${old}\n`,
		'binary.bin': text(8191),
		'late.txt': text(8192),
		'early.bin': `\0${old}\n`
	});
	repo.write('a', 'two\n');
	repo.write('new.txt', `${old}\n`);
	fs.writeFileSync(repo.at('.git/outside'), `${old}\n`);
	fs.symlinkSync('.git/outside', repo.at('link.txt'));
	fs.rmSync(repo.at('gone.txt'));
	const edits = repin({ root: repo.root, ...none });
	assert.deepEqual(edits.map(({ file }) => file).sort(), ['late.txt', 'new.txt']);
	assert.equal(repo.read('.git/outside'), `${old}\n`);
	assert.ok(!repo.has('gone.txt'));
});

test('two files equal before the step and different after it stop it only when pinned', (t) => {
	const twins = { x: 'same\n', y: 'same\n' };
	const pinned = plant(t, { ...twins, pin: `${sha256('same\n')}\n` });
	const free = plant(t, { ...twins, z: 'z\n', pin: `${sha256('z\n')}\n` });
	const alike = plant(t, { ...twins, pin: `${sha256('same\n')}\n` });
	for (const repo of [pinned, free]) {
		repo.write('x', 'one\n');
		repo.write('y', 'two\n');
	}
	assert.throws(() => repin({ root: pinned.root, ...none }), /pin pins [0-9a-f]{64}, shared by/);
	free.write('z', 'z 2\n');
	assert.equal(repin({ root: free.root, ...none }).length, 1);
	for (const file of ['x', 'y']) alike.write(file, 'both\n');
	repin({ root: alike.root, ...none });
	assert.equal(alike.read('pin'), `${sha256('both\n')}\n`);
});

/** A file, then `length` files each pinning the one before. */
function chain(t, length) {
	const files = { f00: 'one\n' };
	for (let i = 1; i <= length; i++) {
		const [name, last] = [i, i - 1].map((n) => `f${String(n).padStart(2, '0')}`);
		files[name] = `${sha256(files[last])}\n`;
	}
	const repo = plant(t, files);
	repo.write('f00', 'two\n');
	return repo;
}

test('a chain of nine pins settles, a longer one or a loop is refused', (t) => {
	const repo = chain(t, 9);
	assert.equal(repin({ root: repo.root, ...none }).length, 9);
	assert.equal(repo.read('f09'), `${sha256(repo.read('f08'))}\n`);
	const long = chain(t, 10);
	assert.throws(() => repin({ root: long.root, ...none }), /do not settle after 10 rounds/);
});

test('a check says what is stale and writes nothing', (t) => {
	const repo = chain(t, 2);
	const before = repo.read('f01');
	assert.deepEqual(
		repin({ root: repo.root, write: false, ...none }).map(({ file }) => file),
		['f01']
	);
	assert.equal(repo.read('f01'), before);
});

test('a pin follows its file through the later rounds of one step', (t) => {
	const repo = plant(t, { a: 'one\n', b: 'b\n', pin: `${sha256('one\n')}\n` });
	const history = {};
	for (const text of ['two\n', 'three\n', 'four\n']) {
		repo.write('a', text);
		repin({ root: repo.root, history, ...none });
		assert.equal(repo.read('pin'), `${sha256(text)}\n`);
	}
	assert.deepEqual(history, { a: ['two\n', 'three\n', 'four\n'].map(sha256) });
	// Back to its first bytes: what the earlier rounds wrote goes back with it.
	repo.write('a', 'one\n');
	repo.write('b', 'b 2\n');
	repin({ root: repo.root, history: { a: [sha256('four\n')] }, ...none });
	assert.equal(repo.read('pin'), `${sha256('four\n')}\n`, 'an unchanged file is not compared');
});

test('a value two files held in earlier rounds is refused', (t) => {
	const repo = plant(t, { a: 'a\n', b: 'b\n', pin: 'none\n' });
	repo.write('a', 'a 2\n');
	repo.write('b', 'b 2\n');
	repo.write('pin', `${sha256('was\n')}\n`);
	const history = () => ({ a: [sha256('was\n')], b: [sha256('was\n')] });
	assert.throws(() => repin({ root: repo.root, history: history(), ...none }), /shared by files/);
	repo.write('b', 'a 2\n');
	repin({ root: repo.root, history: history(), ...none });
	assert.equal(repo.read('pin'), `${sha256('a 2\n')}\n`);
});

test('a file of the base Git cannot give back stops the step', (t) => {
	const repo = plant(t, { a: 'a\n' });
	repo.git('update-index', '--add', '--cacheinfo', `160000,${'1'.repeat(40)},sub`);
	repo.git('commit', '-q', '-m', 'sub');
	repo.git('update-index', '--cacheinfo', `160000,${'2'.repeat(40)},sub`);
	assert.throws(() => repin({ root: repo.root, ...none }), /repin: HEAD:sub cannot be read/);
});

test('an immutable receipt is re-pinned only as a named requalification', (t) => {
	const repo = plant(t, {
		a: 'a\n',
		b: 'b\n',
		frame: `${sha256('a\n')} ${sha256('b\n')}\n`,
		other: `${sha256('a\n')}\n`
	});
	repo.move('a', 'x/a', 'a 2\n');
	repo.write('b', 'b 2\n');
	const requalifications = ['left by an earlier run'];
	const requalify = [{ file: 'frame' }];
	repin({
		root: repo.root,
		moves: new Map([['a', 'x/a']]),
		derived: [],
		requalify,
		requalifications
	});
	const pins = [
		{ file: 'frame', from: sha256('a\n'), to: sha256('a 2\n'), oldPath: 'a', newPath: 'x/a' },
		{ file: 'frame', from: sha256('b\n'), to: sha256('b 2\n'), oldPath: 'b', newPath: 'b' }
	];
	assert.deepEqual(requalifications, pins);
	assert.equal(
		requalificationSection(requalifications),
		[
			'Requalification of the immutable Windows cohort receipts (to confirm',
			'on the real Windows PC):',
			`- frame: ${pins[0].from} -> ${pins[0].to} (a -> x/a)`,
			`- frame: ${pins[1].from} -> ${pins[1].to} (b rewritten in place)`
		].join('\n')
	);
	assert.equal(requalificationSection([]), '');
});

test('a receipt naming a file the step removed stops it, another holder does not', (t) => {
	const files = { gone: 'g\n', twin: 'g\n', frame: `${sha256('g\n')}\n` };
	const repo = plant(t, files);
	const requalify = [{ file: 'frame' }];
	repo.git('rm', '-q', 'gone');
	const run = (more) => repin({ root: repo.root, derived: [], requalify, ...more });
	assert.throws(run, /frame pins [0-9a-f]{64} of gone, which the step removed/);
	assert.deepEqual(run({ requalify: [] }), []);
	// Moved according to the list, but absent from its new place: removed too.
	assert.throws(() => run({ moves: new Map([['gone', 'nowhere']]) }), /which the step removed/);
	// A file with the same bytes went somewhere: the pin follows that one.
	repo.write('twin', 'g 2\n');
	assert.equal(run().length, 1);
});

const upper = (source) => sha256(source.toUpperCase());
const entry = { file: 'holder', source: 'origin', derive: upper };

test('a derived pin is computed again from its source', (t) => {
	const repo = plant(t, { origin: 'a\n', holder: `${upper('a\n')} ${upper('a\n')}\n`, b: 'b\n' });
	const derivedBefore = deriveAll({ root: repo.root, entries: [entry], pinned: true });
	assert.deepEqual(derivedBefore, { holder: upper('a\n') });
	const run = (more) => repin({ root: repo.root, derived: [entry], derivedBefore, ...more });
	assert.deepEqual(run(), [], 'an unchanged source changes nothing');
	repo.move('holder', 'x/holder');
	repo.write('origin', 'c\n');
	const moves = new Map([['holder', 'x/holder']]);
	assert.equal(run({ moves, write: false }).length, 1);
	assert.equal(repo.read('x/holder'), `${upper('a\n')} ${upper('a\n')}\n`);
	assert.throws(
		() => run({ moves, requalify: [{ file: 'x/holder' }] }),
		/x\/holder is requalified, not re-derived/
	);
	assert.throws(() => run({ moves, derivedBefore: {} }), /no pre-step value of the derived pin/);
	assert.deepEqual(run({ moves }), [{ file: 'x/holder', pins: [[upper('a\n'), upper('c\n')]] }]);
	assert.equal(repo.read('x/holder'), `${upper('c\n')} ${upper('c\n')}\n`);
	repo.write('x/holder', 'nothing\n');
	assert.throws(() => run({ moves }), /x\/holder lost its pin [0-9a-f]{64}/);
});

test('one holder may pin a file and a derived value', (t) => {
	const repo = plant(t, { origin: 'a\n', holder: `${upper('a\n')} ${sha256('a\n')}\n` });
	const derivedBefore = deriveAll({ root: repo.root, entries: [entry] });
	repo.write('origin', 'c\n');
	assert.deepEqual(repin({ root: repo.root, derived: [entry], derivedBefore }), [
		{
			file: 'holder',
			pins: [
				[sha256('a\n'), sha256('c\n')],
				[upper('a\n'), upper('c\n')]
			]
		}
	]);
});

test('a derivation gets the source, the holder, a loader and the source path', (t) => {
	const repo = plant(t, { origin: 's\n', holder: 'h\n', 'lib/x.cjs': 'module.exports = 7;\n' });
	let given;
	const derive = (source, holder, lib, sourcePath) => {
		given = [source, holder, lib('lib/x.cjs'), sourcePath];
		return 'h';
	};
	deriveAll({ root: repo.root, entries: [{ ...entry, derive }], pinned: true });
	assert.deepEqual(given, ['s\n', 'h\n', 7, repo.at('origin')]);
	assert.throws(
		() => deriveAll({ root: repo.root, entries: [{ ...entry, derive: () => null }] }),
		/holder cannot be derived from origin/
	);
	const wrong = { root: repo.root, entries: [{ ...entry, derive: () => 'z' }] };
	assert.deepEqual(deriveAll(wrong), { holder: 'z' });
	assert.throws(() => deriveAll({ ...wrong, pinned: true }), /no longer reproduces its pin/);
});

test('a file an earlier step moved is found through the committed move map', (t) => {
	const map = repoPaths.rel('docs', 'design', 'structure-plan', 'move-map.tsv');
	const repo = plant(t, {
		[map]:
			'old\tnew\tstep\nw/origin\tx/origin\tS01\nw/holder\tx/holder\tS02\nw/lost\tx/lost\tS03\n',
		'x/origin': 'a\n',
		'y/holder': `${upper('a\n')}\n`
	});
	const entries = [{ ...entry, source: 'w/origin', file: 'w/holder' }];
	// The step under way moved the holder once more.
	const moves = new Map([['x/holder', 'y/holder']]);
	assert.deepEqual(deriveAll({ root: repo.root, entries, moves, pinned: true }), {
		'x/holder': upper('a\n')
	});
	for (const source of ['w/lost', 'w/never'])
		assert.throws(
			() => deriveAll({ root: repo.root, entries: [{ ...entry, source, file: 'x/origin' }] }),
			new RegExp(`derived pin names a missing file ${source}$`)
		);
});

test('a file moved as it was changes no pin and asks for no requalification', (t) => {
	const repo = plant(t, { a: 'a\n', frame: `${sha256('a\n')}\n` });
	repo.move('a', 'x/a');
	const requalifications = [];
	const history = {};
	const moves = new Map([['a', 'x/a']]);
	const requalify = [{ file: 'frame' }];
	const edits = repin({
		root: repo.root,
		moves,
		derived: [],
		requalify,
		requalifications,
		history
	});
	assert.deepEqual([edits, requalifications, history], [[], [], {}]);
});

test('without the values recorded before the step, no derived pin is touched', (t) => {
	const repo = plant(t, { origin: 'a\n', holder: `${upper('a\n')}\n` });
	repo.write('origin', 'c\n');
	assert.deepEqual(repin({ root: repo.root, derived: [entry], requalify: [] }), []);
	assert.equal(repo.read('holder'), `${upper('a\n')}\n`);
});

test('a pin of a file that holds a derived pin follows it too', (t) => {
	const holder = `${upper('a\n')}\n`;
	const repo = plant(t, { origin: 'a\n', holder, pin: `${sha256(holder)}\n` });
	const derivedBefore = deriveAll({ root: repo.root, entries: [entry] });
	repo.write('origin', 'c\n');
	repin({ root: repo.root, derived: [entry], derivedBefore });
	assert.equal(repo.read('pin'), `${sha256(`${upper('c\n')}\n`)}\n`);
});
