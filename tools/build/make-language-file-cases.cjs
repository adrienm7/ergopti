// tools/build/make-language-file-cases.cjs

/**
 * ==============================================================================
 * MODULE: The Shared Cases Of The Language Files
 * DESCRIPTION:
 * Writes language_files.cases.json, which the reference (language-file-keeper.cjs) and both
 * phone keyboards replay: what a catalog is worth, what a phone does with its
 * files, when it looks, and what happens when a transfer goes wrong. Run it after
 * a change of the format or of a case: node make-language-file-cases.cjs
 *
 * FEATURES & RATIONALE:
 * 1. What is expected is written here by hand, never taken from the reference: a
 *    wrong rule would otherwise agree with itself.
 * 2. The key is made for each run and forgotten: nothing signed here can pass on a
 *    phone, whose key is another.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('../lib/repo-paths.cjs');
const {
	F,
	MODEL,
	SIGNED,
	catalog,
	file,
	first,
	keys,
	name,
	policy,
	second,
	sealed,
	sealedText,
	stranger
} = require('./language-file-fixtures.cjs');
const { stories } = require('./language-file-stories.cjs');
const { policyFor } = require('../lib/language-file-catalog.cjs');
const Signature = require('./update-asset-signature.cjs');

const TARGET = repoPaths.abs(
	'packages',
	'features',
	'touch-keyboard',
	'tests',
	'common',
	'unit',
	'language_files.cases.json'
);
const HOUR = 3600;
const DAY = 24 * HOUR;

const changed = (field, value) => sealed(catalog(1, [{ ...F.frOld.entry, [field]: value }]));
const opened = (id, text, verdict, known = 0, more = {}) => ({ id, text, known, verdict, ...more });

const catalogs = [
	opened('first', SIGNED.first, 'newer', 0, { sequence: 1 }),
	opened('newer', SIGNED.second, 'newer', 1, { sequence: 2 }),
	opened('the_one_held', SIGNED.second, 'same', 2),
	opened('replayed', SIGNED.first, 'older', 2),
	opened('kind_to_come', sealed(catalog(3, [F.frOld, MODEL])), 'newer', 1, { sequence: 3 }),
	opened('file_of_a_format_to_come', sealed(catalog(3, [F.frNext])), 'newer', 1, { sequence: 3 }),
	opened('unknown_fields', sealed(catalog(3, [F.frOld], { note: 'to come' })), 'newer', 0, {
		sequence: 3
	}),
	opened('no_file', sealed(catalog(3, [])), 'newer', 0, { sequence: 3 }),
	opened('catalog_of_a_format_to_come', sealed({ format: 2, whatever: true }), 'unknown_format'),
	opened('empty', '', 'unsigned'),
	opened('page_of_a_network', '<html>\n<body>Sign in</body></html>\n', 'unsigned'),
	opened('no_signature', SIGNED.first.slice(SIGNED.first.indexOf('\n') + 1), 'unsigned'),
	opened('empty_signature', SIGNED.first.slice(SIGNED.first.indexOf('\n')), 'unsigned'),
	opened('cut', SIGNED.first.slice(0, -40), 'unsigned'),
	opened('altered', SIGNED.first.replace('"sequence":1', '"sequence":9'), 'unsigned'),
	opened('added_to', `${SIGNED.first} `, 'unsigned'),
	opened(
		'signature_of_another',
		`${SIGNED.second.split('\n')[0]}\n${SIGNED.first.split('\n')[1]}\n`,
		'unsigned'
	),
	opened('signed_by_a_stranger', sealed(first, stranger.privateKeyPem), 'unsigned'),
	opened(
		'signed_as_an_update',
		sealedText(`${JSON.stringify(first)}\n`, Signature.loadPolicy().record_header),
		'unsigned'
	),
	opened(
		'signed_for_a_prerelease',
		sealedText(
			`${JSON.stringify(first)}\n`,
			policyFor(policy, 'v2.0.0-dev.1').catalog.record_header
		),
		'unsigned'
	),
	opened('oversized', SIGNED.first, 'oversized', 0, { pad_to: policy.catalog.most_bytes + 1 }),
	opened('not_json', sealedText('{"format":1,'), 'malformed'),
	opened('null', sealedText('null'), 'malformed'),
	opened('no_format', sealed({ sequence: 1 }), 'malformed'),
	opened('sequence_zero', sealed(catalog(0, [])), 'malformed'),
	opened('sequence_too_large', sealed(catalog(2 ** 31, [])), 'malformed'),
	opened('sequence_as_text', sealed(catalog('1', [])), 'malformed'),
	opened('no_moment', sealed(catalog(1, [], { published: 'today' })), 'malformed'),
	opened('files_as_an_object', sealed(catalog(1, [], { files: {} })), 'malformed'),
	opened('null_file', sealed(catalog(1, [null])), 'malformed'),
	opened('path_in_a_name', changed('file', '../words'), 'malformed'),
	opened('name_of_another_content', changed('file', F.frNew.entry.file), 'malformed'),
	opened('release_of_an_app', changed('release', 'v2.0.0'), 'malformed'),
	opened('release_of_another_name', changed('release', 'language-filez-1'), 'malformed'),
	opened('release_with_a_path', changed('release', 'language-files-1/../x'), 'malformed'),
	opened('digest_in_capitals', changed('sha256', F.frOld.entry.sha256.toUpperCase()), 'malformed'),
	opened(
		'digest_that_is_none',
		changed('sha256', F.frOld.entry.sha256.slice(0, 16).padEnd(64, 'z')),
		'malformed'
	),
	opened('no_size', changed('bytes', undefined), 'malformed'),
	opened('size_with_a_fraction', changed('bytes', 1.5), 'malformed'),
	opened(
		'unpacks_too_large',
		changed('unpacked', policy.kinds.words.most_unpacked + 1),
		'malformed'
	),
	opened('no_day', changed('date', '29/12/2026'), 'malformed'),
	opened('words_for_all', sealed(catalog(1, [file('words', 'all', 'all', 1)])), 'malformed'),
	opened(
		'layouts_of_a_language',
		sealed(catalog(1, [file('layouts', 'fr', 'fr', 1)])),
		'malformed'
	),
	opened('twice_the_same', sealed(catalog(1, [F.frOld, F.frNew])), 'malformed')
];

const everything = [F.frOld, F.rules, F.emojis, F.layouts];
const nothing = {
	'words.fr': 'not_published',
	'hotstrings.fr': 'not_published',
	'emoji-names.all': 'not_published',
	'layouts.all': 'not_published'
};
/** What only a newer application writes, and one that goes back to an older one finds. */
const LATER = `words.fr.2.${'a'.repeat(16)}.gz`;
const planned = (id, value, languages, held, expected) => ({
	id,
	catalog: value,
	languages,
	held,
	inside: [],
	take: [],
	fetch: [],
	remove: [],
	serve: {},
	lacks: {},
	...expected
});
const plans = [
	planned('no_catalog_yet', null, ['fr'], [], {}),
	planned('no_catalog_keeps_what_serves', null, ['fr'], [name(F.frOld), name(F.en)], {
		remove: [name(F.en)],
		serve: { 'words.fr': name(F.frOld) }
	}),
	planned(
		'all_of_a_language_in_order',
		catalog(1, [F.layouts, F.emojis, F.rules, F.en, F.frOld]),
		['fr'],
		[],
		{
			fetch: everything.map(name)
		}
	),
	planned(
		'hotstrings_without_the_words_of_their_language',
		catalog(1, [F.frOld, F.rules, F.en, F.emojis, F.layouts]),
		{ words: ['en'], hotstrings: ['fr'] },
		[name(F.frOld)],
		{ fetch: [F.en, F.rules, F.emojis, F.layouts].map(name), remove: [name(F.frOld)] }
	),
	planned('all_there', catalog(1, everything), ['fr'], everything.map(name), {
		serve: {
			'words.fr': name(F.frOld),
			'hotstrings.fr': name(F.rules),
			'emoji-names.all': name(F.emojis),
			'layouts.all': name(F.layouts)
		}
	}),
	planned(
		'only_what_changed',
		catalog(2, [F.frNew, F.rules, F.emojis, F.layouts]),
		['fr'],
		everything.map(name),
		{
			fetch: [name(F.frNew)],
			serve: {
				'words.fr': name(F.frOld),
				'hotstrings.fr': name(F.rules),
				'emoji-names.all': name(F.emojis),
				'layouts.all': name(F.layouts)
			}
		}
	),
	planned('the_old_leaves_once_the_new_is_there', second, ['fr'], [name(F.frOld), name(F.frNew)], {
		remove: [name(F.frOld)],
		serve: { 'words.fr': name(F.frNew) },
		lacks: { ...nothing, 'words.fr': undefined }
	}),
	planned('needs_a_newer_app', catalog(2, [F.frNext]), ['fr'], [name(F.frOld)], {
		serve: { 'words.fr': name(F.frOld) },
		lacks: { ...nothing, 'words.fr': 'needs_app' }
	}),
	planned('two_formats_side_by_side', catalog(2, [F.frNext, F.frOld]), ['fr'], [], {
		fetch: [name(F.frOld)],
		lacks: { ...nothing, 'words.fr': undefined }
	}),
	planned('an_app_put_back_to_an_older_one', first, ['fr'], [LATER], {
		fetch: [name(F.frOld)],
		lacks: { ...nothing, 'words.fr': undefined }
	}),
	planned('no_longer_listed_still_serves', catalog(3, [F.en]), ['fr'], [name(F.frOld)], {
		serve: { 'words.fr': name(F.frOld) },
		lacks: nothing
	}),
	planned('the_application_carries_it', first, ['fr'], [], {
		inside: [F.frOld.entry, F.en.entry],
		take: [name(F.frOld)],
		lacks: { ...nothing, 'words.fr': undefined }
	}),
	planned('the_application_carries_older_words_than_the_catalog', second, ['fr'], [], {
		inside: [F.frOld.entry],
		take: [name(F.frOld)],
		fetch: [name(F.frNew)],
		lacks: { ...nothing, 'words.fr': undefined }
	}),
	planned('the_phone_has_words_already_and_newer_are_to_come', second, ['fr'], [name(F.frOld)], {
		inside: [F.frOld.entry],
		fetch: [name(F.frNew)],
		serve: { 'words.fr': name(F.frOld) },
		lacks: { ...nothing, 'words.fr': undefined }
	}),
	planned('the_phone_has_newer_words_than_the_application', second, ['fr'], [name(F.frNew)], {
		inside: [F.frOld.entry],
		serve: { 'words.fr': name(F.frNew) },
		lacks: { ...nothing, 'words.fr': undefined }
	}),
	planned(
		'what_the_user_taught_is_never_named',
		second,
		[],
		['learned.tsv', 'words-fr-ab5f20313b9b9216.gz', `${name(F.frOld)}.part`, name(F.frOld)],
		{
			remove: [name(F.frOld)],
			lacks: { 'emoji-names.all': 'not_published', 'layouts.all': 'not_published' }
		}
	)
];

