// tools/test/test-product-name-literals.cjs

/**
 * ==============================================================================
 * MODULE: Product Name Literal Ratchet
 * DESCRIPTION:
 * Every product name and identifier is defined once, in manifest/products.json
 * (rename plan phase 0c). This gate counts, per tracked file and kind, the
 * literal spellings of the application's current and former names
 * (« Ergopti+ », ErgoptiPlus, ergoptiplus, ergopti-plus, ergopti_plus,
 * ERGOPTI_PLUS), the reverse-DNS root and the Lab's display name, and holds
 * them to {tools.lint}/baselines/product-name-literal-baseline.json, which may only
 * shrink. The bare « Ergopti » is also the project brand and the layout's name,
 * so it is not counted; « Ergopti+ » still names both the app and the layout
 * variant, which rename phase 0b tells apart by hand.
 * Exempt: the manifests, generated outputs ({tools.build}/generators/generators.cjs and the
 * native DLL's provenance manifest its builder writes), the
 * manifest's history globs, lockfiles and the Claude skill mirror, and the
 * literal holders of manifest/products.json: the files that must spell the
 * names (Markdown read by users, shipped helpers), which
 * the rename tool rewrites, and the history it keeps.
 * Not a spelling: a path id of manifest/paths.json, written as a template
 * (`{ergoptia.shared}`) or quoted (`'ergoptia.windows'`), the form the
 * repository-path ratchet asks for: it names a folder through the manifest,
 * so a rename never touches it. Nor a module import (Swift's
 * `@testable import <Module>`) or a first-line header naming the file's own
 * path: both follow the module or folder they name, which a rename moves
 * with its manual actions, and every new file would otherwise add them.
 *
 * USAGE: node <this file> [--shrink|--report|--self-test]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const { allOutputs } = require('../build/generators/generators.cjs');
const { BASELINES, compare, runCli } = require('../lib/quality/literal-ratchet.cjs');

const BASELINE_REL = repoPaths.rel('tools.lint', 'baselines/product-name-literal-baseline.json');
// The Windows driver's anchor, found by its role so its product name stays out.
const WINDOWS_DRIVER_ID = Object.keys(repoPaths.manifest.anchors).find((id) =>
	id.endsWith('.windows')
);

const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/**
 * Builds the counter for a list of spellings: one alternation, longest first,
 * so « com.ergoptiplus » is one reverse-DNS hit and not also a slug hit. A hit
 * counts under its product family (app, reverse_dns, lab), not its field: a
 * rename can give several fields one literal (« Ergoptia » is both the display
 * name and the file stem), and replacing ErgoptiPlus by Ergoptia must keep the
 * count instead of moving it to another kind.
 * @param {{kind: string, literal: string}[]} spellings
 * @returns {(rel: string, text: string) => Record<string, number>}
 */
function makeCounter(spellings) {
	const sorted = [...spellings].sort((a, b) => b.literal.length - a.literal.length);
	const kindOf = new Map(sorted.map((s) => [s.literal, s.kind.split('.')[0]]));
	// A lowercase letter right after a hit means a longer word (« ergoptialtgr »
	// is the AltGr emulation key, not the slug « ergoptia »).
	const re = new RegExp(`(?:${sorted.map((s) => esc(s.literal)).join('|')})(?![a-z])`, 'g');
	return (_rel, text) => {
		const counts = {};
		for (const m of text.matchAll(re)) {
			const kind = kindOf.get(m[0]);
			counts[kind] = (counts[kind] || 0) + 1;
		}
		return counts;
	};
}

/**
 * The path ids a file may name instead of a literal path, longest first: each
 * id that holds a product spelling, written as a template or quoted with a dot.
 * @param {string[]} ids The path ids of manifest/paths.json.
 * @returns {RegExp} Their template and quoted dotted references.
 */
function pathIdReferences(ids) {
	const named = ids.filter((id) => /[a-z]/.test(id)).sort((a, b) => b.length - a.length);
	const dotted = named.filter((id) => id.includes('.'));
	return new RegExp(
		`\\{(?:${named.map(esc).join('|')})\\}|(['"\`])(?:${dotted.map(esc).join('|')})\\1`,
		'g'
	);
}

const PATH_ID_REFERENCES = pathIdReferences(Object.keys(repoPaths.resolveIds(repoPaths.manifest)));
const countSpellings = makeCounter(products.spellings());

/**
 * Counts a file's product spellings, its path-id references left out.
 * @param {string} rel The repository-relative file.
 * @param {string} text Its text.
 * @returns {Record<string, number>} Hits per product family.
 */
