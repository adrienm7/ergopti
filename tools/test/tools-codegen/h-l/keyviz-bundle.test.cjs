// tools/test/tools-codegen/h-l/keyviz-bundle.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyviz Bundle Generator Behaviour
 * DESCRIPTION:
 * Runs a copy of codegen-keyviz-bundle.cjs on a two-entry fixture package:
 * the written scripts must define the KEYVIZ global in a plain context, the
 * drawing stylesheet must drop exactly the rules the drawing cannot write, and
 * --check must refuse any difference.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const ENTRY = (file) => `./${require('node:path').posix.join('src', 'web', file)}`;
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const codegen = require('../../../codegen/layouts/codegen-keyviz-bundle.cjs');
const { sandbox } = require('../helpers/script-tree-apps.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-keyviz-bundle.cjs`;
const PKG = repoPath('{keyviz}');
const OUT = `${repoPath('{lab.ui}')}/_generated`;
const FULL = `${OUT}/keyviz_bundle.js`;
const DRAWING = `${OUT}/keyviz_drawing.js`;
const STYLE = `${OUT}/keyviz_drawing.css`;
const OUTPUTS = [FULL, DRAWING, STYLE];

// ==========================================
// ==========================================
// ======= 1/ Fixture package ===============
// ==========================================
// ==========================================

const DRAWING_SOURCE = `
export const buildViewModel = () => 'keyviz-key';
export const renderSvg = () => 'keyviz-cap';
export const validateGeometry = () => true;
export const nearestKey = () => null;
export const rowEdge = () => 0;
`;

// The full entry alone writes the magnifier (a built class family), the legend,
// the toolbar and the two classes a page writes itself.
const INDEX_SOURCE = `
export * from './drawing.js';
export const mountKeyviz = () => ['keyviz-legend', 'keyviz-toolbar', 'keyviz-root', 'keyviz-board'];
export const getGeometry = (area) => 'keyviz-mag-' + area;
export const DEFAULT_LABELS = {};
`;

const CSS = `/* package comment */
.keyviz-root { a: 1 }
.keyviz-board .keyviz-key { a: 2 }
.keyviz-legend { a: 3 }
.keyviz-mag-top { a: 4 }
.keyviz-cap, .keyviz-toolbar, .keyviz-unknown { a: 5 }
.keyviz-key .keyviz-legend { a: 6 }
@media print {
	.keyviz-toolbar { a: 7 }
}
@media screen {
	.keyviz-key { a: 8 }
}
@keyframes keyviz-pulse {
	from { a: 9 }
	to { a: 10 }
}
`;

function files(extra = {}) {
	return {
		[`${PKG}/package.json`]: JSON.stringify({
			type: 'module',
			exports: { '.': ENTRY('index.js'), './drawing': ENTRY('drawing.js') }
		}),
		[`${PKG}/src/web/index.js`]: INDEX_SOURCE,
		[`${PKG}/src/web/drawing.js`]: DRAWING_SOURCE,
		[`${PKG}/src/web/keyviz.css`]: CSS,
		...extra
	};
}

function tree(extra) {
	return sandbox({
		copy: [
			SCRIPT,
			`${repoPath('{tools.lib}')}/paths.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			'manifest/paths.json'
		],
		files: files(extra)
	});
}

/** The KEYVIZ global a script defines in an empty page. */
function globalOf(text) {
	const context = vm.createContext({});
	vm.runInContext(text, context);
	return vm.runInContext('KEYVIZ', context);
}

// ==========================================
// ==========================================
// ======= 2/ Written files =================
// ==========================================
// ==========================================

test('each bundle is a classic script defining KEYVIZ with its entry exports', (t) => {
	const box = tree();
	t.after(() => box.remove());
	const result = box.run(SCRIPT);
	assert.equal(result.status, 0, result.stderr);
	for (const file of OUTPUTS) assert.ok(result.stdout.includes(`wrote ${file}\n`), result.stdout);

	const full = globalOf(box.read(FULL));
	assert.equal(full.getGeometry('x'), 'keyviz-mag-x');
	assert.equal(full.buildViewModel(), 'keyviz-key');
	const drawing = globalOf(box.read(DRAWING));
	assert.equal(drawing.renderSvg(), 'keyviz-cap');
	assert.equal('mountKeyviz' in drawing, false);

	for (const [file, name, source] of [
		[FULL, 'keyviz_bundle.js', 'index.js'],
		[DRAWING, 'keyviz_drawing.js', 'drawing.js']
	]) {
		const text = box.read(file);
		assert.ok(text.startsWith(`// _shared/ui/_generated/${name}\n\n// ====`), text.slice(0, 80));
		assert.ok(text.includes(`// Source: ${PKG}/src/web/${source} (@ergopti/keyviz)\n`));
		assert.ok(text.includes('// Run: npm run gen\n'));
		assert.ok(text.includes('defining KEYVIZ, for the pages\n'));
	}
});

test('the drawing stylesheet keeps only the rules the drawing can write', (t) => {
	const box = tree();
	t.after(() => box.remove());
	assert.equal(box.run(SCRIPT).status, 0);
	const css = box.read(STYLE);
	assert.ok(css.startsWith('/* _shared/ui/_generated/keyviz_drawing.css */\n\n/* ====='), css);
	assert.ok(css.includes(`/* Source: ${PKG}/src/web/keyviz.css (@ergopti/keyviz) */\n`), css);
	assert.ok(!css.includes('package comment'));
	const rules = css.slice(css.lastIndexOf('===== */') + 8);
	// Declarations that survive name their rule.
	const kept = [...rules.matchAll(/a: (\d+)/g)].map((m) => Number(m[1]));
	assert.deepEqual(kept, [1, 2, 5, 8, 9, 10]);
	assert.ok(rules.includes('.keyviz-root {'));
	assert.ok(rules.includes('.keyviz-board .keyviz-key {'));
	// A list loses only its unwritable selector.
	assert.match(rules, /\.keyviz-cap,\s*\.keyviz-unknown \{/);
	assert.ok(!rules.includes('@media print'), 'an emptied at-rule goes');
	assert.ok(rules.includes('@media screen'));
	assert.ok(css.endsWith('}\n') && !css.endsWith('\n\n'));
});

test('a stylesheet the drawing needs in full is refused', (t) => {
	const box = tree({ [`${PKG}/src/web/keyviz.css`]: '.keyviz-key { a: 1 }\n' });
	t.after(() => box.remove());
	const result = box.run(SCRIPT);
	assert.equal(result.status, 1);
	assert.match(result.stderr, /keyviz_drawing\.css: the drawing leaves out no rule of the package/);
	assert.ok(!box.exists(STYLE));
});

test('a drawing entry that carries the mounting code is refused and not written', (t) => {
	const box = tree({
		[`${PKG}/src/web/drawing.js`]: DRAWING_SOURCE + 'export const mountKeyviz = 1;'
	});
	t.after(() => box.remove());
	box.write(`${PKG}/src/web/index.js`, INDEX_SOURCE);
	const result = box.run(SCRIPT);
	assert.equal(result.status, 1);
	assert.ok(!box.exists(DRAWING));
});

// ==========================================
// ==========================================
// ======= 3/ Check mode ====================
// ==========================================
// ==========================================

test('--check passes on fresh output and refuses a missing or edited file', (t) => {
	const box = tree();
	t.after(() => box.remove());
	const missing = box.run(SCRIPT, ['--check']);
	assert.equal(missing.status, 1);
	assert.ok(missing.stderr.includes(`${FULL} is stale: run this generator`), missing.stderr);
	assert.ok(!box.exists(FULL));

	assert.equal(box.run(SCRIPT).status, 0);
	const fresh = box.run(SCRIPT, ['--check']);
	assert.equal(fresh.status, 0, fresh.stderr);
	for (const file of OUTPUTS) assert.ok(fresh.stdout.includes(`[OK] ${file} is current.`));
	assert.ok(!fresh.stdout.includes('wrote'));

	for (const file of OUTPUTS) {
		const text = box.read(file);
		box.write(file, `${text} `);
		const stale = box.run(SCRIPT, ['--check']);
		assert.equal(stale.status, 1, file);
		assert.ok(stale.stderr.includes(`${file} is stale`), stale.stderr);
		assert.equal(box.read(file), `${text} `, 'the check does not repair');
		fs.writeFileSync(box.path(file), text);
	}
});

// ==========================================
// ==========================================
// ======= 4/ Bundle verification ===========
// ==========================================
// ==========================================

test('a bundle is refused without the global, a required export, or with a forbidden one', () => {
	assert.equal(codegen.GLOBAL, 'KEYVIZ');
	const script = (names) => `var KEYVIZ = { ${names.map((n) => `${n}: 1`).join(', ')} };`;
	for (const target of codegen.BUNDLES) {
		assert.doesNotThrow(() => codegen.verify(script(target.required), target));
		for (const text of ['var OTHER = {};', 'var KEYVIZ = 3;', 'var KEYVIZ = null;'])
			assert.throws(() => codegen.verify(text, target), /no global KEYVIZ|has no/);
		assert.throws(() => codegen.verify('var x;', target), /: no global KEYVIZ$/);
		for (const name of target.required)
			assert.throws(
				() => codegen.verify(script(target.required.filter((n) => n !== name)), target),
				new RegExp(`KEYVIZ has no ${name}$`)
			);
		for (const name of target.absent)
			assert.throws(
				() => codegen.verify(script([...target.required, name]), target),
				new RegExp(`KEYVIZ carries ${name}$`)
			);
	}
});

test('the two bundles split the package: only the full one mounts a board', () => {
	const [full, drawing] = codegen.BUNDLES;
	assert.deepEqual([full.entry, drawing.entry], ['.', './drawing']);
	assert.ok(full.required.includes('mountKeyviz') && full.required.includes('getGeometry'));
	for (const name of ['mountKeyviz', 'getGeometry', 'parseKeylayout'])
		assert.ok(drawing.absent.includes(name), name);
	assert.equal(full.style, undefined);
	assert.ok(drawing.style.endsWith('keyviz_drawing.css'));
});
