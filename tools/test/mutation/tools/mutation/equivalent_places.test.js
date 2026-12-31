// tools/test/mutation/tools/mutation/equivalent_places.test.js

/**
 * ==============================================================================
 * MODULE: Checking the Places of the Equivalents
 * DESCRIPTION:
 * The command refuses an entry that names no change of the present sources and one
 * whose number moved, and never records a moved number unless told it was judged.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import equivalentPlaces from '../../../../mutation/equivalent_places.cjs';
import places from '../../../../mutation/places.cjs';
import { CONFIG, openShop } from '../mutation-verdicts/lib/shop-repository.js';

const { checkPlaces, listerState } = equivalentPlaces;
const { digest } = places;
const skip = process.platform === 'win32' && 'the sandbox copy needs a POSIX host';
const RECORD = repoPaths.expand('{tools}/mutation/places/shop.json');
const SOURCE = 'shop.lua';

const refusals = (...names) =>
	`${names.map((name) => `if not ${name} then\n\treturn false\nend`).join('\n\n')}\n`;
const refusal = (occurrence) => ({
	file: SOURCE,
	source: 'return false',
	original: 'false',
	replacement: 'true',
	...(occurrence && { occurrence }),
	reason: 'Nothing of this module reads the answer of this refusal.'
});
const named = `shop: %s ${SOURCE}: false -> true in « return false »: `;
const line = (kind, text) => named.replace('%s', kind) + text;
const counts = (refused, listed, written) =>
	`${refused} refused, ${listed} file(s) listed, ${written} record(s) written`;

/** Gives some work a repository of one Lua source, its check and its record. */
function inShop(work) {
	const shop = openShop();
	const run = (...options) =>
		spawnSync(
			process.execPath,
			[repoPaths.expand('{tools}/mutation/equivalent_places.cjs'), ...options],
			{ cwd: shop.root, encoding: 'utf8' }
		);
	const check = (...options) => {
		const { status, stdout, stderr } = run(...options, CONFIG);
		assert.equal(stderr, '');
		return { status, lines: stdout.split('\n').slice(0, -1) };
	};
	const list = (...numbers) => shop.list(numbers.map(refusal), [SOURCE]);
	try {
		shop.write(SOURCE, refusals('ready', 'open', 'known'));
		return work({ shop, run, check, list, record: () => shop.read(RECORD) });
	} finally {
		shop.dispose();
	}
}

test(
	'a number is refused until its place is recorded, then its file is not listed again',
	{ skip },
	() =>
		inShop(({ shop, check, list, record }) => {
			list(3, 2);
			const unknown = line('NOT RECORDED', 'its place is not recorded');
			assert.deepEqual(check(), { status: 1, lines: [unknown, counts(1, 1, 0)] });
			assert.deepEqual(check('--write'), { status: 0, lines: [counts(0, 1, 1)] });
			assert.match(record(), /"seen": "[0-9a-f]{16}"/);
			assert.match(record(), /: "2,3 [0-9a-f]{18}"/);
			assert.deepEqual(check(), { status: 0, lines: [counts(0, 0, 0)] });
			assert.deepEqual(check('--write').lines, [counts(0, 0, 0)], 'an equal record is left alone');
			shop.write(SOURCE, `${refusals('ready', 'open', 'known')}print(1)\n`);
			assert.deepEqual(check(), { status: 0, lines: [counts(0, 1, 0)] });
		})
);

test(
	'a moved number is refused with where it went, and only its correction is recorded',
	{ skip },
	() =>
		inShop(({ shop, check, list, record }) => {
			shop.write(SOURCE, refusals('ready', 'open', 'known', 'last'));
			list(3, 4);
			check('--write');
			const before = record();
			shop.write(SOURCE, refusals('open', 'known', 'last'));
			const moved = line('MOVED', '3 is 2 now, 4 is 3 now');
			assert.deepEqual(check(), { status: 1, lines: [moved, counts(1, 1, 0)] });
			assert.deepEqual(check('--write'), { status: 1, lines: [moved, counts(1, 1, 0)] });
			assert.equal(record(), before);
			list(2, 3);
			assert.deepEqual(check(), { status: 0, lines: [counts(0, 1, 0)] });
			assert.deepEqual(check('--write'), { status: 0, lines: [counts(0, 1, 1)] });
			assert.deepEqual(check(), { status: 0, lines: [counts(0, 0, 0)] });
		})
);

