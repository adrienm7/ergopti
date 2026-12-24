// tools/test/analyzer-comparer/settings.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Score Settings And Layout Import
 * DESCRIPTION:
 * Drives the mounted Comparer's score settings (presets, weights, graded costs,
 * floors, ideal finger load, shortcut and board tables, export, import, reset)
 * and checks what the page shows, saves and calls.
 *
 * FEATURES & RATIONALE:
 * 1. One page for every case: a mount is the slow part.
 * 2. Numbers come from the engine's public API or are the inputs typed here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { mount, read, dom } = require('../lib/comparer-mount.cjs');

const PRESET_IDS = ['balanced', 'pinkies', 'rolls', 'code', 'forgiving'];
const PRESET_NAMES = ['Balanced', 'Pinkies spared', 'Rolls first', 'Programming', 'Forgiving'];
const FINGERS = ['lp', 'lr', 'lm', 'li', 'ri', 'rm', 'rr', 'rp'];

async function main() {
	const page = await mount({
		saved: { presets: [{ name: 'Old', config: { format: 'gone' } }] }
	});
	const { $, one, all, choose, press, settle } = page;
	const document = page.document;
	const E = read('LAYOUT_ANALYSIS');
	const INFO = window.LAYOUT_ANALYSIS_INFO;
	const HOST = window.LAYOUT_ANALYSIS_HOST;
	const SETTINGS = window.LAYOUT_ANALYSIS_SCORE_SETTINGS;
	let runs = 0;
	page.comparer.onResults(() => runs++);
	runs = 0;

	// What a visit saved, over the engine's defaults for what it has not written yet.
	const engine = {
		weights: E.defaultWeights(),
		floors: E.defaultFloors(),
		grades: E.defaultGrades(),
		idealLoad: { ...E.defaultIdealLoad() },
		shortcuts: E.defaultShortcuts(),
		formWeights: E.defaultFormFactorWeights()
	};
	const saved = () => ({ ...engine, ...page.saved() });
	const parts = () => {
		const { weights, floors, grades, idealLoad, shortcuts, formWeights } = saved();
		return { weights, floors, grades, idealLoad, shortcuts, formWeights };
	};
	const attr = (node, name) => node.getAttribute(name);
	const status = () => $('la-config-status');
	const undoName = () => attr($('la-undo'), 'aria-label');
	const focused = () => document.activeElement;
	const event = (type, more) =>
		new dom.Event(type, { bubbles: true, cancelable: true, ...(more || {}) });
	const send = async (target, type, more) => {
		const sent = event(type, more);
		(typeof target === 'string' ? $(target) : target).dispatchEvent(sent);
		await settle();
		return sent;
	};
	const defaults = parts();
	assert.deepEqual(defaults, engine);

	// ====== Section icons ======
	const sections = all('#la-side-score [data-section-icon]');
	assert.equal(sections.length, 5);
	const checkIcon = (icon) => {
		assert.equal(icon.localName, 'svg');
		assert.equal(icon.namespaceURI, 'http://www.w3.org/2000/svg');
		assert.equal(attr(icon, 'viewBox'), '0 0 24 24');
		assert.equal(attr(icon, 'aria-hidden'), 'true');
		assert.equal(attr(icon, 'focusable'), 'false');
		assert.equal(icon.children.length, 1);
		assert.equal(icon.firstElementChild.localName, 'path');
		assert.match(attr(icon.firstElementChild, 'd'), /^M\d/);
		return attr(icon.firstElementChild, 'd');
	};
	const drawings = sections.map((section) => {
		const heading = section.querySelector('.la-heading h2');
		assert.equal(heading.querySelectorAll('.la-section-icon').length, 1);
		assert.equal(heading.firstChild.getAttribute('class'), 'la-section-icon');
		return checkIcon(heading.firstChild);
	});

	// ====== Weight groups ======
	const groups = all('#la-weight-list section');
	const GROUPS = ['pairs', 'rolls', 'load', 'position', 'access', 'bonuses'];
	assert.equal(groups.length, GROUPS.length);
	groups.forEach((section, i) => {
		const id = GROUPS[i];
		assert.equal(attr(section, 'class'), `la-weight-group la-accent-${i + 1}`);
		const heading = section.querySelector('h3');
		assert.equal(attr(section, 'aria-labelledby'), `la-weight-group-${id}`);
		assert.equal(heading.id, `la-weight-group-${id}`);
		assert.equal(attr(heading, 'class'), 'la-group-heading');
		assert.ok(heading.textContent.length > 3);
		drawings.push(checkIcon(heading.firstChild));
		assert.ok(section.querySelector('p.la-muted').textContent.length > 20);
		assert.equal(section.querySelector('ul').className, 'la-weight-list');
	});
	assert.equal(new Set(drawings).size, drawings.length, 'each section has its own icon');

	// ====== Weight cards, floors, grades ======
	const weights = E.defaultWeights();
	assert.equal(all('#la-weight-list li.la-weight-card').length, Object.keys(weights).length);
	for (const [id, weight] of Object.entries(weights)) {
		const input = $(`la-weight-${id}`);
		const unit = E.METRICS[id].unit === 'mm' ? 'mm' : '%';
		const direction = E.METRICS[id].better === 'lower' ? 'lost' : 'gained';
		assert.equal(input.value, String(weight), id);
		assert.equal(input.type, 'number');
		assert.equal(input.min, '0');
		assert.equal(input.step, 'any');
		assert.equal(attr(input, 'aria-describedby'), `la-weight-${id}-unit la-weight-${id}-help`);
		assert.equal($(`la-weight-${id}-unit`).textContent, `points ${direction} per ${unit}`);
		assert.equal($(`la-weight-${id}-unit`).className, 'la-weight-unit');
		assert.ok($(`la-weight-${id}-help`).textContent.length > 20);
		assert.equal($(`la-weight-${id}-help`).className, 'la-weight-help');
		const card = input.closest('li');
		assert.equal(card.querySelector('label').htmlFor, `la-weight-${id}`);
		assert.equal(card.querySelector('label').className, 'la-weight-name');
		assert.equal(card.querySelector('label').parentElement.className, 'la-weight-top');
		assert.equal(card.querySelector('[data-info]').dataset.info, id);
		assert.equal(input.parentElement.className, 'la-weight-field');
		assert.equal(Boolean(document.getElementById(`la-floor-${id}`)), id in E.defaultFloors(), id);
		assert.equal(Boolean(card.querySelector('fieldset')), id in E.defaultGrades(), id);
	}
	for (const [id, unit] of [
		['sfb', '%'],
		['distance', 'mm']
	]) {
		const field = $(`la-floor-${id}`);
		const name = one(`label[for="la-weight-${id}"]`).textContent;
		assert.equal(field.value, '0');
		assert.equal(field.type, 'number');
		assert.equal(field.min, '0');
		assert.equal(field.step, 'any');
		assert.equal(attr(field, 'aria-label'), `Floor of ${name}`);
		assert.equal(attr(field, 'aria-describedby'), `la-floor-${id}-unit la-floor-${id}-help`);
		assert.equal($(`la-floor-${id}-unit`).textContent, `${unit}: no points lost below it`);
		assert.equal($(`la-floor-${id}-unit`).className, 'la-weight-unit');
		assert.ok($(`la-floor-${id}-help`).textContent.includes(`part of ${name} above`));
		assert.equal($(`la-floor-${id}-help`).className, 'la-weight-help la-floor-help');
		assert.equal(field.parentElement.className, 'la-weight-field la-floor-field');
		assert.equal(one(`label[for="la-floor-${id}"]`).textContent, 'Floor');
		assert.equal(one(`label[for="la-floor-${id}"]`).className, 'la-floor-name');
	}
	const grades = E.defaultGrades();
	for (const [id, table] of Object.entries(grades)) {
		const group = $(`la-weight-${id}`).closest('li').querySelector('fieldset');
		assert.equal(group.className, 'la-grade-group');
		assert.equal(group.querySelector('legend').className, 'la-floor-name');
		assert.ok(group.querySelector('legend').textContent.length > 2);
		assert.equal($(`la-grades-${id}-help`).className, 'la-weight-help');
		assert.ok($(`la-grades-${id}-help`).textContent.length > 20);
		assert.equal(group.querySelector('ul').className, 'la-grade-list');
		assert.equal(group.querySelectorAll('li').length, Object.keys(table).length);
		for (const [grade, value] of Object.entries(table)) {
			const inputId = `la-grade-${id}-${grade}`;
			const input = $(inputId);
			const label = one(`label[for="${inputId}"]`);
			assert.equal(label.className, 'la-grade-name');
			assert.ok(label.textContent.length > 0 && !label.textContent.startsWith('layout_analysis'));
			assert.equal(input.parentElement.className, 'la-weight-field');
			if (id === 'alternation') {
				assert.equal(input.type, 'checkbox');
				assert.equal(input.checked, value);
				assert.equal(attr(input, 'aria-describedby'), `la-grades-${id}-help`);
				assert.equal(input.nextElementSibling, label);
				assert.equal(input.parentElement.children.length, 2);
				continue;
			}
			assert.equal(input.type, 'number');
			assert.equal(input.value, String(value));
			assert.equal(input.min, String(E.gradeMinimum(id, grade)));
			assert.equal(input.step, 'any');
			assert.equal(attr(input, 'aria-describedby'), `${inputId}-unit la-grades-${id}-help`);
			assert.equal($(`${inputId}-unit`).className, 'la-weight-unit');
			assert.equal(
				$(`${inputId}-unit`).textContent,
				id === 'hand_run' ? '× a keystroke' : '× the weight'
			);
		}
	}

	// ====== Editing a weight, a floor, a grade ======
	assert.equal($('la-now-score').textContent, 'Balanced');
	/** A number field's refusals and acceptance: invalid values are marked, not kept. */
	const edit = async (id, refused, accepted, stored) => {
		const before = stored();
		for (const value of refused) {
			await choose(id, value);
			assert.equal(attr($(id), 'aria-invalid'), 'true', `${id} « ${value} » is refused`);
			assert.equal(stored(), before, `${id} « ${value} » is not kept`);
		}
		await choose(id, accepted);
		assert.equal(attr($(id), 'aria-invalid'), null, id);
		assert.equal(stored(), Number(accepted), id);
	};
	await edit('la-weight-sfb', ['', '-1'], '7', () => saved().weights.sfb);
	assert.equal(runs, 0, 'a weight re-scores without typing the layouts again');
	assert.equal($('la-now-score').textContent, 'Own settings');
	await edit('la-weight-sfs', [], '0', () => saved().weights.sfs);
	await edit('la-weight-altgr_usage', [], '9', () => saved().weights.altgr_usage);
	assert.equal(runs, 1, 'an access weight types the layouts again');
	await edit('la-floor-sfb', ['', '-1'], '2', () => saved().floors.sfb);
	await edit('la-floor-lsb', [], '0', () => saved().floors.lsb);
	await edit('la-grade-sfb-two_rows', ['', '-1'], '0', () => saved().grades.sfb.two_rows);
	await edit('la-grade-hand_run-length_3', ['0.5'], '1', () => saved().grades.hand_run.length_3);
	await edit('la-grade-hand_run-growth', ['-0.5'], '0.5', () => saved().grades.hand_run.growth);
	await press('la-grade-alternation-rewarded');
	assert.equal(saved().grades.alternation.rewarded, false);
	assert.equal(runs, 1);

	// ====== Presets: the cards ======
	const card = (id) => one(`#la-preset-list button[data-preset="${id}"]`);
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
	checkCards(null);
	const mine = parts();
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
	assert.equal(runs, 2);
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

	// A preset the engine refuses is said in words; nothing changes.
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

	// ====== Presets: the user's own ======
	const ownItems = () => all('#la-preset-mine > li');
	const ownNames = () => saved().presets.map((preset) => preset.name);
	const saveAs = async (name) => {
		$('la-preset-name').value = name;
		const sent = await send('la-preset-save', 'submit');
		assert.equal(sent.defaultPrevented, true);
	};
	const action = (index, id) =>
		one(`#la-preset-mine li[data-index="${index}"] [data-mine="${id}"]`);
	const useButton = (index) => ownItems()[index].querySelector('.la-preset-use');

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

	const badges = () => ownItems().map((item) => item.querySelectorAll('.la-preset-active').length);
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

	// Rename: Escape and « Cancel » close, an empty name is refused.
	const openRename = async () => {
		await press(action(1, 'rename'));
		return $('la-preset-rename-field');
	};
	let field = await openRename();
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
	field = await openRename();
	field.value = '  ';
	$('la-preset-name').focus();
	let sent = await send(field.closest('form'), 'submit');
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

	// ====== Ideal finger load ======
	const load = E.defaultIdealLoad();
	const fingerInput = (id) => $('la-ideal-list').querySelectorAll('input')[FINGERS.indexOf(id)];
	const bars = () => $('la-ideal-hands').querySelectorAll('rect.la-ideal-finger');
	const values = () => $('la-ideal-hands').querySelectorAll('text.la-ideal-value');
	const box = (node) => ['x', 'y', 'width', 'height', 'rx'].map((name) => Number(attr(node, name)));
	const X = [10, 34, 58, 82, 118, 142, 166, 190];
	const checkHands = (heights, shown) => {
		assert.deepEqual(
			bars().map((bar) => bar.dataset.finger),
			FINGERS
		);
		bars().forEach((bar, i) => {
			assert.equal(bar.namespaceURI, 'http://www.w3.org/2000/svg');
			assert.deepEqual(box(bar), [X[i], 100 - heights[i], 20, heights[i], 9], FINGERS[i]);
			const text = values()[i];
			assert.equal(Number(attr(text, 'x')), X[i] + 10);
			assert.equal(Number(attr(text, 'y')), 96 - heights[i]);
			assert.equal(text.textContent, shown[i]);
		});
		const palms = $('la-ideal-hands').querySelectorAll('rect.la-ideal-palm');
		assert.deepEqual(palms.map(box), [
			[8, 102, 96, 16, 8],
			[116, 102, 96, 16, 8]
		]);
		assert.equal($('la-ideal-hands').children.length, 18);
	};
	const rows = all('#la-ideal-list > li');
	assert.equal(rows.length, 8);
	FINGERS.forEach((id, i) => {
		const input = fingerInput(id);
		assert.equal(rows[i].className, 'la-weight-item');
		assert.equal(rows[i].firstElementChild.className, 'la-weight');
		assert.ok(rows[i].textContent.length > 3 && !rows[i].textContent.includes('layout_'));
		assert.equal(input.type, 'number');
		assert.equal(input.min, '0');
		assert.equal(input.max, '100');
		assert.equal(input.step, 'any');
		assert.equal(input.value, String(load[id]));
	});
	// Each bar against the 20 % the picture is scaled to at least.
	checkHands(
		[26, 46, 62, 66, 66, 62, 46, 26],
		FINGERS.map((id) => INFO.format(load[id], 0))
	);
	assert.equal($('la-ideal-sum').textContent, 'Total: 100.0%');

	const refusalOf = (given) => {
		try {
			E.idealLoad(given);
		} catch (error) {
			return `This load cannot be used: ${INFO.refusal(error)}`;
		}
		throw new Error('the engine accepts the load');
	};
	const invalid = () =>
		FINGERS.map((id) => attr(fingerInput(id), 'aria-invalid')).filter((v) => v === 'true').length;
	const sum = $('la-ideal-sum');
	runs = 0;
	// A share above 20 % rescales the bars.
	await choose(fingerInput('lp'), '40');
	assert.equal(sum.textContent, refusalOf({ ...load, lp: 40 }));
	assert.equal(sum.className, 'la-error');
	assert.equal(invalid(), 8);
	assert.equal(Number(attr(bars()[0], 'height')), 80);
	assert.equal(Number(attr(bars()[3], 'height')), 33);
	// An empty share is no number, drawn as nothing: not a zero.
	await choose(fingerInput('lp'), '');
	assert.equal(sum.textContent, refusalOf({ ...load, lp: NaN }));
	assert.equal(Number(attr(bars()[0], 'height')), 4);
	assert.equal(values()[0].textContent, '0');
	assert.deepEqual(saved().idealLoad, load);
	assert.equal(runs, 0);
	await choose(fingerInput('lp'), '5.5');
	await choose(fingerInput('li'), '17.5');
	assert.equal(sum.textContent, 'Total: 100.0%');
	assert.equal(sum.className, 'la-muted');
	assert.equal(invalid(), 0);
	assert.deepEqual(saved().idealLoad, { ...load, lp: 5.5, li: 17.5 });
	assert.equal(runs, 1);

	// ====== Shortcut and board tables ======
	const shortcuts = E.defaultShortcuts();
	const forms = E.defaultFormFactorWeights();
	const cells = (list) => $(list).querySelectorAll('input');
	for (const [list, table, max, name] of [
		['la-shortcut-letters', shortcuts.letters, '10', (id) => id.toUpperCase()],
		['la-shortcut-ease', shortcuts.ease, '1', (id) => id],
		['la-form-list', forms, '', null]
	]) {
		assert.equal(cells(list).length, Object.keys(table).length, list);
		Object.entries(table).forEach(([id, value], i) => {
			const input = cells(list)[i];
			assert.equal(input.dataset.id, id);
			assert.equal(input.value, String(value));
			assert.equal(input.type, 'number');
			assert.equal(input.min, '0');
			assert.equal(input.step, 'any');
			assert.equal(attr(input, 'max') || '', max);
			const label = input.parentElement;
			assert.equal(label.className, 'la-weight');
			assert.equal(label.parentElement.className, 'la-weight-item');
			if (name) assert.equal(label.textContent, name(id));
			else assert.ok(label.textContent.length > 1 && !label.textContent.includes('layout_'));
		});
	}
	const tableCase = async (list, lists, statusId, check, stored) => {
		const input = cells(list)[0];
		const before = JSON.stringify(stored());
		const marked = () => lists.flatMap((id) => cells(id)).map((cell) => attr(cell, 'aria-invalid'));
		runs = 0;
		await choose(input, '');
		let reason;
		try {
			check(input.dataset.id);
		} catch (error) {
			reason = INFO.refusal(error);
		}
		assert.equal($(statusId).textContent, `Not kept: ${reason}`);
		assert.equal($(statusId).className, 'la-error');
		assert.ok(marked().every((value) => value === 'true'));
		assert.equal(JSON.stringify(stored()), before);
		assert.equal(runs, 0);
		await choose(input, '0.5');
		assert.equal($(statusId).textContent, '');
		assert.equal($(statusId).className, 'la-muted');
		assert.ok(marked().every((value) => value === null));
		assert.equal(runs, 1);
	};
	const letterLists = ['la-shortcut-letters', 'la-shortcut-ease'];
	await tableCase(
		'la-shortcut-letters',
		letterLists,
		'la-shortcuts-status',
		(id) => E.shortcuts({ ...shortcuts, letters: { ...shortcuts.letters, [id]: NaN } }),
		() => saved().shortcuts
	);
	assert.equal(saved().shortcuts.letters.a, 0.5);
	await tableCase(
		'la-form-list',
		['la-form-list'],
		'la-forms-status',
		(id) => E.formFactorWeights({ ...forms, [id]: NaN }),
		() => saved().formWeights
	);
	assert.equal(Object.values(saved().formWeights)[0], 0.5);

	// ====== Export ======
	const current = () => `${JSON.stringify(E.scoreConfig(parts()), null, '\t')}\n`;
	await choose('la-weight-sfb', '6');
	await choose('la-floor-sfs', '1');
	await choose('la-grade-sfb-same_row', '3');
	await press('la-config-export');
	assert.equal(page.blobs.length, 1);
	assert.equal(page.blobs[0].type, 'application/json');
	const exported = await page.blobs[0].text();
	assert.equal(exported, current());
	assert.deepEqual(document.downloads, [
		{ name: 'ergopti-score-settings.json', href: 'blob:test/1' }
	]);
	assert.equal(all('a[download]').length, 0, 'the link leaves the page');
	assert.equal(status().textContent, 'Settings downloaded as ergopti-score-settings.json.');
	assert.equal(status().className, 'la-muted');
	await new Promise((resolve) => setTimeout(resolve, 5));
	assert.deepEqual(page.revoked, ['blob:test/1']);
	const writes = [];
	HOST.saveFile = async (name, text) => {
		writes.push([name, text]);
		return '/home/me/score.json';
	};
	await press('la-config-export');
	assert.deepEqual(writes, [['ergopti-score-settings.json', exported]]);
	assert.equal(status().textContent, 'Settings saved: /home/me/score.json');
	assert.equal(status().className, 'la-muted');
	assert.equal(page.blobs.length, 1, 'the host saves, the browser does not');
	for (const [thrown, code] of [
		[Object.assign(new Error('no'), { code: 'EACCES' }), 'EACCES'],
		[new Error('boom'), 'Error: boom'],
		[undefined, 'undefined']
	]) {
		HOST.saveFile = () => Promise.reject(thrown);
		await press('la-config-export');
		assert.equal(status().textContent, `The settings could not be saved (${code}).`);
		assert.equal(status().className, 'la-error');
	}

	// ====== Import ======
	const settingsFile = async (name, text) => {
		const input = $('la-config-import');
		input.files = name ? [{ name, text: async () => text }] : [];
		input.value = 'C:\\fakepath';
		await send(input, 'change');
		assert.equal(input.value, '', 'the same file can be chosen again');
	};
	const kept = parts();
	const said = status().textContent;
	await settingsFile(null);
	assert.equal(status().textContent, said);
	await settingsFile('bad.json', '{');
	assert.equal(
		status().textContent,
		`bad.json was not imported, nothing changed: ${INFO.refusal(new SyntaxError())}`
	);
	assert.equal(status().className, 'la-error');
	assert.deepEqual(parts(), kept);
	const incoming = E.scoreConfig({
		...defaults,
		weights: { ...defaults.weights, sfb: 4 },
		idealLoad: { ...load, lp: 4.5, li: 18.5 },
		shortcuts: { ...shortcuts, letters: { ...shortcuts.letters, a: 1 } },
		formWeights: { ...forms, 40: 3 }
	});
	runs = 0;
	await settingsFile('theirs.json', JSON.stringify(incoming));
	assert.equal(status().textContent, 'Settings imported from theirs.json.');
	assert.equal(status().className, 'la-muted');
	assert.equal(undoName(), 'Undo: import theirs.json');
	assert.equal(runs, 1);
	assert.deepEqual(E.scoreConfig(parts()), incoming);
	assert.equal($('la-weight-sfb').value, '4');
	assert.equal(fingerInput('lp').value, '4.5');
	assert.equal(cells('la-shortcut-letters')[0].value, '1');
	assert.equal(cells('la-form-list')[0].value, '3');

	// ====== Reset all ======
	const offer = () => one('#la-config-label').closest('section').querySelector('p.la-undo');
	assert.equal(status().previousElementSibling, offer());
	assert.equal(offer().textContent, '');
	await choose('la-floor-sfs', '1');
	await choose('la-grade-sfb-same_row', '3');
	const before = parts();
	await press('la-config-reset');
	assert.deepEqual(parts(), defaults);
	assert.equal(status().textContent, '');
	assert.equal(status().className, 'la-muted');
	assert.equal(undoName(), 'Undo: restore Import, export and reset');
	assert.equal($('la-weight-sfb').value, String(defaults.weights.sfb));
	assert.equal(offer().textContent, 'Import, export and reset: defaults restored. Undo');
	await press(offer().querySelector('button'));
	assert.deepEqual(parts(), before);
	assert.equal($('la-floor-sfs').value, '1');
	assert.equal(focused(), $('la-config-reset'));
	await press('la-config-reset');
	assert.ok(offer().querySelector('button'));
	await press('la-config-reset');
	assert.equal(offer().textContent, '', 'nothing to restore, nothing to offer');

	// A weight the engine gains must join a group before the page draws it.
	const defaultWeights = E.defaultWeights;
	E.defaultWeights = () => ({ ...defaultWeights(), newcomer: 1 });
	assert.throws(
		() => document.dispatchEvent(new dom.Event('i18n:applied')),
		/the weight newcomer is in no WEIGHT_GROUPS group/
	);
	E.defaultWeights = defaultWeights;
	document.dispatchEvent(new dom.Event('i18n:applied'));
	await settle();
	for (const section of sections)
		assert.equal(section.querySelectorAll('.la-heading .la-section-icon').length, 1);
	assert.equal(all('#la-weight-list li.la-weight-card').length, Object.keys(weights).length);
	assert.equal(bars().length, 8);
	page.restoreConsole();
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
