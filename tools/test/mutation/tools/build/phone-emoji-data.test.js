// tools/test/mutation/tools/build/phone-emoji-data.test.js

/**
 * ==============================================================================
 * MODULE: Emoji Data Of The Phone Keyboards Tests
 * DESCRIPTION:
 * Runs make-emoji.mjs ({ergoptia.android}/tools) with a scripted curl and small lists
 * of Unicode and CLDR: the two files both phone keyboards read, and what is refused.
 *
 * ROOT CAUSE ENCODED:
 * The files are committed and nobody reads them line by line. A source that changed
 * under its address, or an emoji without a name, must stop before one is written.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { runModule, sandbox, toolOf } from './lib/phone-tools.js';

const DATA = path.join('packages', 'features/touch-keyboard/catalog/common/emoji');
const TOOL = repoPaths.abs('ergoptia.android', 'tools', 'make-emoji.mjs');
const LANGUAGES = ['fr', 'en', 'de', 'es', 'it', 'pt', 'nl'];
const LIST = `# emoji-test.txt
# group: Smileys & Emotion
# subgroup: heart
2764 FE0F                                              ; fully-qualified     # ❤️ E0.6 red heart
2764                                                   ; unqualified         # ❤ E0.6 red heart
# group: People & Body
1F44B                                                  ; fully-qualified     # 👋 E0.6 waving hand
1F44B 1F3FB                                            ; fully-qualified     # 👋🏻 E1.0 waving hand: light skin tone
1F44B 1F3FF                                            ; fully-qualified     # 👋🏿 E1.0 waving hand: dark skin tone
1F9D1 200D 1F9B0                                       ; fully-qualified     # 🧑‍🦰 E12.1 person: red hair
1F9D1 1F3FB 200D 1F9B0                                 ; fully-qualified     # 🧑🏻‍🦰 E12.1 person: light skin tone, red hair
# group: Component
1F3FB                                                  ; component           # 🏻 E1.0 light skin tone
`;

/** The names of one language: the first heart is French, with an accent and two joined letters. */
const NAMES = {
	annotations: (language) => ({
		'❤': {
			default: language === 'fr' ? ['Cœur', 'aimé', 'rouge vif'] : ['heart'],
			tts: [language === 'fr' ? 'Cœur rouge' : 'red heart']
		},
		'👋': { default: ['hand', 'Straße', 'curriculæ'], tts: ['waving hand'] }
	}),
	annotationsDerived: () => ({ '🧑‍🦰': { default: ['hair'], tts: ['red hair'] } })
};

/** Runs the tool; `changed` is a source whose bytes are no longer those it pins. */
async function made(t, { list = LIST, names = NAMES, changed } = {}) {
	const box = sandbox(t);
	const kept = { 'list.txt': 'old\n', 'words.txt': 'old\n' };
	for (const [name, text] of Object.entries(kept)) box.plant(path.join(DATA, name), text);
	const asked = [];
	const execFileSync = (program, args) => {
		if (program === 'curl') {
			assert.ok(args.includes('--fail'), 'an error page is no source');
			asked.push(args.at(-1));
			fs.writeFileSync(
				args.at(-2),
				args.at(-1).endsWith('.txt') ? list : path.basename(args.at(-1))
			);
			return;
		}
		assert.deepEqual([program, args[0], args[2]], ['tar', '-xzf', '-C']);
		const kind = path.basename(args[3]);
		assert.match(
			args[1],
			kind === 'annotations' ? /annotations-full-/ : /annotations-derived-full-/
		);
		for (const language of LANGUAGES) {
			const folder = path.join(args[3], 'package', kind, language);
			fs.mkdirSync(folder, { recursive: true });
			const said = { [kind]: { annotations: names[kind](language) } };
			fs.writeFileSync(path.join(folder, 'annotations.json'), JSON.stringify(said));
		}
	};
	// The digests pinned in the tool are those of the real sources: ours answer to them in turn.
	const pinned = [...fs.readFileSync(TOOL, 'utf8').matchAll(/hash: 'sha512-([^']+)'/g)];
	const digests = pinned.map(([, digest], i) => (i === changed ? 'other' : digest));
	const createHash = (kind) => {
		assert.equal(kind, 'sha512');
		return { update: (bytes) => ({ digest: () => (bytes.length > 0 ? digests.shift() : '') }) };
	};
	const said = await runModule(t, toolOf('android', 'make-emoji.mjs'), {
		fakes: {
			'node:child_process': { execFileSync },
			'node:crypto': { default: { createHash } },
			'node:os': { default: { tmpdir: () => box.at() } },
			'#paths': { default: box.paths }
		}
	});
	const left = fs.readdirSync(box.at()).filter((name) => name !== 'packages');
	assert.deepEqual(left, [], 'what was downloaded is removed, whatever happened');
	const files = Object.keys(kept).map((name) => box.read(path.join(DATA, name)));
	return { ...said, asked, files };
}

test('each emoji has its French name, its skin tones and the words of a search', async (t) => {
	const { files, out, error, asked } = await made(t);
	assert.equal(error, undefined);
	const [list, words] = files.map((text) => text.split('\n'));
	assert.match(list[0], /^# Unicode [\d.]+, CLDR [\d.]+$/);
	assert.deepEqual(list.slice(1), [
		'# Smileys & Emotion',
		'❤️\tCœur rouge',
		'# People & Body',
		'👋\twaving hand\t👋🏻 👋🏿',
		'🧑‍🦰\tred hair\t🧑🏻‍🦰',
		''
	]);
	assert.deepEqual(words, [
		'coeur rouge;red heart|aime vif',
		'waving hand|strasse curriculae',
		'red hair|',
		''
	]);
	assert.deepEqual(out, ['3 emojis in 2 groups.']);
	assert.deepEqual(
		asked.map((url) => new URL(url).host),
		['unicode.org', 'registry.npmjs.org', 'registry.npmjs.org']
	);
});

test('a source that changed, or an emoji nobody names, writes nothing', async (t) => {
	const refused = async (options, message) => {
		const { error, files } = await made(t, options);
		assert.match(error.message, message);
		assert.deepEqual(files, ['old\n', 'old\n']);
	};
	await refused(
		{ changed: 0 },
		/^https:\/\/unicode\.org\/.*emoji-test\.txt changed: sha512-other$/
	);
	await refused({ changed: 2 }, /annotations-derived-full.* changed: sha512-other$/);
	const lost = {
		...NAMES,
		annotations: (language) =>
			language === 'de' ? { '❤': NAMES.annotations('de')['❤'] } : NAMES.annotations(language)
	};
	await refused({ names: lost }, /^👋 has no name in de$/);
	const alone = LIST.split('\n')
		.filter((line) => !line.startsWith('1F44B  '))
		.join('\n');
	await refused({ list: alone }, /^waving hand: light skin tone: no emoji without skin tone$/);
});
