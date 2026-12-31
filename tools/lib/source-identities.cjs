// tools/lib/source-identities.cjs

/**
 * ==============================================================================
 * MODULE: Source Identities
 * DESCRIPTION:
 * The identity of the sources a tracked Windows binary was built from, as its
 * builder computes it and as the manifest beside the binary records it. The
 * builders themselves are PowerShell and need Windows; this module lets every
 * other host check the record, and carries it through a move.
 *
 * FEATURES & RATIONALE:
 * 1. An identity covers the text of the sources, and for the navigation owner
 *    their paths too. A folder move or a product rename rewrites both and
 *    changes no compiled byte, so the record must follow or every Windows
 *    build refuses the tree. digest-follow.cjs cannot: it follows the digest of
 *    one file, and these are digests of a list.
 * 2. Only a record that was right before is followed. A stale one means the
 *    binary waits to be published again, which no rewrite may hide.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const path = require('node:path');
const repoPaths = require('./repo-paths.cjs');

const VENDOR_ID = Object.keys(repoPaths.manifest.anchors).find((id) => id.endsWith('.windows'));
const sha256 = (text) => createHash('sha256').update(text, 'utf8').digest('hex');
/** The ordinal order both builders sort by. */
const ordinal = (a, b) => (a < b ? -1 : a > b ? 1 : 0);

/**
 * A tree of sources: its tracked files, their text, and the name a file has in
 * the identity (its own, or the one a move gives it). `home` is the native folder, for a caller
 * that read it in the builder; without it, the folder of the .def file the manifest lists.
 * @typedef {{files: Iterable<string>, read: (file: string) => string, nameOf: (file: string) => string, home?: string}} SourceTree
 */

/** The folder of the .def file a manifest lists: the native folder of the navigation owner. */
function folderOfExports({ fingerprint_files: listed }) {
	const exported = listed.find((file) => file.endsWith('.def'));
	if (!exported) throw new Error('The navigation owner lists no .def file.');
	return path.posix.dirname(exported);
}

/**
 * Get-SourceRecipeFingerprint of the navigation owner's builder: each source by
 * path and by the digest of its text without byte-order mark and with LF, then
 * the recipe. The sources are every one of the native folder, so a file the
 * manifest does not list yet makes it stale, and the builder itself.
 * @param {object} manifest The manifest, its files named as the tree reads them.
 * @param {SourceTree} tree The sources.
 * @returns {object} The fields the identity fills.
 */
function navigationOwner(manifest, { files, read, nameOf, home = folderOfExports(manifest) }) {
	const listed = manifest.fingerprint_files;
	const folder = `${home}/`;
	const sources = [...files].filter(
		(file) =>
			file.startsWith(folder) &&
			(/\.(?:c|h|def)$/.test(file) || path.posix.basename(file) === 'CMakeLists.txt')
	);
	const named = [...sources, ...listed.filter((file) => !file.startsWith(folder))]
		.map((file) => ({ file, name: nameOf(file) }))
		.sort((a, b) => ordinal(a.name, b.name));
	const lines = ['ergopti-nav-owner-source-recipe-v1'];
	for (const [index, { file, name }] of named.entries()) {
		const text = read(file)
			.replace(/^\uFEFF/, '')
			.replace(/\r\n?/g, '\n');
		lines.push(`input[${index}].path=${name}`);
		lines.push(`input[${index}].sha256=${sha256(text).toUpperCase()}`);
	}
	lines.push(`recipe.executable=${manifest.build_recipe.executable}`);
	for (const [index, argument] of manifest.build_recipe.arguments.entries())
		lines.push(`recipe.argument[${index}]=${argument}`);
	return {
		source_fingerprint_sha256: sha256(`${lines.join('\n')}\n`).toUpperCase(),
		fingerprint_files: named.map(({ name }) => name)
	};
}

