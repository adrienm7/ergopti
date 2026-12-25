// tools/test/test-menu-construction-reader-edges.cjs

/**
 * ==============================================================================
 * MODULE: Edges Of The Windows Construction Reader
 * DESCRIPTION:
 * The reader credits a declared frame only when the Windows sources hold each
 * reviewed function exactly once. These cases move, hide and imitate those
 * definitions, dress the declaration as something else than plain data, and
 * serve a damaged comment masker.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { shortcutConstructionReaderEvidence } = require('../lib/menu-row-availability.cjs');
const { appPath, shared } = require('../lib/paths.cjs');

const RECIPE = 'shortcut_extension_construction_ahk';
const read = (file) => fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '');
const menu = JSON.parse(read(shared('menu/data/menu_manifest.json')));
const windows = read(appPath('windows/shortcuts/ui/menu/shortcuts.ahk'));
const renderer = read(appPath('windows/menu/engine/manifest_menu.ahk'));
const evidence = (changes = {}) => {
	const given = { menu, windows, renderer, ...changes };
	return shortcutConstructionReaderEvidence(given.menu, given.windows, given.renderer);
};
const credited = (changes, why) => assert.notEqual(evidence(changes), null, why);
const refused = (changes, why) => assert.equal(evidence(changes), null, why);
credited({}, 'the committed sources');

// ==============================
// ======= 1/ Where a definition stands =======
// ==============================

const OWNER = '\n_MR_GetManifestRoot(';
const at = renderer.indexOf(OWNER) + 1;
assert.ok(at > 0, 'the helper is defined');
credited({ renderer: `${renderer.slice(at)}\n${renderer.slice(0, at)}` }, 'on the first line');
credited({ renderer: `\n${renderer}` }, 'after an empty first line');
credited({ renderer: renderer.replace(OWNER, `\n; note${OWNER}`) }, 'under a comment line');
for (const [tail, why] of [
	['Outer() {\n_MR_GetManifestRoot() {\n}\n}\n', 'a nested function of the same name'],
	['_MR_GetManifestRoot x) {\n}\n', 'a name without a parameter list'],
	['_MR_GetManifestRoot()\n', 'a call of the name'],
	['Open(\n', 'an unclosed parameter list'],
	[', _MR_GetManifestRoot() {\n}\n', 'a definition that does not start its line']
])
	credited({ renderer: `${renderer}\n${tail}` }, why);
refused(
	{ renderer: `${renderer}\n_MR_GetManifestRoot(x := Map()) {\n}\n` },
	'a second definition with a call as default'
);
for (const text of ['")"', '"("'])
	refused(
		{ renderer: `${renderer}\n_MR_GetManifestRoot(x := ${text}) {\n}\n` },
		'a second definition with a parenthesis in a default string'
	);
refused({ renderer: `}\n${renderer}` }, 'a brace closed before any was opened');
refused({ renderer: new String(renderer) }, 'a boxed string is not text');
refused({ windows: new String(windows) }, 'a boxed producer');

// ==============================
// ======= 2/ Plain data only =======
// ==============================

const plain = (value) => Object.setPrototypeOf(value, Object.prototype);
const callable = plain(Object.assign(() => {}, menu));
delete callable.length;
delete callable.name;
for (const [impostor, why] of [
	[Object.assign(Object.create({}), menu), 'a class instance'],
	[plain(Object.assign([], menu)), 'a list dressed as a record'],
	[callable, 'a function dressed as a record']
])
	refused({ menu: impostor }, why);

const recipe = menu[RECIPE];
const withList = (key, list) => ({ menu: { ...menu, [RECIPE]: { ...recipe, [key]: list } } });
class List extends Array {}
const hidden = Object.defineProperty([...recipe.program], 'more', { value: 1 });
const computed = [...recipe.program];
Object.defineProperty(computed, 0, { get: () => recipe.program[0], enumerable: true });
const holed = [];
holed[1] = recipe.append_outcomes[1];
holed.more = 1;
for (const [key, list, why] of [
	['program', List.from(recipe.program), 'a list subclass'],
	['program', hidden, 'a hidden property'],
	['program', computed, 'a computed element'],
	['append_outcomes', holed, 'a hole hidden by another property']
])
	refused(withList(key, list), why);

// ==============================
// ======= 3/ The comment masker it borrows =======
// ==============================

const GATE = path.join(__dirname, 'test-ahk-loop-capture.cjs');
const gate = read(GATE);
const start = gate.indexOf('function codeLines(src) {');
const masker = gate.slice(start, gate.indexOf('/**', start));
/** The evidence with another text served as the loop gate. */
function servedBy(text) {
	const { readFileSync } = fs;
	fs.readFileSync = (file, ...rest) =>
		path.resolve(String(file)) === GATE ? text : readFileSync.call(fs, file, ...rest);
	try {
		return evidence();
	} finally {
		fs.readFileSync = readFileSync;
	}
}
assert.notEqual(servedBy(`${masker}/** next */\n`), null, 'the masker opens the file');
assert.equal(servedBy(`'use strict';\n${masker}\n\n`), null, 'no doc comment ends the masker');
assert.equal(servedBy(gate.replace('function codeLines(', 'function other(')), null, 'renamed');

console.log('menu construction reader edges: ok');
