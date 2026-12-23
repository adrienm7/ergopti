// apps/site/src/web/lib/islands/playground/engine.js

/**
 * ==============================================================================
 * MODULE: Playground Engine
 * DESCRIPTION:
 * Assembles the emulator the playground types through: a registry layout and,
 * when the visitor leaves them on, the shipped tap-hold keys, abbreviations
 * and repeat key. It holds no DOM, so its test types through it under Node.
 *
 * FEATURES & RATIONALE:
 * 1. Every rule is an adapter's; this module only chooses the parts.
 * 2. The files are given by the caller: the page loads them on demand, the
 *    test reads them from the disk.
 * ==============================================================================
 */

import { parseKeylayout } from '@ergopti/keyviz';
import { compileLayout, createTypist } from '@ergopti/layouts';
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
	repeatKey
} from '@ergopti/keyboard-web';
import {
	defaultSelection,
	familySections,
	loadCatalogue,
	matcherOptions
} from '@ergopti/hotstrings/web';
import { ExpansionUndo, HotstringMatcher, expandOutput } from '@ergopti/hotstrings-web';
import { createEmulator, textPlanner } from '@ergopti/emulator';

/** The navigation layer's section for Windows and Linux, whose tap-hold rules the browser follows. */
const NAV_SYSTEM = 'linux';
const names = createKeyNames(TAP_HOLD_DATA);

/** The families that read the text alone; the others are written for one layout's keys. */
const ANY_LAYOUT = /(?:autocorrection|magic_?key)$/;

/** The features a visitor can turn off, in the order they are shown. */
export const FEATURES = Object.freeze(['hotstrings', 'taphold', 'repeat']);

/**
 * The abbreviations a page offers: the recommended ones that belong to no
 * language, and every one of the page's own language.
 * @param {string} language The page's language.
 * @param {(file: string) => Promise<object>} read Reads one file of the catalogue.
 * @returns {Promise<{index: object, list: object[]}>} The catalogue, for createPlayground.
 */
export async function loadAbbreviations(language, read) {
	const index = await read('index.json');
	const recommended = defaultSelection(index, 'recommended');
	const selection = index.families
		.filter((family) => ANY_LAYOUT.test(family.id))
		.flatMap((family) => {
			const sections = familySections(index, family.id);
			if (family.language === null) return sections.filter((id) => recommended.has(id));
			return family.language === language ? sections : [];
		});
	return { index, list: await loadCatalogue(index, selection, read) };
}

/**
 * The emulator of one layout with the chosen features.
 * @param {object} options
 * @param {{keycode_convention: string}} options.entry The layout's catalogue entry.
 * @param {string} options.text Its `.keylayout`.
 * @param {Set<string>} options.features Some of FEATURES.
 * @param {{index: object, list: object[]}} [options.hotstrings] The loaded catalogue, for that feature.
 * @returns {{emulator: object, model: object}} The emulator and the model its board is drawn from.
 */
export function createPlayground({ entry, text, features, hotstrings }) {
	const compiled = compileLayout(text, entry.keycode_convention);
	const typist = createTypist(compiled);
	const policy = compilePolicy(CAPS_WORD_DEFAULTS);
	if (!policy.ok) throw new Error(`playground: CapsWord defaults refused (${policy.reason})`);
	const parts = { typist, capsWord: createCapsWord(policy.policy) };
	if (features.has('taphold')) {
		parts.tapHold = {
			names,
			engine: createTapHoldEngine({
				defaults: TAP_HOLD_DATA,
				bindings: recommendedBindings(),
				keyText: (key) => typist.legend(names.codeOfKey(key)),
				planText: textPlanner(compiled, (code) => names.keyOfCode(code)),
				oneShotResult: createOneShotResult(TAP_HOLD_DATA, DEFAULT_MAGIC_KEY)
			})
		};
		parts.nav = createNavLayer({ os: NAV_SYSTEM, layer: layerIds(NAV_SYSTEM)[0] });
	}
	if (features.has('repeat'))
		parts.repeat = {
			magicKey: DEFAULT_MAGIC_KEY,
			delimiterChars: defaultDelimiterChars(DEFAULT_MAGIC_KEY),
			resolve: repeatKey
		};
	if (features.has('hotstrings')) {
		if (!hotstrings) throw new Error('playground: the abbreviations are not loaded');
		parts.hotstrings = {
			matcher: new HotstringMatcher(hotstrings.list, matcherOptions(hotstrings.index)),
			undo: new ExpansionUndo(),
			expand: (output) => expandOutput(output, {})
		};
	}
	return {
		emulator: createEmulator(parts),
		model: parseKeylayout(text, { convention: entry.keycode_convention })
	};
}

/**
 * Whether the browser keeps a key: Tab leaves the field, so a keyboard is never
 * trapped in it (WCAG 2.1.2), and a real Ctrl or Command chord does its usual
 * job. AltGr reads as Ctrl + Alt on Windows, and is the layout's.
 * @param {KeyboardEvent} event A key event of the field.
 * @returns {boolean} True when the emulator must not see it.
 */
export function browserKeeps(event) {
	if (event.isComposing || !event.code || event.code === 'Tab') return true;
	return (event.ctrlKey || event.metaKey) && !event.getModifierState('AltGraph');
}
