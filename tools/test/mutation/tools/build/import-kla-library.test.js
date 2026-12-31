// tools/test/mutation/tools/build/import-kla-library.test.js

/**
 * ==============================================================================
 * MODULE: KLA Layout Library Tests
 * DESCRIPTION:
 * Duplicates, credits and what the KLA import command writes into the library
 * and its credits.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import identifiers from '../../../../lib/product/identifiers.cjs';
import { plain } from './lib/load-build-tool.cjs';
import {
	DIR,
	LIBRARY,
	CREDITS,
	DUPLICATE,
	XKB_REPLACED,
	typing,
	kla,
	setup,
	classify,
	known,
	left
} from './lib/kla-world.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

// =============================
// ======= 1/ Duplicates =======
// =============================

test('a file of the same letters and digits as a library layout is its duplicate', () => {
	const options = { known: [known('first', 'ab'), known('second', 'ab')] };
	const run = (rows) => classify({ 'standard.demo': kla(rows) }, options);
	assert.deepEqual(run('ab'), {
		imported: [],
		notImported: [left('standard.demo', DUPLICATE, 'first')],
		credits: {}
	});
	assert.equal(run('ba').imported.length, 1);
	assert.equal(run({ ...typing('ab'), Digit1: ['1'] }).imported.length, 1);
	// A copy of an earlier import of this source is imported again.
	assert.equal(
		classify({ 'standard.demo': kla('ab') }, { known: [known('demo', 'ab', { source: 'kla' })] })
			.imported.length,
		1
	);
});

test('a file of the same arrangement as an earlier file is its duplicate', () => {
	const files = {
		'standard.one': kla('ab', { author: 'Someone' }),
		'european.two': kla('ab')
	};
	assert.deepEqual(classify(files).notImported, [left('standard.one', DUPLICATE, 'two')]);
	assert.deepEqual(classify(files).credits, {}, 'its layout is not a library one yet');
});

test('some duplicates state their reason or their layout', () => {
	const files = {
		'european.qwerty-spanish': kla('a'),
		'standard.adnw': kla('b'),
		'standard.neo2_new': kla('c')
	};
	const options = { known: [known('es', 'a'), known('klanext', 'b'), known('neo', 'c')] };
	assert.deepEqual(classify(files, options).notImported, [
		left('european.qwerty-spanish', XKB_REPLACED, 'es'),
		left('standard.adnw', DUPLICATE, 'adnw'),
		left('standard.neo2_new', XKB_REPLACED, 'neo')
	]);
	for (const file of Object.keys(files))
		assert.throws(() => classify({ [file]: kla('d') }, options), {
			message: `${file}: STATED_DUPLICATES names a file that is not a duplicate`
		});
});

// ==========================
// ======= 2/ Credits =======
// ==========================

test('an imported layout is credited to its author, KLA’s own author aside', () => {
	const credit = (json) => classify({ 'standard.demo': kla('a', json) }).credits.demo;
	const url = 'https://a.org';
	assert.deepEqual(credit({ author: ' Someone ' }), { authors: ['Someone'] });
	for (const author of ['Patrick Gillespie', 'PatrickGillespie', '', undefined])
		assert.equal(credit({ author }), undefined, author);
	for (const author of ['By Patrick Gillespie', 'Patrick Gillespie Jr', 'Patrick  Gillespie'])
		assert.deepEqual(credit({ author }), { authors: [author] });
	const linked = (authorUrl, moreInfoUrl) =>
		credit({ author: 'Someone', authorUrl, moreInfoUrl }).url;
	assert.equal(linked(url, 'https://b.org'), url);
	assert.equal(linked('http://a.org'), 'http://a.org');
	assert.equal(linked(undefined, url), url);
	for (const invalid of ['', 'ftp://a.org', 'see https://a.org', 'https:/a.org', [url]]) {
		assert.equal(linked(invalid, url), url);
		assert.equal(linked(invalid, invalid), undefined);
	}
});

test('a duplicate credits a library layout that has no credit yet', () => {
	const credits = (files, fields) =>
		classify(files, { known: [known('first', 'ab', fields)] }).credits;
	const by = (author, url) => kla('ab', { author, authorUrl: url });
	assert.deepEqual(credits({ 'standard.a': by(' Someone ', 'https://a.org') }), {
		first: { authors: ['Someone'], url: 'https://a.org' }
	});
	assert.deepEqual(credits({ 'standard.a': by('One'), 'standard.b': by('Two') }), {
		first: { authors: ['One'] }
	});
	assert.deepEqual(credits({ 'standard.a': by('Someone') }, { origin: 'registry' }), {});
	for (const author of ['Patrick Gillespie', '', undefined])
		assert.deepEqual(credits({ 'standard.a': by(author) }), {});
});

// ============================
// ======= 3/ Rewriting =======
// ============================

const SOURCE = {
	name: 'Keyboard Layout Analyzer',
	url: `https://${identifiers.hosts.github}/patorjk/keyboard-layout-analyzer/tree/c4f2f9bb43ca8de98c8cb0cd28a78043602c7dcb/layouts`,
	commit: 'c4f2f9bb43',
	licence:
		'MIT (repository, « Copyright (C) 2015-present Patrick Gillespie and other contributors »); arrangements re-encoded',
	licence_id: 'MIT',
	reencoded: true
};
const entry = (id, letters, fields = {}) => ({
	id,
	name: 'Label',
	language: 'en',
	source: 'kla',
	source_path: `layouts/standard.${id}`,
	fingering: 'standard',
	rows: plain(typing(letters)),
	...fields
});
/** An entry as the import states it: four levels. */
const fresh = (id, letters, fields) => {
	const made = entry(id, letters, fields);
	for (const code of Object.keys(made.rows)) made.rows[code] = made.rows[code].slice(0, 4);
	return made;
};

