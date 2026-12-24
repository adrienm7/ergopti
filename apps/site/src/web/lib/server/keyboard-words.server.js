// apps/site/src/web/lib/server/keyboard-words.server.js

/**
 * ==============================================================================
 * MODULE: Live Keyboard Words
 * DESCRIPTION:
 * The words of the keyboard package's live board in the language of its page:
 * those the app's catalogue already has, and the names of the boards made of
 * words, from the site's own.
 * ==============================================================================
 */

import { DEFAULT_LABELS, GEOMETRIES } from '@ergopti/keyviz';
import { DEFAULT_LANGUAGE } from '../i18n/languages.js';
import { translator } from '../i18n/index.js';
import { withFrenchSpaces } from '../i18n/core.js';
import { keyboardLabels } from '../keyboard/keyboardLabels.js';
import { readLocale } from './driver-files.server.js';

/** The boards whose name is made of words; the others keep their own name everywhere. */
const DESCRIBED_BOARDS = Object.freeze([
	'iso_laptop',
	'ansi_laptop',
	'apple_iso_keypad',
	'apple_ansi_keypad',
	'ortho_4x12',
	'ortho_5x12',
	'split_3x6_3',
	'split_4x6_5',
	'ergo'
]);

/**
 * The labels of a live board, as mountKeyviz takes them.
 * @param {string|undefined} language The language of the page's address, none for the default one.
 * @returns {object|null} The labels, null where the package's own words are the page's.
 */
export function keyboardWords(language = DEFAULT_LANGUAGE) {
	if (language === DEFAULT_LANGUAGE) return null;
	const { t } = translator(language);
	const known = new Set(Object.keys(DEFAULT_LABELS));
	const labels = Object.entries(keyboardLabels(readLocale(language))).filter(([key]) =>
		known.has(key)
	);
	for (const id of DESCRIBED_BOARDS)
		if (!Object.hasOwn(GEOMETRIES, id)) throw new Error(`site: the package has no board ${id}`);
	const boards = Object.entries(GEOMETRIES).map(([id, { name }]) => [
		id,
		// A name kept as it is still sets its signs apart (« 75 % ») as the page does.
		DESCRIBED_BOARDS.includes(id) ? t(`developers.keyviz.boards.${id}`) : withFrenchSpaces(name)
	]);
	return { ...Object.fromEntries(labels), geometries: Object.fromEntries(boards) };
}
