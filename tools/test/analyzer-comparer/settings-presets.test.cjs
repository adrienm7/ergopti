// tools/test/analyzer-comparer/settings-presets.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Score Presets
 * DESCRIPTION:
 * Applies the built-in presets of the mounted Comparer, then saves, applies,
 * renames and removes the user's own, and checks the page and what it keeps.
 *
 * FEATURES & RATIONALE:
 * 1. One page for every case, starting with one preset an older Studio saved.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { open } = require('./settings-helpers.cjs');

const PRESET_IDS = ['balanced', 'pinkies', 'rolls', 'code', 'forgiving'];
const PRESET_NAMES = ['Balanced', 'Pinkies spared', 'Rolls first', 'Programming', 'Forgiving'];
// The page under test, set once by main().
let $,
	one,
	all,
	choose,
	press,
	send,
	document,
	E,
	INFO,
	engine,
	saved,
	parts,
	runs,
	resetRuns,
	attr,
	status,
	undoName,
	focused;

const card = (id) => one(`#la-preset-list button[data-preset="${id}"]`);
/** The five built-in cards, one in use or none. */
const checkCards = (active) => {
	const items = all('#la-preset-list > li');
	assert.equal(items.length, 5);
	items.forEach((item, i) => {
		const button = item.querySelector('button');
		const on = PRESET_IDS[i] === active;
		assert.equal(item.className, `la-preset la-preset-accent-${i + 1}`);
		assert.equal(button.className, 'la-preset-apply');
		assert.equal(button.type, 'button');
		assert.equal(button.dataset.preset, PRESET_IDS[i]);
		assert.equal(attr(button, 'aria-pressed'), String(on));
		assert.equal(button.querySelector('b.la-preset-name').textContent, PRESET_NAMES[i]);
		assert.ok(button.querySelector('small.la-preset-help').textContent.length > 10);
		const badge = button.querySelector('b.la-preset-active');
		assert.equal(badge && badge.textContent, on ? 'In use' : null);
	});
};
const ownItems = () => all('#la-preset-mine > li');
const ownNames = () => saved().presets.map((preset) => preset.name);
const saveAs = async (name) => {
	$('la-preset-name').value = name;
	const sent = await send('la-preset-save', 'submit');
	assert.equal(sent.defaultPrevented, true);
};
const action = (index, id) => one(`#la-preset-mine li[data-index="${index}"] [data-mine="${id}"]`);
const useButton = (index) => ownItems()[index].querySelector('.la-preset-use');
const badges = () => ownItems().map((item) => item.querySelectorAll('.la-preset-active').length);
const openRename = async () => {
	await press(action(1, 'rename'));
	return $('la-preset-rename-field');
};

/** A built-in preset applies whole and can be taken back. */
async function builtInPresets() {
	const SETTINGS = window.LAYOUT_ANALYSIS_SCORE_SETTINGS;
	const defaults = engine;
	checkCards('balanced');
	await choose('la-weight-sfb', '7');
	await choose('la-weight-altgr_usage', '9');
	checkCards(null);
	const mine = parts();
	resetRuns();
	await press(card('pinkies'));
	assert.equal(saved().weights.pinky_load, 1.2);
	assert.deepEqual(saved().weights, SETTINGS.presetConfig('pinkies').weights);
	assert.deepEqual(saved().floors, defaults.floors);
	assert.deepEqual(saved().grades, defaults.grades);
	assert.equal($('la-weight-pinky_load').value, '1.2');
	assert.equal(undoName(), 'Undo: apply preset Pinkies spared');
	assert.equal(status().textContent, 'Pinkies spared applied to every score. Undo');
	assert.equal(status().className, 'la-muted');
	assert.equal($('la-now-score').textContent, 'Pinkies spared');
	assert.equal(runs(), 1);
	checkCards('pinkies');
	const back = status().querySelector('button');
	assert.equal(back.type, 'button');
	assert.equal(back.className, 'la-mine-undo');
	await press(back);
	assert.equal(back.disabled, true);
	assert.deepEqual(parts(), mine);
	assert.equal($('la-weight-sfb').value, '7');
	assert.equal(status().textContent, 'Your settings before Pinkies spared are back.');
	assert.equal(status().className, 'la-muted');
}

