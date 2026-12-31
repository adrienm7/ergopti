// tools/test/mutation/tools/mutation-verdicts/cache.test.js

/**
 * ==============================================================================
 * MODULE: Mutation Cache Between Runs
 * DESCRIPTION:
 * What one run judged, the next reads back, from a file of its own per
 * configuration, whatever its size and however the run that wrote it ended.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import cacheModule from '../../../../mutation/cache.cjs';

const { openCache } = cacheModule;

/** Runs a case in a folder of its own. */
function inFolder(body) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-cache-test-'));
	try {
		body(folder);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

const onlyFile = (folder) => {
	const names = fs.readdirSync(folder);
	assert.equal(names.length, 1);
	return path.join(folder, names[0]);
};
const rowsOf = (folder) =>
	fs
		.readFileSync(onlyFile(folder), 'utf8')
		.split('\n')
		.filter((line) => line !== '')
		.map((line) => JSON.parse(line));

test('a folder that is missing is made, with its parents', () => {
	inFolder((folder) => {
		const deep = path.join(folder, 'a', 'b');
		const cache = openCache(deep, 'x');
		assert.equal(fs.existsSync(deep), true);
		assert.equal(cache.get('k'), undefined);
		assert.deepEqual(fs.readdirSync(deep), []);
	});
});

test('each name keeps its own rows, under a file named by 16 hexadecimals', () => {
	inFolder((folder) => {
		openCache(folder, 'one').set('k', 1);
		openCache(folder, 'two').set('k', 2);
		assert.equal(openCache(folder, 'one').get('k'), 1);
		assert.equal(openCache(folder, 'two').get('k'), 2);
		const names = fs.readdirSync(folder);
		assert.equal(names.length, 2);
		for (const name of names) assert.match(name, /^[0-9a-f]{16}\.jsonl$/);
	});
});

test('what was set is read back, at once and by the next run, the last one winning', () => {
	inFolder((folder) => {
		const cache = openCache(folder, 'x');
		cache.set('k', { list: [1] });
		cache.set('k', { list: [2] });
		assert.deepEqual(cache.get('k'), { list: [2] });
		assert.deepEqual(openCache(folder, 'x').get('k'), { list: [2] });
	});
});

test('a verdict is read back with its tests, at once and by the next run', () => {
	inFolder((folder) => {
		const cache = openCache(folder, 'x');
		const tests = [
			['a.lua', '1'],
			['b.lua', '2']
		];
		cache.judged('k', 'survived', tests);
		const expected = { state: 'survived', tests };
		assert.deepEqual(cache.get('k'), expected);
		assert.deepEqual(openCache(folder, 'x').get('k'), expected);
	});
});

test('a test in a given state is written once, however many verdicts name it', () => {
	inFolder((folder) => {
		const cache = openCache(folder, 'x');
		cache.judged('one', 'killed', [['a.lua', '1']]);
		cache.judged('two', 'killed', [['a.lua', '1']]);
		cache.judged('three', 'killed', [['a.lua', '2']]);
		const judges = rowsOf(folder).filter((row) => row.judge);
		assert.deepEqual(
			judges.map((row) => row.judge),
			[
				['a.lua', '1'],
				['a.lua', '2']
			]
		);
		const verdict = rowsOf(folder).find((row) => row.key === 'two').value;
		assert.equal(verdict.judges.length, 1);
		assert.match(verdict.judges[0], /^[0-9a-f]{16}$/);
	});
});

test('a test already written by an earlier run is not written again', () => {
	inFolder((folder) => {
		openCache(folder, 'x').judged('one', 'killed', [['a.lua', '1']]);
		openCache(folder, 'x').judged('two', 'killed', [['a.lua', '1']]);
		assert.equal(rowsOf(folder).filter((row) => row.judge).length, 1);
	});
});

test('the two parts of a test are told apart', () => {
	inFolder((folder) => {
		const cache = openCache(folder, 'x');
		cache.judged('one', 'killed', [['ab', 'c']]);
		cache.judged('two', 'killed', [['a', 'bc']]);
		assert.deepEqual(openCache(folder, 'x').get('one').tests, [['ab', 'c']]);
		assert.deepEqual(openCache(folder, 'x').get('two').tests, [['a', 'bc']]);
	});
});

test('a verdict whose test was never written is judged again', () => {
	inFolder((folder) => {
		openCache(folder, 'x').judged('k', 'killed', [['a.lua', '1']]);
		const file = onlyFile(folder);
		const lines = fs.readFileSync(file, 'utf8').split('\n');
		fs.writeFileSync(file, lines.filter((line) => !line.includes('"judge"')).join('\n'));
		assert.equal(openCache(folder, 'x').get('k'), undefined);
	});
});

test('rows of an older tool hold their tests in full', () => {
	inFolder((folder) => {
		openCache(folder, 'x').set('seed', 1);
		const old = { state: 'survived', tests: [['a.lua', '1']] };
		const covered = { green: ['u'] };
		const rows = [
			{ key: 'old', value: old },
			{ key: 'covered', value: covered },
			{ key: 'tests only', value: { tests: ['u'] } }
		];
		fs.appendFileSync(onlyFile(folder), rows.map((row) => `${JSON.stringify(row)}\n`).join(''));
		const cache = openCache(folder, 'x');
		assert.deepEqual(cache.get('old'), old);
		assert.deepEqual(cache.get('covered'), covered);
		assert.deepEqual(cache.get('tests only'), { tests: ['u'] });
	});
});

test('a row a killed run left unfinished is ignored and the next starts on its own line', () => {
	inFolder((folder) => {
		openCache(folder, 'x').set('whole', 1);
		const file = onlyFile(folder);
		fs.appendFileSync(file, '{"key":"cut","va');
		const cache = openCache(folder, 'x');
		assert.equal(cache.get('whole'), 1);
		assert.equal(cache.get('cut'), undefined);
		cache.set('next', 2);
		assert.equal(openCache(folder, 'x').get('next'), 2);
		assert.equal(openCache(folder, 'x').get('whole'), 1);
	});
});

test('a file ending on a whole line is left as it is', () => {
	inFolder((folder) => {
		openCache(folder, 'x').set('k', 1);
		const before = fs.readFileSync(onlyFile(folder), 'utf8');
		openCache(folder, 'x');
		assert.equal(fs.readFileSync(onlyFile(folder), 'utf8'), before);
	});
});

test('a character cut between two pieces of a large file is read whole', () => {
	inFolder((folder) => {
		const cache = openCache(folder, 'x');
		// Three bytes each, so a piece of a megabyte ends inside one of them.
		const long = '€'.repeat(800000);
		cache.set('long', long);
		cache.set('after', 'é');
		const again = openCache(folder, 'x');
		assert.equal(again.get('long'), long);
		assert.equal(again.get('after'), 'é');
	});
});

test('a cache path that cannot be read is an error, not an empty cache', () => {
	inFolder((folder) => {
		openCache(folder, 'x').set('k', 1);
		const file = onlyFile(folder);
		fs.rmSync(file);
		fs.mkdirSync(file);
		assert.throws(() => openCache(folder, 'x'), /EISDIR/);
	});
});

test('a test named by several verdicts is held once in memory', () => {
	inFolder((folder) => {
		openCache(folder, 'x').set('seed', 1);
		const old = { state: 'survived', tests: [['a.lua', '1']] };
		const rows = ['one', 'two'].map((key) => `${JSON.stringify({ key, value: old })}\n`);
		fs.appendFileSync(onlyFile(folder), rows.join(''));
		const cache = openCache(folder, 'x');
		assert.strictEqual(cache.get('one').tests[0], cache.get('two').tests[0]);
		cache.judged('three', 'killed', [['a.lua', '1']]);
		assert.strictEqual(cache.get('three').tests[0], cache.get('one').tests[0]);
	});
});

test('a file one byte past a piece is read to its last character', () => {
	inFolder((folder) => {
		openCache(folder, 'x').set('k', '');
		const file = onlyFile(folder);
		const missing = (1 << 20) + 1 - fs.statSync(file).size;
		fs.rmSync(file);
		openCache(folder, 'x').set('k', 'x'.repeat(missing));
		assert.equal(fs.statSync(file).size, (1 << 20) + 1);
		// The case means something only if a piece is one megabyte: a larger one
		// would read the file at once and never meet the boundary it is named for.
		const reads = [];
		const readSync = fs.readSync;
		fs.readSync = (...args) => {
			const read = readSync(...args);
			reads.push(read);
			return read;
		};
		try {
			openCache(folder, 'x');
		} finally {
			fs.readSync = readSync;
		}
		assert.deepEqual(reads, [1 << 20, 1, 0]);
		assert.equal(fs.statSync(file).size, (1 << 20) + 1, 'no line was taken for unfinished');
	});
});

const noDescriptors = !fs.existsSync('/proc/self/fd') && 'open files are counted through /proc';

test('reading a cache leaves no file open', { skip: noDescriptors }, () => {
	inFolder((folder) => {
		openCache(folder, 'x').set('k', 1);
		const open = () => fs.readdirSync('/proc/self/fd').length;
		const before = open();
		for (let index = 0; index < 20; index++) openCache(folder, 'x');
		assert.equal(open(), before);
	});
});

const FORMER = 'f'.repeat(64);
const NOW = 'e'.repeat(64);

test('what was kept under the former name of a state is read under its new one', () => {
	inFolder((folder) => {
		const before = openCache(folder, 'x');
		before.judged('m1', 'killed', [['a', FORMER]], { file: 'a', test: 't' }, true);
		before.judged('m2', 'killed', [
			['a', FORMER],
			['b', 'other']
		]);
		before.judged('m3', 'killed', [['b', 'other']]);
		before.set(`coverage:a:${FORMER}:one`, { of: 1 });
		before.set('list', ['t']);
		const rows = rowsOf(folder).length;
		const moved = openCache(folder, 'x');
		moved.carry(new Map([[FORMER, NOW], [NOW, NOW]])); // prettier-ignore
		assert.equal(rowsOf(folder).length, rows + 1, 'one row says it, whatever was kept');
		for (const cache of [moved, openCache(folder, 'x')]) {
			const { tests, ...rest } = cache.get('m1');
			assert.deepEqual(tests, [['a', NOW]]);
			assert.deepEqual(rest, {
				state: 'killed',
				killer: { file: 'a', test: 't' },
				confirmed: true
			});
			assert.deepEqual(cache.get('m2').tests, [['a', NOW], ['b', 'other']]); // prettier-ignore
			assert.deepEqual(cache.get('m3').tests, [['b', 'other']]);
			assert.deepEqual(cache.get(`coverage:a:${NOW}:one`), { of: 1 });
			assert.deepEqual(cache.get('list'), ['t']);
		}
		for (const cache of [moved, openCache(folder, 'x')]) cache.carry(new Map([[FORMER, NOW]]));
		assert.equal(rowsOf(folder).length, rows + 1, 'said once');
	});
});

test('a verdict given after a state was carried over names it in full', () => {
	inFolder((folder) => {
		openCache(folder, 'x').judged('m1', 'killed', [['a', FORMER]]);
		const cache = openCache(folder, 'x');
		cache.carry(new Map([[FORMER, NOW]]));
		cache.judged('m2', 'killed', [['a', NOW]]);
		assert.deepEqual(openCache(folder, 'x').get('m2').tests, [['a', NOW]]);
	});
});

test('what a run kept under the new name is not replaced by what the former one held', () => {
	inFolder((folder) => {
		const cache = openCache(folder, 'x');
		cache.set(`coverage:${FORMER}`, 'old');
		cache.set(`coverage:${NOW}`, 'new');
		cache.carry(new Map([[FORMER, NOW]]));
		for (const one of [cache, openCache(folder, 'x')])
			assert.equal(one.get(`coverage:${NOW}`), 'new');
	});
	// An earlier tool can run again, and write its own name for that state later.
	inFolder((folder) => {
		const cache = openCache(folder, 'x');
		cache.set(`coverage:${NOW}`, 'new');
		cache.set(`coverage:${FORMER}`, 'old');
		cache.carry(new Map([[FORMER, NOW]]));
		assert.equal(cache.get(`coverage:${NOW}`), 'new');
	});
});

test('a state whose name was carried over can be given another one later', () => {
	inFolder((folder) => {
		const later = 'd'.repeat(64);
		const cache = openCache(folder, 'x');
		cache.judged('m1', 'killed', [['a', FORMER]]);
		cache.carry(new Map([[FORMER, NOW]]));
		const next = openCache(folder, 'x');
		next.carry(new Map([[NOW, later]]));
		assert.deepEqual(next.get('m1').tests, [['a', later]]);
	});
});
