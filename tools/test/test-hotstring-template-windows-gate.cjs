// tools/test/test-hotstring-template-windows-gate.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Windows Gate
 * DESCRIPTION:
 * The Windows driver has its template executor
 * (windows/hotstrings/engine/template/), so the shared editor offers the
 * template box and the « Variables et actions » panel on Windows as on macOS
 * and Linux, and the AutoHotkey loader admits a template entry instead of
 * refusing it. This pins the shipped state so the pending gate cannot come back
 * by accident, and every Windows host of the editor page names its platform.
 *
 * FEATURES & RATIONALE:
 * 1. The registry names no system without an executor (`pending_executors`
 *    stays as the mechanism, empty), and no locale keeps the old reason.
 * 2. The picker shows each variable's own Windows availability.
 * 3. The editor page (run in a stub page) enables the box and the panel on
 *    Windows, completes and validates there, and refuses an invalid template.
 * 4. The AutoHotkey sources admit a template at boot and on a live reload, keep
 *    the flag on a round trip, and send `platform` (the page throws without
 *    it). The behavioural proof is the AutoHotkey suite
 *    (tests/unit/hotstrings/engine/personal/test_toml_template_entry.ahk and
 *    tests/unit/hotstrings/engine/template/), run on Windows.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/product/products.cjs');

const assert = require('assert');
const fs = require('fs');
const vm = require('vm');
const { loadCompanions } = require('./lib/hotstring-editor-companions.cjs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');
const { loadTemplatePage } = require('./lib/hotstring-template-scripts.cjs');
const { shared, REPO_ROOT } = require('../lib/paths.cjs');
const { testPath, windowsSuite } = require('../lib/drivers/driver-tests.cjs');

const read = (relative) => fs.readFileSync(shared(relative), 'utf8');
const registry = JSON.parse(read('hotstrings/data/template_variables.json'));
const LOCALES = 'ar cs da de en es fr he hi it ja ko nl no pl pt ru sv tr uk zh'.split(' ');
const RETIRED_REASON_KEY = 'hotstring_template.reason.executor_pending';

// 1. The registry and the locales.
assert.deepStrictEqual(
	registry.pending_executors,
	{},
	'every driver has a template executor; a system listed here gets a disabled editor panel'
);
const en = fillCatalogue(JSON.parse(read('core/i18n/data/locales/en.json')));
for (const code of LOCALES) {
	const strings = fillCatalogue(JSON.parse(read(`core/i18n/data/locales/${code}.json`)));
	assert.ok(!(RETIRED_REASON_KEY in strings), `${code}: ${RETIRED_REASON_KEY} is no longer used`);
}

// 2. The picker.
const { registry: generatedRegistry, Template, Picker } = loadTemplatePage();
assert.deepStrictEqual(
	JSON.parse(JSON.stringify(generatedRegistry.pending_executors)),
	{},
	'the editor script is regenerated from the registry'
);
const model = Picker.create(generatedRegistry, Template.create(generatedRegistry));
const plain = (value) => JSON.parse(JSON.stringify(value));
const itemsOf = (os) => plain(model.catalogue(os)).flatMap((group) => group.items);
const variableOs = new Map(
	registry.variables.map((variable) => [variable.id, variable.os.windows])
);
for (const item of itemsOf('windows')) {
	assert.notStrictEqual(
		item.reason,
		'executor_pending',
		`windows: ${item.id} is no longer pending`
	);
	if (item.kind === 'variable')
		assert.strictEqual(
			item.availability,
			variableOs.get(item.id),
			`windows: ${item.id} as the registry says`
		);
}
assert.ok(
	itemsOf('windows').some((item) => item.id === 'clipboard_history' && item.availability !== 'no'),
	'windows: the system clipboard history is offered'
);
assert.ok(Template.create(generatedRegistry).compile('{date:YYYY}', { os: 'windows' }).ok);

// 3. The editor page.
const source = fs.readFileSync(repoPaths.abs('lab.ui', 'hotstring_editor/script.js'), 'utf8');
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
		// The « saved » notice waits for the reader's next key or click.
		document: {
			getElementById: fields,
			createElement: () => element(),
			querySelectorAll: () => [],
			addEventListener() {}
		},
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
	// The scripts the page loads before script.js, as the page loads them.
	loadCompanions(page);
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
assert.strictEqual(winEl('cb-template').disabled, false, 'windows: the template box works');
assert.strictEqual(winEl('cb-template').checked, true, 'windows: a flagged entry stays checked');
assert.strictEqual(winEl('tpl-panel').inert, false, 'windows: the panel works');
assert.ok(!winEl('tpl-panel').classes.has('tpl-disabled'), 'windows: the panel is not greyed');
assert.strictEqual(winEl('tpl-search').disabled, false, 'windows: the search works');
assert.strictEqual(winEl('tpl-chord-capture').disabled, false, 'windows: the chord capture works');
assert.strictEqual(winEl('tpl-pending').hidden, true, 'windows: no pending reason is shown');
assert.deepStrictEqual(
	plain(vm.runInContext("templateAcMatches('cl')", onWindows)),
	['clipboard', 'clipboard_history'],
	'windows: completion offers the clipboard history, which only Windows has'
);

