// tools/test/test-lib-behavior-capabilities.cjs

/**
 * ==============================================================================
 * MODULE: Reviewed Behaviour Catalogue Test
 * DESCRIPTION:
 * Projects a planted behaviour catalogue and refuses it changed one field at a
 * time: an unknown field, a stale source receipt, an owner of another platform,
 * a missing translation or an owner nothing uses.
 *
 * ROOT CAUSE ENCODED:
 * The real catalogue is always valid, so none of its refusals had ever run: a
 * receipt whose source had changed could have been accepted in silence.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const {
	CATALOGUE,
	loadBehaviors,
	projectBehaviors
} = require('../lib/features/behavior-capabilities.cjs');

const FOLDERS = {
	windows: repoPaths.rel('ergoptia.windows'),
	macos: repoPaths.rel('ergoptia.macos'),
	linux: repoPaths.rel('ergoptia.linux')
};
const SYSTEMS = Object.keys(FOLDERS);
const SYMBOL = 'function reviewed()';
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-behaviours-'));
const locales = { en: { label: 'Paste', note: 'Yes' }, fr: { label: 'Coller', note: 'Oui' } };

/** Writes a source below the fixture root and returns the hash of its bytes. */
function source(file, text) {
	const target = path.join(root, file);
	fs.mkdirSync(path.dirname(target), { recursive: true });
	fs.writeFileSync(target, text);
	return crypto.createHash('sha256').update(text).digest('hex');
}

/** A valid catalogue, changed in place by the caller's edit. */
function catalogue(edit = () => {}) {
	const owners = SYSTEMS.map((platform) => {
		const file = `${FOLDERS[platform]}/paste.txt`;
		return { id: platform, platform, file, symbol: SYMBOL, sha256: source(file, `${SYMBOL} é`) };
	});
	const state = (os) => ({ declared: os !== 'linux', note_key: 'note', owners: [os] });
	const value = {
		schema_version: 1,
		audited_sha: 'a'.repeat(40),
		reviewed_at: '2026-12-24',
		owners,
		behaviors: [
			{
				id: 'clipboard.paste_2',
				label_key: 'label',
				platforms: Object.fromEntries(SYSTEMS.map((os) => [os, state(os)]))
			}
		]
	};
	edit(value);
	return value;
}

const project = (edit, words = locales) => projectBehaviors(catalogue(edit), root, words);

/** Requires each edit to be refused with a message matching the pattern. */
function refuses(pattern, edits) {
	for (const edit of edits) assert.throws(() => project(edit), pattern, String(edit));
}