const usual = [
	{ id: 'never', now: 5 * DAY, looked: null, tried: null, failures: 0, wait: 0 },
	{ id: 'just_done', now: 5 * DAY, looked: 5 * DAY, tried: 5 * DAY, failures: 0, wait: 7 * DAY },
	{
		id: 'a_second_early',
		now: 12 * DAY - 1,
		looked: 5 * DAY,
		tried: 5 * DAY,
		failures: 0,
		wait: 1
	},
	{ id: 'a_week_later', now: 12 * DAY, looked: 5 * DAY, tried: 5 * DAY, failures: 0, wait: 0 },
	{
		id: 'a_phone_off_for_months',
		now: 99 * DAY,
		looked: 5 * DAY,
		tried: 5 * DAY,
		failures: 0,
		wait: 0
	},
	{ id: 'one_failure', now: 12 * DAY, looked: 5 * DAY, tried: 12 * DAY, failures: 1, wait: HOUR },
	{
		id: 'two_failures',
		now: 12 * DAY,
		looked: 5 * DAY,
		tried: 12 * DAY,
		failures: 2,
		wait: 6 * HOUR
	},
	{ id: 'many_failures', now: 12 * DAY, looked: null, tried: 12 * DAY, failures: 99, wait: DAY },
	{ id: 'retry_time', now: 12 * DAY + HOUR, looked: null, tried: 12 * DAY, failures: 1, wait: 0 },
	{ id: 'clock_set_back', now: DAY, looked: 900 * DAY, tried: 900 * DAY, failures: 0, wait: 0 },
	{
		id: 'clock_set_back_after_a_failure',
		now: DAY,
		looked: null,
		tried: 900 * DAY,
		failures: 3,
		wait: 0
	}
];

