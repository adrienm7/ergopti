// tools/test/test-onboarding-typography-page.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Typography Page
 * DESCRIPTION:
 * The first-run wizard offers typography while typing in one click, with an
 * example (maintainer requirement of 2026-12-22). The offer is one generated
 * page of the shared wizard; its answers are manifest paths every host already
 * validates and writes.
 *
 * WHAT IS CHECKED, on each driver platform:
 * 1. The offer follows the hotstrings page, starts at No, and an answer left
 *    alone writes the switch off and no language.
 * 2. One click on Yes is enough: it writes the switch, and the language only
 *    when it is not the default one.
 * 3. The example shows before any answer, and follows the chosen rules.
 * 4. The rules start from the wizard's language, one per interface language,
 *    until the user chooses; a configured language, or a typography already on,
 *    is kept.
 * 5. A No to the hotstrings is recalled where that answer gates the typing.
 *
 * USAGE: node {tools}/test/test-onboarding-typography-page.cjs
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const { fillCatalogue } = require('../lib/product/products.cjs');
const { loadPage } = require('./lib/onboarding-page.cjs');

const ACTIVE = 'hotstrings.typography.active';
const LANGUAGE = 'hotstrings.typography.language';
const EN = fillCatalogue(
	JSON.parse(fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'en.json'), 'utf8'))
);
const EXAMPLES = JSON.parse(
	fs.readFileSync(shared('hotstrings', 'data', 'typography.json'), 'utf8')
).languages;
const HOTSTRINGS_GATE = { windows: true, macos: true, linux: false };

/** A wizard on its typography page. */
function atTypography(platform, { locale = 'fr', current = {} } = {}) {
	const page = loadPage();
	const host = { gesture_registration: false };
	page.window.initData({
		platform,
		locale,
		current,
		strings: EN,
		capabilities: host,
		empty_config_dir: '/srv/'
	});
	let before = '';
	for (let left = 20; page.el('page-title').textContent !== EN['menu.hotstrings.typography']; ) {
		assert.ok(left-- > 0, `${platform}: the wizard never offers the typography`);
		before = page.el('page-title').textContent;
		page.click('btn-next');
	}
	assert.equal(before, EN['menu.hotstrings.title'], `${platform}: right after the hotstrings`);
	return page;
}

/** Selects a radio button of the page. */
function select(radio) {
	radio.checked = true;
	radio.dispatch('change');
}

/** The list of the rules' languages. */
const rules = (page) => page.el('page-controls').children[0].children[1];

const chosen = (page) => rules(page).value;

const example = (page) =>
	page
		.el('page-example')
		.children.map((element) =>
			element.children.length > 0 ? element.children[0].textContent : element.textContent
		);

const shownFor = (language) => [
	EN['onboarding.typography.typed'],
	EXAMPLES[language].example.typed,
	EN['onboarding.typography.shown'],
	EXAMPLES[language].example.shown
];

/** Finishes the wizard and returns what it writes of the typography. */
function finish(page) {
	page.messages.splice(0);
	for (let left = 20; left > 0; left--) {
		page.click('btn-next');
		const sent = page.messages.find((message) => message.action === 'finish');
		if (sent)
			return Object.fromEntries(
				sent.answers.operations
					.filter((operation) => [ACTIVE, LANGUAGE].includes(operation.path))
					.map((operation) => [operation.path, operation.value])
			);
	}
	throw new Error('the wizard never finishes');
}

for (const platform of Object.keys(HOTSTRINGS_GATE)) {
	const declined = atTypography(platform);
	assert.equal(declined.el('page-no').checked, true, `${platform}: the offer starts at No`);
	assert.deepEqual(example(declined), shownFor('fr'), `${platform}: the example shows at once`);
	assert.equal(
		declined.el('page-hotstrings-off').classList.contains('hidden'),
		!HOTSTRINGS_GATE[platform],
		`${platform}: a No to the hotstrings is recalled where it gates the typing`
	);
	assert.deepEqual(finish(declined), { [ACTIVE]: false });

	const french = atTypography(platform);
	select(french.el('page-yes'));
	assert.deepEqual(finish(french), { [ACTIVE]: true }, `${platform}: one click is enough`);

	for (const locale of Object.keys(EXAMPLES).filter((code) => code !== 'fr')) {
		const other = atTypography(platform, { locale });
		assert.deepEqual(example(other), shownFor(locale), `${platform}: ${locale} has its rules`);
		select(other.el('page-yes'));
		assert.deepEqual(finish(other), { [ACTIVE]: true, [LANGUAGE]: locale });
	}

	const picked = atTypography(platform, { locale: 'en' });
	select(picked.el('page-yes'));
	assert.deepEqual(
		rules(picked).children.map((option) => option.value),
		Object.keys(EXAMPLES),
		`${platform}: every interface language, in the order of the menus`
	);
	rules(picked).value = 'fr';
	rules(picked).dispatch('change');
	assert.deepEqual(example(picked), shownFor('fr'), `${platform}: the example follows the rules`);
	picked.click('btn-back');
	picked.click('btn-next');
	assert.equal(chosen(picked), 'fr', `${platform}: a choice is never followed over`);
	assert.deepEqual(finish(picked), { [ACTIVE]: true });

	const kept = atTypography(platform, { locale: 'fr', current: { [LANGUAGE]: 'en' } });
	assert.equal(chosen(kept), 'en', `${platform}: a configured language is kept`);
	const running = atTypography(platform, { locale: 'en', current: { [ACTIVE]: true } });
	assert.equal(running.el('page-yes').checked, true);
	assert.equal(chosen(running), 'fr', `${platform}: rules in force are kept`);
}

console.log(
	'[OK] onboarding typography page: offered in one click, with its example, on 3 systems.'
);
