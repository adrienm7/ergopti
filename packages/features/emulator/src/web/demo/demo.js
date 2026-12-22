// packages/features/emulator/src/web/demo/demo.js

/**
 * ==============================================================================
 * MODULE: Emulator Demo Page
 * DESCRIPTION:
 * A framework-free page that wires every web adapter into the emulator and
 * lets a visitor type in a text field as the app would type: any registry
 * layout, the shipped tap-hold preset, the navigation layer, CapsWord, the
 * repeat key, the shipped hotstrings, the typography rules and the typing metrics. The site embeds
 * the same modules; this page is their smallest working assembly.
 *
 * FEATURES & RATIONALE:
 * 1. Every word comes from the locale data (catalog/languages/<language>/demo.json),
 *    the product names in it from the generated identifiers.
 * 2. The field never types by itself: each keydown is prevented and the
 *    emulator's operations are applied through applyOps, as the drivers
 *    replace the OS's own typing.
 * 3. Operations a text field cannot apply (a shortcut, a system action) are
 *    listed, never run.
 * ==============================================================================
 */

import { getGeometry } from '@ergopti/keyviz';
import { CATALOGUE, catalogueEntry, compileLayout, createTypist } from '@ergopti/layouts';
import {
	TAP_HOLD_DATA,
	createKeyNames,
	createOneShotResult,
	createTapHoldEngine,
	recommendedBindings
} from '@ergopti/tap-hold';
import {
	CAPS_WORD_DEFAULTS,
	DEFAULT_MAGIC_KEY,
	compilePolicy,
	createCapsWord,
	createNavLayer,
	defaultDelimiterChars,
	layerIds,
	pointerKindOfEvent,
	repeatKey
} from '@ergopti/keyboard-web';
import { defaultSelection, loadCatalogue, matcherOptions } from '@ergopti/hotstrings/web';
import {
	ExpansionUndo,
	HotstringMatcher,
	TypographyEngine,
	expandOutput
} from '@ergopti/hotstrings-web';
import typographyData from '#hotstrings-data/typography.json';
import { createRecorder } from '#metrics-web/recorder.js';
import { RECORDER_TIMINGS } from '#metrics-generated/recorder_timings.js';
import { applyOps, createEmulator, fromKeyboardEvent, OPS, textPlanner } from '../index.js';

// ============================
// ======= 1/ Data ============
// ============================

const LANGUAGE = 'english';
// Every kind of correction, in French: what a user gets from the feature's one switch.
const TYPOGRAPHY_SETTINGS = Object.freeze({
	language: 'fr',
	apostrophe: true,
	quotes: true,
	spaces: true,
	ellipsis: true,
	dashes: true
});
const NAV_OS = 'linux'; // the layer file's Linux section: Windows and Linux semantics
const layouts = import.meta.glob('#layouts-registry/*/*.keylayout', {
	query: '?raw',
	import: 'default'
});
const catalogueFiles = import.meta.glob('#hotstrings-catalogue/*.json', { import: 'default' });
const languages = import.meta.glob('#emulator-languages/*/demo.json', { import: 'default' });
const identifiersScript = import('#shared-ui/_generated/identifiers.js?url');
const classicScripts = [
	import('#metrics-web/metrics_wpm.js?url'),
	import('#shared-ui/_generated/key_legend.js?url'),
	import('#analyzer/_generated/analysis_data.js?url'),
	import('#analyzer/src/common/analysis_engine.js?url')
];

const byEnd = (files, end) => {
	const key = Object.keys(files).find((name) => name.endsWith(end));
	if (!key) throw new Error(`demo: no file ending ${end}`);
	return files[key]();
};

/** Loads a classic script as a page does, for its global. */
function loadClassic(url) {
	return new Promise((resolve, reject) => {
		const script = document.createElement('script');
		script.src = url;
		script.onload = resolve;
		script.onerror = () => reject(new Error(`demo: ${url} did not load`));
		document.head.append(script);
	});
}

// ============================
// ======= 2/ Assembly ========
// ============================

const page = {
	status: document.querySelector('.emu-status'),
	form: document.querySelector('.emu-controls'),
	field: document.querySelector('.emu-field textarea'),
	sample: document.querySelector('.emu-sample'),
	metrics: document.querySelector('.emu-metrics dl'),
	events: document.querySelector('.emu-events ol')
};
const names = createKeyNames(TAP_HOLD_DATA);
let labels = {};
let emulator = null;
let recorder = null;
let hotstringParts = null;
let state = { value: '', start: 0, end: 0 };

function label(id) {
	if (!Object.hasOwn(labels, id)) throw new Error(`demo: no label ${id}`);
	return labels[id].replace(/\{@([a-z_]+)\}/g, (_slot, name) => productName(name));
}

/**
 * The product name a label's {@name} placeholder stands for.
 * @param {string} name - A placeholder of the products manifest.
 * @returns {string}
 */
function productName(name) {
	// A classic script's constant: a global binding, not a property of window.
	const names = ERGOPTI_IDENTIFIERS.product_names;
	if (!Object.hasOwn(names, name)) throw new Error(`demo: no product name ${name}`);
	return names[name];
}

async function hotstrings() {
	if (hotstringParts) return hotstringParts;
	const index = await byEnd(catalogueFiles, '/index.json');
	const list = await loadCatalogue(index, defaultSelection(index, 'recommended'), (file) =>
		byEnd(catalogueFiles, `/${file}`)
	);
	hotstringParts = { index, list };
	return hotstringParts;
}

