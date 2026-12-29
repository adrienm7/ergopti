// tools/test/test-mutation-editor-tools-insight.cjs

/**
 * ==============================================================================
 * MODULE: Editor — What the Editor Says About a Trigger
 * DESCRIPTION:
 * Runs the real editor page: the verdict under the trigger (free, taken, hidden
 * behind another, hiding another, turned off), the suggested triggers, the badge
 * of a hotstring that can never fire, the « Conflicts » filter and the count.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, payload, section, entry } = require('./lib/mutation-editor-tools-page.cjs');

const library = () => [
	section(
		'one',
		[
			entry('btw', 'by the way'),
			entry('btw', 'between'),
			entry(',d', 'des'),
			entry('zzlong', 'long one'),
			entry('off', 'turned off', { enabled: false })
		],
		{ description: 'Mots' }
	),
	section('two', [entry('qq', 'second ★')], { description: '' })
];

const opened = (more = {}, sections = library()) => openEditor(payload(sections, more));
const verdict = (page) => page.$('#trig-verdict');
const said = (page) => [
	verdict(page).textContent,
	verdict(page).dataset.verdict,
	verdict(page).title
];
const suggestions = (page) => Array.from(page.all('.trig-suggestion'));
const badges = (page) => Array.from(page.all('.tag-conflict'));
const about = (page, key, trigger, name) =>
	page.t(key, { '{trigger}': trigger, '{section}': name });

/** Opens the form of a new hotstring with its trigger typed. */
function form(page, trigger) {
	page.click('.btn-add');
	page.wait(1000);
	if (trigger !== undefined) page.type('#e-trig', trigger);
}

// The verdict names the other entry, its category, and shows what it types.
for (const [trigger, key, verdictName, other, name, output] of [
	['btw', 'editor.hotstrings.verdict_taken', 'taken', 'btw', 'Mots', 'by the way'],
	['BTW', 'editor.hotstrings.verdict_taken', 'taken', 'btw', 'Mots', 'by the way'],
	['qq', 'editor.hotstrings.verdict_taken', 'taken', 'qq', 'two', 'second ★'],
	[',date', 'editor.hotstrings.verdict_over', 'over', ',d', 'Mots', 'des'],
	['zzl', 'editor.hotstrings.verdict_under', 'under', 'zzlong', 'Mots', 'long one']
]) {
	const page = opened();
	form(page, trigger);
	assert.deepEqual(said(page), [about(page, key, other, name), verdictName, output], trigger);
}

// A free trigger says so; an empty one says nothing; a turned-off entry neither
// takes a trigger nor hides one.
{
	const page = opened();
	form(page);
	assert.deepEqual(said(page), ['', 'free', '']);
	page.type('#e-trig', 'nouveau');
	assert.deepEqual(said(page), [page.t('editor.hotstrings.verdict_free'), 'free', '']);
	page.type('#e-trig', 'off');
	assert.equal(verdict(page).dataset.verdict, 'free');
}

// The verdict is read out as it is typed, not when the form opens.
{
	const page = opened();
	form(page);
	page.wait(1000);
	assert.equal(page.text('#form-status'), '');
	page.type('#e-trig', 'btw');
	page.wait(1000);
	assert.equal(page.text('#form-status'), verdict(page).textContent);
}

// The entry being edited is not compared with itself.
{
	const page = opened();
	page.run('showEditEntry(0, 3)');
	assert.deepEqual(said(page), [page.t('editor.hotstrings.verdict_free'), 'free', '']);
	assert.equal(suggestions(page).length, 0);
	page.run('showEditEntry(0, 1)');
	assert.equal(verdict(page).dataset.verdict, 'taken');
}

// A turned-off form says only that, whatever the trigger.
{
	const page = opened();
	form(page, 'btw');
	page.tick('#cb-enabled', false);
	assert.deepEqual(said(page), [page.t('editor.hotstrings.verdict_off'), 'off', '']);
	page.wait(1000);
	assert.equal(page.text('#form-status'), page.t('editor.hotstrings.verdict_off'));
	page.tick('#cb-enabled', true);
	assert.equal(verdict(page).dataset.verdict, 'taken');
}

// Each option that changes what fires judges again, at once, and it is heard.
for (const [box, trigger, before, after] of [
	['#cb-auto', '.,d', 'free', 'over'],
	['#cb-word', 'zlo', 'free', 'under'],
	['#cb-case', 'ZZL', 'under', 'free']
]) {
	const page = opened();
	form(page, trigger);
	assert.equal(verdict(page).dataset.verdict, before, box);
	page.$('#form-status').textContent = '';
	page.click(box);
	assert.equal(verdict(page).dataset.verdict, after, box);
	page.wait(1000);
	assert.equal(page.text('#form-status'), verdict(page).textContent, `${box} is heard`);
}

