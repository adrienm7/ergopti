// tools/test/mutation/tools/maintainer-live/list-one-problem.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Exactly One Of Something
 * DESCRIPTION:
 * One error, one problem or one other driver is as bad as several, a title may
 * not repeat the brand, and a refusal is awaited for its whole delay.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import products from '../../../../lib/product/identifiers.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { runCheck } from './lib/expect.cjs';

const detailOf = async (id, options) => (await runCheck(id, options)).verdict.detail;
const ONE = ['[ERROR] only'];
const LOGGED = 'the log holds an error: [ERROR] only';

test('a single logged error fails the reload click and the AI checks', async () => {
	const join = await detailOf('reload-click-joins', {
		script: {
			quiesce: () => ({ pid: 2, reloaded: true }),
			logs: ['Reload requested by', 'joined the reload in flight'],
			errors: ONE
		}
	});
	assert.equal(join, LOGGED);
	const ai = await detailOf('ai-off-inert', {
		processes: () => [],
		script: {
			logs: ['the system refused them'],
			errors: ONE,
			run: {
				ai_state: 'enabled=0 await=1 navslot=0 scans=0',
				ai_hotkey_refused: 'settled=1 await=1 notified=1',
				info: 'pid=1'
			}
		}
	});
	assert.equal(ai, LOGGED);
});

test('one inert choice wrong in one ordering is enough', async () => {
	const inert = 'No effect  [checked]  [disabled]';
	const detail = await detailOf('number-row-inert-choice', {
		script: (name) => {
			const digits = name.includes('digits');
			const wanted = digits ? 'Digits first' : 'Symbols first';
			const edges = digits ? 'three edge keys' : `three edge keys ${inert}`;
			return { run: { rows: `${wanted} ${inert} | ${edges}` } };
		}
	});
	assert.equal(
		detail,
		'digits: the edge-keys choice reads "three edge keys", expected ticked, gr' +
			'eyed and suffixed'
	);
});

test('one other driver keeps CapsWord from being judged', async () => {
	const { verdict } = await runCheck('capsword-auto-off', { pids: [8] });
	assert.equal(verdict.state, 'NOT EXECUTED');
});

test('a title repeating the brand is refused even when it is the catalogue one', async () => {
	const brand = products.app.display_name;
	const readFileSync = (file, encoding) => {
		const text = fs.readFileSync(file, encoding);
		if (!String(file).endsWith('en.json')) return text;
		const catalogue = JSON.parse(text);
		catalogue['dialog.unused_keys.title'] = `${brand} again`;
		return JSON.stringify(catalogue);
	};
	const detail = await detailOf('window-titles', {
		stubs: { fs: { ...fs, readFileSync } },
		script: { run: { window_titles: `unused=${brand} — ${brand} again api=x` } }
	});
	assert.equal(detail, 'unused: the brand is not shown once');
});

test('a refused AI hotkey is awaited in the log for eight seconds', async () => {
	const { lines } = await runCheck('ai-off-inert', {
		processes: () => [],
		script: {
			run: { ai_state: 'enabled=0 await=1 navslot=0 scans=0', info: 'pid=1' }
		}
	});
	assert.ok(lines.includes('sleep 250 x32'), lines.join('\n'));
});

test('one family alone logging an error is enough to fail', async () => {
	let sessions = 0;
	const { samples } = JSON.parse(
		fs.readFileSync(
			repoPaths.abs('ergoptia.shared', 'tests', 'corpus', 'hotstrings', 'family_samples.json'),
			'utf8'
		)
	);
	const family = samples.filter((sample) => sample.family === 'autocorrection');
	const detail = await detailOf('autocorrection-family-alone', {
		script: (name) => {
			const alone = name.replace(/^family-/, '');
			const first = (sessions += 1) === 1;
			let typed = '';
			return {
				errors: first ? ONE : [],
				type: (lines) => {
					typed = lines.find(([kind]) => kind === 'text')[1];
				},
				run: {
					hse_buffer: () => {
						const sample = family.find((one) => one.buffer === typed);
						return `buffer=${sample.section === alone ? sample.expected.replacement : typed}`;
					}
				}
			};
		}
	});
	assert.equal(detail, `${family[0].section}: the log holds [ERROR] only`);
});