test('a place that is gone is told, and --judged records the numbers as they stand', { skip }, () =>
	inShop(({ shop, check, list }) => {
		list(2);
		check('--write');
		shop.write(SOURCE, refusals('ready', 'known'));
		const gone = line('MOVED', '2 is gone or not to be told from its neighbors');
		assert.deepEqual(check('--write'), { status: 1, lines: [gone, counts(1, 1, 0)] });
		assert.deepEqual(check('--write', '--judged'), { status: 0, lines: [counts(0, 1, 1)] });
		assert.deepEqual(check(), { status: 0, lines: [counts(0, 0, 0)] });
	})
);

test('an entry that names no change is refused, and nothing records it', { skip }, () =>
	inShop(({ shop, check, list }) => {
		list(4);
		const beyond = line('NAMES NOTHING', '4 of 3');
		assert.deepEqual(check('--write', '--judged'), { status: 1, lines: [beyond, counts(1, 1, 0)] });
		assert.equal(fs.existsSync(path.join(shop.root, RECORD)), false);
		shop.write(SOURCE, 'return true\n');
		list(undefined);
		const absent = line('NAMES NOTHING', 'no such change');
		assert.deepEqual(check(), { status: 1, lines: [absent, counts(1, 1, 0)] });
	})
);

test('two entries for one change are refused, and nothing records them', { skip }, () =>
	inShop(({ shop, check, list }) => {
		list(1, 3, 3, 1);
		const twice = line('NAMED TWICE', 'occurrence 3, 1');
		assert.deepEqual(check('--write', '--judged'), { status: 1, lines: [twice, counts(1, 1, 0)] });
		assert.equal(fs.existsSync(path.join(shop.root, RECORD)), false);
		list(3, 3);
		assert.equal(check().lines[0], line('NAMED TWICE', 'occurrence 3'));
		shop.write(SOURCE, refusals('ready'));
		const unnumbered = line('NAMED TWICE', 'without a number');
		list(undefined, undefined);
		assert.deepEqual(check(), { status: 1, lines: [unnumbered, counts(1, 1, 0)] });
		list(1, undefined);
		assert.equal(check('--write').lines[0], unnumbered);
	})
);

test('an entry without a number is checked for its change alone', { skip }, () =>
	inShop(({ shop, check, list, record }) => {
		shop.write(SOURCE, refusals('ready'));
		list(undefined);
		assert.deepEqual(check('--write'), { status: 0, lines: [counts(0, 1, 1)] });
		assert.deepEqual(Object.values(JSON.parse(record()).files)[0].places, {});
	})
);

test('another number in the list is read though its source is the same', { skip }, () =>
	inShop(({ check, list }) => {
		list(1);
		check('--write');
		list(2);
		const unknown = line('NOT RECORDED', 'its place is not recorded');
		assert.deepEqual(check(), { status: 1, lines: [unknown, counts(1, 1, 0)] });
	})
);

test('without a name, every configuration of the modules folder is checked', { skip }, () =>
	inShop(({ shop, run, list }) => {
		list(2);
		const modules = repoPaths.expand('{tools}/mutation/modules');
		fs.rmSync(path.join(shop.root, modules), { recursive: true });
		fs.mkdirSync(path.join(shop.root, modules));
		shop.write(`${modules}/first.mutation.json`, shop.read(CONFIG));
		shop.write(`${modules}/second.mutation.json`, shop.read(CONFIG));
		shop.write(`${modules}/other.json`, 'not a configuration');
		const { status, stdout } = run();
		assert.equal(status, 1);
		assert.deepEqual(stdout.match(/^\w+(?=: NOT RECORDED)/gm), ['first', 'second']);
		assert.match(stdout, /\n2 refused, 2 file\(s\) listed, 0 record\(s\) written\n$/);
	})
);