// Free triggers are proposed from the replacement while the trigger is empty.
{
	const page = opened();
	form(page);
	assert.equal(page.$('#trig-suggestions').hidden, true);
	assert.equal(page.$('#trig-suggestions-label').hidden, true);
	page.type('#e-out', '   ');
	assert.equal(page.$('#trig-suggestions').hidden, true, 'a blank replacement proposes nothing');
	page.type('#e-out', 'bientot tres grand');
	assert.equal(page.$('#trig-suggestions').hidden, false);
	assert.equal(page.$('#trig-suggestions-label').hidden, false);
	const buttons = suggestions(page);
	assert.ok(buttons.length > 1 && buttons.length <= 5);
	assert.equal(buttons[0].textContent, 'bn');
	for (const button of buttons) {
		assert.equal(button.type, 'button');
		assert.equal(button.dataset.verdict, 'free');
		assert.equal(button.title, page.t('editor.hotstrings.suggestion_free'));
	}
	assert.equal(page.all('#trig-suggestions li').length, buttons.length);

	// Choosing one writes it, keeps the keyboard in the trigger and judges it.
	const chosen = buttons[0].textContent;
	page.click(buttons[0]);
	assert.equal(page.$('#e-trig').textContent, chosen);
	assert.equal(page.document.activeElement.id, 'e-trig');
	assert.equal(verdict(page).textContent, page.t('editor.hotstrings.verdict_free'));
	assert.equal(suggestions(page).length, 0);
	assert.equal(page.$('#trig-suggestions').hidden, true);
	page.wait(1000);
	assert.equal(page.text('#form-status'), page.t('editor.hotstrings.verdict_free'));
}

// A proposal already taken says so; a turned-off form still proposes.
{
	const page = opened({}, [
		section(
			's',
			['bn', 'bo', 'bnj', 'bon'].map((t) => entry(t, 'x'))
		)
	]);
	form(page);
	page.type('#e-out', 'bonjour');
	const taken = suggestions(page).filter((b) => b.dataset.verdict === 'taken');
	assert.ok(taken.length > 0);
	for (const button of taken)
		assert.equal(button.title, page.t('editor.hotstrings.suggestion_taken'));
	page.tick('#cb-enabled', false);
	assert.ok(suggestions(page).length > 0);
}

// The list marks a hotstring that can never fire, naming the one that wins.
{
	const page = opened({ trigger_char: 'ù' });
	const [badge] = badges(page);
	assert.equal(badges(page).length, 1);
	assert.equal(badge.textContent, page.t('editor.hotstrings.tag_conflict'));
	assert.equal(
		badge.title,
		`${about(page, 'editor.hotstrings.conflict_lost_taken', 'btw', 'Mots')}\n→ by the way`
	);
	assert.equal(badge.closest('.entry-row').querySelector('.e-out').textContent, 'between');
}
{
	const page = opened({ trigger_char: 'ù' }, [
		section('s', [entry('a★', ''), entry('a★', 'z <b>')], { description: 'S' })
	]);
	assert.equal(
		badges(page)[0].title,
		`${about(page, 'editor.hotstrings.conflict_lost_taken', 'a★ (ù)', 'S')}\n→ `
	);
}

const count = (page) => page.text('#list-count');
const filter = (page) => page.$('#conflicts-filter');
const rowsShown = (page) => page.all('.trig-lbl').length;

// The count says how many, and « 12 of 191 » once the list is narrowed.
{
	const page = opened();
	assert.equal(count(page), page.t('editor.hotstrings.list_count', { '{total}': '6' }));
	const field = page.$('#search-input');
	field.value = 'btw';
	page.input(field);
	assert.equal(
		count(page),
		page.t('editor.hotstrings.list_count_filtered', { '{shown}': '2', '{total}': '6' })
	);
	assert.equal(count(opened({}, [])), page.t('editor.hotstrings.list_count', { '{total}': '0' }));
	const many = [
		section(
			's',
			Array.from({ length: 1500 }, (_, i) => entry(`t${i}`, 'x'))
		)
	];
	const large = opened({}, many);
	assert.equal(
		count(large),
		page.t('editor.hotstrings.list_count', { '{total}': (1500).toLocaleString('fr') })
	);
	const search = large.$('#search-input');
	search.value = 't1';
	large.input(search);
	assert.equal(
		count(large),
		page.t('editor.hotstrings.list_count_filtered', {
			'{shown}': (611).toLocaleString('fr'),
			'{total}': (1500).toLocaleString('fr')
		})
	);
}

// The « Conflicts » filter is offered only while there are conflicts.
{
	const clean = opened({}, [section('s', [entry('a', 'b')])]);
	assert.equal(filter(clean).hidden, true);
	clean.click('#conflicts-filter');
	assert.equal(rowsShown(clean), 1);
	assert.equal(filter(clean).getAttribute('aria-pressed'), 'false');

	const page = opened();
	assert.equal(filter(page).hidden, false);
	assert.equal(
		filter(page).textContent,
		page.t('editor.hotstrings.filter_conflicts', { '{count}': '1' })
	);
	assert.equal(filter(page).getAttribute('aria-pressed'), 'false');
	page.click('#conflicts-filter');
	assert.equal(filter(page).getAttribute('aria-pressed'), 'true');
	assert.equal(rowsShown(page), 1);
	assert.equal(page.all('.drag-handle').length, 0);
	assert.equal(page.all('.btn-add').length, 0);
	assert.equal(page.all('.sec-card').length, 1, 'a category without a conflict is not listed');
	page.click('#conflicts-filter');
	assert.equal(rowsShown(page), 6);
	assert.equal(filter(page).getAttribute('aria-pressed'), 'false');

	// Once the last conflict is gone the filter goes with it.
	page.click('#conflicts-filter');
	page.run('D.sections[0].entries.splice(1, 1); render()');
	assert.equal(filter(page).hidden, true);
	assert.equal(rowsShown(page), 5);
	assert.equal(filter(page).getAttribute('aria-pressed'), 'false');
}

// A turned-off duplicate is no conflict.
{
	const page = opened({}, [section('s', [entry('a', '1'), entry('a', '2', { enabled: false })])]);
	assert.equal(filter(page).hidden, true);
	assert.equal(badges(page).length, 0);
}

console.log('[OK] the editor says what a trigger meets and lists the lost hotstrings.');
