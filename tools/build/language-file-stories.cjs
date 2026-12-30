// tools/build/language-file-stories.cjs

/**
 * ==============================================================================
 * MODULE: What Happens To The Language Files, Step By Step
 * DESCRIPTION:
 * The stories of the shared cases (make-language-file-cases.cjs): a transfer that
 * goes wrong, a language left while its words come, an offline application over a
 * light one. What is expected after each step is written by hand.
 * ==============================================================================
 */

'use strict';

const { F, SIGNED, name, sealed } = require('./language-file-fixtures.cjs');

const base64 = (bytes) => bytes.toString('base64');
const flipped = (bytes) => {
	const copy = Buffer.from(bytes);
	copy[copy.length - 1] ^= 1;
	return copy;
};
const LOOK = { begin: 'catalog', answer: 'catalog' };
/** Steps: « begin » what comes, then « end » it with bytes or say why it « fails », « choose » languages, « restart »; then what the phone holds and misses. */
const end = (came, answer, held, missing) => ({
	...(Buffer.isBuffer(came) ? { end: base64(came) } : { fails: came }),
	answer,
	held: held.map(name),
	missing: missing.map(name)
});
const looked = (text, answer, held, missing) => [
	LOOK,
	end(Buffer.from(text), answer, held, missing)
];
const brought = (one, came, answer, held, missing) => [
	{ begin: 'file', answer: name(one) },
	end(came, answer, held, missing)
];
/** The next file, copied from the application itself. */
const copied = (one, came, answer, held, missing) => [
	{ begin: 'carried', answer: name(one) },
	end(came, answer, held, missing)
];
/** An application opened, with the catalog and the files it carries; null for a light one. */
const installed = (text, files, answer, held, missing) => ({
	install: text,
	inside: files.map(name),
	answer,
	held: held.map(name),
	missing: missing.map(name)
});
const start = [
	...looked(SIGNED.first, 'newer', [], [F.frOld]),
	...brought(F.frOld, F.frOld.packed, 'whole', [F.frOld], [])
];
const update = [...start, ...looked(SIGNED.second, 'newer', [F.frOld], [F.frNew])];
const bad = (id, came, answer) => ({
	id,
	languages: ['fr'],
	steps: [
		...update,
		...brought(F.frNew, came, answer, [F.frOld], [F.frNew]),
		...brought(F.frNew, F.frNew.packed, 'whole', [F.frNew], [])
	]
});
const stories = [
	{ id: 'first_start', languages: ['fr'], steps: [...start, { begin: 'file', answer: 'nothing' }] },
	bad('cut_file', F.frNew.packed.subarray(0, -1), 'cut'),
	bad('nothing_came', Buffer.alloc(0), 'cut'),
	bad('altered_file', flipped(F.frNew.packed), 'altered'),
	bad('too_long_file', Buffer.concat([F.frNew.packed, Buffer.from('x')]), 'too_long'),
	bad('network_dropped', 'dropped', 'dropped'),
	bad('phone_full', 'full', 'full'),
	bad('server_refused', 'refused', 'refused'),
	{
		id: 'catalog_goes_wrong',
		languages: ['fr'],
		steps: [
			...start,
			...looked('dropped', 'unsigned', [F.frOld], []),
			LOOK,
			end('dropped', 'dropped', [F.frOld], []),
			...looked(SIGNED.second, 'newer', [F.frOld], [F.frNew]),
			...looked(SIGNED.first, 'older', [F.frOld], [F.frNew]),
			...looked(sealed({ format: 2 }), 'unknown_format', [F.frOld], [F.frNew]),
			...looked(SIGNED.second, 'same', [F.frOld], [F.frNew])
		]
	},
	{
		id: 'two_at_once',
		languages: ['fr'],
		steps: [
			LOOK,
			{ begin: 'catalog', answer: 'busy' },
			{ begin: 'file', answer: 'busy' },
			end(Buffer.from(SIGNED.first), 'newer', [], [F.frOld]),
			{ begin: 'file', answer: name(F.frOld) },
			{ begin: 'file', answer: 'busy' },
			{ begin: 'catalog', answer: 'busy' },
			end(F.frOld.packed, 'whole', [F.frOld], [])
		]
	},
	{
		id: 'language_left_while_it_comes',
		languages: ['fr', 'en'],
		steps: [
			...looked(SIGNED.first, 'newer', [], [F.frOld, F.en]),
			{ begin: 'file', answer: name(F.frOld) },
			{ choose: ['en'], answer: 'chosen', held: [], missing: [name(F.en)] },
			end(F.frOld.packed, 'unwanted', [], [F.en]),
			...brought(F.en, F.en.packed, 'whole', [F.en], []),
			{ choose: ['fr'], answer: 'chosen', held: [], missing: [name(F.frOld)] }
		]
	},
	{
		id: 'language_added_while_another_comes',
		languages: ['fr'],
		steps: [
			...looked(SIGNED.first, 'newer', [], [F.frOld]),
			{ begin: 'file', answer: name(F.frOld) },
			{ choose: ['en', 'fr'], answer: 'chosen', held: [], missing: [name(F.en), name(F.frOld)] },
			end(F.frOld.packed, 'whole', [F.frOld], [F.en])
		]
	},
	{
		id: 'offline_app_without_a_network',
		languages: ['fr'],
		steps: [
			installed(SIGNED.first, [F.frOld, F.en], 'newer', [], []),
			...copied(F.frOld, F.frOld.packed, 'whole', [F.frOld], []),
			{ begin: 'carried', answer: 'nothing' },
			{ begin: 'file', answer: 'nothing' },
			{ choose: ['fr', 'en'], answer: 'chosen', held: [name(F.frOld)], missing: [] },
			...copied(F.en, F.en.packed, 'whole', [F.frOld, F.en], [])
		]
	},
	{
		id: 'offline_app_of_some_languages',
		languages: ['fr'],
		steps: [
			installed(SIGNED.first, [F.en], 'newer', [], [F.frOld]),
			{ begin: 'carried', answer: 'nothing' },
			...brought(F.frOld, F.frOld.packed, 'whole', [F.frOld], [])
		]
	},
	{
		id: 'offline_app_takes_newer_words_from_the_network',
		languages: ['fr'],
		steps: [
			installed(SIGNED.first, [F.frOld], 'newer', [], []),
			...copied(F.frOld, F.frOld.packed, 'whole', [F.frOld], []),
			...looked(SIGNED.second, 'newer', [F.frOld], [F.frNew]),
			...brought(F.frNew, F.frNew.packed, 'whole', [F.frNew], [])
		]
	},
	{
		id: 'light_app_then_offline_with_older_words',
		languages: ['fr'],
		steps: [
			...update,
			...brought(F.frNew, F.frNew.packed, 'whole', [F.frNew], []),
			installed(SIGNED.first, [F.frOld, F.en], 'kept', [F.frNew], []),
			{ begin: 'carried', answer: 'nothing' },
			{ choose: ['fr', 'en'], answer: 'chosen', held: [name(F.frNew)], missing: [] },
			...copied(F.en, F.en.packed, 'whole', [F.frNew, F.en], [])
		]
	},
	{
		id: 'light_app_then_offline_with_newer_words',
		languages: ['fr'],
		steps: [
			...start,
			installed(SIGNED.second, [F.frNew, F.en], 'newer', [F.frOld], []),
			...copied(F.frNew, F.frNew.packed, 'whole', [F.frNew], [])
		]
	},
	{
		id: 'offline_app_then_light',
		languages: ['fr'],
		steps: [
			installed(SIGNED.first, [F.frOld, F.en], 'newer', [], []),
			...copied(F.frOld, F.frOld.packed, 'whole', [F.frOld], []),
			installed(null, [], 'light', [F.frOld], []),
			{ begin: 'file', answer: 'nothing' },
			{ choose: ['en'], answer: 'chosen', held: [], missing: [name(F.en)] }
		]
	},
	{
		id: 'offline_app_whose_copy_goes_wrong',
		languages: ['fr'],
		steps: [
			installed(SIGNED.first, [F.frOld], 'newer', [], []),
			...copied(F.frOld, 'full', 'full', [], []),
			...copied(F.frOld, F.frOld.packed.subarray(1), 'cut', [], []),
			...copied(F.frOld, F.frOld.packed, 'whole', [F.frOld], [])
		]
	},
	{
		id: 'offline_app_with_a_catalog_nobody_signed',
		languages: ['fr'],
		steps: [...start, installed(`${SIGNED.second} `, [F.frNew], 'unsigned', [F.frOld], [])]
	},
	{
		id: 'stopped_while_it_comes',
		languages: ['fr'],
		steps: [
			...update,
			{ begin: 'file', answer: name(F.frNew) },
			{ restart: true, answer: 'restarted', held: [name(F.frOld)], missing: [name(F.frNew)] },
			...brought(F.frNew, F.frNew.packed, 'whole', [F.frNew], [])
		]
	}
];

module.exports = { stories };
