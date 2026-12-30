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
import path from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import { stringify } from 'smol-toml';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { runModule, sandbox, toolOf } from './lib/phone-tools.js';

const PACK = pathToFileURL(repoPaths.abs('ergoptia.android', 'tools', 'layout-pack.mjs')).href;
const { writeLayout } = await import(PACK);
const TOUCH = path.join('packages', 'features/touch-keyboard');
const [IOS, ANDROID] = ['ergoptia.ios', 'ergoptia.android'];
const CARRIED = `${IOS}/out/carried`;
const choice = (id, name = id) => ({ id, name });

/** The files both phones share, with these rows on the only page. */
const shared = (rows) => ({
	look: { accents: [], sets: [] },
	shapes: {},
	arrangements: { actions: [choice('enter', 'Entrée')], androidOnly: [], bottom: [] },
	gestures: {
		moves: [{ id: 'up', name: 'Haut', two: 'copy' }],
		actions: [choice('none', 'Nothing'), choice('copy', 'Copier')],
		...{ androidOnly: [], layers: [] }
	},
	'settings/choices': {},
	...{ hotstrings: { families: [] }, emoji: {}, mail: {} },
	'settings/pages': { pages: { main: [{ title: 'A page', rows }] } }
});

/** Runs the tool on these rows of the two phones and of this one. */
async function made(t, { both = [], own = [], argv = [], first = false } = {}) {
	const box = sandbox(t);
	box.plant(`${IOS}/data/settings.toml`, stringify({ pages: [{ rows: own }], skipped: {} }));
	for (const [name, value] of Object.entries(shared(both)))
		box.plant(`${TOUCH}/catalog/common/${name}.json`, value);
	const clipboard = { days: [{ count: 7, name: 'A week' }], kinds: ['text'], usual: 7 };
	box.plant('clipboard.package/catalog/common/clipboard.json', clipboard);
	box.plant('keyboard.package/catalog/common/wrap_symbols/wrap_symbols.json', { groups: [] });
	box.plant(`${ANDROID}/tools/layout-pack.mjs`, `export * from ${JSON.stringify(PACK)};\n`);
	box.plant('hotstrings.catalog/common/magic_key_space.json', '{}');
	box.plant(`${TOUCH}/tests/android/unit/case.json`, '{}');
	box.plant('dictionary.package/tests/common/unit/learned_vectors.json', '{}');
	for (const id of ['ergopti', 'ergol', 'optimot'])
		box.plant(`layouts.registry/${id}/${id}.keylayout`);
	box.plant('dictionary.package/catalog/common/charset.txt', 'abc');
	box.plant('dictionary.package/catalog/languages/context.toml', '');
	if (!first) box.plant(`${CARRIED}/old.txt`, 'old');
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

/** What the Android build leaves, with files that only its own keyboard reads. */
function assets(box) {
	const out = `${ANDROID}/out/assets`;
	const layout = { name: 'One', language: 'fr', rows: {}, dead: {} };
	box.plant(`${out}/layouts/o.txt`, `one\t${writeLayout(layout)}\n`);
	box.plant(`${out}/hotstrings/dates.tsv`);
	box.plant(`${out}/index.json`, [['one', 'One']]);
	const texts = ['scores.tsv', 'emoji-list.txt', 'emoji-words.txt', 'emoji-license.txt'];
	for (const name of ['boards.json', ...texts]) box.plant(`${out}/${name}`);
	box.plant(`${out}/android-only/large.bin`, 'large');
	box.plant(`${ANDROID}/out/cases.tsv`);
}

test('the keyboard carries what it reads, and nothing else the Android build made', async (t) => {
	for (const first of [true, false]) {
		const { error, box } = await made(t, { first });
		assert.equal(error, undefined);
		assert.deepEqual(fs.readdirSync(box.at(CARRIED)).sort(), [
			...['boards.json', 'clipboard.json', 'emoji-license.txt', 'emoji-list.txt'],
			...['emoji-words.txt', 'emoji.json', 'families.json', 'hotstrings', 'index.json'],
			...['layouts', 'magic_key_space.json', 'mail.json', 'scores.tsv', 'settings.json'],
			...['words', 'wraps.json']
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
		await refusal(t, { own: [{ id: 'preview', type: 'slot' }] }),
		'settings.toml: preview is no sound slot'
	);
});

test('the project is written again over the one before', async (t) => {
	const box = sandbox(t);
	box.plant(`${IOS}/project.yml`, 'id: ${APP_ID}\n');
	box.plant(`${IOS}/data/release.json`, { name: '1.2.3', code: 45 });
	box.plant(`${IOS}/out/project.yml`, 'old');
	const { error } = await runModule(t, toolOf('ios', 'make-project.mjs'), {
		fakes: {
			'node:child_process': { execFileSync: () => '' },
			'#paths': { default: box.paths },
			'#products': {
				manifest: {
					reverse_dns: { current: 'org.example' },
					products: { app: { current: { display: 'Shown' } } }
				}
			}
		}
	});
	assert.equal(error, undefined);
	assert.equal(box.read(`${IOS}/out/project.yml`), 'id: org.example.clavier\n');
});