/** A preset the engine refuses changes nothing. */
async function refusedPreset() {
	// A preset the engine refuses is said in words; nothing changes.
	const SETTINGS = window.LAYOUT_ANALYSIS_SCORE_SETTINGS;
	const presetConfig = SETTINGS.presetConfig;
	SETTINGS.presetConfig = (id) => (id === 'code' ? { format: 'gone' } : presetConfig(id));
	await choose('la-weight-sfb', '8');
	await press(card('code'));
	SETTINGS.presetConfig = presetConfig;
	let refusal;
	try {
		E.readScoreConfig({ format: 'gone' });
	} catch (error) {
		refusal = INFO.refusal(error);
	}
	assert.equal(status().textContent, `Programming was not applied, nothing changed: ${refusal}`);
	assert.equal(status().className, 'la-error');
	assert.equal(saved().weights.sfb, 8);
	assert.equal(saved().weights.altgr_usage, 9);
}

/** A stale preset is said so; a name saves or replaces one. */
async function savedPresets() {
	// A preset an older Studio saved is said stale, never applied.
	assert.equal($('la-preset-none').hidden, true);
	assert.equal(
		ownItems()[0].querySelector('b.la-preset-stale').textContent,
		'Saved by an older Lab: save it again'
	);
	assert.equal(ownItems()[0].querySelector('.la-preset-active'), null);
	assert.equal(useButton(0).disabled, true);
	await press(action(0, 'remove'));
	assert.equal(ownItems().length, 0);
	assert.equal($('la-preset-none').hidden, false);

	await saveAs('   ');
	assert.equal(status().textContent, 'A layout needs a name: type at least one character.');
	assert.equal(status().className, 'la-error');
	assert.equal(focused(), $('la-preset-name'));
	assert.deepEqual(ownNames(), []);
	await saveAs('  Alpha ');
	assert.equal(status().textContent, 'Preset Alpha saved.');
	assert.equal(status().className, 'la-muted');
	assert.equal($('la-preset-name').value, '');
	assert.equal($('la-preset-none').hidden, true);
	assert.deepEqual(saved().presets, [{ name: 'Alpha', config: E.scoreConfig(parts()) }]);
	await choose('la-weight-sfb', '11');
	await saveAs('Beta');
	await choose('la-weight-sfb', '12');
	await saveAs('Gamma');
	await saveAs('Beta');
	assert.equal(status().textContent, 'Preset Beta updated with the current settings.');
	assert.deepEqual(ownNames(), ['Alpha', 'Beta', 'Gamma']);
	assert.equal(saved().presets[1].config.weights.sfb, 12);
}

/** Each own preset: its name, its actions, whether in use. */
async function presetList() {
	assert.deepEqual(badges(), [0, 1, 1]);
	assert.equal(ownItems()[1].querySelector('b.la-preset-active').textContent, 'In use');
	assert.equal(ownItems()[1].querySelector('.la-preset-stale'), null);
	ownItems().forEach((item, i) => {
		assert.equal(item.className, 'la-preset-own');
		assert.equal(item.dataset.index, String(i));
		assert.equal(item.querySelector('b.la-preset-name').textContent, ownNames()[i]);
		const use = useButton(i);
		assert.equal(use.type, 'button');
		assert.equal(use.disabled, false);
		assert.equal(use.textContent, 'Apply');
		assert.equal(use.className, 'la-mine-button la-preset-use');
		assert.equal(attr(use, 'aria-label'), `Apply ${ownNames()[i]}`);
		assert.equal(use.parentElement.className, 'la-mine-actions');
		assert.equal(action(i, 'rename').dataset.layout, `preset-${i}`);
		assert.ok(attr(action(i, 'remove'), 'aria-label').includes(ownNames()[i]));
	});
	await press(useButton(0));
	assert.equal(saved().weights.sfb, 8);
	assert.equal(status().textContent, 'Alpha applied to every score. Undo');
	assert.equal(undoName(), 'Undo: apply preset Alpha');
	assert.deepEqual(badges(), [1, 0, 0]);
	assert.equal($('la-now-score').textContent, 'Alpha');
}

