// tools/test/mutation/tools/build/lib/phone_iphone_box.js

/**
 * ==============================================================================
 * MODULE: A Small Repository For The iPhone Keyboard
 * DESCRIPTION:
 * The files make-resources.mjs ({ergoptia.ios}/tools) reads, each as small as it may be,
 * and what the build of the Android keyboard leaves beside them.
 *
 * FEATURES & RATIONALE:
 * 1. Every list is empty unless the tool needs one entry: a test names only the rows it
 *    is about, and what it then finds comes from them.
 * ==============================================================================
 */

import path from 'node:path';
import { pathToFileURL } from 'node:url';

import { stringify } from 'smol-toml';

import repoPaths from '../../../../../lib/repo-paths.cjs';

const PACK = pathToFileURL(repoPaths.abs('ergoptia.android', 'tools', 'layout-pack.mjs')).href;
const { writeLayout } = await import(PACK);
const TOUCH = path.join('packages', 'features/touch-keyboard');
export const [IOS, ANDROID] = ['ergoptia.ios', 'ergoptia.android'];
/** Where the files that go with the keyboard are. */
export const CARRIED = `${IOS}/out/carried`;
const choice = (id, name = id) => ({ id, name });

/** The files both phones share, with these rows on the only page. */
const shared = (rows) => ({
	look: { accents: [], sets: [] },
	shapes: {},
	themes: { groups: [], ready: [] },
	typing: { accents: {} },
	'settings/profiles': { profiles: [] },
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

/**
 * Plants the repository the tool reads.
 * @param {object} box The sandbox of the test.
 * @param {{both: object[], own: object[], first: boolean}} rows The rows both phones share and
 *   those of this one; `first` when no build came before.
 */
export function plantPhone(box, { both, own, first }) {
	box.plant(
		`${IOS}/data/settings.toml`,
		stringify({ profiles: {}, pages: [{ rows: own }], skipped: {} })
	);
	for (const [name, value] of Object.entries(shared(both)))
		box.plant(`${TOUCH}/catalog/common/${name}.json`, value);
	const clipboard = { days: [{ count: 7, name: 'A week' }], kinds: ['text'], usual: 7 };
	box.plant('clipboard.package/catalog/common/clipboard.json', clipboard);
	box.plant('keyboard.package/catalog/common/wrap_symbols/wrap_symbols.json', { groups: [] });
	box.plant(`${ANDROID}/tools/layout-pack.mjs`, `export * from ${JSON.stringify(PACK)};\n`);
	box.plant(`${ANDROID}/tools/make-data.cjs`, 'module.exports = { statistics: () => ({}) };');
	box.plant(`${TOUCH}/catalog/common/emoji/words.txt`);
	box.plant('metrics/tests/common/unit/live_wpm_produced_text_vectors.json', '{}');
	for (const language of ['french', 'english'])
		box.plant(`dictionary.package/catalog/languages/${language}/never_suggested.txt`);
	box.plant('hotstrings.catalog/common/magic_key_space.json', '{}');
	box.plant(`${TOUCH}/tests/android/unit/case.json`, '{}');
	box.plant('dictionary.package/tests/common/unit/learned_vectors.json', '{}');
	for (const id of ['ergopti', 'ergol', 'optimot'])
		box.plant(`layouts.registry/${id}/${id}.keylayout`);
	box.plant('dictionary.package/catalog/common/charset.txt', 'abc');
	box.plant('dictionary.package/catalog/languages/context.toml', '');
	if (!first) box.plant(`${CARRIED}/old.txt`, 'old');
}

/**
 * Plants what the Android build leaves, with files that only its own keyboard reads.
 * @param {object} box The sandbox of the test.
 */
export function assets(box) {
	const out = `${ANDROID}/out/assets`;
	const layout = { name: 'One', language: 'fr', rows: {}, dead: {} };
	box.plant(`${out}/layouts/o.txt`, `one\t${writeLayout(layout)}\n`);
	box.plant(`${out}/hotstrings/dates.tsv`);
	box.plant(`${out}/index.json`, [['one', 'One']]);
	const texts = ['scores.tsv', 'emoji-list.txt', 'emoji-license.txt', 'braille/fr.json'];
	for (const name of ['boards.json', ...texts]) box.plant(`${out}/${name}`);
	box.plant(`${out}/android-only/large.bin`, 'large');
	for (const name of ['cases', 'braille', 'braille-likely'])
		box.plant(`${ANDROID}/out/${name}.tsv`);
}
