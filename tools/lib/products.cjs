// tools/lib/products.cjs

/**
 * ==============================================================================
 * MODULE: Product Names Resolver
 * DESCRIPTION:
 * Serves manifest/products.json, the one definition of every product name and
 * identifier, to the Node tools (`require('#products')`). `current` is what
 * ships today; `target` is the settled rename that
 * tools/maintainer/rename-product.cjs applies.
 *
 * FEATURES & RATIONALE:
 * 1. Fail fast: a product without a current display name or slug, or a
 *    non-string field, stops the tool at load time.
 * 2. Spellings: `spellings()` lists every literal the product-name ratchet
 *    refuses, derived from the current and former values, so the ratchet never
 *    keeps its own copy of the names.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('./repo-paths.cjs');

const MANIFEST_REL = 'manifest/products.json';
const manifest = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, MANIFEST_REL), 'utf8'));

if (manifest.schema !== 1)
	throw new Error(`${MANIFEST_REL}: unsupported schema ${manifest.schema}.`);
for (const [id, product] of Object.entries(manifest.products)) {
	const cur = product.current;
	if (!cur || typeof cur.display !== 'string' || typeof cur.slug !== 'string')
		throw new Error(`${MANIFEST_REL}: products.${id}.current needs a display name and a slug.`);
	for (const [field, value] of Object.entries({ ...cur, ...product.target }))
		if (typeof value !== 'string' || value === '')
			throw new Error(`${MANIFEST_REL}: products.${id}.${field} is not a non-empty string.`);
	if (!Array.isArray(product.former))
		throw new Error(`${MANIFEST_REL}: products.${id}.former is not a list.`);
}

/**
 * The current value of one product field.
 * @param {string} product Product id ("app", "layout", "lab").
 * @param {string} field Field name ("display", "file_stem", ...).
 * @returns {string}
 */
function name(product, field) {
	const p = manifest.products[product];
	if (!p) throw new Error(`${MANIFEST_REL}: unknown product "${product}".`);
	if (!Object.hasOwn(p.current, field))
		throw new Error(`${MANIFEST_REL}: products.${product} has no "${field}".`);
	return p.current[field];
}

/**
 * Every ratcheted spelling: the app's current and former names and the reverse
 * DNS root, plus the Lab's display name. The bare layout name « Ergopti » is the
 * project brand too, so it is never a spelling (rename plan section 2.2).
 * @param {object} [source] A products manifest (defaults to the committed one).
 * @returns {{kind: string, literal: string, caseSensitive: boolean}[]}
 */
function spellings(source = manifest) {
	const out = [];
	const seen = new Set();
	const add = (kind, literal, caseSensitive = true) => {
		if (!literal || seen.has(literal)) return;
		seen.add(literal);
		out.push({ kind, literal, caseSensitive });
	};
	const app = source.products.app;
	// A folder_only entry names folders of the layout's name, not the app.
	for (const values of [app.current, ...app.former.filter((entry) => !entry.folder_only)]) {
		add('app.display', values.display);
		add('app.file_stem', values.file_stem);
		add('app.slug', values.slug);
		add('app.tarball_stem', values.tarball_stem);
		add('app.folder', values.folder);
		add('app.env_prefix', values.env_prefix);
	}
	for (const root of [source.reverse_dns.current, ...source.reverse_dns.former])
		add('reverse_dns', root);
	const lab = source.products.lab;
	for (const values of [lab.current, ...lab.former]) add('lab.display', values.display);
	return out;
}

/**
 * The folder names the application used before its current one, newest first,
 * from every `former` entry of the app (a rename appends the replaced values,
 * so the last entry is the newest): the folder migration of each driver moves
 * each of them into the current folder, with no list of its own.
 * @param {object} [source] A products manifest (defaults to the committed one).
 * @returns {{file_stem: string, folder: string}[]} Entries with both names.
 */
function formerFolders(source = manifest) {
	const app = source.products.app;
	const out = [];
	let fileStem = app.current.file_stem;
	let folder = app.current.folder;
	// Each former entry holds only the fields that changed: a missing field kept
	// the value of the entry after it.
	for (const entry of [...app.former].reverse()) {
		fileStem = entry.file_stem || fileStem;
		folder = entry.folder || folder;
		if (typeof fileStem !== 'string' || typeof folder !== 'string')
			throw new Error(`${MANIFEST_REL}: a former app entry has no folder name.`);
		if (!out.some((seen) => seen.file_stem === fileStem && seen.folder === folder))
			out.push({ file_stem: fileStem, folder });
	}
	return out.filter(
		(entry) =>
			entry.file_stem.toLowerCase() !== app.current.file_stem.toLowerCase() ||
			entry.folder.toLowerCase() !== app.current.folder.toLowerCase()
	);
}

module.exports = Object.freeze({
	MANIFEST_REL,
	formerFolders,
	manifest: Object.freeze(manifest),
	name,
	spellings
});
