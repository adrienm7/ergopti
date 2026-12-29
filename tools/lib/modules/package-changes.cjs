// tools/lib/modules/package-changes.cjs

/**
 * ==============================================================================
 * MODULE: Changes Of A Package Move
 * DESCRIPTION:
 * What move-to-package.cjs changes in the files that stay: the prepared edits
 * and the lists a module is entered in. They are applied once the files have
 * moved, and rehearsed before anything is written.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { gitPaths } = require('../host/git-paths.cjs');
const { globToRegExp } = require('../quality/literal-ratchet.cjs');
const repoPaths = require('../repo-paths.cjs');
const { MANIFEST_REL: PRODUCTS_REL } = require('../product/products.cjs');
const { declareInternal, editText, offerModule } = require('./package-move.cjs');

/** The issue form a contributor names a module in. */
const CONTRIBUTOR_FORM = Object.freeze(['ISSUE_TEMPLATE', 'contributor_task.yml']);

/**
 * The file a prepared edit names. A glob finds a tool in whatever folder an earlier
 * move sorted it into, and must find that one file.
 * @param {string} name A path, or a glob, from the repository root.
 * @returns {string}
 */
function editedFile(name) {
	const file = repoPaths.expand(name);
	if (!file.includes('*')) return file;
	const wanted = globToRegExp(file);
	const found = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']).filter((at) => wanted.test(at));
	if (found.length !== 1) throw new Error(`${name}: an edit names ${found.length} files.`);
	return found[0];
}

/**
 * The changes a prepared move makes to the files that stay: its edits, and the
 * lists a new module or an internal one is entered in.
 * @param {object} move The move.
 * @returns {{file: string, change: (text: string) => string}[]} In order.
 */
function changesOf(move) {
	const spelled = (text) => text.replace(/@\{([\w.]+)\}/g, (_, id) => repoPaths.rel(id));
	const changes = [];
	if (move.internal)
		changes.push({
			file: repoPaths.rel('tools.lib', 'site/competitors/competitors.cjs'),
			change: (text) => declareInternal(text, path.posix.basename(move.dir), move.internal)
		});
	if (move.module)
		changes.push({
			file: repoPaths.rel('github', ...CONTRIBUTOR_FORM),
			change: (text) => offerModule(text, path.posix.basename(move.dir))
		});
	for (const { file, replace } of move.edits ?? []) {
		const target = editedFile(file);
		// @{id} is the place of a path id, where the text spells it whole.
		const texts = replace.map(([old, next]) => [spelled(old), next]);
		changes.push({ file: target, change: (text) => editText(text, texts, target) });
	}
	return changes;
}

/**
 * Refuses, while nothing is written yet, a change that would fail once the files
 * have moved: a text a branch removed since the preparation. A file the move
 * writes or rewrites first can only be checked when it is.
 * @param {object} move The move.
 * @param {{from: string, to: string}[]} files The planned file moves.
 * @returns {void}
 */
function refuseStaleChanges(move, files) {
	const sources = new Map(files.map(({ from, to }) => [to, from]));
	const lint = `${repoPaths.rel('tools.lint')}/`;
	const texts = new Map();
	for (const { file, change } of changesOf(move)) {
		if (file.endsWith('.md') || file === PRODUCTS_REL || file.startsWith(lint)) continue;
		const at = path.join(repoPaths.REPO_ROOT, sources.get(file) ?? file);
		if (!texts.has(file) && !fs.existsSync(at)) continue;
		texts.set(file, change(texts.get(file) ?? fs.readFileSync(at, 'utf8')));
	}
}

/**
 * Applies the prepared edits of the files that stay, and the reason of a module
 * that has no comparison file.
 * @param {object} move The move.
 * @returns {string[]} The files edited.
 */
function applyChanges(move) {
	return changesOf(move).map(({ file, change }) => {
		const at = path.join(repoPaths.REPO_ROOT, file);
		fs.writeFileSync(at, change(fs.readFileSync(at, 'utf8')));
		return file;
	});
}

module.exports = Object.freeze({ applyChanges, refuseStaleChanges });
