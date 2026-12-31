// tools/test/test-menu-delegation-edges.cjs

/**
 * ==============================================================================
 * MODULE: Edges Of The Shared Menu Delegation
 * DESCRIPTION:
 * Small planted sources for what credits a shared menu method or a wired
 * command: a binding at either end of a file, words that only look like a call
 * or a declaration, and the bounds of a WIRING table.
 * ==============================================================================
 */

'use strict';

require('../lib/drivers/config-key-source-view.cjs').install(); // driver Lua may name a generated constant
const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
	delegatedMenuSources,
	publishesMenuTemplate
} = require('../lib/menu/menu-shared-delegation.cjs');
const { appPath } = require('../lib/paths.cjs');

const MODULE = 'menu.engine.personal_files';
const BUILDER = 'metrics.engine.view.menu_commands';
const reached = (natives, shared) =>
	delegatedMenuSources(
		natives.map((src, index) => ({ rel: `n${index}.lua`, src })),
		'/shared',
		() => shared
	);
const names = (natives, shared) => reached(natives, shared).map((source) => source.rel);
const DRAWN = 'function M.draw()\n\tmanifest.build("x")\nend\n';
const BINDING = `P = require("${MODULE}")`;
const DRAW = [`${MODULE}.draw`];

// ==============================
// ======= 1/ Methods and their calls =======
// ==============================

assert.deepEqual(names([`${BINDING}\nP.draw()`], DRAWN), DRAW, 'bound by the first words');
assert.deepEqual(names([`P.draw()\nlocal ${BINDING}`], DRAWN), DRAW, 'called by the first words');
assert.deepEqual(names([`local ${BINDING}\nP.draw(`], DRAWN), DRAW, 'called by the last words');
assert.deepEqual(names([`local ${BINDING}\nP.draw`], DRAWN), [], 'named but not called');
assert.deepEqual(names([`wrap(${BINDING.replace('(', ', ').slice(0, -1)})\nP.draw()`], DRAWN), []);
{
	const [method] = reached([`local ${BINDING}\nP.draw()`], `${DRAWN}x("function" M.ghost())`);
	assert.ok(method.src.includes('ghost'), 'a string opens no method');
}
const PORT = (tail) =>
	`function M.draw(opts)\n\tlocal manifest = opts.manifest${tail}\n\treturn manifest.template_rows("s")\nend`;
for (const tail of ['', ';'])
	assert.deepEqual(names([`local ${BINDING}\nP.draw()`], PORT(tail)), DRAW, `port${tail}`);
assert.deepEqual(
	names([`local ${BINDING}\nP.draw()`], `${PORT('').replace('return ', 'function ')}`),
	[],
	'a declaration renders nothing'
);

// ==============================
// ======= 2/ Command builders =======
// ==============================

const WIRING = 'M.WIRING = { { id = "one" }, { id = "two" } }';
const BOUND = 'local COMMAND = require("settings._generated.keys").COMMAND';
const BUILD = 'function M.build()\n\treturn M.WIRING\nend';
const BUILT = `require("${BUILDER}").build()`;
const handlers = (shared, natives = [BUILT]) =>
	reached(natives, shared).map((source) => [...source.handlers]);
for (const parts of [
	[BOUND, WIRING, BUILD],
	[WIRING, BOUND, BUILD]
])
	assert.deepEqual(handlers(parts.join('\n')), [['one', 'two']], parts[0]);
assert.deepEqual(
	handlers([BOUND, 'local a = { id = "before" }', WIRING, 'id = "after"', BUILD].join('\n')),
	[['one', 'two']],
	'only the ids of the table'
);
const SHARED = [BOUND, WIRING, BUILD].join('\n');
assert.equal(handlers(SHARED, [BUILT, BUILT]).length, 1, 'one builder, however many callers');
for (const native of [
	`x = { "require"("${BUILDER}").build() }`,
	`f(require, "${BUILDER}").build()`
])
	assert.deepEqual(handlers(SHARED, [native]), [], native);

// ==============================
// ======= 3/ Template publication =======
// ==============================

for (const source of [
	'function MenuRenderer_TemplateRows("s")',
	'"MenuRenderer_TemplateRows"("s")',
	'x:MenuRenderer_TemplateRows("s")'
])
	assert.equal(publishesMenuTemplate(source, '.ahk', 's'), false, source);

// The download shortcut is credited from its real owner, which calls no template by name.
const FRAME = 'llm_download_shortcut_frame';
const owner = fs.readFileSync(appPath('macos/ai/ui/menu/init.lua'), 'utf8');
assert.equal(publishesMenuTemplate(owner, '.lua', FRAME), true, 'the retained construction');
assert.equal(publishesMenuTemplate(owner, '.lua', 's'), false, 'it publishes that frame alone');
assert.equal(publishesMenuTemplate(owner, '.ahk', FRAME), false, 'a Lua construction only');

console.log('menu delegation edges: ok');
