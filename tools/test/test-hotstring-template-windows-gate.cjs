// tools/test/test-hotstring-template-windows-gate.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Windows Gate
 * DESCRIPTION:
 * Until the Windows driver has a template executor, the shipped state must be
 * safe there: the shared editor shows the template box and the « Variables et
 * actions » panel disabled with a plain reason, an entry already flagged stays
 * editable as text and keeps its flag, and the AutoHotkey personal TOML path
 * keeps `template = true` on a round trip while its loader refuses the entry.
 *
 * FEATURES & RATIONALE:
 * 1. The registry names the systems without an executor (`pending_executors`)
 *    and every locale says why in plain words.
 * 2. The picker lists everything as unavailable on such a system and nowhere else.
 * 3. The editor page (run in a stub page) gates the box and the panel, skips the
 *    validation it cannot run there, and saves a flagged entry with its flag.
 * 4. The AutoHotkey sources carry the fail-closed contract (source-level: the
 *    behavioural proof is tests/unit/hotstrings/engine/personal/
 *    test_toml_template_entry.ahk, run on Windows).
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const fs = require('fs');
const vm = require('vm');
const path = require('path');
const { shared, REPO_ROOT } = require('../lib/paths.cjs');

const read = (relative) => fs.readFileSync(shared(relative), 'utf8');
const registry = JSON.parse(read('hotstrings/data/template_variables.json'));
const LOCALES = 'ar cs da de en es fr he hi it ja ko nl no pl pt ru sv tr uk zh'.split(' ');
const REASON_KEY = 'hotstring_template.reason.executor_pending';

// 1. The registry and the locales.
assert.deepStrictEqual(
	registry.pending_executors,
	{ windows: 'executor_pending' },
	'only Windows has no template executor yet; remove its entry when the executor ships'
);
const en = JSON.parse(read('core/i18n/data/locales/en.json'));
for (const code of LOCALES) {
	const strings = JSON.parse(read(`core/i18n/data/locales/${code}.json`));
	assert.ok(strings[REASON_KEY], `${code}: ${REASON_KEY} is missing`);
	if (code !== 'en')
		assert.notStrictEqual(strings[REASON_KEY], en[REASON_KEY], `${code}: untranslated`);
}
assert.strictEqual(
	JSON.parse(read('core/i18n/data/locales/fr.json'))[REASON_KEY],
	'pas encore disponible sur Windows'
);

// 2. The picker.
const context = vm.createContext({ TextEncoder, TextDecoder });
const generated = read('ui/_generated/hotstring_template_registry.js');
const generatedRegistry = vm.runInContext(`${generated}\n;HOTSTRING_TEMPLATE_REGISTRY`, context);
const load = (relative, name) => {
	vm.runInContext(read(relative), context, { filename: relative });
	return vm.runInContext(name, context);
};
const Template = load('ui/hotstring_template.js', 'HOTSTRING_TEMPLATE');
const Picker = load('ui/hotstring_template_picker.js', 'HOTSTRING_TEMPLATE_PICKER');
const model = Picker.create(generatedRegistry, Template.create(generatedRegistry));
const plain = (value) => JSON.parse(JSON.stringify(value));
const itemsOf = (os) => plain(model.catalogue(os)).flatMap((group) => group.items);
for (const item of itemsOf('windows')) {
	assert.strictEqual(
		item.availability,
		'no',
		`windows: ${item.kind}:${item.id} must be unavailable`
	);
	assert.strictEqual(item.reason, 'executor_pending', `windows: ${item.id} must say why`);
}
for (const os of ['macos', 'linux']) {
	assert.ok(
		itemsOf(os).some((item) => item.availability === 'yes'),
		`${os}: the language stays available`
	);
	assert.ok(
		itemsOf(os).every((item) => item.reason !== 'executor_pending'),
		`${os}: has an executor`
	);
}
// The engine port itself still judges a Windows template (the AutoHotkey port replays it).
assert.ok(Template.create(generatedRegistry).compile('{date:YYYY}', { os: 'windows' }).ok);

// 3. The editor page.
const source = fs.readFileSync(
	path.join(REPO_ROOT, 'static/ergopti_plus/_shared/ui/hotstring_editor/script.js'),
	'utf8'
);
const markerAt = source.indexOf('// ======= 15/ Event Wiring');
assert.ok(markerAt > 0, 'the editor script keeps its separable event-wiring section');

