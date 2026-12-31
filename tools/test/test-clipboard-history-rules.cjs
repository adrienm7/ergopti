// tools/test/test-clipboard-history-rules.cjs

/**
 * ==============================================================================
 * MODULE: Clipboard History — Reading Rules
 * DESCRIPTION:
 * Replays history_vectors.json through the rules of the shared page, in the
 * context the page runs them in: kinds, parts, links, and what each search of a
 * story finds. What a story keeps comes from the shared Lua rules, so the two
 * halves of the history are proven together. The translated patterns are also
 * compared with the engine's own look-behind over many texts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { test } = require('node:test');
const repoPaths = require('../lib/repo-paths.cjs');

const RULES = ['patterns', 'kinds', 'links', 'search'];
const data = JSON.parse(
	fs.readFileSync(repoPaths.abs('clipboard.package', 'catalog', 'common', 'clipboard.json'), 'utf8')
);
const vectors = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('clipboard.package', 'tests', 'common', 'unit', 'history_vectors.json'),
		'utf8'
	)
);

const page = vm.createContext({});
for (const name of RULES)
	vm.runInContext(
		fs.readFileSync(
			repoPaths.abs('clipboard.package', 'src', 'web', 'clipboard_history', 'rules', `${name}.js`),
			'utf8'
		),
		page,
		{ filename: `${name}.js` }
	);

const kinds = page.ClipboardKinds.open(data);
const clean = page.ClipboardLinks.open(data);
/** A value of the page's context as one of this one. */
const plain = (value) => JSON.parse(JSON.stringify(value));

test('the phones start from the settings the computers start from, but for those the vectors name', () => {
	const MEGABYTE = 1024 * 1024;
	const pages = JSON.parse(
		fs.readFileSync(
			repoPaths.abs(
				'packages',
				'features',
				'touch-keyboard',
				'catalog',
				'common',
				'settings',
				'pages.json'
			),
			'utf8'
		)
	).pages;
	const phone = {};
	JSON.stringify(pages, (_key, value) => {
		if (value?.id?.startsWith?.('clip') && 'default' in value) phone[value.id] = value.default;
		return value;
	});
	const { settings, phone_settings: own } = vectors;
	for (const [id, value] of Object.entries(own)) assert.notEqual(value, settings[id], id);
	assert.deepEqual(
		{
			days: phone.clipDays,
			longest: phone.clipLongest,
			most: phone.clipMost,
			heaviest: phone.clipWeight,
			codeMinutes: phone.clipCodes,
			sensitiveMinutes: phone.clipSensitive,
			private: phone.clipPrivate,
			pictures: phone.clipPictures,
			pictureCount: phone.clipPicturesMost,
			pictureDays: phone.clipPicturesDays,
			pictureSize: phone.clipPicturesEach * MEGABYTE,
			pictureTotal: phone.clipPicturesTotal * MEGABYTE
		},
		{ ...settings, ...own }
	);
});

test('each text is of the kind the vectors say', () => {
	assert.ok(vectors.kinds.length > 20);
	for (const { text, kind } of vectors.kinds)
		assert.equal(kinds.kindOf(text), kind, JSON.stringify(text));
});

test('each text holds the parts the vectors say', () => {
	assert.ok(vectors.parts.length > 10);
	for (const { text, parts } of vectors.parts)
		assert.deepEqual(plain(kinds.partsOf(text)), parts, JSON.stringify(text));
	assert.deepEqual(plain(kinds.partsOf(`12,50 € ${'a'.repeat(data.partsUpTo)}`)), []);
});

test('each link is cleaned as the vectors say', () => {
	assert.ok(vectors.links.length > 10);
	for (const { text, clean: expected } of vectors.links) assert.equal(clean(text), expected, text);
});

test('a translated pattern finds what the engine finds with its look-behinds', () => {
	const java = (pattern) => {
		const flags = pattern.startsWith('(?i)') ? 'gi' : 'g';
		return new RegExp(pattern.replace(/^\(\?i\)/, ''), flags);
	};
	const pieces = [
		'code ',
		'votre code : ',
		'4821',
		'123 456',
		' est votre',
		'12/05/2026',
		'.',
		',',
		'-'
	];
	pieces.push(
		'0612345678',
		'+33 6 12 34 56 78',
		'12,50 €',
		'a@b.fr',
		'\n',
		' ',
		'x',
		'3 mai 2026',
		'#'
	);
	const texts = [...vectors.parts, ...vectors.kinds, ...vectors.links].map(({ text }) => text);
	for (const a of pieces) for (const b of pieces) for (const c of pieces) texts.push(a + b + c);
	let found = 0;
	for (const { kind, pattern } of data.parts) {
		const own = page.ClipboardPatterns.compile(pattern);
		const native = java(pattern);
		for (const text of texts) {
			const expected = [...text.matchAll(native)].map((match) => match.groups?.it ?? match[0]);
			const answered = plain(own.find(text)).map((part) => part.text);
			assert.deepEqual(answered, expected, `${kind}: ${JSON.stringify(text)}`);
			for (const part of own.find(text)) assert.equal(text.slice(part.from, part.to), part.text);
			found += expected.length;
		}
	}
	assert.ok(found > 1000, `${found} parts compared`);
});

test('a look-behind the page cannot run is refused', () => {
	for (const pattern of ['a(?<!b)c', '(?<=[a])b', '(?<!ab)c'])
		assert.throws(() => page.ClipboardPatterns.compile(pattern), /look-behind/);
});

/** The Lua this machine has: any of them runs the pure rules. */
function luaRuntime() {
	const found = ['luajit', 'lua5.4', 'lua'].find(
		(name) => spawnSync(name, ['-v'], { encoding: 'utf8' }).status === 0
	);
	assert.ok(found, 'no Lua runtime on PATH');
	return found;
}

/** What the shared Lua rules keep before each question of a story. */
function keptByLua() {
	const shared = repoPaths.abs('ergoptia.shared');
	const run = spawnSync(
		luaRuntime(),
		[path.join(shared, 'tests', 'lua', 'clipboard_history_replay.lua'), shared],
		{ encoding: 'utf8' }
	);
	assert.equal(run.status, 0, run.stderr || String(run.error));
	return JSON.parse(run.stdout);
}

test('each search of a story finds what the vectors say', () => {
	const stories = keptByLua();
	const labels = {
		// The vectors were written with the phone's French words.
		kindOf: (clip) => data.kinds[clip.picture ? 'image' : kinds.kindOf(clip.text)].name,
		sensitive: 'sensible',
		locale: 'fr-FR',
		timeZone: 'UTC'
	};
	let asked = 0;
	for (const { name, steps } of vectors.stories)
		steps.forEach((step, at) => {
			const clips = stories[name][at];
			if (step.found) {
				const found = page.ClipboardSearch.search(
					clips,
					{ words: step.words, app: step.app, group: step.group, from: step.from, to: step.to },
					(clip) => page.ClipboardSearch.indexOf(clip, labels)
				);
				assert.deepEqual(plain(found.map((clip) => clip.text)), step.found, `${name}, step ${at}`);
				asked += 1;
			}
			if (step.apps)
				assert.deepEqual(
					plain(page.ClipboardSearch.apps(clips).map((one) => one.app)),
					step.apps,
					name
				);
			if (step.groups)
				assert.deepEqual(plain(page.ClipboardSearch.groups(clips, 'fr')), step.groups, name);
		});
	assert.ok(asked > 15, `${asked} searches replayed`);
});