// An invalid template is refused on Windows as everywhere; a valid one saves with its flag.
const refused = runPage('windows', {
	output: 'Hello {clipboard|nonsense}',
	templateChecked: true,
	body: 'initTemplatePanel(); saveEntry(false);'
});
assert.strictEqual(refused.__payloads.length, 0, 'windows: an invalid template is not saved');
const valid = runPage('windows', {
	output: 'Hello {clipboard}',
	templateChecked: true,
	body: 'initTemplatePanel(); refreshTemplateState(); saveEntry(false);'
});
assert.strictEqual(valid.__payloads.length, 1, 'windows: a valid template saves');
const saved = valid.__payloads[0].sections.mine.entries[0];
assert.strictEqual(saved.template, true, 'windows: with its flag');
assert.strictEqual(saved.output, 'Hello {clipboard}', 'windows: and its text as written');

// 4. The AutoHotkey sources.
const WINDOWS = path.join(REPO_ROOT, repoPaths.expand('{ergoptia.windows}'));
const ahk = (relative) => fs.readFileSync(testPath('windows', relative), 'utf8');
const loader = ahk('core/text/engine/toml/loader.ahk');
assert.match(
	loader,
	/\|template\\s\*=\\s\*\(\?:true\|false\)\|enabled/,
	'the entry pattern knows template'
);
const apply = loader.slice(loader.indexOf('HS_EntryApplyAction(Line, Options, Where) {'));
assert.ok(
	apply.indexOf('HS_EntryLineAdmitTemplate(Line') > 0 &&
		apply.indexOf('HS_EntryLineAdmitTemplate(Line') < apply.indexOf('HS_EntryLineAction(Line'),
	'a template entry is admitted before anything reads it as an action'
);
assert.match(apply, /Options\["Template"\] := Compiled/, 'and registered compiled');
const io = ahk('hotstrings/engine/catalogue/personal_toml_io.ahk');
for (const [name, text] of [
	['loader.ahk', loader],
	['personal_toml_io.ahk', io]
])
	assert.doesNotMatch(text, /executor_missing/, `${name}: the pending-executor refusal is gone`);
assert.match(io, /non-Boolean template/);
assert.match(
	io,
	/^ReloadPersonalHotstrings\(\) \{[\s\S]*?HotstringsLoadPersonalSections\(\)/m,
	'the live reload goes through the loader of the start, which admits a template entry'
);
const preservation = ahk('hotstrings/engine/catalogue/personal_toml_preservation.ahk');
assert.match(
	preservation,
	/"is_case_sensitive_strict", "template", "alternatives", "pick", "priority", "action"/,
	'the writer keeps the canonical member order of the shared writer (the template keys before priority)'
);
assert.match(preservation, /Value\["template"\] := TOML_Bool\(true\)/);
assert.match(preservation, /Entry\["template"\] := Value\["template"\]\.Value/);
assert.match(ahk('hotstrings/ui/personal_toml_editor_webview.ahk'), /entry \.= ",template:true"/);
assert.match(
	ahk('Ergoptia.ahk'),
	/^#Include hotstrings\/engine\/template\/expansion\.ahk$/m,
	'the driver includes the template engine and its executor'
);

// Every Windows host of the personal hotstrings editor page names its platform:
// the page throws without it.
const hosts = [];
const walk = (dir) => {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) {
			if (entry.name !== 'tests' && entry.name !== 'vendor') walk(full);
		} else if (entry.name.endsWith('.ahk')) {
			const text = fs.readFileSync(full, 'utf8');
			if (/window\.initData\(\{sections:/.test(text)) hosts.push([full, text]);
		}
	}
};
walk(WINDOWS);
assert.ok(hosts.length > 0, 'the editor page has a Windows host');
for (const [file, text] of hosts)
	assert.match(text, /,platform:" \. _HsEdWeb_JsStr\("windows"\)/, `${file} sends platform`);

assert.match(
	ahk('tests/unit/hotstrings/engine/personal/test_toml_io.ahk'),
	/#Include test_toml_template_entry\.ahk/,
	'the AutoHotkey tests are included'
);
const design = fs.readFileSync(
	path.join(REPO_ROOT, repoPaths.expand('{hotstrings}/docs/hotstring-templates.md')),
	'utf8'
);
for (const name of ahk(
	'tests/unit/hotstrings/engine/personal/test_toml_template_entry.ahk'
).matchAll(/^Test\("([^"]+)"/gm))
	assert.ok(design.includes(name[1]), `the Windows section does not list the test "${name[1]}"`);
const runAll = windowsSuite();
const templateTests = path.dirname(
	testPath('windows/tests/unit/hotstrings/engine/template/test_choices.ahk')
);
for (const name of fs
	.readdirSync(templateTests, { recursive: true })
	.map((entry) => entry.split(path.sep).join('/'))
	.filter((entry) => entry.endsWith('.ahk')))
	assert.ok(
		runAll.includes(`#Include unit/hotstrings/engine/template/${name}`),
		`tests/run_all.ahk runs ${name}`
	);

console.log(
	'hotstring template windows gate: registry, locales, picker, page and AutoHotkey admission hold'
);
