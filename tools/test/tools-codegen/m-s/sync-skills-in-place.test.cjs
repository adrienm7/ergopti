// tools/test/tools-codegen/m-s/sync-skills-in-place.test.cjs

/**
 * ==============================================================================
 * MODULE: Skill Mirror In-Place Update Tests
 * DESCRIPTION:
 * A write updates the mirror where it stands: folders that keep files are not
 * removed and recreated, a mirror that is not a folder is refused, and repeated
 * or extra arguments are read one pair at a time.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const skills = require('../../../agents/sync-skills.cjs');

/** A source tree `s` beside the given target entries, removed after the test. */
function trees(t, source, ...targets) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'skills-in-place-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const at = (rel) => path.join(root, rel);
	fs.mkdirSync(at(path.dirname(source)), { recursive: true });
	fs.writeFileSync(at(source), 'new');
	for (const [rel, content] of targets) {
		fs.mkdirSync(at(path.dirname(rel)), { recursive: true });
		fs.writeFileSync(at(rel), content);
	}
	return at;
}

const NO_MODES = process.platform === 'win32' && 'Windows folders carry no POSIX mode';

test('the mirror and its live folders keep their permissions', { skip: NO_MODES }, (t) => {
	const at = trees(t, 's/a/SKILL.md', ['t/a/SKILL.md', 'old']);
	fs.chmodSync(at('t/a'), 0o700);
	skills.syncTrees(at('s'), at('t'));
	assert.equal(fs.statSync(at('t/a')).mode & 0o777, 0o700);
	assert.equal(fs.readFileSync(at('t/a/SKILL.md'), 'utf8'), 'new');

	fs.chmodSync(at('t'), 0o700);
	fs.rmSync(at('t/a'), { recursive: true });
	fs.writeFileSync(at('t/stale'), 'x');
	skills.syncTrees(at('s'), at('t'));
	assert.equal(fs.statSync(at('t')).mode & 0o777, 0o700);
});

test('a mirror path holding a file is refused as existing', (t) => {
	const at = trees(t, 's/a', ['t', 'not a folder']);
	assert.throws(() => skills.syncTrees(at('s'), at('t')), { code: 'EEXIST' });
	assert.equal(fs.readFileSync(at('t'), 'utf8'), 'not a folder');
});

test('the last root wins and a trailing word is refused', () => {
	const argv = ['check', '--root', 'a', '--root', 'b'];
	assert.equal(skills.parseArgs(argv).root, path.resolve('b'));
	assert.throws(() => skills.parseArgs(['check', '--root', 'a', 'junk']), {
		message: 'unknown or incomplete argument: junk'
	});
});
