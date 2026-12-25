// tools/test/test-file-header-lint.cjs

/**
 * ==============================================================================
 * MODULE: File-Path Header Lint
 * DESCRIPTION:
 * What the header lint reads, reports and rewrites on planted trees, then the
 * committed drivers held to it.
 *
 * ROOT CAUSE ENCODED:
 * After the drivers moved below a new folder the lint matched no path any more,
 * checked 0 file and printed « OK » while five headers were stale.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const { auditHeaders } = require('../lint/audit-file-headers.cjs');

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'file-headers-'));
/** Writes a planted source file. */
const plant = (file, text) => {
	fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
	fs.writeFileSync(path.join(root, file), text);
};
const read = (file) => fs.readFileSync(path.join(root, file), 'utf8');
const trees = { 'src/os': '', 'src/all': 'all/' };
const audit = (more) => auditHeaders({ root, trees, mounts: ['src/os/mod/mount'], ...more });

// Each file: its text, then the text a rewrite leaves.
const GOOD = {
	'src/os/mod/a.lua': '--- mod/a.lua\nreturn 1\n',
	'src/os/mod/b.ahk': '\uFEFF; mod/b.ahk\r\nx := 1\r\n',
	'src/os/mod/c.sh': '#!/bin/sh\n# mod/c.sh\n',
	'src/os/mod/deep/d.js': '/**\n * mod/deep/d.js\n */\n',
	'src/all/mod/e.py': '#   all/mod/e.py   \n',
	'src/all/mod/f.swift': '// swift-tools-version:5.9\n// all/mod/f.swift\n'
};
const STALE = {
	'src/os/mod/g.lua': ['-- old/g.lua\nreturn 1\n', '--- mod/g.lua\nreturn 1\n'],
	'src/os/mod/h.ahk': ['\uFEFF;; h.ahk\r\nx := 1\r\n', '\uFEFF; mod/h.ahk\r\nx := 1\r\n'],
	'src/os/mod/i.sh': ['#!/bin/sh\n# i.sh\necho\n', '#!/bin/sh\n# mod/i.sh\necho\n'],
	'src/os/mod/j.py': ['# j.py\n', '# mod/j.py\n'],
	'src/os/mod/k.toml': ['# k.toml\n', '# mod/k.toml\n'],
	'src/os/mod/l.cjs': ['/**\n\t* l.cjs\n */\n', '/**\n\t* mod/l.cjs\n */\n'],
	'src/os/mod/m.mjs': ['// m.mjs\n', '// mod/m.mjs\n'],
	'src/os/mod/n.js': ['// n.js\n', '// mod/n.js\n'],
	'src/all/mod/o.swift': ['// mod/o.swift\n', '// all/mod/o.swift\n']
};
const MISSING = {
	'src/os/mod/p.lua': 'return 1',
	'src/os/mod/q.lua': '--- A module, see q.lua',
	'src/os/mod/r.lua': '--- mod/other.lua',
	'src/os/mod/s.js': '/**',
	'src/os/mod/t.js': '/**\n * Text\n */',
	'src/os/mod/u.sh': '#!/bin/sh',
	'src/os/mod/v.lua': ''
};
const IGNORED = [
	'src/os/loose.lua',
	'src/os/launcher/a.swift',
	'src/os/install/a.sh',
	'src/os/tests/a.lua',
	'src/os/mod/tests/a.lua',
	'src/os/mod/vendor/a.lua',
	'src/os/mod/_generated/a.lua',
	'src/os/mod/node_modules/a.js',
	'src/os/mod/mount/a.lua',
	'src/os/mod/a.md'
];

try {
	for (const [file, text] of Object.entries(GOOD)) plant(file, text);
	for (const file of IGNORED) plant(file, 'no header');
	assert.deepEqual(audit(), { checked: Object.keys(GOOD).length, stale: [], missing: [] });

	for (const [file, [text]] of Object.entries(STALE)) plant(file, text);
	for (const [file, text] of Object.entries(MISSING)) plant(file, text);
	const found = audit();
	assert.equal(found.checked, [GOOD, STALE, MISSING].flatMap(Object.keys).length);
	const byFile = (one, other) => (one.file < other.file ? -1 : 1);
	assert.deepEqual(
		found.stale.sort(byFile).map(({ file, expected }) => [file, expected]),
		Object.entries(STALE)
			.map(([file, [, fixed]]) => [file, /\S+\.\w+(?=\r?\n)/.exec(fixed)[0]])
			.sort()
	);
	assert.equal(found.stale.find(({ file }) => file.endsWith('g.lua')).actual, 'old/g.lua');
	assert.deepEqual(
		found.missing.sort(byFile),
		Object.entries(MISSING).map(([file, text]) => ({ file, line: text.split('\n')[0] }))
	);
	for (const [file, [text]] of Object.entries(STALE))
		assert.equal(read(file), text, 'a check writes nothing');

	audit({ fix: true });
	for (const [file, [, fixed]] of Object.entries(STALE)) assert.equal(read(file), fixed, file);
	for (const [file, text] of Object.entries({ ...GOOD, ...MISSING }))
		assert.equal(read(file), text, file);
	assert.deepEqual(audit().stale, [], 'a rewritten header is the right one');

	plant('src/empty/mod/a.md', '');
	assert.throws(
		() => audit({ trees: { ...trees, 'src/empty': '' } }),
		/^Error: src\/empty holds no source file to check$/
	);
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}

// The committed drivers, from the command line.
const run = spawnSync(process.execPath, [require.resolve('../lint/audit-file-headers.cjs')], {
	encoding: 'utf8'
});
assert.match(run.stdout, /^Checked \d{4} file\(s\): 0 stale, 0 missing\.\n$/, run.stdout);
assert.equal(run.status, 0);
console.log('file header lint: ok');
