// tools/test/lib/hotstring-editor-companions.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Companion Scripts
 * DESCRIPTION:
 * The personal hotstring editor's page loads, between the template picker and
 * its own script.js, the scripts that script.js calls into (trigger insight,
 * library import). Tests that run script.js in a vm context load them through
 * here, read from index.html itself, so a companion added to the page is loaded
 * by every such test instead of being stubbed out of it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { shared } = require('../../lib/paths.cjs');

const EDITOR = shared('ui', 'hotstring_editor');
const FIRST_AFTER = '../hotstring_template_picker.js';
const PAGE_SCRIPT = 'script.js';

/**
 * Lists the companion scripts in page order, as files.
 * @returns {string[]} Absolute paths.
 */
function companions() {
	const html = fs.readFileSync(path.join(EDITOR, 'index.html'), 'utf8');
	const sources = Array.from(
		html.matchAll(/<script src="([^"?]+)(?:\?[^"]*)?"><\/script>/g),
		(m) => m[1]
	);
	const start = sources.indexOf(FIRST_AFTER);
	const end = sources.indexOf(PAGE_SCRIPT);
	if (start < 0 || end < start)
		throw new Error('hotstring editor: script order changed in index.html');
	return sources.slice(start + 1, end).map((src) => path.resolve(EDITOR, src));
}

/**
 * Runs the companion scripts in a context, before script.js runs there.
 * @param {object} context - A vm context.
 */
function loadCompanions(context) {
	// A window of the usual, narrow size: the form is over the list.
	context.ResizeObserver ??= class {
		observe() {}
	};
	companions().forEach((file) =>
		vm.runInContext(fs.readFileSync(file, 'utf8'), context, { filename: file })
	);
}

module.exports = { companions, loadCompanions };
