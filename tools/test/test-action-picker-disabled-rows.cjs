// tools/test/test-action-picker-disabled-rows.cjs

/**
 * ==============================================================================
 * MODULE: Action Picker Disabled Rows (behavioural)
 * DESCRIPTION:
 * Runs the shared picker page (common/ui/action_picker/script.js) against a
 * minimal DOM and checks what a host-greyed row does.
 *
 * ROOT CAUSE ENCODED:
 * The picker had no way to say "this machine cannot run this action": a row was
 * either listed as if it worked or hidden, and a hidden row reads as a bug. A
 * host now marks an action `disabled` with a `hint` when it has proven a
 * requirement absent (Linux: a missing tool, a Wayland session for an
 * X11-only action). Such a row must stay visible with its reason, and must be
 * impossible to pick — by click, by arrow keys or by Enter — because a greyed
 * row that still confirms is the silent no-op binding this exists to prevent.
 *
 * The search field is the combobox that drives those rows. Naming the
 * highlighted row as its active descendant from the start, it was read, when
 * it took the focus, as that row (« Taper un texte, current action, 1 of 3 »),
 * never by its name (NVDA, 2026-12-13): it names the row only once the arrows
 * or the search moved the highlight, and keeps the attribute, empty, so the
 * keyboard walk still sees it drive its list boxes.
 *
 * The Workflows and Tray menu sections are preset rows: each confirms its own
 * action with its value, a greyed tray row keeps its reason, and « New
 * workflow… » asks the host for the workflow editor.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/product/products.cjs');

const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');
const vm = require('vm');
const { loadSearchStatus } = require('./support/search-status-page.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const SCRIPT = path.join(ROOT, repoPaths.rel('lab.ui'), 'action_picker', 'script.js');

/** A DOM element with just what the page script touches. */
class FakeElement {
	constructor(tag, id) {
		this.tagName = tag;
		this.id = id || '';
		this.children = [];
		this.listeners = {};
		this.attributes = {};
		this.dataset = {};
		this.style = {};
		this.hidden = false;
		this.textContent = '';
		this.value = '';
		this.placeholder = '';
		this.title = '';
		this._classes = new Set();
		const self = this;
		this.classList = {
			add: (c) => self._classes.add(c),
			remove: (c) => self._classes.delete(c),
			contains: (c) => self._classes.has(c)
		};
	}
	set className(v) {
		this._classes = new Set(String(v).split(/\s+/).filter(Boolean));
	}
	get className() {
		return [...this._classes].join(' ');
	}
	set innerHTML(v) {
		if (v === '') this.children = [];
	}
	appendChild(child) {
		child.parent = this;
		this.children.push(child);
		return child;
	}
	/** The page's delegation only asks for the option a click landed in. */
	closest(selector) {
		if (selector !== '[role="option"]') throw new Error('unexpected closest(' + selector + ')');
		for (let node = this; node; node = node.parent)
			if (node.attributes.role === 'option') return node;
		return null;
	}
	addEventListener(type, fn) {
		(this.listeners[type] = this.listeners[type] || []).push(fn);
	}
	setAttribute(name, value) {
		this.attributes[name] = String(value);
	}
	scrollIntoView() {}
	focus() {}
	dispatch(type, event) {
		for (const fn of this.listeners[type] || []) fn(event || { preventDefault() {} });
	}
	/** Every element under this one, in document order. */
	descendants() {
		return this.children.flatMap((child) => [child, ...child.descendants()]);
	}
	text() {
		return this.textContent + this.children.map((c) => c.text()).join('');
	}
}

