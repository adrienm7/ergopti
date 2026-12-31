// tools/test/mutation/tools/modules/menu-startup-binding.test.js

/**
 * ==============================================================================
 * MODULE: Startup Tray Reader Tests
 * DESCRIPTION:
 * The refusals of menu-native-startup-binding.cjs ({tools.lib}/menu) that the
 * owner routes check leaves out: sources whose braces do not match, a policy list
 * that lies about its length, a generator that writes through a call result, and
 * a locale order that cannot be used.
 *
 * ROOT CAUSE ENCODED:
 * The tray shown before the settings load is built from these files. One of them
 * read halfway would credit rows that the driver never shows.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import Startup from '../../../../lib/menu/menu-native-startup-binding.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { MENU } from '../lib/driver-owners.js';
import { load } from '../lib/load-source.js';

const INPUTS = Startup.startupInputs(repoPaths.REPO_ROOT, MENU);
const rows = (changes) => Startup.nativeStartupRows({ ...INPUTS, ...changes }, 'ahk').size;
const withSource = (name, source) => rows({ sources: { ...INPUTS.sources, [name]: source } });

test('no row is owned when a source has a brace too many or too few', () => {
	assert.equal(rows({}), 4);
	const entry = Startup.keys.entry;
	for (const brace of ['{', '}'])
		assert.equal(withSource(entry, `${INPUTS.sources[entry]}\n${brace}\n`), 0, brace);
	assert.equal(withSource('other.ahk', 'Other() {\n}'), 4);
	assert.equal(withSource('other.ahk', 'Other() {\n'), 0, 'any source given is read whole');
});

test('no row is owned by a policy list that lies about its length', () => {
	const list = (length) =>
		new Proxy([...INPUTS.policy.commands.rows], {
			getOwnPropertyDescriptor: (target, key) => ({
				...Reflect.getOwnPropertyDescriptor(target, key),
				...(key === 'length' && { value: length })
			})
		});
	const policy = (length) => ({ ...INPUTS.policy, commands: { rows: list(length) } });
	assert.equal(rows({ policy: policy(3) }), 4);
	for (const length of [-1, 1.5, '3']) assert.equal(rows({ policy: policy(length) }), 0);
});

test('the generator is judged by the names it writes, wherever it writes them', () => {
	const late = (statement) =>
		Startup.generatorHook(INPUTS.generator.replace(/^build\(\);$/mu, `${statement}\n$&`));
	for (const statement of ['const [, second] = [1, 2];', 'other().first = 1;', 'other.first = 1;'])
		assert.equal(late(statement), true, statement);
	for (const statement of ['shared.first.second = 1;', 'build = other;', 'const build = 1;'])
		assert.equal(late(statement), false, statement);
});

test('the inputs are refused without a usable order of the locales', () => {
	const inputs = (order) => {
		const { readFileSync } = process.getBuiltinModule('node:fs');
		const read = (file, encoding) =>
			String(file).endsWith('locale_order.json')
				? JSON.stringify({ order })
				: readFileSync(file, encoding);
		const { exports } = load(repoPaths.rel('tools.lib', 'menu/menu-native-startup-binding.cjs'), {
			fakes: { 'node:fs': { readFileSync: read } }
		});
		return exports.startupInputs(repoPaths.REPO_ROOT, MENU);
	};
	assert.deepEqual(Object.keys(inputs(['fr', 'en']).locales), ['fr', 'en']);
	for (const order of [undefined, 'en', [], ['en', 'en']])
		assert.throws(() => inputs(order), /Actual startup locale catalogue order is incomplete/);
});
