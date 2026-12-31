// tools/test/test-site-compact-scripts.cjs

/**
 * ==============================================================================
 * TEST: Compact Scripts of the Published Pages
 * DESCRIPTION:
 * The site publishes the shared pages' own scripts without their comments and
 * spacing (build-site-static.cjs), about half of what a Lab page
 * downloads. The pages are classic scripts that find each other by global
 * names and by the strings they hold, so the published copy must be the same
 * program.
 *
 * WHAT IT PROVES:
 * 1. every page script still parses, gives the page the same global names, and
 *    holds the same names and texts (the corpora are data, left out);
 * 2. the analysis engine loaded from its compact files gives the results of
 *    the readable ones, to the last bit;
 * 3. what a visitor downloads is lighter (a budget on the compressed engine),
 *    a vendored library is left as its authors distribute it, and a script
 *    that does not parse stops the build.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const zlib = require('node:zlib');
const { parse } = require('@babel/parser');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { compactScript, isPageScript, publicFiles } = require('../build/site/build-site-static.cjs');

// The compact engine compresses to half of the readable one (110 -> 55 KB).
const ENGINE_BUDGET = 0.6;
const MIN_SCRIPTS = 100;
const CORPUS = /\/_generated\/corpus_[a-z0-9_]+\.js$/;

const read = (file) => fs.readFileSync(repoPaths.abs('lab.ui', file), 'utf8');

/**
 * The names a script gives the other scripts of its page (its top-level
 * declarations) and every name and text it holds, sorted.
 * @param {string} text
 * @returns {{globals: string[], words: string[]}}
 */
function contract(text) {
	const { program } = parse(text, { sourceType: 'script' });
	const globals = [];
	for (const node of program.body) {
		if (node.type === 'VariableDeclaration')
			for (const { id } of node.declarations) globals.push(`${node.kind} ${id.name}`);
		else if (node.id) globals.push(`${node.type} ${node.id.name}`);
	}
	const words = new Set();
	const visit = (node) => {
		if (node.type === 'Identifier') words.add(node.name);
		else if (node.type === 'StringLiteral') words.add(node.value);
		else if (node.type === 'TemplateElement') words.add(node.value.cooked);
		for (const [field, value] of Object.entries(node))
			if (value && typeof value === 'object' && field !== 'loc')
				for (const child of Array.isArray(value) ? value : [value])
					if (child && typeof child.type === 'string') visit(child);
	};
	visit(program);
	return { globals, words: [...words].sort() };
}

async function main() {
	const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
	const scripts = publicFiles(tracked)
		.map(({ source }) => source)
		.filter((file) => isPageScript(file) && !CORPUS.test(file));
	assert.ok(scripts.length > MIN_SCRIPTS, `only ${scripts.length} page scripts published`);
	assert.ok(!scripts.some((file) => file.includes('/vendor/')), 'no vendored library is rewritten');
	for (const file of scripts) {
		const text = fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
		const compact = await compactScript(file, text);
		assert.deepEqual(contract(compact), contract(text), `${file} keeps its names and texts`);
	}

	const engineFiles = [
		'layout_analysis/_generated/analysis_data.js',
		'layout_analysis/analysis_engine.js'
	];
	const text = 'Le vif zéphyr jubile sur les kumquats du clown gracieux, puis il repart.';
	const results = [];
	for (const compact of [false, true]) {
		const sandbox = {};
		vm.createContext(sandbox);
		for (const file of engineFiles)
			vm.runInContext(compact ? await compactScript(file, read(file)) : read(file), sandbox);
		results.push(
			vm.runInContext(
				`JSON.stringify(LAYOUT_ANALYSIS.libraryLayouts().slice(0, 12).map((layout) =>
					LAYOUT_ANALYSIS.analyse(layout, LAYOUT_ANALYSIS.ngramsFromText(${JSON.stringify(text)}), {})))`,
				sandbox
			)
		);
	}
	assert.equal(results[1], results[0], 'the compact engine measures the same');

	const engine = read(engineFiles[1]);
	const size = (code) => zlib.gzipSync(code).length;
	const share = size(await compactScript(engineFiles[1], engine)) / size(engine);
	assert.ok(share < ENGINE_BUDGET, `the compact engine is ${share.toFixed(2)} of the readable one`);
	await assert.rejects(compactScript('broken.js', 'function ('), /broken\.js does not parse/);
	console.log(`test-site-compact-scripts: ${scripts.length} page scripts, the same programs.`);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