/** A checkout, a library and credits that hold one case of each kind. */
function sample() {
	const files = {
		'standard.kept': kla('a', { author: 'Kept Author', authorUrl: 'https://kept.org' }),
		'standard.new': kla('b', { label: 'New', author: 'New Author' }),
		'standard.checked': kla('c', { label: 'Checked', author: 'Checked Author' }),
		'standard.copy': kla('z', { author: 'Copy Author' }),
		'standard.twice': kla('dd'),
		'standard.anonymous': kla('e', { label: 'Anonymous' })
	};
	const handmade = { id: 'handmade', source: 'other', rows: {}, extra: 1 };
	const library = {
		note: 'kept',
		sources: { kla: { name: 'outdated' }, other: { name: 'Other' } },
		layouts: [
			entry('gone', 'x'),
			handmade,
			entry('kept', 'y', {
				name: 'Old name',
				language: 'fr',
				fingering: 'old',
				source_path: 'layouts/old',
				dead_keys: { acute: 1 }
			}),
			entry('anonymous', 'e')
		],
		not_imported: [
			left('standard.gone', 'old'),
			{ source: 'other', source_path: 'x', reason: 'theirs' },
			{ ...left('standard.twice', 'old'), note: 'dropped' }
		]
	};
	const credits = {
		about: 'kept',
		credits: {
			gone: { authors: ['Gone'], basis: 'collection' },
			anonymous: { authors: ['Once'], basis: 'collection' },
			theirs: { authors: ['Theirs'], basis: 'collection' },
			handmade: { authors: ['By hand'], basis: 'collection' },
			kept: { authors: ['Old'], url: 'https://old.org', basis: 'collection' },
			checked: { authors: ['The designer'], basis: 'author' },
			copied: { authors: ['Unsure'], basis: 'collection' }
		}
	};
	return { files, options: { known: [known('copied', 'z')], library, credits }, handmade };
}

/** What the import makes of sample(). */
function rewritten(handmade) {
	return {
		library: {
			note: 'kept',
			sources: { kla: SOURCE, other: { name: 'Other' } },
			layouts: [
				handmade,
				{ ...fresh('kept', 'a', { name: 'Label (KLA)' }), dead_keys: { acute: 1 } },
				fresh('anonymous', 'e', { name: 'Anonymous' }),
				fresh('checked', 'c', { name: 'Checked' }),
				fresh('new', 'b', { name: 'New' })
			],
			not_imported: [
				{ source: 'other', source_path: 'x', reason: 'theirs' },
				left('standard.twice', 'places d on two keys'),
				left('standard.copy', DUPLICATE, 'copied')
			]
		},
		credits: {
			about: 'kept',
			credits: {
				theirs: { authors: ['Theirs'], basis: 'collection' },
				handmade: { authors: ['By hand'], basis: 'collection' },
				kept: { authors: ['Kept Author'], url: 'https://kept.org', basis: 'collection' },
				checked: { authors: ['The designer'], basis: 'author' },
				copied: { authors: ['Copy Author'], basis: 'collection' },
				new: { authors: ['New Author'], basis: 'collection' }
			}
		}
	};
}

test('the command rewrites its own entries at their places and nothing else', () => {
	const { files, options, handmade } = sample();
	options.known.push(known('labelled', 'q', { name: 'Label' }));
	const { load, table } = setup(files, options);
	const { failure, logs } = load([DIR]);
	assert.equal(failure, null);
	const expected = rewritten(handmade);
	assert.deepEqual(table.writes, [LIBRARY, CREDITS]);
	const text = (value) => `${JSON.stringify(value, null, '\t')}\n`;
	assert.equal(table.files.get(LIBRARY), text(expected.library));
	assert.equal(table.files.get(CREDITS), text(expected.credits));
	assert.deepEqual(logs, [
		'import-kla-layouts — 4 imported, 2 not imported (1 duplicates)',
		`  layouts/standard.copy: ${DUPLICATE} (copied)`,
		'  layouts/standard.twice: places d on two keys'
	]);
});

test('the import returns its result without writing it', () => {
	const { files, options } = sample();
	delete options.library.not_imported;
	const { load, table } = setup(files, options);
	const tool = load();
	assert.deepEqual([tool.logs, tool.errors], [[], []]);
	const creditFile = plain(options.credits);
	const result = tool.exports.importInto(DIR, creditFile);
	assert.deepEqual(Object.keys(result), ['library', 'creditFile', 'imported', 'notImported']);
	assert.equal(result.creditFile, creditFile);
	assert.deepEqual(Object.keys(creditFile.credits.new), ['authors', 'basis'], 'no empty link');
	assert.deepEqual(
		result.imported.map((item) => item.id),
		['anonymous', 'checked', 'kept', 'new']
	);
	assert.deepEqual(result.library.not_imported, result.notImported);
	assert.equal(result.notImported.length, 2);
	assert.deepEqual(table.writes, []);
});

test('the command needs a KLA checkout', () => {
	// The third folder exists but holds no layouts.
	for (const argv of [[], [path.join(path.sep, 'elsewhere')], [path.dirname(LIBRARY)]]) {
		const { load, table } = setup({ 'standard.demo': kla('a') });
		assert.equal(
			load(argv).failure.message,
			`usage: node ${repoPaths.rel('tools.build', 'imports/import-kla-layouts.cjs')} <checkout of patorjk/keyboard-layout-analyzer>`
		);
		assert.deepEqual(table.writes, []);
	}
});
