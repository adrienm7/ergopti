// tools/test/test-import-addresses.cjs

/**
 * ==============================================================================
 * MODULE: import() Receives An Address, Never A Path
 * DESCRIPTION:
 * Refuses, on every OS, an import() of a tool that would only fail on Windows.
 *
 * ROOT CAUSE ENCODED:
 * build-site-seo.cjs gave import() a raw path. Linux and macOS
 * loaded it; Windows answered « Received protocol 'd:' », so `npm run build`
 * failed on every Windows PC and no check on Linux could tell.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { pathImports } = require('./lib/import-addresses.cjs');

const HEAD =
	"const path = require('node:path');\nconst repoPaths = require('../lib/repo-paths.cjs');\n";

/** Sources that fail on Windows: the first is the line that broke the build. */
const REFUSED = [
	"const lib = (name) => import(repoPaths.abs('tools', 'site-seo', 'lib', name));",
	"import(path.join(__dirname, 'a.js'));",
	"import(require.resolve('./a.js'));",
	"const file = path.resolve('a.js'); import(file);",
	"let file; file = path.resolve('a.js'); import(file);",
	"const at = (name) => path.join(__dirname, name); import(at('a.js'));",
	"function at(name) { return path.join(__dirname, name); } import(at('a.js'));",
	"const { join } = require('path'); import(join(__dirname, 'a.js'));",
	'import(`${__dirname}/a.js`);',
	"import(__dirname + '/a.js');",
	'import(`${repoPaths.REPO_ROOT}/a.js`);',
	"import(ready ? path.resolve('a.js') : './b.js');",
	"import(given || path.resolve('a.js'));"
];

/** Sources Windows loads too. */
const ACCEPTED = [
	"import('./a.js');",
	"import(pathToFileURL(repoPaths.abs('tools', name)).href);",
	"const url = pathToFileURL(path.resolve('a.js')).href; import(url);",
	"const at = (name) => pathToFileURL(path.join(__dirname, name)).href; import(at('a.js'));",
	'import(`${pathToFileURL(__filename).href}?fresh=1`);',
	'import(`#site-seo/lib/${file}`);',
	"// import(path.join(__dirname, 'a.js'))\nconst text = \"import(path.join(__dirname, 'a.js'))\";",
	'const loop = () => loop(); import(loop());'
];

for (const source of REFUSED)
	assert.deepEqual(pathImports(HEAD + source), [3], `must be refused: ${source}`);
for (const source of ACCEPTED)
	assert.deepEqual(pathImports(HEAD + source), [], `must be accepted: ${source}`);
assert.deepEqual(
	pathImports("import path from 'node:path';\nawait import(path.resolve('a.js'));"),
	[2],
	'a module that imports path is read like the others'
);

const TOOLS = repoPaths.abs('tools');
const files = fs
	.readdirSync(TOOLS, { recursive: true })
	.filter((name) => /\.[cm]?js$/.test(name) && !/(^|[\\/])node_modules[\\/]/.test(name));
const loading = files.filter((name) =>
	fs.readFileSync(path.join(TOOLS, name), 'utf8').includes('import(')
);
assert.ok(loading.length > 0, 'the scan must find the tools that call import()');

const broken = loading.flatMap((name) =>
	pathImports(fs.readFileSync(path.join(TOOLS, name), 'utf8')).map(
		(line) => `${path.relative(repoPaths.REPO_ROOT, path.join(TOOLS, name))}:${line}`
	)
);
assert.deepEqual(
	broken,
	[],
	'import() takes an address: write pathToFileURL(file).href, a raw path fails on Windows'
);
console.log(`[OK] No import() of the ${loading.length} tools that call it receives a raw path.`);
