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
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { CONFIG, openShop } from '../mutation-verdicts/lib/shop-repository.js';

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
			const refused = run('--wrote', CONFIG);
			assert.equal(refused.status, 1);
			assert.match(refused.stderr, /unknown option --wrote/);
		})
);