const ELEMENT_IDS = [
	'title',
	'subtitle',
	'search',
	'search-bar',
	'btn-cancel',
	'list',
	'empty',
	'count',
	'toc',
	'toc-inner',
	'param',
	'param-title',
	'param-prompt',
	'param-hint',
	'param-input',
	'param-error',
	'param-back',
	'param-save',
	'param-choice',
	'param-profile',
	'param-profile-label',
	'param-count',
	'param-count-label',
	'btn-edit-current',
	'param-vision',
	'param-vision-provider',
	'param-vision-provider-label',
	'param-vision-model',
	'param-vision-model-label',
	'param-program',
	'param-program-executable-label',
	'param-program-executable',
	'param-program-arguments-label',
	'param-program-arguments',
	'param-program-add',
	'param-program-provider',
	'param-program-provider-label',
	'param-program-provider-select',
	'param-program-provider-hint',
	'param-program-provider-status'
];
const byId = {};
const docListeners = {};
const posted = [];

/**
 * A fresh page: the picker admits one initialization per page, so every case
 * that calls init() again loads its own copy of the script.
 * @returns {object} The page's script context.
 */
function loadPage() {
	for (const id of ELEMENT_IDS) byId[id] = new FakeElement('div', id);
	for (const type of Object.keys(docListeners)) delete docListeners[type];
	const page = {
		document: {
			getElementById: (id) => byId[id] || null,
			createElement: (tag) => new FakeElement(tag),
			addEventListener: (type, fn) => {
				(docListeners[type] = docListeners[type] || []).push(fn);
			}
		},
		setTimeout: () => 0,
		makeHostBridge: () => (msg) => posted.push(msg),
		console
	};
	vm.createContext(page);
	// The page loads the shared value check (window.ErgoptiValueCheck) first.
	vm.runInContext('var window = this;', page);
	vm.runInContext(
		fs.readFileSync(path.join(ROOT, repoPaths.rel('lab.ui'), 'value_check.js'), 'utf8'),
		page
	);
	loadSearchStatus(page);
	vm.runInContext(fs.readFileSync(SCRIPT, 'utf8'), page, { filename: SCRIPT });
	for (const fn of docListeners.DOMContentLoaded || []) fn();
	return page;
}
let context = loadPage();
posted.length = 0;

vm.runInContext(
	`init({
		title: 'T', cancelLabel: 'Cancel', current: 'none', noneLabel: 'Nothing',
		items: [
			{ type: 'heading', level: 1, text: 'Mouse' },
			{ type: 'action', id: 'left_click_toggle', label: 'Hold left click', disabled: true, hint: 'X11 session only' },
			{ type: 'action', id: 'run_program', label: 'Run a program [configurable]', parameter: 'program', disabled: true, hint: 'Unavailable: Native runner' },
			{ type: 'action', id: 'enter', label: 'Enter' }
		]
	})`,
	context
);

const errors = [];
const check = (cond, message) => {
	if (!cond) errors.push(message);
};
// The rendered action rows: options of the list boxes inside the list.
const listRows = () => byId.list.descendants().filter((r) => r.classList.contains('row'));
// A click on a row reaches the list's one listener, as a real click bubbles.
const clickRow = (row) => byId.list.dispatch('click', { target: row, preventDefault() {} });

const rows = listRows();
const greyed = rows.find((r) => r.dataset.id === 'left_click_toggle');
const live = rows.find((r) => r.dataset.id === 'enter');
check(rows.length === 4, `expected the none row plus three actions, rendered ${rows.length}`);
check(greyed !== undefined, 'a disabled action must stay visible — a vanished row reads as a bug');
check(
	greyed && greyed.classList.contains('disabled'),
	'the disabled row must carry the disabled class'
);
check(
	greyed && greyed.text().includes('X11 session only'),
	'the disabled row must show its reason'
);
check(live && !live.classList.contains('disabled'), 'an ordinary row stays enabled');
check(
	rows.every((r) => r.tagName === 'li' && r.attributes.role === 'option'),
	'every row is an option of a list box, so the highlight is announced'
);
check(
	greyed && greyed.attributes['aria-disabled'] === 'true',
	'a greyed option says it is unavailable'
);