/**
 * The identity of the proxy relay's builder: the Go pin, then each source of
 * the module by its path in the module and its digest.
 * @param {object} manifest The manifest.
 * @param {SourceTree} tree The sources.
 * @param {string} holder The manifest's path: the program carries its name.
 * @returns {object} The field the identity fills.
 */
function proxyRelay(manifest, { files, read }, holder) {
	const command = `cmd/${path.posix.basename(holder, '.json')}`;
	const all = [...files];
	const program = all.find((file) => file.endsWith('.go') && file.includes(`/${command}/`));
	if (!program) throw new Error(`${holder}: no Go source under ${command}.`);
	const module = program.slice(0, program.indexOf(`/${command}/`));
	const sources = all
		.filter((file) => file.startsWith(`${module}/`))
		.map((file) => file.slice(module.length + 1))
		.filter(
			(file) =>
				file === 'go.mod' ||
				(['proxyrelay', command].includes(path.posix.dirname(file)) &&
					file.endsWith('.go') &&
					!file.endsWith('_test.go'))
		)
		.sort(ordinal);
	let identity = `${manifest.go_version}\n`;
	for (const source of sources) identity += `${source}\n${sha256(read(`${module}/${source}`))}\n`;
	return { source_fingerprint: sha256(identity) };
}

/**
 * Each tracked binary whose sources a manifest identifies: the manifest, and how. A tree
 * without a Windows driver, as the tests of the moves plant, tracks none.
 */
const BINARIES = [
	['ergopti_nav_owner.manifest.json', navigationOwner],
	['ergopti-proxy-relay.json', proxyRelay]
];
const IDENTITIES = VENDOR_ID
	? BINARIES.map(([file, identify]) => ({
			holder: repoPaths.rel(VENDOR_ID, 'vendor', file),
			identify
		}))
	: [];

/** The fields of a manifest that the given identity disagrees with. */
function staleFields(manifest, fields) {
	return Object.keys(fields).filter(
		(field) => JSON.stringify(manifest[field]) !== JSON.stringify(fields[field])
	);
}

/**
 * The records that no longer name the sources of a tree.
 * @param {{files: Iterable<string>, read: (file: string) => string}} tree The sources and manifests.
 * @returns {string[]} One sentence per stale field.
 */
function staleIdentities({ files, read }) {
	return IDENTITIES.flatMap(({ holder, identify }) => {
		const manifest = JSON.parse(read(holder));
		const fields = identify(manifest, { files, read, nameOf: (file) => file }, holder);
		return staleFields(manifest, fields).map(
			(field) => `${holder}: ${field} does not name the sources of this tree`
		);
	});
}

/**
 * Carries the records through a rewrite of the tree, in place.
 * @param {Map<string, string>} texts The new text of each rewritten file, by its former path.
 * @param {Map<string, string>} originals The text of every file before the rewrite.
 * @param {(file: string) => string} nameOf Where a former path lands.
 * @throws {Error} When a record was already stale before the rewrite.
 */
function followIdentities(texts, originals, nameOf) {
	const files = [...originals.keys()];
	const before = (file) => originals.get(file);
	for (const { holder, identify } of IDENTITIES) {
		const text = before(holder);
		if (text === undefined) continue;
		const manifest = JSON.parse(text);
		const tree = { files, read: before, nameOf: (file) => file };
		const stale = staleFields(manifest, identify(manifest, tree, holder));
		if (stale.length)
			throw new Error(`${holder}: ${stale.join(', ')} was stale before; publish the binary first.`);
		const after = (file) => texts.get(file) ?? before(file);
		const fields = identify(manifest, { files, read: after, nameOf }, holder);
		const rewritten = { ...JSON.parse(after(holder)), ...fields };
		const next = `${JSON.stringify(rewritten)}\n`;
		if (next !== text) texts.set(holder, next);
	}
}

module.exports = { IDENTITIES, followIdentities, navigationOwner, proxyRelay, staleIdentities };