async function build() {
	const options = new FormData(page.form);
	const entry = catalogueEntry(options.get('layout'));
	const model = compileLayout(await byEnd(layouts, `/${entry.file}`), entry.keycode_convention);
	const typist = createTypist(model);
	const policy = compilePolicy(CAPS_WORD_DEFAULTS);
	if (!policy.ok) throw new Error(`demo: CapsWord defaults refused (${policy.reason})`);
	const parts = { typist, capsWord: createCapsWord(policy.policy) };
	if (options.get('tap_hold'))
		parts.tapHold = {
			names,
			engine: createTapHoldEngine({
				defaults: TAP_HOLD_DATA,
				bindings: recommendedBindings(),
				keyText: (key) => typist.legend(names.codeOfKey(key)),
				planText: textPlanner(model, (code) => names.keyOfCode(code)),
				oneShotResult: createOneShotResult(TAP_HOLD_DATA, DEFAULT_MAGIC_KEY)
			})
		};
	if (options.get('nav_layer'))
		parts.nav = createNavLayer({ os: NAV_OS, layer: layerIds(NAV_OS)[0] });
	if (options.get('repeat_key'))
		parts.repeat = {
			magicKey: DEFAULT_MAGIC_KEY,
			delimiterChars: defaultDelimiterChars(DEFAULT_MAGIC_KEY),
			resolve: repeatKey
		};
	if (options.get('hotstrings')) {
		const { index, list } = await hotstrings();
		parts.hotstrings = {
			matcher: new HotstringMatcher(list, matcherOptions(index)),
			undo: new ExpansionUndo(),
			expand: (output) => expandOutput(output, {})
		};
	}
	if (options.get('typography'))
		parts.typography = {
			engine: new TypographyEngine(typographyData, TYPOGRAPHY_SETTINGS),
			undo: new ExpansionUndo()
		};
	recorder = createRecorder({
		wpm: globalThis.METRICS_WPM,
		ngramsFromText: globalThis.LAYOUT_ANALYSIS.ngramsFromText,
		timings: RECORDER_TIMINGS,
		geometry: getGeometry(entry.geometry)
	});
	parts.recorder = recorder;
	emulator = createEmulator(parts);
	state = { value: '', start: 0, end: 0 };
	render();
}

// ============================
// ======= 3/ Rendering =======
// ============================

function log(op) {
	const item = document.createElement('li');
	if (op.op === OPS.SHORTCUT)
		item.textContent = `${label('shortcut')}: ${[...op.mods, op.char ?? op.code].join(' + ')}`;
	else if (op.op === OPS.ACTION)
		item.textContent = `${label('action')}: ${op.labelKey ?? op.action}`;
	else if (op.op === OPS.LAYER)
		item.textContent = `${label('layer_on')}: ${op.layer} ${op.active ? '↓' : '↑'}`;
	else if (op.op === OPS.CAPS_WORD)
		item.textContent = `${label('caps_word')}: ${op.active ? '↓' : '↑'}`;
	else return;
	page.events.prepend(item);
}

function render() {
	page.field.value = state.value;
	page.field.setSelectionRange(state.start, state.end);
	const summary = recorder.summary();
	page.metrics.replaceChildren();
	for (const [id, value] of [
		['keystrokes', summary.keystrokes],
		['wpm', Math.round(summary.wpm)],
		['saved', summary.hotstrings.savedChars + summary.repeats.savedKeystrokes]
	]) {
		const term = document.createElement('dt');
		term.textContent = label(id);
		const detail = document.createElement('dd');
		detail.textContent = String(value);
		page.metrics.append(term, detail);
	}
}

function apply(ops) {
	const { state: next, rest } = applyOps(
		{ ...state, start: page.field.selectionStart, end: page.field.selectionEnd },
		ops
	);
	state = next;
	rest.forEach(log);
	render();
}

// ============================
// ======= 4/ Start ===========
// ============================

async function start() {
	const demo = await byEnd(languages, `/${LANGUAGE}/demo.json`);
	labels = demo.labels;
	await loadClassic((await identifiersScript).default);
	for (const node of document.querySelectorAll('[data-label]'))
		node.textContent = label(node.dataset.label);
	for (const url of await Promise.all(classicScripts)) await loadClassic(url.default);
	const layoutSelect = page.form.elements.layout;
	const defaultLayout = productName('layout_plus');
	for (const entry of CATALOGUE) {
		const selected = entry.name === defaultLayout;
		layoutSelect.add(new Option(entry.name, entry.id, selected, selected));
	}
	for (const sample of demo.samples)
		page.form.elements.sample.add(new Option(sample.text, sample.id));
	const showSample = () => {
		page.sample.textContent = demo.samples.find(
			(s) => s.id === page.form.elements.sample.value
		).text;
	};
	page.form.addEventListener('change', (event) =>
		event.target.name === 'sample' ? showSample() : build()
	);
	page.form.elements.caps_word.addEventListener('click', () => {
		apply(emulator.toggleCapsWord(performance.now()));
		page.field.focus();
	});
	page.field.addEventListener('keydown', (event) => {
		event.preventDefault();
		apply(emulator.keydown(fromKeyboardEvent(event)));
	});
	page.field.addEventListener('keyup', (event) => {
		event.preventDefault();
		apply(emulator.keyup({ code: event.code, at: event.timeStamp }));
	});
	page.field.addEventListener('pointerdown', (event) => {
		const ops = emulator.pointer(pointerKindOfEvent(event), event.timeStamp);
		ops.forEach(log);
	});
	showSample();
	await build();
	setInterval(() => apply(emulator.tick(performance.now())), 20);
	page.status.hidden = true;
	page.form.hidden = false;
}

start().catch((error) => {
	page.status.textContent = error.message;
	throw error;
});
