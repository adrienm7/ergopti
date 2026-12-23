// tools/test/test-onboarding-typed-english.cjs

/**
 * ==============================================================================
 * MODULE: The Wizard Asks Whether English Is Typed Too
 * DESCRIPTION:
 * A French correction changes some English words (theatre, naive), and only
 * hotstrings.typed_languages stops it. The first-run wizard offers that choice
 * among the hotstrings on every platform:
 *   - it starts as the setting is recommended, and writes nothing untouched;
 *   - it adds or removes English alone, so another language chosen in the menu
 *     survives a re-run;
 *   - its label exists in every locale and names its examples.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const { openPage, locale } = require('./lib/onboarding-page.cjs');

const PLATFORMS = ['windows', 'macos', 'linux'];
const PATH = 'hotstrings.typed_languages';
const LABEL = 'onboarding.hotstrings.typed_english';
const EXAMPLES = ['theatre', 'naive'];
const EN = locale('en');
const CATALOGUE = JSON.parse(
	fs.readFileSync(shared('ui', '_generated', 'onboarding_catalogue.json'), 'utf8')
);

/** The checkbox of the row the label names. */
function tickOf(page) {
	const rows = page.el('page-checklist-body').querySelectorAll('.check-row');
	const row = rows.find((candidate) => candidate.textContent === EN[LABEL]);
	assert.ok(row, 'the hotstrings page shows the tick');
	return row.children[0];
}

/**
 * Runs the wizard to its end with the hotstrings on.
 * @param {string} platform Driver.
 * @param {object} current Values in force.
 * @param {?boolean} wanted The tick's answer, or null to leave it.
 * @returns {{started: boolean, written: *}} How it started, and the list written.
 */
function answer(platform, current, wanted) {
	const page = openPage(platform, EN, { current });
	let started = null;
	for (let guard = 0; guard < 20; guard++) {
		if (page.el('page-title').textContent === EN['menu.hotstrings.title'] && started === null) {
			page.el('page-yes').checked = true;
			page.el('page-no').checked = false;
			page.el('page-yes').dispatch('change');
			const box = tickOf(page);
			started = box.checked;
			if (wanted !== null) {
				box.checked = wanted;
				box.dispatch('change');
			}
		}
		const finish = page.messages.find((message) => message.action === 'finish');
		if (finish) {
			const written = finish.answers.operations.find((operation) => operation.path === PATH);
			return { started, written: written?.value };
		}
		page.click('btn-next');
	}
	throw new Error('the wizard never finishes');
}

for (const platform of PLATFORMS) {
	const page = CATALOGUE.platforms[platform].pages.find((entry) => entry.id === 'hotstrings');
	const items = page.groups.flatMap((group) => group.items || []);
	const item = items.find((entry) => entry.path === PATH);
	assert.equal(page.groups[0].items?.[0], item, `${platform}: the tick opens the checklist`);

	const fresh = answer(platform, {}, null);
	assert.equal(fresh.started, item.recommended, `${platform}: it starts as recommended`);
	assert.deepEqual(answer(platform, {}, true).written, ['en'], `${platform}: ticked`);
	const german = { [PATH]: ['de'], 'hotstrings.enabled': true };
	assert.deepEqual(answer(platform, german, true).written, ['de', 'en'], `${platform}: added`);
	const both = { [PATH]: ['de', 'en'], 'hotstrings.enabled': true };
	assert.deepEqual(answer(platform, both, false).written, ['de'], `${platform}: removed alone`);
	assert.deepEqual(
		answer(platform, both, null),
		{ started: true, written: undefined },
		`${platform}: an untouched choice is shown and written nowhere`
	);
}

const codes = fs
	.readdirSync(shared('core', 'i18n', 'data', 'locales'))
	.filter((name) => name.endsWith('.json'))
	.map((name) => name.slice(0, -'.json'.length));
for (const code of codes) {
	const text = locale(code)[LABEL];
	assert.ok(text, `${code}: ${LABEL}`);
	for (const example of EXAMPLES) assert.ok(text.includes(example), `${code}: names ${example}`);
}

console.log(
	`ok - typed English in the wizard: ${PLATFORMS.length} platforms, ${codes.length} locales`
);
