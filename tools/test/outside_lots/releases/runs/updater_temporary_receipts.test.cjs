// tools/test/outside_lots/releases/runs/updater_temporary_receipts.test.cjs

/**
 * ==============================================================================
 * MODULE: Updater Temporary Receipts Test
 * DESCRIPTION:
 * The evidence of the temporary files is one plain file that stays as it was read, and
 * the five conflicts it counts are each settled whole; the command counts nothing else.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { linux } = require('../../support/native_run_world.cjs');
const {
	CLEANED,
	HEAD,
	RECEIPTS,
	REFUSED,
	RUNNER
} = require('../../support/updater_temporary_world.cjs');

test(
	'the command counts a receipt, or runs one family',
	{ skip: process.platform !== 'linux' },
	() => {
		const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-temporary-evidence-'));
		const at = (name) => path.join(folder, name);
		const command = (...words) => {
			const env = { ...process.env, ERGOPTI_MANAGED_NATIVE_EXPECTED_HEAD: '' };
			const answer = spawnSync(process.execPath, [RUNNER, ...words], { encoding: 'utf8', env });
			return [answer.status, answer.stdout, answer.stderr];
		};
		const [cleanup, ownership, allocation] = RECEIPTS.map((line) => `${line}\n`);
		try {
			fs.writeFileSync(at('ownership'), cleanup + ownership);
			fs.writeFileSync(at('allocation'), cleanup + allocation);
			fs.symlinkSync(at('ownership'), at('link'));
			fs.writeFileSync(at('long'), (cleanup + ownership).padEnd(4097));
			for (const [family, name, count] of [
				['namespace', 'ownership', 5],
				['ownership', 'ownership', 24],
				['allocation', 'allocation', 24]
			])
				assert.deepEqual(command('--evidence', family, at(name), HEAD), [0, `${count}\n`, '']);
			const refused = [1, '', '[FAIL] Temporary updater evidence refused.\n'];
			for (const words of [
				['allocation', at('ownership'), HEAD],
				['ownership', at('ownership'), 'b'.repeat(40)],
				['ownership', at('ownership'), HEAD, 'more'],
				['ownership', at('link'), HEAD],
				['ownership', at('long'), HEAD],
				['ownership', at('none'), HEAD],
				['ownership', folder, HEAD]
			])
				assert.deepEqual(command('--evidence', ...words), refused, words.join(' '));
			const wrong = [1, '', '[FAIL] Temporary updater native arguments refused.\n'];
			for (const words of [
				['--fixture'],
				['--other', 'ownership'],
				['--fixture', 'ownership', 'more'],
				['x']
			])
				assert.deepEqual(command(...words), wrong, words.join(' '));
			for (const words of [[], ['--fixture', 'ownership']]) {
				const [status, stdout, stderr] = command(...words);
				assert.deepEqual([status, stdout], [1, '']);
				assert.match(stderr, /^\[FAIL\] Linux updater temporary native source-admission: /);
			}
		} finally {
			fs.rmSync(folder, { recursive: true, force: true });
		}
	}
);

linux('the evidence is one plain file that stays as it was read', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-temporary-facts-'));
	const at = (name) => path.join(folder, name);
	const [cleanup, ownership] = RECEIPTS.map((line) => `${line}\n`);
	fs.writeFileSync(at('log'), cleanup + ownership);
	/** Counts the log while its facts change between its two looks at it. */
	const count = (change) => {
		fs.writeFileSync(
			at('change.cjs'),
			`const fs = require('node:fs');
const { lstatSync } = fs;
let seen = 0;
fs.lstatSync = (name, ...rest) => {
	const fact = lstatSync(name, ...rest);
	if (name !== ${JSON.stringify(at('log'))}) return fact;
	seen += 1;
	const made = Object.assign(Object.create(Object.getPrototypeOf(fact)), fact);
	(${change})(made, seen);
	return made;
};
`
		);
		const words = [
			'--require',
			at('change.cjs'),
			RUNNER,
			'--evidence',
			'ownership',
			at('log'),
			HEAD
		];
		return spawnSync(process.execPath, words, { encoding: 'utf8' }).stdout;
	};
	try {
		assert.equal(count('() => {}'), '24\n');
		for (const field of ['dev', 'ino', 'size', 'mode', 'uid', 'nlink'])
			assert.equal(count(`(fact, seen) => { if (seen === 2) fact.${field} += 1n; }`), '', field);
		assert.equal(count('(fact, seen) => { if (seen === 2) fact.isFile = () => false; }'), '');
		assert.equal(count('(fact) => { fact.size += 1n; }'), '', 'all of it was read');
		assert.equal(count('(fact) => { fact.isFile = () => false; }'), '');
		fs.writeFileSync(at('other'), `${ownership}${cleanup}`);
		const { evidenceCount } = require(RUNNER);
		const text = cleanup + ownership;
		assert.equal(evidenceCount('namespace', text, HEAD), 5);
		for (const [family, words, head] of [
			['namespace', ownership + cleanup, HEAD],
			['namespace', cleanup, HEAD],
			['other', text, HEAD],
			['toString', text, HEAD],
			['ownership', text.replaceAll(HEAD, 'undefined'), undefined],
			['ownership', text.replaceAll(HEAD, `${HEAD}a`), `${HEAD}a`],
			['ownership', text.replaceAll(HEAD, `x${HEAD}`), `x${HEAD}`]
		])
			assert.throws(() => evidenceCount(family, words, head), { message: REFUSED });
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

test('only the five conflicts, each settled, give credit', () => {
	const { namespaceReceipt } = require(RUNNER);
	const told = (row) =>
		namespaceReceipt({
			status: 0,
			signal: null,
			error: null,
			stdout: typeof row === 'string' ? row : `${JSON.stringify(row)}\n`,
			stderr: ''
		});
	const good = JSON.parse(CLEANED);
	assert.equal(told(good), true);
	for (const field of ['schema_version', 'state', 'passed', 'failed', 'skipped', 'fixture_debt'])
		assert.equal(told({ ...good, [field]: 9 }), false, field);
	const [first, ...others] = good.cases;
	for (const row of [
		{ ...good, native_owner_debt: 1 },
		{ ...good, more: 1 },
		{ ...good, cases: {} },
		{ ...good, cases: others },
		{ ...good, cases: [...good.cases, first] },
		{ ...good, cases: [null, ...others] },
		{ ...good, cases: [[], ...others] },
		{ ...good, cases: ['x', ...others] },
		{ ...good, cases: [{ ...first, more: 1 }, ...others] },
		...Object.keys(first).map((field) => ({
			...good,
			cases: [{ ...first, [field]: 'other' }, ...others]
		})),
		null,
		7,
		[],
		`${CLEANED}\n`,
		CLEANED.trimEnd(),
		`{\n${CLEANED.slice(1)}`,
		'text\n'
	])
		assert.equal(told(row), false, JSON.stringify(row));
	assert.equal(namespaceReceipt({ status: 0, signal: null, stdout: 7, stderr: '' }), false);
});