// Click, arrows and Enter must never confirm the greyed row.
if (greyed) clickRow(greyed);
check(posted.length === 0, 'clicking a disabled row must not confirm it');
vm.runInContext("doConfirm('left_click_toggle')", context);
check(posted.length === 0, 'a disabled id must be refused even when confirmed directly');
const visibleIds = vm.runInContext('visible.map(function (v) { return v.id; })', context);
check(
	JSON.stringify(visibleIds) === JSON.stringify(['none', 'enter']),
	`arrow keys walk only the pickable rows, got ${JSON.stringify(visibleIds)}`
);
if (live) clickRow(live);
check(
	posted.length === 1 && posted[0].action === 'confirm' && posted[0].id === 'enter',
	'an enabled row still confirms'
);

// Native-unavailable programs retain the same visible/inert DATA contract.
posted.length = 0;
const program = listRows().find((row) => row.dataset.id === 'run_program');
check(
	program && program.classList.contains('disabled'),
	'unavailable program remains visibly disabled'
);
check(
	program && program.text().includes('Unavailable: Native runner'),
	'unavailable program carries its closed native reason'
);
if (program) clickRow(program);
vm.runInContext("doConfirm('run_program')", context);
check(posted.length === 0, 'neither click nor direct confirm may acquire an unavailable program');

// A search which finds only an unavailable action still has a visible result.
byId.search.value = 'program';
byId.search.dispatch('input');
const searchProgram = listRows().find((row) => row.dataset.id === 'run_program');
check(
	searchProgram && searchProgram.classList.contains('disabled'),
	'matching unavailable action remains visible'
);
check(byId.empty.hidden === true, 'a visible disabled match must not be called an empty search');
check(
	vm.runInContext('visible.length', context) === 0,
	'disabled matches remain outside keyboard navigation'
);
if (searchProgram) clickRow(searchProgram);
check(posted.length === 0, 'search must not make an unavailable action clickable');
byId.search.value = 'no-such-action';
byId.search.dispatch('input');
check(byId.empty.hidden === false, 'a search with no matching action still reports no results');

// Input methods and pasted text may use canonically equivalent Unicode forms.
const french = fillCatalogue(
	JSON.parse(fs.readFileSync(repoPaths.abs('i18n', 'data/locales/fr.json'), 'utf8'))
);
context = loadPage();
context.frenchActionLabel = french['sg_actions.eject_all_disks'];
vm.runInContext(
	`init({ title: 'T', cancelLabel: 'Cancel', current: 'none', noneLabel: 'Nothing', items: [
		{ type: 'action', id: 'eject_all_disks', label: frenchActionLabel }
	] })`,
	context
);
byId.search.value = 'e\u0301jecter';
byId.search.dispatch('input');
check(
	listRows().some((row) => row.dataset.id === 'eject_all_disks'),
	'a decomposed query must find the canonically equivalent localized action label'
);

context = loadPage();
context.frenchActionLabel = french['sg_actions.eject_all_disks'].normalize('NFD');
vm.runInContext(
	`init({ title: 'T', cancelLabel: 'Cancel', current: 'none', noneLabel: 'Nothing', items: [
		{ type: 'action', id: 'eject_all_disks', label: frenchActionLabel }
	] })`,
	context
);
byId.search.value = 'Éjecter';
byId.search.dispatch('input');
const normalizedResult = listRows().find((row) => row.dataset.id === 'eject_all_disks');
check(normalizedResult, 'a composed query must find a decomposed localized label');
check(
	normalizedResult && normalizedResult.text().includes(context.frenchActionLabel),
	'normalization must not rewrite the displayed label'
);

