// tools/test/mutation/tools/maintainer-live/list-guards.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, The List And Its Preconditions
 * DESCRIPTION:
 * What --list shows a person, identifiers being unique, and the checks that say
 * « not executed » when the shipped data they type has moved.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { assertVerdict } from './lib/expect.cjs';
import worldModule from './lib/world.cjs';
import journals from './lib/journal-text.cjs';

const { makeWorld } = worldModule;
const { expandJournal, keptJournal } = journals;
const LIST = path.join(import.meta.dirname, 'lib', 'journals', 'list.txt');

test('each check is listed once, under the title a person reads', () => {
	const world = makeWorld();
	try {
		const lines = [
			'# The identifier and title of every check, as --list prints them',
			...world.list.CHECKS.map((check) => `${check.id}  ${check.title}`)
		].map((line) => line.replace(/\bgr[ae]y/g, 'dim'));
		if (process.env.WRITE_JOURNALS) fs.writeFileSync(LIST, keptJournal(`${lines.join('\n')}\n`));
		assert.deepEqual(lines, expandJournal(fs.readFileSync(LIST, 'utf8')).split('\n').slice(0, -1));
		const ids = world.list.CHECKS.map((check) => check.id);
		assert.equal(new Set(ids).size, ids.length);
		assert.ok(world.list.CHECKS.every((check) => typeof check.run === 'function'));
	} finally {
		world.dispose();
	}
});

/**
 * A world whose shipped hotstring `file` is bent by `change` once the modules
 * are loaded: the other check files read their own rules while they load.
 */
function moved(file, change) {
	let bent = false;
	const readFileSync = (name, encoding) => {
		const text = fs.readFileSync(name, encoding);
		return bent && String(name).replaceAll('\\', '/').endsWith(`/catalogue/${file}`)
			? change(text)
			: text;
	};
	const world = makeWorld({ stubs: { fs: { ...fs, readFileSync } } });
	bent = true;
	return world;
}
const without = (trigger) => (text) => text.replace(new RegExp(`^"${trigger}" = .*$`, 'm'), '');
const rewritten = (trigger) => (text) =>
	text.replace(new RegExp(`^("${trigger}" = .*output = ")`, 'm'), '$1moved ');

const ASA = 'autocorrection.toml';
const SRU = 'french/autocorrection.toml';
const STAR = 'french/magickey.toml';
const NO_ASA = 'the shipped autocorrection data no longer holds asa -> ASA';
const NO_SRU = 'the shipped French autocorrection no longer holds sru -> sur';
const NO_BRAND = 'the shipped autocorrection no longer holds facebook -> Facebook';
const NO_PAIR = 'the shipped data no longer holds asa -> ASA and c★ -> c’est';

for (const [id, file, trigger, detail, changes] of [
	['asa-space-fast', ASA, 'asa', NO_ASA, [without, rewritten]],
	['personal-priority-and-left', SRU, 'sru', NO_SRU, [without, rewritten]],
	['backspace-undo-hosts', SRU, 'sru', NO_SRU, [without, rewritten]],
	['cascade-fb-item-50', ASA, 'facebook', NO_BRAND, [without, rewritten]],
	['hotstring-preview-boundaries', ASA, 'asa', NO_PAIR, [without]],
	['hotstring-preview-boundaries', STAR, 'c★', NO_PAIR, [without]],
	['backspace-restore-rules', ASA, 'asa', NO_PAIR, [without, rewritten]],
	['backspace-restore-rules', STAR, 'c★', NO_PAIR, [without]]
])
	for (const change of changes)
		test(`${id} is not executed with ${trigger} ${change.name}`, async () => {
			const world = moved(file, change(trigger));
			try {
				assert.deepEqual({ ...(await world.run(id)) }, { state: 'NOT EXECUTED', detail });
				assert.equal(world.sessions.length, 0);
			} finally {
				world.dispose();
			}
		});

/** The family corpus holding only `count` autocorrection samples. */
const families = (count) => {
	let left = count;
	return {
		stubs: {
			fs: {
				...fs,
				readFileSync: (name, encoding) => {
					const text = fs.readFileSync(name, encoding);
					if (!String(name).endsWith('family_samples.json')) return text;
					const data = JSON.parse(text);
					left = count;
					data.samples = data.samples.filter(
						(sample) => sample.family === 'autocorrection' && left-- > 0
					);
					return JSON.stringify(data);
				}
			}
		}
	};
};

test('fewer than three autocorrection samples cannot show a family alone', async () => {
	await assertVerdict(
		'autocorrection-family-alone',
		families(2),
		'FAIL',
		'only 2 autocorrection samples'
	);
});

test('three samples are enough, and one problem alone fails the check', async () => {
	const world = makeWorld({
		...families(3),
		script: { errors: ['[ERROR] one'] }
	});
	try {
		const verdict = await world.run('autocorrection-family-alone');
		assert.equal(verdict.state, 'FAIL');
		assert.equal(world.sessions.length, 3);
	} finally {
		world.dispose();
	}
});
