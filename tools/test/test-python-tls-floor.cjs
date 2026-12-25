// tools/test/test-python-tls-floor.cjs

/**
 * ==============================================================================
 * MODULE: Python TLS Floor Gate
 * DESCRIPTION:
 * Every ssl.SSLContext a tracked Python file builds sets its minimum version
 * to TLS 1.2 on the next line. A bare PROTOCOL_TLS_SERVER context still
 * accepts TLS 1.0 and 1.1, which CodeQL reports as py/insecure-protocol
 * (alerts 179 and 180); the test servers never need them.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const { execFileSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const ROOT = require('../lib/repo-paths.cjs').REPO_ROOT;
const CONSTRUCTOR = /^([ \t]*)([\w.]+) = ssl\.SSLContext\(/;
const FLOOR = /^([\w.]+)\.minimum_version = ssl\.TLSVersion\.TLSv1_[23]$/;

/**
 * Lists the contexts of `source` that leave the protocol floor open.
 * @param {string} source Python source text.
 * @returns {number[]} The 1-based lines of the offending constructors.
 */
function openContexts(source) {
	const lines = source.split('\n');
	const offending = [];
	lines.forEach((line, index) => {
		const match = CONSTRUCTOR.exec(line);
		if (!match) return;
		const next = FLOOR.exec((lines[index + 1] || '').trim());
		if (!next || next[1] !== match[2]) offending.push(index + 1);
	});
	return offending;
}

// The detector itself: an open context is found, a floored one is not.
assert.deepStrictEqual(
	openContexts(
		'        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)\n        context.load_cert_chain(c, k)\n'
	),
	[1]
);
assert.deepStrictEqual(
	openContexts(
		'        server.context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)\n        server.context.minimum_version = ssl.TLSVersion.TLSv1_2\n'
	),
	[]
);
assert.deepStrictEqual(
	openContexts(
		'a = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)\nb.minimum_version = ssl.TLSVersion.TLSv1_2\n'
	),
	[1]
);

const files = execFileSync('git', ['ls-files', '-z', '--', '*.py'], {
	maxBuffer: 64 * 1024 * 1024,
	cwd: ROOT,
	encoding: 'utf8'
})
	.split('\0')
	.filter(Boolean);
assert.ok(files.length > 0, 'git lists the tracked Python files');
const failures = [];
let contexts = 0;
for (const file of files) {
	const source = fs.readFileSync(path.join(ROOT, file), 'utf8').replace(/\r\n/g, '\n');
	contexts += (source.match(/ssl\.SSLContext\(/g) || []).length;
	for (const line of openContexts(source)) failures.push(`${file}:${line}`);
}
assert.ok(contexts > 0, 'the scan reaches the Python TLS test servers');
assert.deepStrictEqual(
	failures,
	[],
	'set context.minimum_version = ssl.TLSVersion.TLSv1_2 on the line after each ssl.SSLContext'
);
console.log(`OK: ${contexts} Python TLS context(s) refuse TLS 1.0 and 1.1.`);
