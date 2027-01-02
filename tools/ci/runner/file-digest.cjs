// tools/ci/runner/file-digest.cjs

/**
 * ==============================================================================
 * MODULE: File Digest
 * DESCRIPTION:
 * The sha256 of a file one job makes and another receives. Where it is made, the
 * digest is the output « sha256 » of the step; where it is received, the file must
 * have it.
 *
 * USAGE:
 *   node file-digest.cjs <file>            writes sha256=<digest> to GITHUB_OUTPUT
 *   node file-digest.cjs <file> <sha256>   exit 1 when the file is missing or another
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { createHash } = require('node:crypto');
const { pipeline } = require('node:stream/promises');

async function main([file, ...expected]) {
	if (!file || expected.length > 1) throw new Error('usage: file-digest.cjs <file> [<sha256>]');
	if (expected.length && !/^[0-9a-f]{64}$/.test(expected[0]))
		throw new Error(`« ${expected[0]} » is no sha256: the job that made the file gave none`);
	const hash = createHash('sha256');
	await pipeline(fs.createReadStream(file), hash);
	const digest = hash.digest('hex');
	if (!expected.length) fs.appendFileSync(process.env.GITHUB_OUTPUT, `sha256=${digest}\n`);
	else if (digest !== expected[0])
		throw new Error(`${file} is not whole: ${fs.statSync(file).size} bytes, sha256 ${digest}`);
}

main(process.argv.slice(2)).catch((error) => {
	console.error(`::error::${error.message}`);
	process.exitCode = 1;
});