/** Nearly everyone has the switch on, and a catalog. */
const looks = [
	...usual.map((one) => ({ ...one, automatic: true, held: one.id !== 'never' })),
	{
		...{ id: 'switched_off', now: 99 * DAY, looked: 5 * DAY, tried: 5 * DAY, failures: 0 },
		...{ automatic: false, held: true, wait: null }
	},
	{
		...{ id: 'a_first_catalog_is_needed_whatever_failed', now: DAY, looked: null, tried: DAY },
		...{ failures: 2, automatic: false, held: false, wait: 0 }
	}
];

const network = (id, asked, saving, metered, serves, may) => ({
	id,
	asked,
	saving,
	metered,
	serves,
	may
});
const networks = [
	network('first_words_anywhere', false, false, true, false, true),
	network('newer_words_wait_for_free_network', false, false, true, true, false),
	network('newer_words_on_free_network', false, false, false, true, true),
	network('data_saver_stops_the_first_too', false, true, true, false, false),
	network('data_saver_stops_the_newer', false, true, false, true, false),
	network('the_button_passes_all', true, true, true, true, true)
];

/** A « lacks » of nothing is written as an absence. */
const cases = JSON.parse(
	JSON.stringify({
		_comment:
			'GENERATED by make-language-file-cases.cjs, whose expectations are written by hand. What the reference (language-file-keeper.cjs) and both phone keyboards answer: catalogs says what a catalog is worth to a phone that holds the one of the sequence « known » (pad_to: the text grows to that many bytes, with spaces), plans what to do with the files of a phone, looks how many seconds until the next look (null: never), networks whether a transfer may go, stories what a phone holds, and misses from the network, after each step (install: the catalog and the files inside an offline application, or null for a light one). The key was made for these cases and thrown away.',
		public_key: keys.publicKeySpkiBase64,
		catalogs,
		plans,
		looks,
		networks,
		stories
	})
);
fs.writeFileSync(TARGET, `${JSON.stringify(cases, null, '\t')}\n`);