test('a caller that asks for nothing more gets a check, never a record', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-places-'));
	try {
		const source = path.join(folder, SOURCE);
		const config = path.join(folder, CONFIG);
		const file = path.relative(repoPaths.REPO_ROOT, source).replaceAll(path.sep, '/');
		const records = path.join(folder, 'records');
		const ask = (options) => checkPlaces({ configs: [config], records, ...options });
		fs.writeFileSync(source, refusals('ready', 'open', 'known', 'last'));
		fs.writeFileSync(config, JSON.stringify({ equivalents: [{ ...refusal(4), file }] }));
		assert.equal(ask().faults.length, 1);
		assert.equal(fs.existsSync(records), false);
		assert.deepEqual(ask({ write: true }), { faults: [], listed: 1, written: 1 });
		fs.writeFileSync(source, refusals('open', 'known', 'last'));
		const refused = ask({ write: true });
		assert.equal(refused.written, 0);
		assert.match(refused.faults[0], /MOVED .*: 4 is 3 now$/);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

test('each lister decides for its own languages', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-listers-'));
	const TEXT = ['.lua', '.ahk'];
	const GO = ['.go'];
	const decides = {
		'mutants.cjs': TEXT,
		'ahk-syntax.cjs': TEXT,
		'tokens.cjs': [...TEXT, '.sh'],
		'shell-mutants.cjs': ['.sh'],
		'node-mutants.cjs': ['.cjs', '.mjs', '.js'],
		'python_mutants.py': ['.py'],
		'powershell_mutants.cjs': ['.ps1'],
		'powershell_mutants.ps1': ['.ps1'],
		'go/main.go': GO,
		'go/module.go': GO,
		'go/operators.go': GO,
		'go/weave.go': GO
	};
	const languages = [...new Set(Object.values(decides).flat())];
	const states = () => languages.map((extension) => listerState(extension, folder));
	try {
		fs.mkdirSync(path.join(folder, 'go'));
		for (const file of Object.keys(decides)) fs.writeFileSync(path.join(folder, file), 'text');
		// A record written before must still match: the state is that of the text.
		assert.equal(listerState('.py', folder), digest(['text'], 16));
		for (const [file, expected] of Object.entries(decides)) {
			const before = states();
			fs.appendFileSync(path.join(folder, file), 'more');
			const after = states();
			const changed = languages.filter((_, index) => before[index] !== after[index]);
			assert.deepEqual(changed.sort(), [...expected].sort(), file);
		}
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

test('a change of the lister makes the file be listed again', { skip }, () =>
	inShop(({ shop, check, list }) => {
		list(1);
		check('--write');
		const lister = repoPaths.expand('{tools}/mutation/tokens.cjs');
		shop.write(lister, `${shop.read(lister)}\n`);
		assert.deepEqual(check(), { status: 0, lines: [counts(0, 1, 0)] });
	})
);

test(
	'a long change is cut, a removal is named, and an unknown option stops the command',
	{ skip },
	() =>
		inShop(({ shop, run, check }) => {
			const call = `print("${'x'.repeat(90)}",\n\t2)`;
			shop.write(SOURCE, `${call}\n`);
			const entry = { ...refusal(2), source: call.split('\n')[0], original: call, replacement: '' };
			shop.list([entry], [SOURCE]);
			const cut = call.split('\n')[0].slice(0, 70);
			assert.equal(
				check().lines[0],
				`shop: NAMES NOTHING ${SOURCE}: ${cut} -> (removed) in « ${cut} »: 2 of 0`
			);
			const short = 'print(1,\n\t\t2)';
			shop.write(SOURCE, `${short}\n`);
			shop.list([{ ...entry, source: 'print(1,', original: short }], [SOURCE]);
			assert.match(check().lines[0], /: print\(1, 2\) -> \(removed\) in « print\(1, »: 2 of 0$/);
			const refused = run('--wrote', CONFIG);
			assert.equal(refused.status, 1);
			assert.match(refused.stderr, /unknown option --wrote/);
		})
);
