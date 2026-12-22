// tools/test/test-onboarding-practice-step.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Practice Step
 * DESCRIPTION:
 * Plays the step that closes the first-run wizard on the three platforms: one
 * shipped hotstring to type, offered only when the answers turn it on.
 *
 * FEATURES & RATIONALE:
 * 1. The hotstring is one the setup really enables: its item is on the wizard's
 *    own checklist and its trigger and output are the hotstring file's.
 * 2. It can always be skipped: Finish stays enabled, and the answers are the
 *    same whether the user tried or not.
 * 3. The trigger is the character chosen two pages earlier, and a button types
 *    it for a keyboard that lacks it.
 *
 * USAGE: node {tools}/test/test-onboarding-practice-step.cjs
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const TOML = require('smol-toml');
const { shared } = require('../lib/paths.cjs');
const { html, openPage, locale, assertStepTexts } = require('./lib/onboarding-page.cjs');

const PLATFORMS = ['windows', 'macos', 'linux'];
const EN = locale('en');
const CATALOGUE = JSON.parse(
	fs.readFileSync(shared('ui', '_generated', 'onboarding_catalogue.json'), 'utf8')
);
const HOTSTRINGS = TOML.parse(
	fs.readFileSync(shared('hotstrings', 'data', 'catalogue', 'magickey.toml'), 'utf8')
);
const isHidden = (page, id) => page.el(id).classList.contains('hidden');
const plain = (text) => text.replace(/[\u2066-\u2069]/g, '');

/** Answers every question, then presses Next up to the import offer. */
function reachImport(page, yes, onHotstrings) {
	for (let guard = 0; guard < 20; guard++) {
		if (!isHidden(page, 'step-import')) return;
		if (page.el('page-title').textContent === EN['menu.hotstrings.title']) {
			page.el('page-yes').checked = yes;
			page.el('page-no').checked = !yes;
			page.el(yes ? 'page-yes' : 'page-no').dispatch('change');
			if (onHotstrings) onHotstrings(page);
		}
		page.click('btn-next');
	}
	throw new Error('the wizard never reaches the import offer');
}

const finished = (page) => page.messages.find((message) => message.action === 'finish');

/** Types a text at the end of the practice field. */
function type(page, text) {
	const input = page.el('practice-input');
	input.value += text;
	input.dispatch('input');
	return input.value;
}

for (const platform of PLATFORMS) {
	const { practice, pages } = CATALOGUE.platforms[platform];

	// The exercise is a real, recommended item of the checklist.
	const items = [];
	(function walk(groups) {
		for (const group of groups) {
			items.push(...(group.items || []));
			walk(group.groups || []);
		}
	})(pages.find((page) => page.id === practice.page).groups);
	const item = items.find((candidate) => candidate.path === practice.path);
	assert.equal(item?.recommended, true, `${platform}: a Yes to the hotstrings brings the exercise`);
	const section = item.label[0].text_ref.split('#')[1];
	const rows = Object.assign({}, ...[HOTSTRINGS[section]].flat());
	assert.equal(rows[practice.trigger]?.output, practice.output, `${platform}: a shipped hotstring`);

	// Without the hotstrings there is nothing to try: the import offer finishes.
	const declined = openPage(platform, EN);
	reachImport(declined, false);
	assert.equal(declined.el('btn-next').textContent, EN['onboarding.finish']);
	declined.click('btn-next');
	assert.ok(finished(declined), `${platform}: a No leaves the flow as it was`);

	// Skipped at once.
	const skipped = openPage(platform, EN);
	reachImport(skipped, true);
	assert.equal(skipped.el('btn-next').textContent, EN['onboarding.next']);
	skipped.click('btn-next');
	assert.equal(isHidden(skipped, 'step-practice'), false, `${platform}: the exercise comes last`);
	assert.equal(isHidden(skipped, 'step-import'), true);
	assert.equal(skipped.el('btn-next').textContent, EN['onboarding.finish']);
	assert.equal(skipped.el('btn-next').disabled, false);
	assert.equal(skipped.el('practice-result').textContent, '');
	skipped.click('btn-next');
	assert.ok(finished(skipped), `${platform}: Finish skips it`);

	// Tried, with a magic key of the user's own.
	const tried = openPage(platform, EN, { magic_key_default: 'ù' });
	reachImport(tried, true);
	tried.click('btn-next');
	const typed = practice.trigger.replace(practice.marker, 'ù');
	assert.ok(
		plain(tried.el('practice-desc').textContent).includes(typed),
		`${platform}: the text names the character the user chose`
	);
	assert.equal(type(tried, practice.trigger), practice.trigger, 'the marker is not that character');
	tried.el('practice-input').value = '';
	assert.equal(
		type(tried, typed.slice(0, -1)),
		typed.slice(0, -1),
		'half a trigger changes nothing'
	);
	assert.equal(tried.el('practice-result').textContent, '');
	tried.click('practice-insert');
	assert.equal(
		tried.el('practice-input').value,
		practice.output,
		`${platform}: the button types it`
	);
	assert.equal(
		plain(tried.el('practice-result').textContent),
		EN['onboarding.practice.success'].replace('{1}', typed).replace('{2}', practice.output),
		`${platform}: the result is said in words`
	);
	tried.click('btn-next');
	assert.deepEqual(finished(tried).answers.import_now, false);
	const twin = openPage(platform, EN, { magic_key_default: 'ù' });
	reachImport(twin, true);
	twin.click('btn-next');
	twin.click('btn-next');
	assert.deepEqual(
		finished(tried).answers,
		finished(twin).answers,
		`${platform}: trying saves nothing`
	);

	// A driver already running types the text itself: it counts the same.
	const live = openPage(platform, EN);
	reachImport(live, true);
	live.click('btn-next');
	type(live, practice.output);
	assert.notEqual(live.el('practice-result').textContent, '');

	// Back, then a No: the step goes and the wizard still finishes.
	live.click('btn-back');
	live.click('btn-back');
	for (let guard = 0; guard < 20; guard++) {
		if (live.el('page-title').textContent === EN['menu.hotstrings.title']) break;
		live.click('btn-back');
	}
	reachImport(live, false);
	live.click('btn-next');
	assert.ok(finished(live), `${platform}: a later No removes the exercise`);
}

// The field is named and described, and the result reaches a screen reader.
assert.match(html, /<label class="question-label" for="practice-input"/);
assert.match(html, /id="practice-input"\s+aria-describedby="practice-desc"/);
assert.match(html, /id="practice-result" role="status" aria-live="polite"/);

const source = fs.readFileSync(shared('ui', 'onboarding', 'practice_step_view.js'), 'utf8');
const used = [...new Set(source.match(/onboarding\.practice\.\w+/g))];
assert.equal(used.length, 6);
const checked = assertStepTexts(used);

console.log(`ok - onboarding practice step: ${PLATFORMS.length} platforms, ${checked} locales`);
