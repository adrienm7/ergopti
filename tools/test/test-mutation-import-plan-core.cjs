// tools/test/test-mutation-import-plan-core.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Core Check
 * DESCRIPTION:
 * How a source is recognized and read, and what a page that loads the scripts
 * wrongly is told.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { same, page, source } = require('./support/mutation-import-plan.cjs');

// ====================================
// ======= 1/ Recognizing =============
// ====================================

{
	const fresh = page((script) => !script.includes('/adapters/'));
	const api = fresh.run('HOTSTRING_IMPORT');
	const parts = fresh.run('HOTSTRING_IMPORT_PARTS');
	const reader = (id, score, trigger) => ({
		id,
		detect: () => {
			if (score < 0) throw new Error('broken detector');
			return score;
		},
		parse: (read, ctx, collect) => collect.item({ trigger, builder: ctx.output().text(read.name) })
	});
	api.registerFormat(reader('csv', 0.2, 'low'));
	api.registerFormat(reader('autokey', 0.9, 'high'));
	api.registerFormat(reader('espanso', -1, 'broken'));
	api.registerFormat(reader('atext', 0, 'never'));
	const read = source({ 'a.txt': 'x' });
	same(
		api.detect(read).map((candidate) => [candidate.id, candidate.score]),
		[
			['autokey', 0.9],
			['csv', 0.2]
		]
	);
	assert.equal(api.parse(read).format, 'autokey');
	assert.equal(api.parse(read).items[0].trigger, 'high');
	assert.equal(api.parse(read, 'atext').items[0].trigger, 'never', 'the user chooses');
	assert.throws(() => api.parse(read, 'nosuch'), /unknown format nosuch/);
	same(api.parse(read, 'csv').warnings, []);
	const latin = api.makeSource('l.txt', [{ path: 'l.txt', bytes: new Uint8Array([0xe9]) }]);
	same(api.parse(latin, 'csv').warnings, [
		{ code: 'encoding_replaced', where: 'l.txt', detail: null }
	]);

	// A page that registers a reader wrongly is told why.
	const good = { id: 'typinator', detect: () => 0, parse: () => {} };
	for (const [format, message] of [
		[null, /needs an id/],
		[{ ...good, id: '' }, /needs an id/],
		[{ ...good, id: 4 }, /needs an id/],
		[{ ...good, detect: 1 }, /typinator needs detect\(\) and parse\(\)/],
		[{ ...good, parse: 1 }, /typinator needs detect\(\) and parse\(\)/],
		[{ ...good, id: 'csv' }, /csv is registered twice/],
		[{ ...good, id: 'nosuch' }, /nosuch is not in import_sources/]
	])
		assert.throws(() => api.registerFormat(format), message);
	assert.equal(api.registerFormat(good).id, 'typinator');
	assert.ok(api.formats.some((known) => known.id === 'typinator'));
	assert.equal(api.catalogueEntry('typinator').id, 'typinator');
	parts.registerSyntax('mine', () => 'done');
	assert.equal(parts.context().syntax('mine', ''), 'done');
	assert.throws(() => api.registerSyntax('mine', () => {}), /syntax mine is registered twice/);
}

// ====================================
// ======= 2/ A page loading wrong ====
// ====================================

{
	// The advice reader is registered once, by advice.js.
	const without = page((script) => script !== 'hotstring_import/advice.js');
	const api = without.run('HOTSTRING_IMPORT');
	assert.throws(() => api.advise({ groups: [] }, {}), /must load advice\.js/);
	api.registerAdvisor(() => ['mine']);
	assert.throws(() => api.registerAdvisor(() => []), /registered twice/);
	same(api.advise({ groups: [] }, {}), ['mine']);
}
{
	// The word list is made once, from the words and settings of the page.
	const fresh = page((script) => script !== 'hotstring_import/advice.js');
	const api = fresh.run('HOTSTRING_IMPORT');
	const seen = [];
	api.registerAdvisor((planned, data, words, settings) => {
		seen.push(words);
		assert.ok(words.size > 1000 && settings.magic_key);
		return [];
	});
	api.advise({ groups: [] }, {});
	api.advise({ groups: [] }, {});
	assert.equal(seen[0], seen[1]);
}
{
	// A script the page forgot is named.
	const bare = page((name) => /core\/(vocabulary|dependencies|advisor)\.js$/.test(name));
	const parts = bare.run('HOTSTRING_IMPORT_PARTS');
	for (const [read, name] of [
		[parts.deps.yaml, 'jsyaml'],
		[parts.deps.zip, 'fflate'],
		[parts.deps.sources, 'HOTSTRING_IMPORT_SOURCES'],
		[parts.deps.template, 'HOTSTRING_TEMPLATE'],
		[parts.deps.results, 'HOTSTRING_TEMPLATE_RESULTS']
	])
		assert.throws(read, new RegExp(`the page must load ${name} first`), name);
	parts.registerAdvisor(() => []);
	assert.throws(() => parts.advise({}, {}), /must load HOTSTRING_IMPORT_WORDS first/);
}

console.log('hotstring import recognition and loading: OK');
