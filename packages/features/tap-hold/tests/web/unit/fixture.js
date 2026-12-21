// packages/features/tap-hold/tests/web/unit/fixture.js

/**
 * ==============================================================================
 * MODULE: Tap-Hold Web Test Fixture
 * DESCRIPTION:
 * What the tests need besides the engine: the repository paths of the shared
 * corpora and a US-layout double for the one-shot Shift callbacks, the same
 * double the Linux replay uses (tests/support/keyboard/engine/
 * tap_hold_engine_fixture.lua us_text / us_plan), so both engines read one
 * layout.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

// ============================
// ======= 1/ Paths ===========
// ============================

export const ROOT = path.resolve(
	path.dirname(fileURLToPath(import.meta.url)),
	'..',
	'..',
	'..',
	'..',
	'..',
	'..'
);
export const SHARED = path.join(ROOT, 'apps', 'ergoptia', '_shared');

/**
 * Reads a JSON file of the shared tree.
 * @param {...string} parts Path below apps/ergoptia/_shared.
 * @returns {any} The parsed document.
 */
export function sharedJson(...parts) {
	return JSON.parse(readFileSync(path.join(SHARED, ...parts), 'utf8'));
}

// ============================
// ======= 2/ US layout =======
// ============================

// What each key types on a US layout (the Linux fixture's US_TEXT, by key).
const US_TEXT = Object.freeze({
	a: 'a',
	j: 'j',
	KeyA: 'a',
	KeyJ: 'j',
	KeyQ: 'q',
	space: ' ',
	Comma: ',',
	Period: '.'
});

// The strokes a US layout types the tests' characters with (US_PLAN).
const US_PLAN = Object.freeze({
	'-': { key: 'Minus', mods: [] },
	' ': { key: 'space', mods: [] },
	';': { key: 'Semicolon', mods: [] },
	':': { key: 'Semicolon', mods: ['shift'] },
	A: { key: 'a', mods: ['shift'] },
	J: { key: 'j', mods: ['shift'] },
	Q: { key: 'KeyQ', mods: ['shift'] }
});

/**
 * @param {string} key
 * @returns {string|null}
 */
export function usText(key) {
	return Object.prototype.hasOwnProperty.call(US_TEXT, key) ? US_TEXT[key] : null;
}

/**
 * @param {string} text
 * @returns {{key: string, mods: string[]}[]|null}
 */
export function usPlan(text) {
	const steps = [];
	for (const char of text) {
		if (!Object.prototype.hasOwnProperty.call(US_PLAN, char)) return null;
		steps.push(US_PLAN[char]);
	}
	return steps;
}
