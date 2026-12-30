// tools/test/mutation/tools/structure/plan-shared-root.test.js

/**
 * ==============================================================================
 * MODULE: The Switch Of The Shared Lua Root
 * DESCRIPTION:
 * One step turns every resolver of the old shared Lua root into one of the shared
 * tree itself. The root is spelled as a folder, a joined piece, a template or a
 * call, and each form loses its old folder and nothing else.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from '../lib/structure-plan-world.cjs';

const { openPlan, planWorld } = worlds;

const FORMS = [
	['_shared/lua/test', '_shared/tests'],
	['x\\_shared\\lua\\test\\y', 'x\\_shared\\tests\\y'],
	['_shared/lua', '_shared'],
	['"x/_shared\\lua"', '"x/_shared"'],
	['_shared/lua/testing', '_shared/testing'],
	['shared_root .. "/lua"', 'shared_root'],
	["Paths.shared_root() .. 'lua'", 'Paths.shared_root()'],
	['a.b.SHARED .. "/lua"', 'a.b.SHARED'],
	['shared .. "/lua/?.lua;"', 'shared .. "/?.lua;"'],
	["SHARED..'lua/?.lua;'", "SHARED..'?.lua;'"],
	['"_shared" .. sep .. "lua"', '"_shared"'],
	["'_shared' .. SEP .. 'lua' .. SEP", "'_shared' .. SEP"],
	['`${shared}/lua/?.lua;`', '`${shared}/?.lua;`'],
	['`${ paths.sharedDir }/lua`', '`${ paths.sharedDir }`'],
	['LUA_PATH="$shared/lua/?.lua;"', 'LUA_PATH="$shared/?.lua;"'],
	['cd $SRC_SHARED/lua', 'cd $SRC_SHARED'],
	['cd $SRC_SHARED/lua\nls', 'cd $SRC_SHARED\nls'],
	['f"{SHARED}/lua/?.lua;"', 'f"{SHARED}/?.lua;"'],
	["SHARED_ROOT + '/lua'", 'SHARED_ROOT'],
	['SHARED_ROOT+"lua"', 'SHARED_ROOT'],
	['shared / "lua"', 'shared'],
	["shared('lua', modulePath)", 'shared(modulePath)'],
	['shared( "lua" , x)', 'shared(x)'],
	['arg[1] .. "/lua/?.lua;"', 'arg[1] .. "/?.lua;"'],
	["arg[1] .. '/lua/?/init.lua'", "arg[1] .. '/?/init.lua'"],
	['Paths.shared("lua")', 'Paths.shared_root()'],
	["Paths.shared( 'lua' )", 'Paths.shared_root()'],
	['helpers.shared("lua/")', 'helpers.shared("")'],
	["helpers.shared( 'lua' )", "helpers.shared( '' )"]
];
const OTHERS = [
	'my_shared/lua',
	'_shared/luajit',
	'_shared/lua.txt',
	'_shared_lua',
	'root .. "/lua"',
	'shared .. "/luajit"',
	'driver .. "/lua/x.lua"',
	'"_shared" .. "lua"',
	'`${driver}/lua/x`',
	'`${shared}/luajit`',
	'$driver/lua/',
	'$shared/luajit',
	'{driver}/lua/',
	"ROOT + '/lua'",
	'shared / "x"',
	"shared('luajit', x)",
	'"/lua/x.lua"',
	'Paths.shared("luajit")',
	'helpers.driver("lua/")'
];

test('each form of the old root becomes the shared tree', () => {
	const { sharedRootRewrite } = openPlan({});
	for (const [old, fresh] of FORMS) {
		assert.equal(sharedRootRewrite(old), fresh, old);
		assert.equal(sharedRootRewrite(`${old}\n${old}`), `${fresh}\n${fresh}`, `twice: ${old}`);
	}
});

test('a text that only looks like it is left', () => {
	const { sharedRootRewrite } = openPlan({});
	for (const text of OTHERS) assert.equal(sharedRootRewrite(text), text, text);
});

test('the step that empties the root lists each file that names it, and no other step does', () => {
	const marked = (moves, text) =>
		planWorld(moves)
			.rewrites('{docs}/x.txt', text)
			.filter((row) => row.startsWith('shared-root'));
	const empties = { '_shared/lua/a.lua': '_shared/x/a.lua' };
	for (const [old] of FORMS)
		assert.deepEqual(
			marked(empties, old),
			['shared-root: _shared/lua => _shared (~/_shared/lua)'],
			old
		);
	for (const text of OTHERS) assert.deepEqual(marked(empties, text), [], text);
	const later = { ...empties, '_shared/lua/b.lua': '_shared/lua/b.lua' };
	assert.deepEqual(marked(later, '_shared/lua'), []);
});