function count(rel, text) {
	const lines = text.split('\n');
	// A header naming the file's own path (`// Sources/X/y.swift`) follows the file. In a
	// Package.swift it stands second: the version of the Swift tools must come first.
	const first = /^\/\/ swift-tools-version:/.test(lines[0]) ? 1 : 0;
	const header = /^\uFEFF?\s*(?:\/\/|#|;|--+|<!--)\s*([^\s]+?)(?:\s*-->)?\s*$/.exec(
		lines[first] || ''
	);
	if (header && header[1].includes('/') && rel.endsWith(header[1])) lines[first] = '';
	const body = lines
		.join('\n')
		.replace(/^\s*(?:@testable\s+)?import\s+[A-Za-z_]\w*\s*$/gm, '')
		.replace(PATH_ID_REFERENCES, ' ');
	return countSpellings(rel, body);
}

function selfTest() {
	const app = products.manifest.products.app.current;
	const planted = [
		`title = "${app.display}"`,
		`exe = "${app.file_stem}.exe"`,
		`id = "${products.manifest.reverse_dns.current}.app"`,
		`cask = "${app.cask}"`,
		`label = "${products.manifest.products.lab.current.display}"`
	].join('\n');
	const counts = count(repoPaths.expand('{tools}/zz/planted.cjs'), planted);
	assert.deepEqual(counts, { app: 3, reverse_dns: 1, lab: 1 }, JSON.stringify(counts));
	assert.equal(
		compare({ [repoPaths.expand('{tools}/zz/planted.cjs')]: counts }, {}).rises.length,
		3
	);
	// A former spelling replaced by the current one keeps the family count.
	const former = products.manifest.products.app.former[0];
	if (former)
		assert.deepEqual(
			count('x.cjs', `${former.file_stem}.exe`),
			count('x.cjs', `${app.file_stem}.exe`)
		);
	// The brand and the layout alone are not spellings.
	assert.deepEqual(count('x.md', 'Ergopti, the layout; ergopti.fr; layout.ergoptialtgr'), {});
	// A path id of the manifest is not a spelling, a literal path still is.
	const shared = Object.keys(repoPaths.manifest.anchors).find((id) => id.endsWith('.shared'));
	const root = shared.split('.')[0];
	assert.deepEqual(count('x.cjs', `rel('${shared}', 'x'); "{${shared}}/y"; {${root}}`), {});
	assert.equal(count('x.cjs', `'${repoPaths.rel(shared)}/x'`).app, 1);
	assert.equal(count('x.cjs', `'${root}'`).app, 1);
	// A module import and the file's own header follow what they name; a
	// string naming the app still counts.
	const stem = app.file_stem;
	const swift = `// Tests/${stem}Tests/x.swift\n@testable import ${stem}\nlet a = "${stem}"\n`;
	assert.deepEqual(count(`launcher/Tests/${stem}Tests/x.swift`, swift), { app: 1 });
	const manifest = `// swift-tools-version: 6.0\n// ${root}/Package.swift\n`;
	assert.equal(count(`${root}/Package.swift`, manifest).app ?? 0, 0);
	assert.equal(count('other/Package.swift', manifest).app, 1);
	// Elsewhere the header names another file: it counts, the import still not.
	assert.equal(count('other/x.swift', swift).app, 2);
}

if (require.main === module)
	runCli({
		name: 'product-name literals',
		baselineRel: BASELINE_REL,
		comment:
			'Literal product names left outside manifest/products.json, per file and kind. Counts may only go down; after migrating a file run node {tools.test}/test-product-name-literals.cjs --shrink and commit this file with it. {docs.tooling}/repo-paths.md explains the kinds.',
		exemptGlobs: [
			`${path.posix.dirname(products.MANIFEST_REL)}/**`,
			...repoPaths.manifest.history,
			// The files that must spell the names, which the rename tool rewrites,
			// and the history it leaves as written.
			...products.manifest.literal_holders.include,
			...products.manifest.literal_holders.exclude,
			'**/package-lock.json',
			'uv.lock',
			'.claude/**'
		],
		// The native DLL's provenance manifest is written by its builder
		// (build_windows_nav_owner.ps1 -UpdateTracked), which lists
		// every source by repository path: a generated output like those above.
		exemptFiles: [
			// A ledger names the files it counts, and a file may be named after the product.
			...BASELINES,
			...allOutputs(),
			repoPaths.rel(WINDOWS_DRIVER_ID, 'vendor', 'ergopti_nav_owner.manifest.json'),
			// Written by record-check-scans.cjs: the folders the checks were seen reading.
			repoPaths.rel('tools', 'data', 'check-scans.json')
		],
		count,
		selfTest
	});

module.exports = { makeCounter, count };
