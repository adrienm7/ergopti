// tools/test/test-hotstring-template-picker.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Picker
 * DESCRIPTION:
 * The « Variables et actions » panel of the personal hotstrings editor must
 * list EVERYTHING the template registry defines and nothing else, so a user
 * never has to read a document to learn what exists. This gate checks the
 * picker model (_shared/ui/hotstring_template_picker.js) and the editor's real
 * panel builder (hotstring_editor/script.js, run in a stub page).
 *
 * FEATURES & RATIONALE:
 * 1. Coverage: every variable, filter and example of the registry is an item of
 *    the catalogue and a button of the rendered panel; adding one without a
 *    help string, a family label or a refusal text fails here.
 * 2. Honest availability: an item the OS cannot provide stays listed, flagged,
 *    with its reason.
 * 3. The helpers (insertion range, key chord capture, did-you-mean, date
 *    tokens, search) answer on real inputs.
 * 4. The generated registry script the page loads equals the registry file.
 * ==============================================================================
 */

'use strict';

const { fillCatalogue } = require('../lib/products.cjs');

const assert = require('assert');
const fs = require('fs');
const vm = require('vm');
const { shared, REPO_ROOT } = require('../lib/paths.cjs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');

const read = (relative) => fs.readFileSync(shared(relative), 'utf8');
const registry = JSON.parse(read('hotstrings/data/template_variables.json'));
const locales = (code) => fillCatalogue(JSON.parse(read(`core/i18n/data/locales/${code}.json`)));
const en = locales('en');
const OS_LIST = ['windows', 'macos', 'linux'];

/** Loads a classic page script into a context and returns what it defines. */
function load(context, relative, name) {
	vm.runInContext(read(relative), context, { filename: relative });
	return vm.runInContext(name, context);
}

const context = vm.createContext({ TextEncoder, TextDecoder });
const generated = read('ui/_generated/hotstring_template_registry.js');
const generatedRegistry = vm.runInContext(`${generated}\n;HOTSTRING_TEMPLATE_REGISTRY`, context);
assert.deepStrictEqual(
	JSON.parse(JSON.stringify(generatedRegistry)),
	registry,
	'the generated registry script differs from the registry file: run npm run codegen:hotstring-template-registry'
);
const Template = load(context, 'ui/hotstring_template.js', 'HOTSTRING_TEMPLATE');
const Picker = load(context, 'ui/hotstring_template_picker.js', 'HOTSTRING_TEMPLATE_PICKER');
const model = Picker.create(generatedRegistry, Template.create(generatedRegistry));
const plain = (value) => JSON.parse(JSON.stringify(value));

// 1. The catalogue covers the registry, for every OS.
let items = 0;
for (const os of OS_LIST) {
	const groups = plain(model.catalogue(os));
	assert.deepStrictEqual(
		groups.map((group) => group.id),
		registry.families,
		'the catalogue lists the families of the registry, in order'
	);
	const listed = new Set(
		groups.flatMap((group) => group.items.map((entry) => `${entry.kind}:${entry.id}`))
	);
	for (const variable of registry.variables)
		assert.ok(listed.has(`variable:${variable.id}`), `${os}: ${variable.id} is not listed`);
	for (const filter of registry.filters)
		assert.ok(listed.has(`filter:${filter.id}`), `${os}: |${filter.id} is not listed`);
	for (const example of registry.examples)
		assert.ok(listed.has(`example:${example.id}`), `${os}: example ${example.id} is not listed`);
	assert.strictEqual(
		listed.size,
		registry.variables.length + registry.filters.length + registry.examples.length,
		`${os}: the catalogue lists an item the registry lacks`
	);
	for (const group of groups) {
		for (const entry of group.items) {
			assert.ok(en[entry.helpKey], `${entry.helpKey} has no English text`);
			if (entry.availability !== 'yes') {
				assert.ok(
					entry.reason && en[`hotstring_template.reason.${entry.reason}`],
					`${entry.id}: unavailable without a stated reason on ${os}`
				);
				assert.ok(
					en[`hotstring_template.availability.${entry.availability}`],
					'the availability has no label'
				);
			}
			if (entry.kind !== 'variable' || entry.availability !== 'no') {
				assert.ok(
					entry.preview !== null,
					`${entry.id}: the example "${entry.example}" does not render`
				);
			}
			items++;
		}
	}
}
for (const family of registry.families)
	assert.ok(en[`hotstring_template.family.${family}`], `family ${family} has no label`);