try {
	const valid = catalogue();
	const evidence = ({ file, symbol, sha256 }) => ({ file, symbol, sha256 });
	const expected = [
		{
			path: 'clipboard.paste_2',
			labels: { en: 'Paste', fr: 'Coller' },
			platforms: { windows: true, macos: true, linux: false },
			notes: Object.fromEntries(SYSTEMS.map((os) => [os, { en: 'Yes', fr: 'Oui' }])),
			evidence: Object.fromEntries(SYSTEMS.map((os, i) => [os, [evidence(valid.owners[i])]]))
		}
	];
	assert.deepEqual(project(), expected);
	source(CATALOGUE, JSON.stringify(valid));
	assert.deepEqual(loadBehaviors(root, locales), expected, 'the authored file is read below root');
	assert.ok(fs.statSync(path.join(repoPaths.REPO_ROOT, CATALOGUE)).isFile());

	for (const words of [null, {}, { en: locales.en }, { fr: locales.fr }])
		assert.throws(() => project(undefined, words), /translation locales/);

	refuses(/Invalid behavior catalogue fields/, [
		(c) => (c.extra = 1),
		(c) => delete c.owners,
		(c) => delete c.owners && (c.other = 1)
	]);
	for (const value of [null, [], 'text'])
		assert.throws(
			() => projectBehaviors(value, root, locales),
			/^Error: Invalid behavior catalogue$/
		);

	refuses(/catalogue metadata/, [
		(c) => (c.schema_version = 2),
		(c) => (c.audited_sha = 'a'.repeat(39)),
		(c) => (c.audited_sha = `${'a'.repeat(41)}`),
		(c) => (c.audited_sha = `x${'a'.repeat(40)}`),
		(c) => (c.audited_sha = 'g'.repeat(40)),
		(c) => (c.reviewed_at = '2026-12-241'),
		(c) => (c.reviewed_at = '12026-12-24'),
		(c) => (c.reviewed_at = '2026-1-24'),
		(c) => (c.reviewed_at = '2026-12-2'),
		(c) => (c.reviewed_at = '24/12/2026'),
		(c) => (c.owners = { length: 1 }),
		(c) => (c.owners = []),
		(c) => (c.behaviors = { length: 1 }),
		(c) => (c.behaviors = [])
	]);

	refuses(/owner fields/, [(c) => (c.owners[0].line = 3), (c) => delete c.owners[0].symbol]);
	const windows = repoPaths.rel('ergoptia.windows');
	refuses(/Invalid or duplicate behavior owner/, [
		(c) => (c.owners[0].id = 5),
		(c) => (c.owners[0].id = ''),
		(c) => (c.owners[1].id = 'windows'),
		(c) => (c.owners[0].platform = 'shared'),
		(c) => (c.owners[0].file = 5),
		(c) => (c.owners[0].file = `${windows}/a\\paste.txt`),
		(c) => (c.owners[0].file = `${windows}/sub/../paste.txt`),
		(c) => (c.owners[0].file = `${windows}/./paste.txt`),
		(c) => (c.owners[0].file = c.owners[1].file),
		(c) => (c.owners[0].file = `other/${c.owners[0].file}`),
		(c) => (c.owners[0].file = `${windows}paste.txt`),
		(c) => (c.owners[0].symbol = 5),
		(c) => (c.owners[0].symbol = ''),
		(c) => (c.owners[0].sha256 = `0${c.owners[0].sha256}`),
		(c) => (c.owners[0].sha256 = `${c.owners[0].sha256}0`),
		(c) => (c.owners[0].sha256 = c.owners[0].sha256.toUpperCase())
	]);
	fs.mkdirSync(path.join(root, windows, 'folder'));
	refuses(/^Error: Missing behavior owner: .*(absent|folder)$/, [
		(c) => (c.owners[0].file = `${windows}/absent`),
		(c) => (c.owners[0].file = `${windows}/folder`)
	]);
	refuses(/needs source review: .*paste\.txt/, [
		(c) => (c.owners[0].symbol = 'function moved()'),
		(c) => (c.owners[0].sha256 = '0'.repeat(64)),
		(c) => source(c.owners[0].file, `${SYMBOL} changed`)
	]);

	const [entry] = [(c) => c.behaviors[0]];
	refuses(/Invalid behavior entry/, [(c) => (entry(c).more = 1), (c) => (c.behaviors[0] = null)]);
	refuses(/Invalid or duplicate behavior id/, [
		(c) => (entry(c).id = 5),
		(c) => (entry(c).id = ['clipboard.paste']),
		(c) => (entry(c).id = 'a'),
		(c) => (entry(c).id = 'Paste'),
		(c) => (entry(c).id = '2paste'),
		(c) => (entry(c).id = 'paste-it'),
		(c) => (entry(c).id = '-paste'),
		(c) => (entry(c).id = 'paste!'),
		(c) => c.behaviors.push(structuredClone(entry(c)))
	]);
	refuses(/Invalid behavior platforms fields/, [
		(c) => delete entry(c).platforms.linux,
		(c) => (entry(c).platforms.web = {})
	]);
	refuses(/platform state fields/, [(c) => (entry(c).platforms.linux.since = 1)]);
	refuses(/Invalid behavior state: clipboard\.paste_2 linux/, [
		(c) => (entry(c).platforms.linux.declared = 'yes'),
		(c) => (entry(c).platforms.linux.owners = 'linux'),
		(c) => (entry(c).platforms.linux.owners = []),
		(c) => (entry(c).platforms.linux.owners = ['linux', 'linux'])
	]);
	refuses(/Unknown behavior owner: (macos|nobody)/, [
		(c) => (entry(c).platforms.linux.owners = ['nobody']),
		(c) => (entry(c).platforms.linux.owners = ['linux', 'macos'])
	]);
	refuses(/Unused behavior owner/, [(c) => c.owners.push({ ...c.owners[0], id: 'other' })]);

	refuses(/Missing behavior translation/, [
		(c) => (entry(c).label_key = 5),
		(c) => (entry(c).label_key = ''),
		(c) => (entry(c).label_key = 'absent'),
		(c) => (entry(c).platforms.macos.note_key = 'absent')
	]);
	for (const note of [undefined, 5, '', '  '])
		assert.throws(
			() => project(undefined, { ...locales, de: { label: 'Einfügen', note } }),
			/Missing behavior translation: note/,
			'one locale without the text is enough'
		);
	assert.throws(
		() =>
			project((c) => (entry(c).label_key = 5), {
				en: { ...locales.en, 5: 'x' },
				fr: { ...locales.fr, 5: 'x' }
			}),
		/Missing behavior translation: 5/,
		'a key is a text, even when a locale holds its number'
	);
	assert.throws(() => project(undefined, { ...locales, de: null }), /Missing behavior translation/);
	assert.throws(
		() =>
			project((c) => (entry(c).label_key = ''), {
				en: { ...locales.en, '': 'x' },
				fr: { ...locales.fr, '': 'x' }
			}),
		/Missing behavior translation/,
		'an empty key names nothing, even when a locale holds one'
	);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
console.log('[OK] reviewed behaviours: every invalid declaration or stale receipt is refused.');
