// tools/test/mutation/tools/build/phone_iphone_data.test.js

/**
 * ==============================================================================
 * MODULE: Data Of The iPhone Keyboard Tests
 * DESCRIPTION:
 * Runs make-resources.mjs and make-project.mjs ({ergoptia.ios}/tools) on a small
 * repository: which files of the Android build go with the keyboard, how its words are
 * made, and which settings are sound at their very limits.
 *
 * ROOT CAUSE ENCODED:
 * The keyboard of an iPhone may hold little memory, and iOS ends one that carries what
 * it never reads. A setting refused by one step too strict stops a build that was right.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import { runModule, sandbox, toolOf } from './lib/phone-tools.js';
import { ANDROID, assets, CARRIED, IOS, plantPhone } from './lib/phone_iphone_box.js';

/** Runs the tool on these rows of the two phones and of this one. */
async function made(t, { both = [], own = [], argv = [], first = false } = {}) {
	const box = sandbox(t);
	plantPhone(box, { both, own, first });
	const calls = [];
	const execFileSync = (program, args, options) => {
		calls.push({ program, args, options });
		if (program === 'node') assets(box);
		if (args.includes('--show-bin-path')) return `${box.at('bin')}\n`;
		if (program.endsWith('vocabulary-image'))
			for (const file of args.slice(-2)) fs.writeFileSync(file, '');
		return '';
	};
	const said = await runModule(t, toolOf('ios', 'make-resources.mjs'), {
		argv,
		fakes: { 'node:child_process': { execFileSync }, '#paths': { default: box.paths } }
	});
	return { ...said, box, calls };
}

test('the keyboard carries what it reads, and nothing else the Android build made', async (t) => {
	for (const first of [true, false]) {
		const { error, box } = await made(t, { first });
		assert.equal(error, undefined);
		assert.deepEqual(fs.readdirSync(box.at(CARRIED)).sort(), [
			...['boards.json', 'braille', 'clipboard.json', 'emoji-license.txt', 'emoji-list.txt'],
			...['emoji-words.txt', 'emoji.json', 'families.json', 'hotstrings', 'index.json'],
			...['layouts', 'magic_key_space.json', 'mail.json', 'scores.tsv', 'settings.json'],
			...['statistics.json', 'typing.json', 'words', 'wraps.json']
		]);
	}
});

test('the words are made by the optimized tool of the dictionary, once for each language', async (t) => {
	const { box, calls } = await made(t);
	const [prepared, built, asked, ...images] = calls;
	assert.deepEqual(prepared.args, [box.at(ANDROID, 'tools', 'make-assets.mjs')]);
	const build = [
		...['build', '-c', 'release', '--package-path', box.at('dictionary.package')],
		...['--scratch-path', box.at(IOS, 'out', 'dictionary')]
	];
	assert.deepEqual(built.args, [...build, '--product', 'vocabulary-image']);
	assert.deepEqual([asked.program, asked.args], ['swift', [...build, '--show-bin-path']]);
	const catalog = (...parts) => box.at('dictionary.package', 'catalog', ...parts);
	const to = (name) => box.at(CARRIED, 'words', name);
	assert.deepEqual(
		images.map(({ args }) => args),
		[
			['fr', 'french'],
			['en', 'english']
		].map(([language, folder]) => [
			catalog('common', 'charset.txt'),
			catalog('common', 'dictionaries', `${language}.txt`),
			catalog('languages', folder, 'context.txt'),
			...[to(`${language}.words`), to(`${language}.tree`)]
		])
	);
	// Its answers are read as texts, and its errors are those of the build.
	for (const { options } of calls)
		assert.deepEqual(options, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'inherit'] });
});

test('a list of the clipboard without counts stays as it is', async (t) => {
	const { box } = await made(t);
	assert.deepEqual(box.json(`${IOS}/out/shared.json`).clipboard, {
		...{ days: [{ id: 7, name: 'A week' }], kinds: ['text'], usual: 7 }
	});
});

const refusal = async (t, options) =>
	(await made(t, { ...options, argv: ['settings'] })).error?.message;

test('a row that names this phone is for it, and one of its own keeps its own words', async (t) => {
	const both = [
		{ id: 'mine', type: 'switch', default: true, platforms: ['ios'] },
		{ id: 'left', type: 'switch', default: true, label: 'Shared' }
	];
	const own = [
		{ id: 'mine', help: 'Why', needs: 'haptics', byKeys: true },
		{ id: 'left', type: 'switch', default: false }
	];
	const { error, box } = await made(t, { both, own });
	assert.equal(error, undefined);
	const [{ platforms: _platforms, ...mine }, left] = box.json(`${CARRIED}/settings.json`).pages[0]
		.rows;
	assert.deepEqual(mine, {
		...{ id: 'mine', type: 'switch', help: 'Why', default: true, needs: 'haptics', byKeys: true }
	});
	assert.deepEqual(left, { id: 'left', type: 'switch', default: false }, 'no label is lent');
	assert.equal(
		await refusal(t, { both, own: own.slice(1) }),
		'settings.toml:\n  mine is shared, but neither used nor skipped'
	);
});

test('an action has its own name in a list, and « none » the name of nothing', async (t) => {
	const { box } = await made(t, { own: [{ each: 'gestures' }] });
	const [two] = box.json(`${CARRIED}/settings.json`).pages[0].rows;
	assert.deepEqual(
		[two.values, two.names],
		[
			['none', 'copy'],
			['Rien', 'Copier']
		]
	);
});

test('a slider may begin at either end, and each thing the keyboard keeps may be forgotten', async (t) => {
	const slider = { type: 'slider', min: 1, max: 9, step: 1 };
	const own = [
		{ id: 'low', ...slider, default: 1 },
		{ id: 'high', ...slider, default: 9 },
		...['words', 'addresses', 'copies'].map((forgets) => ({ id: forgets, type: 'action', forgets }))
	];
	assert.equal(await refusal(t, { own }), undefined);
	assert.equal(
		await refusal(t, { own: [{ id: 'preview', type: 'slot', label: 'Preview' }] }),
		'settings.toml: preview is no sound slot'
	);
});

test('the project is written again over the one before', async (t) => {
	const box = sandbox(t);
	box.plant(`${IOS}/project.yml`, 'id: ${APP_ID}\n');
	box.plant(`${IOS}/data/release.json`, { name: '1.2.3', code: 45 });
	box.plant(`${IOS}/out/project.yml`, 'old');
	const manifest = {
		reverse_dns: { current: 'org.example' },
		products: { app: { current: { display: 'Shown', asset_stem: 'shown' } } }
	};
	const names = await runModule(t, toolOf('ios', 'app-names.mjs'), {
		env: { GITHUB_RUN_NUMBER: '' },
		fakes: { '#paths': { default: box.paths }, '#products': { default: { manifest } } }
	});
	const { error } = await runModule(t, toolOf('ios', 'make-project.mjs'), {
		fakes: {
			'node:child_process': { execFileSync: () => '' },
			'#paths': { default: box.paths },
			'./app-names.mjs': names.module,
			'./make-icon.mjs': { ICON: 'Icon', writeIcon: async () => {} }
		}
	});
	assert.equal(error, undefined);
	assert.equal(box.read(`${IOS}/out/project.yml`), 'id: org.example.clavier\n');
});
