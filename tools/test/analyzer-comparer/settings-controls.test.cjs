// tools/test/analyzer-comparer/settings-controls.test.cjs

/**
 * ==============================================================================
 * MODULE: Comparer Score Settings Controls
 * DESCRIPTION:
 * Drives the weights, graded costs, floors, ideal finger load and the shortcut
 * and board tables of the mounted Comparer: what each shows, saves and refuses.
 *
 * FEATURES & RATIONALE:
 * 1. One page for every case: a mount is the slow part.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { open } = require('./settings-helpers.cjs');

const FINGERS = ['lp', 'lr', 'lm', 'li', 'ri', 'rm', 'rr', 'rp'];
// The page under test, set once by main().
let $,
	one,
	all,
	choose,
	press,
	settle,
	document,
	dom,
	E,
	INFO,
	engine,
	saved,
	runs,
	resetRuns,
	attr,
	status;

const drawings = [];
let sections;

/** A decorative icon drawn on the 24 × 24 grid; returns its path. */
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
const fingerInput = (id) => $('la-ideal-list').querySelectorAll('input')[FINGERS.indexOf(id)];
const bars = () => $('la-ideal-hands').querySelectorAll('rect.la-ideal-finger');
const values = () => $('la-ideal-hands').querySelectorAll('text.la-ideal-value');
const box = (node) => ['x', 'y', 'width', 'height', 'rx'].map((name) => Number(attr(node, name)));
const X = [10, 34, 58, 82, 118, 142, 166, 190];
/** The eight bars, their values and the two palms. */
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
const cells = (list) => $(list).querySelectorAll('input');

/** A table is checked as a whole: a refused cell keeps nothing. */
const tableCase = async (list, lists, statusId, check, stored) => {
	const input = cells(list)[0];
	const before = JSON.stringify(stored());
	const marked = () => lists.flatMap((id) => cells(id)).map((cell) => attr(cell, 'aria-invalid'));
	resetRuns();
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
	assert.equal(runs(), 0);
	await choose(input, '0.5');
	assert.equal($(statusId).textContent, '');
	assert.equal($(statusId).className, 'la-muted');
	assert.ok(marked().every((value) => value === null));
	assert.equal(runs(), 1);
};
/** Each static settings section has its own icon, once. */
function sectionIcons() {
	// ====== Section icons ======
	sections = all('#la-side-score [data-section-icon]');
	assert.equal(sections.length, 5);
	drawings.push(
		...sections.map((section) => {
			const heading = section.querySelector('.la-heading h2');
			assert.equal(heading.querySelectorAll('.la-section-icon').length, 1);
			assert.equal(heading.firstChild.getAttribute('class'), 'la-section-icon');
			return checkIcon(heading.firstChild);
		})
	);
}

/** The weights stand in six titled groups. */
function weightGroups() {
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
}

/** One card per weight: its field, unit and help. */
function weightCards() {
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
}

/** A penalty has a floor, in its unit. */
function floorFields() {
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
}

/** A graded metric has one control per grade. */
function gradeGroups() {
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
}

/** An edited weight is kept and scores; only access weights retype. */
async function editWeights() {
	// ====== Editing a weight, a floor, a grade ======
	assert.equal($('la-now-score').textContent, 'Balanced');
	await edit('la-weight-sfb', ['', '-1'], '7', () => saved().weights.sfb);
	assert.equal(runs(), 0, 'a weight re-scores without typing the layouts again');
	assert.equal($('la-now-score').textContent, 'Own settings');
	await edit('la-weight-sfs', [], '0', () => saved().weights.sfs);
	await edit('la-weight-altgr_usage', [], '9', () => saved().weights.altgr_usage);
	assert.equal(runs(), 1, 'an access weight types the layouts again');
}

/** Floors and grades refuse what the engine refuses. */
async function editFloorsAndGrades() {
	resetRuns();
	await edit('la-floor-sfb', ['', '-1'], '2', () => saved().floors.sfb);
	await edit('la-floor-lsb', [], '0', () => saved().floors.lsb);
	await edit('la-grade-sfb-two_rows', ['', '-1'], '0', () => saved().grades.sfb.two_rows);
	await edit('la-grade-hand_run-length_3', ['0.5'], '1', () => saved().grades.hand_run.length_3);
	await edit('la-grade-hand_run-growth', ['-0.5'], '0.5', () => saved().grades.hand_run.growth);
	await press('la-grade-alternation-rewarded');
	assert.equal(saved().grades.alternation.rewarded, false);
	assert.equal(runs(), 0);
}

/** The ideal load: a field per finger and its picture. */
function idealFields() {
	// ====== Ideal finger load ======
	const load = E.defaultIdealLoad();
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
}

/** A load the engine refuses is said, an accepted one kept. */
async function idealEdits() {
	const load = E.defaultIdealLoad();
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
	resetRuns();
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
	assert.equal(runs(), 0);
	await choose(fingerInput('lp'), '5.5');
	await choose(fingerInput('li'), '17.5');
	assert.equal(sum.textContent, 'Total: 100.0%');
	assert.equal(sum.className, 'la-muted');
	assert.equal(invalid(), 0);
	assert.deepEqual(saved().idealLoad, { ...load, lp: 5.5, li: 17.5 });
	assert.equal(runs(), 1);
}

/** The shortcut letters, key ease and board weights. */
function tableCells() {
	const shortcuts = E.defaultShortcuts();
	const forms = E.defaultFormFactorWeights();
	// ====== Shortcut and board tables ======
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
}

/** Each table keeps only what the engine accepts. */
async function tableEdits() {
	const shortcuts = E.defaultShortcuts();
	const forms = E.defaultFormFactorWeights();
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
}

/** A redraw keeps one of everything; an ungrouped weight fails. */
async function newWeight() {
	const weights = E.defaultWeights();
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
}

async function main() {
	const page = await open();
	({
		$,
		one,
		all,
		choose,
		press,
		settle,
		document,
		dom,
		E,
		INFO,
		engine,
		saved,
		runs,
		resetRuns,
		attr,
		status
	} = page);
	await sectionIcons();
	await weightGroups();
	await weightCards();
	await floorFields();
	await gradeGroups();
	await editWeights();
	await editFloorsAndGrades();
	await idealFields();
	await idealEdits();
	await tableCells();
	await tableEdits();
	await newWeight();
	page.restoreConsole();
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
