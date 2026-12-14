// tools/test/test-repo-path-literals.cjs

/**
 * ==============================================================================
 * MODULE: Repository Path Literal Ratchet
 * DESCRIPTION:
 * Every repository path is defined once, in manifest/paths.json (restructure
 * plan section 1.5). This gate counts, per tracked file and kind, the literal
 * spellings of every root and anchor that remain elsewhere:
 *   slash      static/ergopti_plus/windows, ./tools/test
 *   backslash  static\ergopti_plus\windows
 *   piecewise  'static', 'ergopti_plus'  or  ROOT, 'tools'
 *   hop        a ../ chain, a '..' argument run, parents[N] or nested dirname
 *              that climbs above the root folder holding the file
 * and holds them to tools/lint/repo-path-literal-baseline.json, which may only
 * shrink. Exempt: the manifest, generated outputs (tools/build/generators.cjs),
 * the manifest's literal_holders and history globs, lockfiles and the Claude
 * skill mirror.
 *
 * USAGE: node tools/test/test-repo-path-literals.cjs [--shrink|--report|--self-test]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { allOutputs } = require('../build/generators.cjs');
const { compare, runCli } = require('../lib/literal-ratchet.cjs');

const { manifest } = repoPaths;
const BASELINE_REL = repoPaths.rel('tools.lint', 'repo-path-literal-baseline.json');

/** Escapes a literal for a regular expression. */
const esc = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

/**
 * Builds the counter for a set of path values and product roots.
 * @param {string[]} values Every root, anchor and former path, POSIX.
 * @param {string[]} roots The root folders that bound a hop, POSIX.
 * @param {string[]} independent Folders with their own module roots (packages).
 * @returns {(rel: string, text: string) => Record<string, number>}
 */
