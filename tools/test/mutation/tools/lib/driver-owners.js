// tools/test/mutation/tools/lib/driver-owners.js

/**
 * ==============================================================================
 * MODULE: Driver Owners For The Menu Readers
 * DESCRIPTION:
 * The committed driver files that the menu binding readers ({tools.lib}/menu)
 * accept, and the tables that edit them one statement at a time.
 *
 * ROOT CAUSE ENCODED:
 * A reader that answers no to everything passes any table of refusals. Every
 * table therefore starts from the committed source, which the reader must accept.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load } from './load-source.js';

const require = createRequire(import.meta.url);
// A driver file may name a generated constant where the readers look for its value.
require('../../../../lib/drivers/config-key-source-view.cjs').install();

const { linuxMenuRootSource } = require('../../../../lib/menu/linux-menu-parts.cjs');

/** The menu manifest that every driver shares. */
export const MENU = JSON.parse(
	fs.readFileSync(repoPaths.abs('ergoptia.shared', 'menu/_generated/menu_manifest.json'), 'utf8')
);

/** The menu manifest with one change made to its own copy. */
export function changedMenu(change) {
	const menu = structuredClone(MENU);
	change(menu);
	return menu;
}

/** A committed file of one driver, by the driver's path name and the path inside it. */
export const driverFile = (driver, file) => fs.readFileSync(repoPaths.abs(driver, file), 'utf8');

/** The Linux tray menu, its section modules read into their places. */
export const linuxMenu = () => linuxMenuRootSource(path.dirname(repoPaths.abs('ergoptia.linux')));

/** A source with one text, written once in it in any spacing, replaced. */
export function edited(source, from, into) {
	const words = from
		.trim()
		.split(/\s+/)
		.map((word) => word.replace(/[^\w]/g, '\\$&'));
	const parts = source.split(new RegExp(words.join('\\s+')));
	assert.equal(parts.length, 2, `written ${parts.length - 1} times: ${from}`);
	return parts.join(into);
}

/** An entry of a table of edits: why, and a statement added after or before a text. */
export const after = (why, text, added) => [why, text, `${text}\n${added}`];
export const before = (why, text, added) => [why, text, `${added}\n${text}`];

/**
 * Checks that a reader accepts a source as it is, then gives one same refusal
 * for each edit of a table.
 * @param {(source: string) => unknown} reader The reader.
 * @param {string} source A source that the reader accepts.
 * @param {[string, string, string][]} table Why it must refuse, the text, its replacement.
 * @param {{accepted?: unknown, refusal?: unknown}} [answers] What the reader answers.
 */
export function refusesEach(reader, source, table, { accepted = true, refusal = false } = {}) {
	assert.deepEqual(reader(source), accepted, 'the committed source');
	for (const [why, from, into] of table)
		assert.deepEqual(reader(edited(source, from, into)), refusal, why);
}

/**
 * Functions of one reader that it does not export. Its exports answer false for
 * every refusal, so the text of an error, or one helper alone, is read from here.
 * @param {string} file Name of the reader in the folder of the menu readers.
 * @param {string[]} names The functions.
 * @returns {Record<string, Function>} The functions by name.
 */
export const internals = (file, names) =>
	load(repoPaths.rel('tools.lib', 'menu', file), {
		fakes: { fs, 'node:fs': fs },
		extra: `\nmodule.exports.internals = { ${names.join(', ')} };`
	}).exports.internals;