/** A page element that remembers what the script sets on it. */
function element(extra = {}) {
	const classes = new Set();
	return {
		children: [],
		dataset: {},
		className: '',
		textContent: '',
		hidden: false,
		checked: false,
		disabled: false,
		inert: false,
		open: true,
		value: '',
		classes,
		classList: {
			add: (name) => classes.add(name),
			remove: (name) => classes.delete(name),
			contains: (name) => classes.has(name)
		},
		setAttribute() {},
		focus() {},
		addEventListener() {},
		appendChild(child) {
			this.children.push(child);
			return child;
		},
		append(...nodes) {
			nodes.forEach((child) => this.children.push(child));
		},
		...extra
	};
}

/** Runs the editor model on a host system; `body` runs inside the page. */
function runPage(platform, { output, templateChecked, body }) {
	const elements = {};
	const fields = (id) => (elements[id] = elements[id] || element());
	fields('e-trig').value = 'tpl';
	fields('e-out').value = output;
	fields('cb-template').checked = templateChecked;
	fields('cb-word').checked = true;
	fields('cb-auto').checked = true;
	const page = vm.createContext({
		console,
		TextEncoder,
		TextDecoder,
		document: { getElementById: fields, createElement: () => element() },
		makeHostBridge: () => () => {},
		setTimeout: (callback) => {
			callback();
			return 1;
		},
		clearTimeout() {},
		HOTSTRING_TEMPLATE_REGISTRY: generatedRegistry,
		HOTSTRING_TEMPLATE: Template,
		HOTSTRING_TEMPLATE_PICKER: Picker,
		__platform: platform,
		__payloads: [],
		__elements: elements
	});
	page.window = page;
	page._i18n_strings = en;
	vm.runInContext(source.slice(0, markerAt), page, { filename: 'hotstring_editor/script.js' });
	vm.runInContext(
		`
		D = { platform: __platform, sections: [{ name: 'mine', description: 'Mine', entries: [] }] };
		edEntry = { si: 0, ei: null };
		clearEntryErrors = function () {};
		serializeTrigEditor = function (el) { return el.value; };
		serializeEditor = function (el) { return el.value; };
		parsePrio = function () { return null; };
		closeModal = function () {};
		render = function () {};
		toLua = function (action, payload) { if (action === 'save') __payloads.push(payload); };
		${body}
		`,
		page,
		{ filename: 'windows-gate-harness.js' }
	);
	return page;
}

const GATE = 'initTemplatePanel();';
const onWindows = runPage('windows', { output: 'x', templateChecked: true, body: GATE });
const winEl = (id) => onWindows.__elements[id];
assert.strictEqual(winEl('cb-template').disabled, true, 'windows: the template box is disabled');
assert.strictEqual(winEl('cb-template').checked, true, 'windows: a flagged entry stays checked');
assert.strictEqual(winEl('tpl-panel').inert, true, 'windows: the panel is inert');
assert.strictEqual(winEl('tpl-panel').open, false, 'windows: the panel is collapsed');
assert.ok(winEl('tpl-panel').classes.has('tpl-disabled'), 'windows: the panel looks disabled');
assert.strictEqual(winEl('tpl-search').disabled, true, 'windows: the search is disabled');
assert.strictEqual(
	winEl('tpl-chord-capture').disabled,
	true,
	'windows: the chord capture is disabled'
);
assert.strictEqual(winEl('tpl-pending').hidden, false, 'windows: the reason is shown');
assert.strictEqual(winEl('tpl-pending').textContent, en[REASON_KEY]);

const onLinux = runPage('linux', { output: 'x', templateChecked: false, body: GATE });
const linEl = (id) => onLinux.__elements[id];
assert.strictEqual(linEl('cb-template').disabled, false, 'linux: the template box works');
assert.strictEqual(linEl('tpl-panel').inert, false, 'linux: the panel works');
assert.strictEqual(linEl('tpl-search').disabled, false, 'linux: the search works');
assert.strictEqual(linEl('tpl-pending').hidden, true, 'linux: no reason is shown');
assert.deepStrictEqual(plain(vm.runInContext("templateAcMatches('cl')", onLinux)), ['clipboard']);
assert.deepStrictEqual(
	plain(vm.runInContext("templateAcMatches('cl')", onWindows)),
	[],
	'windows: no completion'
);

