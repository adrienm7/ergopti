// tools/test/test-repo-path-literals.cjs

/**
 * ==============================================================================
 * MODULE: Repository Path Literal Ratchet
 * DESCRIPTION:
 * Every repository path is defined once, in manifest/paths.json (restructure
 * plan section 1.5). This gate counts, per tracked file and kind, the literal
 * spellings of every root and anchor that remain elsewhere:
 *   slash      apps/ergoptia/src/windows, ./tools/test
 *   backslash  apps\ergoptia\src\windows
 *   piecewise  'apps', 'ergoptia'  or  ROOT, 'tools'
 *   hop        a ../ chain, a '..' argument run, parents[N] or nested dirname
 *              that climbs above the root folder holding the file
 * and holds them to tools/lint/baselines/repo-path-literal-baseline.json, which may only
 * shrink. Exempt: the manifest, generated outputs (tools/build/generators/generators.cjs),
 * the manifest's literal_holders and history globs, lockfiles, the Claude
 * skill mirror and the test suite registries (a path list by nature). Two
 * structurally required lines are not counted: a file's first-line header
 * naming its own path (after a shebang), which the convention lint demands,
 * and a workflow or action step's `uses: ./…`, which GitHub reads only as a
 * literal path.
 *
 * USAGE: node tools/test/test-repo-path-literals.cjs [--shrink|--report|--self-test]
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { allOutputs } = require('../build/generators/generators.cjs');
const { compare, runCli } = require('../lib/quality/literal-ratchet.cjs');

const { manifest } = repoPaths;
const BASELINE_REL = repoPaths.rel('tools.lint', 'baselines/repo-path-literal-baseline.json');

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
		text = blankRequiredLines(rel, text);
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

/** A comment line that names the file itself, as the convention lint's header does. */
const HEADER = /^\s*(?:#|\/\/|--|;|<!--|\/\*)\s*(\S+?)\s*(?:-->|\*\/)?\s*$/;
/** A step's local action or reusable workflow, which GitHub reads only as a literal. */
const LOCAL_USES = /^\s*(?:-\s+)?uses:\s*['"]?\.\/\S+?['"]?\s*$/;

/** What must stand on the first line, before the header: a shebang, or the version of the Swift tools. */
const REQUIRED_FIRST = /^(#!|\/\/ swift-tools-version:)/;

/**
 * Blanks the structurally required path lines: the first-line header naming
 * the file's own path (the line after a shebang), and in workflow and action
 * YAML every `uses: ./…` step line. Blanking keeps every other offset.
 * @param {string} rel Repository-relative path of the file.
 * @param {string} text File text.
 * @returns {string}
 */
function blankRequiredLines(rel, text) {
	const lines = text.split('\n');
	const first = REQUIRED_FIRST.test(lines[0] ?? '') ? 1 : 0;
	const header = HEADER.exec(lines[first] ?? '');
	if (header && header[1] === rel) lines[first] = '';
	if (/^\.github\/.*\.ya?ml$/.test(rel))
		for (let i = 0; i < lines.length; i++) if (LOCAL_USES.test(lines[i])) lines[i] = '';
	return lines.join('\n');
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
		"const a = 'apps/ergoptia/src/windows/x.ahk';",
		'const b = "apps\\\\ergoptia\\\\src\\\\windows";',
		"const c = path.join(ROOT, 'apps', 'ergoptia');",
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
	assert.deepEqual(count('apps/ergoptia/src/windows/a/b/c.ahk', clean), {});
	// The first-line header naming the file itself is required, after a shebang
	// too; a header naming another file, or the same line further down, counts.
	// The planted paths are built from the manifest, so this file holds none.
	const ci = (name) => repoPaths.rel('tools.ci', name);
	const test = (name) => repoPaths.rel('tools.test', name);
	assert.deepEqual(count(ci('zz.sh'), `#!/usr/bin/env bash\n# ${ci('zz.sh')}\n`), {});
	const swift = `// swift-tools-version: 6.0\n// ${ci('zz.swift')}\n`;
	assert.deepEqual(count(ci('zz.swift'), swift), {});
	assert.deepEqual(count(test('zz.cjs'), `// ${test('zz.cjs')}\n`), {});
	assert.deepEqual(count(test('zz.cjs'), `// ${test('other.cjs')}\n`), { slash: 1 });
	assert.deepEqual(count(test('zz.cjs'), `'use strict';\n// ${test('zz.cjs')}\n`), { slash: 1 });
	// A stylesheet's header is a block comment.
	assert.deepEqual(count(test('zz.css'), `/* ${test('zz.css')} */\n`), {});
	assert.deepEqual(count(test('zz.css'), `/* ${test('other.css')} */\n`), { slash: 1 });
	// A workflow or action step's local `uses:` is GitHub's literal; anywhere
	// else, or as a run line, it counts.
	const action = repoPaths.rel('github', 'actions', 'zz');
	const workflow = repoPaths.rel('github.workflows', 'zz.yml');
	const uses = `      - uses: ./${action}\n        uses: ./${workflow}\n`;
	assert.deepEqual(count(workflow, uses), {});
	assert.deepEqual(count(`${action}/action.yml`, uses), {});
	assert.deepEqual(count(test('zz.cjs'), uses), { slash: 2 });
	assert.deepEqual(count(workflow, `        run: node ${ci('zz.cjs')}\n`), { slash: 1 });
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
			// The JS suite registry lists each test by its path: a sanctioned consumer.
			`${repoPaths.rel('tools.test')}/features/*/suite.json`,
			'.claude/**',
			// A self-contained package names its own files relative to itself, and
			// may not read the manifest (it imports nothing of the repository).
			`${repoPaths.rel('keyviz')}/**`,
			// The browser hotstring engine names its own files the same way; its tests
			// reach repository folders only through manifest ids (repository_root.ts).
			`${repoPaths.rel('hotstrings_web')}/**`,
			// A module's manifests name its files relative to the module folder by
			// their schema (module.json entry and where, package.json main, exports
			// and files), never a folder of the repository.
			`${repoPaths.rel('packages')}/**/module.json`,
			`${repoPaths.rel('packages')}/**/package.json`,
			'apps/*/module.json',
			'apps/*/package.json',
			// The application is one of them, wherever the path manifest puts it.
			repoPaths.rel(repoPaths.APP_ID, 'module.json'),
			repoPaths.rel(repoPaths.APP_ID, 'package.json'),
			// A Swift package names its targets' folders relative to itself, as its
			// format requires, and can read no other file while it is loaded.
			'**/Package.swift'
		],
		exemptFiles: [BASELINE_REL, ...allOutputs()],
		count,
		selfTest
	});

module.exports = { makeCounter, count };
