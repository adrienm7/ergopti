// tools/test/analyzer-comparer/analysis-labels.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Result Labels Gate
 * DESCRIPTION:
 * The names of the origins, the flag of an incomplete layout, the user's own
 * colour, the count of layouts shown and a collection the data does not know.
 *
 * FEATURES & RATIONALE:
 * 1. The library is cut to a few layouts of several origins, so each order and
 *    count is worked out by hand.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read } = require('../lib/comparer-mount.cjs');
const h = require('./analysis-helpers.cjs');

const say = h.stringsOf('en');
const LIBRARY = ['qwerty', 'azerty', 'bepo', 'ergol', 'aptv3', 'morgenstern', 'graphite'];

const names = (page, id) => Array.from(page.$(id).options, (option) => option.textContent);
const row = (page, name) => {
	const found = Array.from(page.all('#la-chart tr')).find((tr) => tr.title.startsWith(`${name}:`));
	assert.ok(found, `the chart has no ${name}`);
	return found;
};

/** A user layout made of a library layout's keys, less some of them. */
function userLayout(id, name, from, without = []) {
	const rows = { ...h.libraryOf(from).rows };
	for (const code of without) delete rows[code];
	return { id, name, rows };
}

async function mountLabels() {
	const hosted = [];
	const saved = {
		selected: ['qwerty', 'bepo', 'mine_best', 'mine_short', 'mine_kept'],
		selectionChosen: true,
		imported: [],
		pick: { origin: 'reference', language: 'nowhere' }
	};
	return mount({
		saved,
		host: { layouts: hosted },
		before: (p) => {
			// The library is read once the page's scripts are loaded, before the page runs.
			// The third registry layout is the engine's next one, found, not named.
			const registry = read('LAYOUT_ANALYSIS')
				.libraryLayouts()
				.find((l) => l.origin === 'registry' && !LIBRARY.includes(l.id)).id;
			h.harness([...LIBRARY, registry]);
			hosted.push(
				userLayout('mine_best', 'My best', registry),
				userLayout('mine_short', 'My short', 'qwerty', ['KeyQ', 'Space'])
			);
			saved.imported.push(userLayout('mine_kept', 'My kept', 'azerty'));
			const key = window.LAYOUT_ANALYSIS_FILES.SETTINGS_KEY;
			p.localStorage.setItem(key, JSON.stringify(saved));
		}
	});
}

/** Origins, the most frequent first, then by name; a choice still offered is kept. */
async function checkOrigins(page) {
	const sources = window.LAYOUT_ANALYSIS_DATA.library_sources;
	const collection = (id) => say('filter.origin_collection', { name: sources[id].name });
	const origins = [
		say('filter.origin_all'),
		// Three registry layouts and three of the user's own, two references and two
		// cmini ones, one Oxeylyzer: the ties by name.
		window._i18n_strings['layout_analysis.filter.origin_registry'],
		say('filter.origin_user'),
		collection('cmini'),
		say('filter.origin_reference'),
		collection('oxeylyzer')
	];
	assert.deepEqual(names(page, 'la-row-origin'), origins);
	assert.deepEqual(names(page, 'la-pick-origin'), origins);
	assert.equal(page.$('la-pick-origin').value, 'reference', 'a saved choice still offered is kept');
	assert.equal(page.$('la-pick-language').value, '', 'an unknown one falls back to every language');
	assert.equal(h.libraryOf('morgenstern').source, 'cmini');
	await page.choose('la-pick-origin', '');
}

/** An incomplete layout says what it lacks; the user's own take their colour. */
function checkFlagsAndColours(page) {
	// The space is named, the letters are written as they are.
	const flag = say('incomplete.flag', { chars: `${say('incomplete.space')} q Q` });
	const short = row(page, 'My short');
	assert.equal(short.querySelector('.la-incomplete-flag').textContent, flag);
	assert.ok(short.classList.contains('la-incomplete'));
	assert.equal(row(page, 'bépo').querySelector('.la-incomplete-flag'), null);
	const bar = (name) => row(page, name).querySelector('.la-bar').className;
	assert.equal(bar('My best'), 'la-bar la-bar-mine');
	assert.equal(bar('bépo'), 'la-bar la-bar-score');
	assert.equal(bar('QWERTY (US)'), 'la-bar la-bar-score');
	assert.ok(page.all('#la-leaders .la-leader-mine').length > 0);
}

async function main() {
	const page = await mountLabels();
	await checkOrigins(page);
	checkFlagsAndColours(page);
	// The count of shown layouts follows the filters.
	await page.choose('la-row-name', 'my');
	assert.equal(page.text('la-table-count'), say('table.count', { shown: 3, total: 5 }));
	await page.choose('la-row-name', '');
	// A collection the data does not know is refused by name.
	const lost = { ...userLayout('lost', 'Lost', 'qwerty'), origin: 'library', source: 'nowhere' };
	assert.throws(() => page.api.addLayouts([lost]), /no library collection nowhere/);
	console.log('OK: the Comparer names, flags and colours its results.');
	process.exit(0);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