for (const reason of [...registry.parse_refusals, ...registry.render_refusals]) {
	assert.ok(
		en[`hotstring_template.refusal.${reason}`],
		`refusal ${reason} has no plain-words text`
	);
}
for (const id of ['windows', 'macos', 'linux']) {
	const variable = registry.variables.find((entry) => entry.id === 'clipboard_history');
	const listed = plain(model.catalogue(id))
		.flatMap((group) => group.items)
		.find((entry) => entry.id === variable.id);
	assert.strictEqual(
		listed.availability,
		// A system whose driver has no executor offers nothing (test-hotstring-template-windows-gate).
		(registry.pending_executors || {})[id] ? 'no' : variable.os[id],
		`clipboard_history availability on ${id}`
	);
}

// 2. The editor's real panel builder renders one button per item.
const source = fs.readFileSync(repoPaths.abs('lab.ui', 'hotstring_editor/script.js'), 'utf8');
const markerAt = source.indexOf('// ======= 15/ Event Wiring');
assert.ok(markerAt > 0, 'the editor script keeps its separable event-wiring section');
const stub = (extra = {}) => {
	const node = {
		children: [],
		dataset: {},
		className: '',
		textContent: '',
		hidden: false,
		checked: false,
		value: '',
		classList: { add() {}, remove() {}, contains: () => false },
		setAttribute() {},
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
	return node;
};
const elements = {};
const page = vm.createContext({
	console,
	TextEncoder,
	TextDecoder,
	document: {
		getElementById: (id) => (elements[id] = elements[id] || stub()),
		createElement: () => stub()
	},
	makeHostBridge: () => () => {},
	setTimeout: () => 0,
	_t: (key) => en[key] || key,
	HOTSTRING_TEMPLATE_REGISTRY: generatedRegistry,
	HOTSTRING_TEMPLATE: Template,
	HOTSTRING_TEMPLATE_PICKER: Picker
});
page.window = page;
page._i18n_strings = en;
vm.runInContext(source.slice(0, markerAt), page, { filename: 'hotstring_editor/script.js' });
vm.runInContext("D = { platform: 'linux' }; buildTemplatePanel(); buildDateTokens();", page);
const buttons = [];
const collect = (node) => {
	if (node.dataset && node.dataset.item) buttons.push(node.dataset.item);
	(node.children || []).forEach(collect);
};
collect(elements['tpl-groups']);
const expected = [
	...registry.variables.map((variable) => `variable:${variable.id}`),
	...registry.filters.map((filter) => `filter:${filter.id}`),
	...registry.examples.map((example) => `example:${example.id}`)
];
assert.deepStrictEqual(
	[...buttons].sort(),
	[...expected].sort(),
	'the editor panel must render every registry item and no other'
);
assert.strictEqual(
	elements['tpl-tokens'].children.length,
	registry.date_tokens.length,
	'the date helper lists every token'
);
assert.match(
	fs.readFileSync(repoPaths.abs('lab.ui', 'hotstring_editor/index.html'), 'utf8'),
	/<details class="tpl-panel" id="tpl-panel">/,
	'the panel is a collapsed-by-default disclosure'
);

// 3. Search, insertion, chords, suggestions.
const translate = (key) => en[key] || key;
const groups = model.catalogue('linux');
const found = plain(model.search(groups, 'sheet', translate)).flatMap((group) =>
	group.items.map((entry) => entry.id)
);
assert.ok(
	found.includes('sheet_from_id') && found.includes('sheet_from_any'),
	'search finds items by their help text'
);
assert.deepStrictEqual(
	plain(model.search(groups, 'zzzzqqq', translate)),
	[],
	'search can come back empty'
);
for (const group of groups) {
	for (const entry of group.items) {
		const range = model.insertionOf(entry);
		assert.strictEqual(range.text, entry.insert, 'the insertion is the registry snippet');
		if (entry.select)
			assert.strictEqual(
				range.text.slice(range.from, range.to),
				entry.select,
				`${entry.id}: the placeholder is selected`
			);
	}
}
const keyEvent = (code, flags) => ({
	code,
	ctrlKey: false,
	altKey: false,
	shiftKey: false,
	metaKey: false,
	...flags
});
assert.deepStrictEqual(plain(model.chordOf(keyEvent('KeyV', { ctrlKey: true }), 'windows')), {
	specific: 'ctrl+v',
	portable: 'mod+v'
});
assert.deepStrictEqual(plain(model.chordOf(keyEvent('KeyV', { metaKey: true }), 'macos')), {
	specific: 'cmd+v',
	portable: 'mod+v'
});
assert.deepStrictEqual(
	plain(model.chordOf(keyEvent('ArrowLeft', { ctrlKey: true, shiftKey: true }), 'linux')),
	{
		specific: 'ctrl+shift+left',
		portable: 'mod+shift+left'
	}
);
assert.deepStrictEqual(plain(model.chordOf(keyEvent('F5', {}), 'linux')), {
	specific: 'f5',
	portable: 'f5'
});
assert.deepStrictEqual(plain(model.chordOf(keyEvent('Digit7', { altKey: true }), 'linux')), {
	specific: 'alt+7',
	portable: 'alt+7'
});
assert.strictEqual(
	model.chordOf(keyEvent('ShiftLeft', { shiftKey: true }), 'linux'),
	null,
	'a modifier alone is no chord'
);
assert.strictEqual(
	model.chordOf(keyEvent('MediaPlayPause', {}), 'linux'),
	null,
	'a key the registry lacks is refused'
);
assert.strictEqual(model.suggest('clipbord', 'variable'), 'clipboard');
assert.strictEqual(model.suggest('upr', 'filter'), 'upper');
assert.strictEqual(model.suggest('zzzzzzzzzz', 'variable'), null);
const typo = plain(model.validate('Hello {clipbord}', 'linux'));
assert.strictEqual(typo.reason, 'unknown_variable');
assert.strictEqual(typo.suggestion, 'clipboard');
assert.match(
	model.describeRefusal(typo, translate),
	/clipbord.*clipboard/s,
	'the refusal names the typo and the suggestion'
);
assert.strictEqual(plain(model.validate('{date:YYYY}', 'linux')).ok, true);
const tokens = plain(model.dateTokens('linux'));
assert.strictEqual(tokens.length, registry.date_tokens.length);
assert.ok(
	tokens.every((entry) => entry.sample !== ''),
	'every date token prints its sample'
);
assert.strictEqual(tokens.find((entry) => entry.token === 'YYYY').sample, '2026');
assert.ok(
	items >= 3 * (registry.variables.length + registry.filters.length + registry.examples.length),
	'the scan covered every OS'
);

// 4. The design document names everything the registry defines.
const doc = fs.readFileSync(
	path.join(REPO_ROOT, 'packages/features/hotstrings/docs/hotstring-templates.md'),
	'utf8'
);
for (const variable of registry.variables) {
	assert.ok(
		new RegExp(`\\b${variable.id}\\b`).test(doc),
		`packages/features/hotstrings/docs/hotstring-templates.md does not mention {${variable.id}}`
	);
}
for (const filter of registry.filters) {
	assert.ok(
		new RegExp(`\\b${filter.id}\\b`).test(doc),
		`packages/features/hotstrings/docs/hotstring-templates.md does not mention |${filter.id}`
	);
}
for (const reason of ['executor_missing', 'template_with_action', 'template_not_boolean']) {
	assert.ok(doc.includes(reason), `the loader reason ${reason} is not documented`);
}

console.log(
	`hotstring template picker: ${items} items over ${OS_LIST.length} systems, ${buttons.length} buttons rendered`
);
