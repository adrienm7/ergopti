// tools/test/mutation/tools/structure/apply-spelling.test.js

/**
 * ==============================================================================
 * MODULE: How A Moved Path Is Spelled Again
 * DESCRIPTION:
 * A reference is written from some base: the repository, a driver, the shared
 * tree, the file itself. The step gives the new place of the target; the new
 * spelling must start from the same base, with the same separator.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { newPathToken } from '../../../../audit/structure/apply-step.cjs';
import { TREES_REL } from '../../../../lib/paths.cjs';

const at = (treePath) => `${TREES_REL}/${treePath}`;

/** Spells the token `old` of `file` for a target that lands at `target`. */
function spell({ old, form, target, file = 'macos/x/user.lua', moved = {}, ...resolution }) {
	const row = {
		old,
		file: at(file),
		resolution: { lead: '', form, newRepo: at(target), ...resolution }
	};
	const places = Object.entries(moved).map(([from, to]) => [at(from), at(to)]);
	return newPathToken(row, new Map(places));
}

test('a path written from the repository, a tree or a bundle keeps that base', () => {
	const target = 'linux/b/x.lua';
	assert.equal(spell({ old: at('linux/a/x.lua'), form: 'repo', target }), at(target));
	assert.equal(spell({ old: 'linux/a/x.lua', form: 'tree', target }), target);
	const embedded = { old: 'app/linux/a/x.lua', form: 'embedded', keep: 'app/', target };
	assert.equal(spell(embedded), 'app/linux/b/x.lua');
});

test('a path written from the shared tree stays relative to it, wherever the target lands', () => {
	const shared = { old: 'a/x.json', form: 'shared' };
	assert.equal(spell({ ...shared, target: '_shared/b/x.json' }), 'b/x.json');
	assert.equal(spell({ ...shared, target: 'macos/b/x.json' }), '../macos/b/x.json');
	const alias = {
		old: '/shared/a/x',
		form: 'shared-alias',
		keep: '/shared/',
		target: '_shared/b/x'
	};
	assert.equal(spell(alias), '/shared/b/x');
});

test('a path written from the driver of its target, or from the Windows suite, stays so', () => {
	assert.equal(spell({ old: 'a/x.lua', form: 'driver', target: 'linux/b/x.lua' }), 'b/x.lua');
	const suite = { form: 'tests-relative', keep: at('windows/tests'), target: 'windows/b/x.ahk' };
	assert.equal(spell({ old: '../a/x.ahk', ...suite }), '../b/x.ahk');
});

test('a path written from the root of its own tree climbs only when it did or has to', () => {
	const root = { form: 'root', target: 'macos/b/c/x.lua' };
	assert.equal(spell({ ...root, old: 'a/x.lua' }), 'b/c/x.lua');
	assert.equal(spell({ ...root, old: '/a/x.lua' }), '/b/c/x.lua');
	assert.equal(spell({ ...root, old: 'a/x.lua', target: '_shared/b/x.lua' }), '../_shared/b/x.lua');
	// Climbing out and back in: the base of the climb is a driver root only at run time.
	assert.equal(spell({ ...root, old: '../macos/a/x.lua' }), '../macos/b/c/x.lua');
	assert.equal(spell({ ...root, old: '/../macos/a/x.lua' }), '/../macos/b/c/x.lua');
	const shared = { form: 'root', old: '/../_shared/a/x.json', target: '_shared/b/x.json' };
	assert.equal(spell(shared), '/../_shared/b/x.json');
	assert.equal(spell({ ...shared, old: 'q/../../_shared/a/x.json' }), 'q/../../_shared/b/x.json');
	// The longest climb that still holds the target is kept, never a longer one.
	assert.equal(spell({ ...shared, old: '../_shared/b/a/x.json' }), '../_shared/b/x.json');
	assert.equal(spell({ ...shared, old: '../linux/a/x.json' }), '../_shared/b/x.json');
	assert.equal(spell({ ...shared, old: '../_shared/b' }), '../_shared/b/x.json');
	// A climb that ends below another tree cannot lead to the target.
	assert.equal(spell({ ...shared, old: '../linux/a/../x.json' }), '../_shared/b/x.json');
	const lead = '%A_ScriptDir%/';
	const script = { ...root, lead, old: `${lead}../macos/a/x.lua` };
	assert.equal(spell(script), `${lead}../macos/b/c/x.lua`);
});

test('a path written from the file is measured from where the file will be', () => {
	const own = { form: 'file', target: 'macos/b/x.lua' };
	assert.equal(spell({ ...own, old: '../a/x.lua' }), '../b/x.lua');
	const moved = { 'macos/x/user.lua': 'macos/b/deep/user.lua' };
	assert.equal(spell({ ...own, old: '../a/x.lua', moved }), '../x.lua');
	const beside = { 'macos/x/user.lua': 'macos/b/user.lua' };
	assert.equal(spell({ ...own, old: '../a/x.lua', moved: beside }), 'x.lua');
	assert.equal(spell({ ...own, old: './x.lua', moved: beside }), './x.lua', 'a local module');
	assert.equal(spell({ ...own, old: './x.lua' }), '../b/x.lua');
	const lead = '%A_LineFile%/../';
	assert.equal(spell({ ...own, lead, old: './x.lua', moved: beside }), `${lead}x.lua`);
});

test('the separator of the token is kept, in a Windows string or an escaped one', () => {
	const tree = { form: 'tree', target: 'windows/b/c/x.ahk' };
	assert.equal(spell({ ...tree, old: 'windows\\a\\x.ahk' }), 'windows\\b\\c\\x.ahk');
	assert.equal(spell({ ...tree, old: 'windows\\\\a\\\\x.ahk' }), 'windows\\\\b\\\\c\\\\x.ahk');
	assert.equal(spell({ ...tree, old: '\\windows\\a\\x.ahk' }), '\\windows\\b\\c\\x.ahk');
	assert.equal(spell({ ...tree, old: '\\\\windows\\\\a.ahk' }), '\\\\windows\\\\b\\\\c\\\\x.ahk');
	assert.equal(spell({ ...tree, old: 'windows/a\\x.ahk' }), 'windows/b/c/x.ahk');
	assert.equal(spell({ ...tree, old: 'x' }), 'windows/b/c/x.ahk');
	const shared = { form: 'root', old: '\\..\\_shared\\a\\x.json', target: '_shared/b/x.json' };
	assert.equal(spell(shared), '\\..\\_shared\\b\\x.json');
	const back = { form: 'root', target: 'macos/b/x.lua' };
	assert.equal(spell({ ...back, old: '..\\macos\\a\\x.lua' }), '..\\macos\\b\\x.lua');
	assert.equal(spell({ ...back, old: '..\\\\macos\\\\x.lua' }), '..\\\\macos\\\\b\\\\x.lua');
});

test('a folder that becomes the root of its base keeps nothing of its name', () => {
	const shared = { old: '/lua', form: 'shared', target: '_shared' };
	assert.equal(spell(shared), '');
});