// The search field is read as itself when it takes the focus, and names the
// highlighted row once the arrows or the search moved it.
context = loadPage();
vm.runInContext(
	`init({ title: 'T', cancelLabel: 'Cancel', current: 'none', noneLabel: 'Nothing', items: [
		{ type: 'action', id: 'enter', label: 'Enter' },
		{ type: 'action', id: 'escape', label: 'Escape' }
	] })`,
	context
);
const pointed = () => byId.search.attributes['aria-activedescendant'];
const highlighted = () => listRows().find((row) => row.classList.contains('active'));
const pressInSearch = (key) => {
	for (const fn of docListeners.keydown || [])
		fn({ key, target: byId.search, preventDefault() {} });
};
check(
	pointed() === '',
	`the field opens naming no row, so a reader says its name and role, got ${JSON.stringify(pointed())}`
);
check(
	highlighted() && highlighted().attributes['aria-selected'] === 'true',
	'the list still shows and selects the highlighted row'
);
pressInSearch('ArrowDown');
check(
	highlighted() && pointed() === highlighted().id,
	'an arrow in the field makes it name the row it moved to'
);
byId.search.dispatch('focus');
check(pointed() === '', 'the field taking the focus again is read as itself');
byId.search.value = 'esc';
byId.search.dispatch('input');
check(
	highlighted() && highlighted().dataset.id === 'escape' && pointed() === highlighted().id,
	'a search makes the field name the first row it found'
);

// The Workflows and Tray menu sections: a preset row confirms its own action
// with its value, a greyed tray row stays listed with its reason and is never
// picked, and « New workflow… » asks the host to open the workflow editor.
context = loadPage();
posted.length = 0;
vm.runInContext(
	`init({ title: 'T', cancelLabel: 'Cancel', current: 'none', noneLabel: 'Nothing', items: [
		{ type: 'action', id: 'run_workflow', label: 'Run a workflow [configurable]', parameter: 'workflow' },
		{ type: 'heading', level: 1, text: 'Workflows' },
		{ type: 'preset', action: 'run_workflow', value: 'wf_1', label: 'Mine' },
		{ type: 'new_workflow', label: 'New workflow…' },
		{ type: 'heading', level: 1, text: 'Tray menu' },
		{ type: 'heading', level: 2, text: 'Debug' },
		{ type: 'preset', action: 'menu_command', value: 'debug_menu/open_logs', label: 'Open logs' },
		{ type: 'preset', action: 'menu_command', value: 'debug_menu/field_report', label: 'Field report',
			disabled: true, hint: 'Logging is off.' },
		{ type: 'preset', action: 'menu_command', value: 'debug_menu/detailed_log:on', label: 'Detailed log: Turn on' },
		{ type: 'preset', action: 'menu_command', value: 'debug_menu/detailed_log:off', label: 'Detailed log: Turn off' }
	] })`,
	context
);
const sectionRows = listRows();
const byLabel = (label) => sectionRows.find((row) => row.text().startsWith(label));
check(
	sectionRows.length === 8,
	`the none row, the action and six section rows, rendered ${sectionRows.length}`
);
clickRow(byLabel('Mine'));
check(
	posted.length === 1 &&
		posted[0].action === 'confirm' &&
		posted[0].id === 'run_workflow' &&
		posted[0].parameter === 'wf_1',
	`a workflow row binds run_workflow with its id, got ${JSON.stringify(posted[0])}`
);
clickRow(byLabel('Detailed log: Turn off'));
check(
	posted.length === 2 &&
		posted[1].id === 'menu_command' &&
		posted[1].parameter === 'debug_menu/detailed_log:off',
	`a switch mode binds menu_command with its reference, got ${JSON.stringify(posted[1])}`
);
const greyedRow = byLabel('Field report');
check(
	greyedRow && greyedRow.classList.contains('disabled'),
	'a greyed tray row stays listed, greyed'
);
check(greyedRow && greyedRow.text().includes('Logging is off.'), 'with the reason its tray shows');
clickRow(greyedRow);
check(posted.length === 2, 'a greyed tray row is never picked');
clickRow(byLabel('New workflow…'));
check(
	posted.length === 3 && posted[2].action === 'new_workflow',
	'« New workflow… » asks the host for the workflow editor'
);

if (errors.length > 0) {
	console.error('\x1b[31m[ERROR] action picker disabled rows:\x1b[0m');
	for (const e of errors) console.error('    - ' + e);
	process.exit(1);
}
console.log('\x1b[32m[OK] a greyed picker row shows its reason and can never be picked.\x1b[0m');