// A flagged entry on Windows: no preview, no refusal text, the flag is saved, the text untouched.
const flagged = runPage('windows', {
	output: 'Hello {clipboard|nonsense}',
	templateChecked: true,
	body: 'initTemplatePanel(); refreshTemplateState(); saveEntry(false);'
});
assert.strictEqual(flagged.__elements['tpl-preview'].hidden, true, 'windows: nothing to preview');
assert.strictEqual(flagged.__elements['out-err'].textContent, '', 'windows: nothing is judged');
assert.strictEqual(flagged.__payloads.length, 1, 'windows: a flagged entry saves');
const saved = flagged.__payloads[0].sections.mine.entries[0];
assert.strictEqual(saved.template, true, 'windows: the flag survives the save');
assert.strictEqual(
	saved.output,
	'Hello {clipboard|nonsense}',
	'windows: the text is kept as written'
);
assert.strictEqual(
	flagged.__elements['desc-template'].textContent,
	en[REASON_KEY],
	'windows: the box says why it is off'
);

// The same bad template is still refused where the language exists.
const refused = runPage('linux', {
	output: 'Hello {clipboard|nonsense}',
	templateChecked: true,
	body: 'initTemplatePanel(); saveEntry(false);'
});
assert.strictEqual(refused.__payloads.length, 0, 'linux: an invalid template is not saved');

// 4. The AutoHotkey sources: the fail-closed contract at source level.
const ahk = (relative) =>
	fs.readFileSync(path.join(REPO_ROOT, 'static/ergopti_plus/windows', relative), 'utf8');
const loader = ahk('core/text/engine/toml/loader.ahk');
assert.match(
	loader,
	/priority\\s\*=\\s\*\[0-9\]\+\|template\\s\*=\\s\*\(\?:true\|false\)/,
	'the entry pattern knows template'
);
assert.doesNotMatch(
	loader,
	/HS_TEMPLATE_REFUSAL_EXECUTOR_MISSING/,
	'the reason is typed where it is logged'
);
assert.match(loader, /Where, "executor_missing"\)/);
const apply = loader.slice(loader.indexOf('HS_EntryApplyAction(Line, Options, Where) {'));
assert.ok(
	apply.indexOf('HS_EntryLineTemplate(Line)') > 0 &&
		apply.indexOf('HS_EntryLineTemplate(Line)') < apply.indexOf('HS_EntryLineAction(Line'),
	'a template entry is refused before anything registers it'
);
const preservation = ahk('hotstrings/engine/catalogue/personal_toml_preservation.ahk');
assert.match(
	preservation,
	/"is_case_sensitive_strict", "template", "priority", "action"/,
	'the writer keeps the canonical member order of the shared writer (template before priority)'
);
assert.match(preservation, /Value\["template"\] := TOML_Bool\(true\)/);
assert.match(preservation, /Entry\["template"\] := Value\["template"\]\.Value/);
assert.match(ahk('hotstrings/ui/personal_toml_editor_webview.ahk'), /entry \.= ",template:true"/);
assert.match(ahk('hotstrings/engine/catalogue/personal_toml_io.ahk'), /non-Boolean template/);
assert.match(
	ahk('hotstrings/engine/catalogue/personal_toml_io.ahk'),
	/E\.Get\("template", false\)[\s\S]{0,400}"executor_missing"/,
	'the live reload skips a template entry'
);
assert.match(
	ahk('hotstrings/engine/matcher/registry.ahk'),
	/HS_EntryLineTemplate\(Line\)/,
	'no preview of a refused entry'
);
assert.match(
	ahk('tests/unit/hotstrings/engine/personal/test_toml_io.ahk'),
	/#Include test_toml_template_entry\.ahk/,
	'the AutoHotkey tests are included'
);
for (const name of fs
	.readFileSync(
		path.join(
			REPO_ROOT,
			'static/ergopti_plus/windows/tests/unit/hotstrings/engine/personal/test_toml_template_entry.ahk'
		),
		'utf8'
	)
	.matchAll(/^Test\("([^"]+)"/gm)) {
	assert.ok(
		fs
			.readFileSync(path.join(REPO_ROOT, 'docs/design/hotstring-templates.md'), 'utf8')
			.includes(name[1]),
		`the Windows follow-up does not list the test "${name[1]}"`
	);
}

console.log(
	'hotstring template windows gate: registry, locales, picker, page and AutoHotkey contract hold'
);
