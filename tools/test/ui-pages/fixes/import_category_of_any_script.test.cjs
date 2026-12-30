// tools/test/ui-pages/fixes/import_category_of_any_script.test.cjs

/**
 * ==============================================================================
 * MODULE: Import Category Of Any Script Test
 * DESCRIPTION:
 * An imported hotstring goes to the category its source names, whatever the
 * script the name is written in.
 *
 * ROOT CAUSE ENCODED:
 * Names were compared by their letters a to z alone. Every Russian, Chinese or
 * Arabic name was then the same empty one, and an import poured its hotstrings
 * into the first such category the user already had.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Import, plain, item, planOf } = require('../../support/mutation-import-plan.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('import-category-of-any-script');

const section = (name, description, ...entries) => ({ name, description, entries });
/** Each section after the import: its id, its title and its triggers. */
function imported(sections, ...categories) {
	const model = { sections };
	const rows = categories.map((name, at) => item(`t${at}`, 'text', { category: [name] }));
	const { data } = plain(Import.apply(planOf(model, ...rows), model));
	return data.sections.map(({ name, description, entries }) => [
		name,
		description,
		entries.map(({ trigger }) => trigger)
	]);
}

test('a category of another script is never another one of that script', () => {
	assert.deepEqual(imported([section('work', 'Работа')], 'Личное', '朋友', 'أصدقاء'), [
		['work', 'Работа', []],
		['imported', 'Личное', ['t0']],
		['imported_2', '朋友', ['t1']],
		['imported_3', 'أصدقاء', ['t2']]
	]);
});

test('it is found again whatever its capitals, its accents and its spacing', () => {
	assert.deepEqual(
		imported(
			[section('a', 'Личное  дело'), section('b', 'Été'), section('c', 'ガス')],
			'ЛИЧНОЕ ДЕЛО',
			'ete',
			'ガス'
		),
		[
			['a', 'Личное  дело', ['t0']],
			['b', 'Été', ['t1']],
			['c', 'ガス', ['t2']]
		]
	);
});

test('a mark that makes another word keeps the words apart', () => {
	// In kana and Devanagari the marks are letters of their own, no accents.
	assert.notEqual(Import.foldName('ガス'), Import.foldName('カス'));
	assert.notEqual(Import.foldName('कि'), Import.foldName('का'));
});

test('a name made of signs alone is itself, and no name is empty', () => {
	assert.deepEqual(imported([section('x', '📧')], '💼', ' 📧 '), [
		['x', '📧', ['t1']],
		['imported', '💼', ['t0']]
	]);
	assert.equal(Import.foldName(undefined), '');
	assert.equal(Import.foldName(null), '');
});

test('the id of a new category keeps its plain letters, and counts from two', () => {
	assert.deepEqual(imported([section('mail_pro', 'Autre')], 'Mail & Pro', 'Почта mail', 'Mail'), [
		['mail_pro', 'Autre', ['t0']],
		['mail', 'Почта mail', ['t1']],
		['mail_2', 'Mail', ['t2']]
	]);
});

test('two words are not one', () => {
	assert.deepEqual(imported([section('report', 'Report')], 'Re port', 'Vie  privée'), [
		['report', 'Report', []],
		['re_port', 'Re port', ['t0']],
		['vie_privee', 'Vie  privée', ['t1']]
	]);
});

run();