/** Renaming opens a field; Escape and « Cancel » close it. */
async function renameCancelled() {
	// Rename: Escape and « Cancel » close, an empty name is refused.
	const field = await openRename();
	const form = field.closest('form');
	const [ok, cancel] = form.querySelectorAll('button');
	assert.equal(form.className, 'la-rename');
	assert.equal(form.parentElement.dataset.index, '1');
	assert.equal(form.parentElement.children.length, 1);
	assert.equal(field.className, 'la-rename-input');
	assert.equal(field.value, 'Beta');
	assert.equal(field.maxLength, 60);
	assert.ok(attr(field, 'aria-label').includes('Beta'));
	assert.equal(focused(), field);
	assert.equal(ok.type, 'submit');
	assert.equal(ok.className, 'la-mine-button');
	assert.equal(cancel.type, 'button');
	assert.equal(cancel.className, 'la-mine-button');
	assert.ok(ok.textContent && cancel.textContent && ok.textContent !== cancel.textContent);
	const other = await send(field, 'keydown', { key: 'a' });
	assert.equal(other.defaultPrevented, false);
	assert.equal($('la-preset-rename-field'), field);
	const escape = await send(field, 'keydown', { key: 'Escape' });
	assert.equal(escape.defaultPrevented, true);
	assert.equal(document.getElementById('la-preset-rename-field'), null);
	assert.equal(focused(), action(1, 'rename'));
	await openRename();
	await press($('la-preset-rename-field').closest('form').querySelectorAll('button')[1]);
	assert.equal(document.getElementById('la-preset-rename-field'), null);
	assert.equal(focused(), action(1, 'rename'));
}

/** A new name is kept, an empty one refused. */
async function renameSaved() {
	const field = await openRename();
	field.value = '  ';
	$('la-preset-name').focus();
	const sent = await send(field.closest('form'), 'submit');
	assert.equal(sent.defaultPrevented, true);
	assert.equal(status().textContent, 'A layout needs a name: type at least one character.');
	assert.equal(status().className, 'la-error');
	assert.equal(focused(), field);
	assert.deepEqual(ownNames(), ['Alpha', 'Beta', 'Gamma']);
	field.value = ' Delta ';
	await send(field.closest('form'), 'submit');
	assert.deepEqual(ownNames(), ['Alpha', 'Delta', 'Gamma']);
	assert.equal(status().textContent, 'Beta is now named Delta.');
	assert.equal(status().className, 'la-muted');
	assert.equal(document.getElementById('la-preset-rename-field'), null);
}

/** A removed preset comes back where it was. */
async function removePreset() {
	// Remove, then « Undo » puts it back where it was.
	await press(action(1, 'remove'));
	assert.deepEqual(ownNames(), ['Alpha', 'Gamma']);
	assert.equal(status().textContent, 'Delta removed. Undo');
	assert.equal(focused(), status().querySelector('button'));
	await press(status().querySelector('button'));
	assert.deepEqual(ownNames(), ['Alpha', 'Delta', 'Gamma']);
	assert.equal(ownItems().length, 3);
	assert.equal(status().textContent, 'Delta is back.');
	assert.equal(status().className, 'la-muted');

	// A built-in preset names the settings before one of the user's that matches.
	await press(card('balanced'));
	await saveAs('Mine');
	await press(card('balanced'));
	assert.equal($('la-now-score').textContent, 'Balanced');
}

async function main() {
	const page = await open({
		saved: { presets: [{ name: 'Old', config: { format: 'gone' } }] }
	});
	({
		$,
		one,
		all,
		choose,
		press,
		send,
		document,
		E,
		INFO,
		engine,
		saved,
		parts,
		runs,
		resetRuns,
		attr,
		status,
		undoName,
		focused
	} = page);
	await builtInPresets();
	await refusedPreset();
	await savedPresets();
	await presetList();
	await renameCancelled();
	await renameSaved();
	await removePreset();
	page.restoreConsole();
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
