// tools/test/test-recompress-zip.cjs

/**
 * ==============================================================================
 * MODULE: Zip Recompression Guard
 * DESCRIPTION:
 * Runs recompress_zip.py on real archives, with a stand-in for 7-Zip where a
 * failure is needed: the bundle the Windows exe extracts keeps every member and
 * byte, in a format System32\tar.exe reads, or is left as it was.
 *
 * ROOT CAUSE ENCODED:
 * The exe checks each extracted file against an inventory compiled from the
 * first archive. A recompression that dropped, renamed or altered one member
 * would make every first launch refuse its own bundle.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { pythonExecutable } = require('../lib/host/python.cjs');

const TOOL = repoPaths.abs('tools.build', 'release/recompress_zip.py');
const PYTHON = pythonExecutable();

// Writes the fixture archive, or prints the members of one as [name, method, hex] rows.
const ARCHIVE = `
import json, sys, zipfile
if sys.argv[1] == "make":
    with zipfile.ZipFile(sys.argv[2], "w", zipfile.ZIP_DEFLATED, compresslevel=1) as made:
        for name in ("a b.json", "deep/folder/x.lua", "deep/empty.txt"):
            data = "" if name.endswith("empty.txt") else "".join(f"{name} {i * i % 9973}\\n" for i in range(4000))
            made.writestr(name, data)
else:
    with zipfile.ZipFile(sys.argv[2]) as read:
        print(json.dumps(sorted([i.filename, i.compress_type, read.read(i).hex()] for i in read.infolist())))
`;

/** Runs Python and returns its result. */
function python(args, env) {
	return spawnSync(PYTHON, args, { encoding: 'utf8', env: { ...process.env, ...env } });
}

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-recompress-'));
try {
	const archive = path.join(scratch, 'bundle.zip');
	const make = () => assert.equal(python(['-c', ARCHIVE, 'make', archive]).status, 0);
	const list = () => {
		const listed = python(['-c', ARCHIVE, 'list', archive]);
		assert.equal(listed.status, 0, listed.stderr);
		return JSON.parse(listed.stdout);
	};
	const DEFLATED = 8;

	// A 7-Zip that fails, or answers with an archive missing a member, changes nothing.
	const fake = path.join(scratch, 'bin');
	fs.mkdirSync(fake);
	const standIn = (body) =>
		fs.writeFileSync(path.join(fake, '7z'), `#!/bin/sh\n${body}\n`, { mode: 0o755 });
	const withFake = { PATH: `${fake}${path.delimiter}${process.env.PATH}` };
	if (process.platform !== 'win32') {
		make();
		const original = fs.readFileSync(archive);
		standIn('exit 2');
		assert.equal(python([TOOL, archive], withFake).status, 1);
		assert.deepEqual(fs.readFileSync(archive), original);
		const partial = path.join(scratch, 'partial.py');
		fs.writeFileSync(
			partial,
			'import sys, zipfile\nout = next(a for a in sys.argv if a.endswith(".zip"))\n' +
				'zipfile.ZipFile(out, "w").writestr("a b.json", "x")\n'
		);
		standIn(`exec "${PYTHON}" "${partial}" "$@"`);
		const refused = python([TOOL, archive], withFake);
		assert.equal(refused.status, 1);
		assert.match(refused.stderr, /7-Zip changed the members/);
		assert.deepEqual(fs.readFileSync(archive), original);
		assert.deepEqual(fs.readdirSync(scratch).sort(), ['bin', 'bundle.zip', 'partial.py']);
	}

	// The real encoder, where the host has it: the hosted runners that build the exe do.
	if (spawnSync('7z', ['i'], { stdio: 'ignore' }).status === 0) {
		make();
		const before = list();
		const size = fs.statSync(archive).size;
		const done = python([TOOL, archive]);
		assert.equal(done.status, 0, done.stderr);
		assert.ok(fs.statSync(archive).size < size, 'the archive must get smaller');
		const after = list();
		assert.deepEqual(
			after.map(([name, , data]) => [name, data]),
			before.map(([name, , data]) => [name, data])
		);
		assert.ok(
			after.every(([, method, data]) => method === DEFLATED || data === ''),
			'Windows 10 reads deflate only'
		);
		// Twice in a row: nothing left to gain is a refusal, never a larger archive.
		const again = fs.readFileSync(archive);
		assert.equal(python([TOOL, archive]).status, 1);
		assert.deepEqual(fs.readFileSync(archive), again);
		console.log('[OK] zip recompression: same members and bytes, or the archive is left alone.');
	} else {
		console.log(
			'[OK] zip recompression: refusals judged; no 7z on this host for the real encoder.'
		);
	}
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}