function makeCounter(values, roots, independent) {
	const sorted = [...new Set(values)].sort((a, b) => b.length - a.length);
	const multi = sorted.filter((v) => v.includes('/'));
	const single = sorted.filter((v) => !v.includes('/'));
	// No lookbehind in the patterns: V8 scans a literal-led alternation quickly
	// and checks the character before each hit in JS (a lookbehind-led pattern
	// made one full scan take fourteen minutes).
	const tail = String.raw`(?=[/\\][\w.*{$-]|['"\x60\s,;)\]}:]|$)`;
	// A one-segment root (tools, docs) is a path only when a segment follows it.
	const sep = String.raw`(?=[/\\][\w.*{$-])`;
	const alt = (vals) => vals.map(esc).join('|') || '(?!)';
	const slashAll = new RegExp(`(?:${alt(multi)})${tail}|(?:${alt(single)})${sep}`, 'gm');
	const slashMulti = new RegExp(`(?:${alt(multi)})${tail}`, 'gm');
	const backAll = new RegExp(
		`(?:${
			multi
				.map((v) =>
					v
						.split('/')
						.map(esc)
						.join(String.raw`\\{1,2}`)
				)
				.join('|') || '(?!)'
		})(?=\\\\)`,
		'gm'
	);
	const quoted = (seg) => `['"]${esc(seg)}['"]`;
	const piece = new RegExp(
		multi
			.map((v) =>
				v
					.split('/')
					.map(quoted)
					.join(String.raw`\s*[,/]\s*`)
			)
			.join('|') || '(?!)',
		'gm'
	);
	const pieceSingle = new RegExp(
		String.raw`\b(?:REPO_ROOT|ROOT|ROOT_DIR|repoRoot|repo_root|REPO|rootDir|root)\s*(?:,|/)\s*['"](?:${alt(single)})['"]`,
		'gm'
	);
	const hopChain = /(?:\.\.[/\\])+/g;
	const hopPieces = /(?:(['"])\.\.\1\s*,\s*)*(['"])\.\.\2/g;
	const hopParents = /\.parents\[(\d+)\]/g;
	const hopDirname = /(?:(?:path\.|os\.path\.)?dirname\(\s*){2,}(?:__dirname|__file__)/g;
	const rootsByLength = [...roots].sort((a, b) => b.length - a.length);
	const word = /[\w@$.\-/\\]/;

	/** A path starts at a boundary, or after "./" (but not "../", which is a hop). */
	const leads = (text, i) => {
		if (i === 0 || !word.test(text[i - 1])) return true;
		const slash = text[i - 1] === '/' || text[i - 1] === '\\';
		return slash && text[i - 2] === '.' && (i < 3 || !/[.\w]/.test(text[i - 3]));
	};
	const hits = (re, text) => {
		let n = 0;
		for (const m of text.matchAll(re)) if (leads(text, m.index)) n++;
		return n;
	};

	return (rel, text) => {
		const counts = {};
		const add = (kind, n = 1) => {
			if (n > 0) counts[kind] = (counts[kind] || 0) + n;
		};
		const inIndependent = independent.some((p) => rel.startsWith(`${p}/`));
		add('slash', hits(inIndependent ? slashMulti : slashAll, text));
		add('backslash', hits(backAll, text));
		add('piecewise', (text.match(piece) || []).length);
		if (!inIndependent)
			add(
				'piecewise',
				(text.replace(piece, (m) => ' '.repeat(m.length)).match(pieceSingle) || []).length
			);

		const root = rootsByLength.find((r) => rel.startsWith(`${r}/`)) || '';
		const dir = path.posix.dirname(rel);
		const depth = root
			? dir.slice(root.length).split('/').filter(Boolean).length
			: dir === '.'
				? 0
				: dir.split('/').length;
		for (const m of text.matchAll(hopChain))
			if (m[0].length / 3 > depth && (m.index === 0 || !/[\w.]/.test(text[m.index - 1])))
				add('hop');
		for (const m of text.matchAll(hopPieces))
			if ((m[0].match(/\.\./g) || []).length > depth) add('hop');
		for (const m of text.matchAll(hopParents)) if (Number(m[1]) > depth) add('hop');
		for (const m of text.matchAll(hopDirname)) {
			const levels = (m[0].match(/dirname\(/g) || []).length - (m[0].endsWith('__file__') ? 1 : 0);
			if (levels > depth) add('hop');
		}
		return counts;
	};
}

/** Every path value the manifest defines or used to define. */
function manifestValues() {
	const values = Object.values(repoPaths.ids);
	for (const old of Object.values(manifest.former)) values.push(...[].concat(old));
	return values;
}

const ROOT_VALUES = Object.keys(manifest.roots).map((id) => repoPaths.ids[id]);
const count = makeCounter(manifestValues(), ROOT_VALUES, manifest.independent_projects);

function selfTest() {
	// Planted in a file two folders below the tools root: one literal per kind.
	const planted = [
		"const a = 'static/ergopti_plus/windows/x.ahk';",
		'const b = "static\\\\ergopti_plus\\\\windows";',
		"const c = path.join(ROOT, 'static', 'ergopti_plus');",
		"const d = require('../../../static/x');",
		"const e = path.join(__dirname, '..', '..', '..');",
		'f = Path(__file__).parents[5]',
		"const g = 'node ./tools/test/x.cjs';",
		"const h = path.join(REPO_ROOT, 'docs');"
	].join('\n');
	const counts = count('tools/test/zz/planted.cjs', planted);
	assert.deepEqual(
		counts,
		{ slash: 2, backslash: 1, piecewise: 2, hop: 3 },
		JSON.stringify(counts)
	);
	const { rises } = compare({ 'tools/test/zz/planted.cjs': counts }, {});
	assert.equal(rises.length, 4, 'every planted kind must fail the gate');
	// Module paths inside one root and foreign folders are not repository paths.
	const clean = [
		'#Include ..\\..\\lib\\x.ahk',
		"const z = 'node_modules/@sveltejs/kit/src/core';",
		'see https://github.com/owner/repo/tree/dev/docs/x'
	].join('\n');
	assert.deepEqual(count('static/ergopti_plus/windows/a/b/c.ahk', clean), {});
}

if (require.main === module)
	runCli({
		name: 'repo-path literals',
		baselineRel: BASELINE_REL,
		comment:
			'Literal repository paths left outside manifest/paths.json, per file and kind (slash, backslash, piecewise, hop). Counts may only go down; after migrating a file run node tools/test/test-repo-path-literals.cjs --shrink and commit this file with it. docs/tooling/repo-paths.md explains each kind.',
		exemptGlobs: [
			`${path.posix.dirname(repoPaths.MANIFEST_REL)}/**`,
			...manifest.literal_holders,
			...manifest.history,
			'**/package-lock.json',
			'uv.lock',
			'.claude/**'
		],
		exemptFiles: [BASELINE_REL, ...allOutputs()],
		count,
		selfTest
	});

module.exports = { makeCounter, count };
