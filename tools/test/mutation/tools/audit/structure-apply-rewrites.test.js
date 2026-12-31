// tools/test/mutation/tools/audit/structure-apply-rewrites.test.js

/**
 * ==============================================================================
 * MODULE: Structure Step Applier, The Text Rewrites
 * DESCRIPTION:
 * Gives apply-step.cjs ({tools}/audit/structure) one text and its references: the
 * spelling of each path form, the references it keeps or refuses, and the lines it
 * repairs because a rewritten path made them wrong.
 *
 * ROOT CAUSE ENCODED:
 * The step rewrites text it does not understand. Where it cannot be sure it must
 * keep the text or stop, and those answers were not tested.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import Apply from '../../../../audit/structure/apply-step.cjs';
import Edits from '../../../../audit/structure/edits.cjs';
import Plan from '../../../../audit/structure/plan.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { TREES_REL } from '../../../../lib/paths.cjs';

const { REPO_ROOT: REPO, currentPath } = repoPaths;
const FILE = 'notes.md';
const at = (rel) => `${TREES_REL}/${rel}`;
const spell = (old, resolution, file = FILE, moved = new Map()) =>
	Apply.newPathToken({ file, old, resolution }, moved);
const rewrite = (text, row, file = FILE) =>
	Apply.rewriteText(text, [{ file, ...row }], new Map(), file);

test('a path is spelled again from the place its form starts at', () => {
	const target = at('linux/core/fs/engine/x.lua');
	assert.equal(spell('fs/x.lua', { form: 'driver', newRepo: target }), 'core/fs/engine/x.lua');
	assert.equal(
		spell('..\\fs\\x.ahk', { form: 'tests-relative', keep: at('linux/tests'), newRepo: target }),
		'..\\core\\fs\\engine\\x.lua'
	);
	const beside = { lead: '', newRepo: at('linux/core/y.lua') };
	assert.equal(spell('./y.lua', beside, at('linux/core/x.lua')), './y.lua');
	assert.equal(spell('y.lua', beside, at('linux/core/x.lua')), 'y.lua');
	const moved = new Map([[at('linux/core/x.lua'), at('linux/x.lua')]]);
	assert.equal(spell('./y.lua', beside, at('linux/core/x.lua'), moved), './core/y.lua');
});

test('a reference no rewrite can decide is refused, and a scattered folder keeps its name', () => {
	for (const kind of Plan.REFUSED_KINDS)
		assert.throws(() => rewrite('old', { kind, old: 'old', new: 'new' }), {
			message: `refused reference ${FILE}: old`
		});
	const kept = 'the folder old/ is named here';
	assert.equal(rewrite(kept, { kind: 'dir-split-prose', old: 'old', new: Plan.SPLIT }), kept);
	assert.equal(rewrite(kept, { kind: 'dir-kept', old: 'old', new: 'new' }), kept);
});

test('a listed edit replaces its text, and stops when that text is gone', () => {
	const row = { kind: 'lua-rewrite', old: 'load("a." .. n)', new: 'load("b." .. n)' };
	assert.equal(rewrite('x = load("a." .. n)', row), 'x = load("b." .. n)');
	assert.throws(() => rewrite('x = load(n)', row), {
		message: `${FILE}: the listed runtime edit no longer matches`
	});
});

test('the name of a shared folder is not rewritten behind a base of another tree', () => {
	const row = {
		kind: 'path',
		old: 'fs/data/x.json',
		new: '',
		resolution: { form: 'shared', newRepo: at('common/core/fs/data/x.json') }
	};
	const text = 'local a, b = "fs/data/x.json", DRIVER_ROOT .. "fs/data/x.json"';
	assert.equal(rewrite(text, row), text.replace('"fs/', '"core/fs/'));
});

test('a scan list drops the line a wider line of the same list already covers', () => {
	const row = (added) => ({
		kind: 'scope-split',
		old: "'ui',",
		new: ["'ui',", ...added].join('\n')
	});
	const list = (...lines) => ['const A = [', ...lines, '];'].join('\n');
	const before = list("'ui',", "'core',");
	assert.equal(rewrite(before, row(["'core/net',"])), before, 'core already reads core/net');
	assert.equal(rewrite(before, row(["'net',"])), list("'ui',", "'net',", "'core',"));
	assert.equal(rewrite(before, row(["'net',", "'net',"])), list("'ui',", "'net',", "'core',"));
	assert.equal(rewrite(before, row(['...MORE,'])), list("'ui',", '...MORE,', "'core',"));
});

test('a measured prefix follows its text, and an unmeasured one keeps its number', () => {
	const row = { kind: 'join', old: 'old/', new: 'longer/' };
	const check = (n, text) => `if p:sub(1, ${n}) == "${text}" then`;
	assert.equal(rewrite(check(4, 'old/'), row), check(7, 'longer/'));
	assert.equal(rewrite(check(9, 'old/'), row), check(9, 'longer/'));
});

test('a list of folders gains the parents of a deeper one and keeps computed entries', () => {
	const row = { kind: 'join', old: '/old', new: '/core/fs' };
	const loop = (body) => `for _, dir in ipairs({ ${body} }) do mkdir(dir) end`;
	assert.equal(
		rewrite(loop('base, join(base, "x"), base .. "/old",'), row),
		loop('base, join(base, "x"), base .. "/core", base .. "/core/fs"')
	);
});

test('a guard follows a reader that gained a line, by the only line that fits', () => {
	const guard = (needle) => `{ reader: 'app/x.lua', needles: ['${needle}'] }`;
	const texts = (after) => () => ({ before: 'path = up("1")\n', after });
	const follow = (after) => Apply.followGuardNeedles(guard('up("1")'), texts(after));
	assert.equal(follow('-- new line\npath = up("2")\n'), guard('up("2")'));
	assert.throws(() => follow('path = up("2")\npath = up("3")\n'), /no single rewritten line/);
});

test('a derived pin whose source lost its landmark has no value, never a wrong one', () => {
	const pinnedIn = (name) => Edits.DERIVED_PINS.find(({ file }) => file.endsWith(name));
	const menu = pinnedIn('/personal-section-owner-counterexamples.cjs');
	const lib = () => ({ expandConfigKeys: (text) => text });
	const holder = 'const ORIGINAL_SECTION_ROW = `row`;';
	const start = '\n\t\t\t\tlocal ready = group_enabled';
	for (const source of ['', start]) assert.equal(menu.derive(source, holder, lib), null);
	const owner = Edits.DERIVED_PINS.find(({ source }) => source.endsWith('.ps1'));
	const builder = path.join(REPO, currentPath(owner.source));
	const text = fs.readFileSync(builder, 'utf8');
	assert.equal(owner.derive('', '{}', lib, builder), null, 'no source folder is named');
	const other = JSON.stringify({ fingerprint_files: ['other.c'] });
	assert.equal(
		owner.derive(text, other, lib, builder),
		null,
		'the list is not the one of the tree'
	);
});
