// tools/test/test-generated-writes.cjs

/**
 * ==============================================================================
 * TEST MODULE: Generated File Writes
 * DESCRIPTION:
 * Pins what the preload of the generators promises: identical bytes leave the
 * file alone, different bytes always arrive, and a reader never sees part of a
 * file. Each guarantee is planted against the plain write it replaces.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');

const PRELOAD = path.join(__dirname, '..', 'build', 'generators/generated-writes.cjs');
const LONG_AGO = new Date('2001-01-01T00:00:00Z');
const CONTENT_BYTES = 4 * 1024 * 1024;
const REWRITES = 60;

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-generated-writes-'));
process.on('exit', () => fs.rmSync(folder, { recursive: true, force: true }));

/** Runs one statement list as a generator, with or without the preload. */
function generate(code, preload = true) {
	const args = [...(preload ? ['--require', PRELOAD] : []), '-e', code];
	return spawnSync(process.execPath, args, { cwd: folder, encoding: 'utf8' });
}

function write(file, expression, options = '') {
	const result = generate(
		`require('fs').writeFileSync(${JSON.stringify(file)}, ${expression}${options})`
	);
	assert.equal(result.status, 0, result.stderr);
}

/** The file's bytes after a write, and whether its old date survived. */
function rewritten(name, before, expression, options) {
	const file = path.join(folder, name);
	fs.writeFileSync(file, before);
	fs.utimesSync(file, LONG_AGO, LONG_AGO);
	write(file, expression, options);
	return {
		bytes: fs.readFileSync(file),
		untouched: fs.statSync(file).mtimeMs === LONG_AGO.getTime()
	};
}

// Identical bytes, whatever form they are written in.
for (const [expression, options] of [
	["'né\\n'"],
	["'né\\n'", ", 'utf8'"],
	["'né\\n'", ", { encoding: 'utf8' }"],
	["Buffer.from('né\\n')"],
	["Buffer.from('né\\n').toString('base64')", ", 'base64'"]
]) {
	const { bytes, untouched } = rewritten('same.txt', 'né\n', expression, options);
	assert.equal(bytes.toString(), 'né\n');
	assert.ok(untouched, `an identical file must keep its date: ${expression}${options ?? ''}`);
}

// Different bytes always arrive, same length included.
for (const next of ['new\n', 'a longer text\n', '']) {
	const { bytes, untouched } = rewritten('changed.txt', 'old\n', JSON.stringify(next));
	assert.equal(bytes.toString(), next);
	assert.equal(untouched, false);
}

// An append is not a whole write: it is left to Node.
assert.equal(
	rewritten('append.txt', 'a', "'a'", ", { flag: 'a' }").bytes.toString(),
	'aa',
	'an append of the present content must still append'
);

// A file that does not exist yet, and one whose folder is missing.
write(path.join(folder, 'created.txt'), "'created'");
assert.equal(fs.readFileSync(path.join(folder, 'created.txt'), 'utf8'), 'created');
const orphan = generate(`require('fs').writeFileSync('absent/file.txt', 'x')`);
assert.notEqual(orphan.status, 0, 'a refused write must fail the generator');
assert.match(orphan.stderr, /ENOENT/);

if (process.platform !== 'win32') {
	const script = path.join(folder, 'script.sh');
	fs.writeFileSync(script, 'old');
	fs.chmodSync(script, 0o755);
	const link = path.join(folder, 'link.sh');
	fs.symlinkSync(script, link);
	write(link, "'new'");
	assert.ok(fs.lstatSync(link).isSymbolicLink(), 'a link must stay a link');
	assert.equal(fs.readFileSync(script, 'utf8'), 'new');
	assert.equal(fs.statSync(script).mode & 0o777, 0o755, 'an executable must stay one');
}

/** Counts the partial contents a reader sees while a file is rewritten. */
async function partialReads(preload) {
	const file = path.join(folder, `read-${preload}.txt`);
	fs.writeFileSync(file, Buffer.alloc(CONTENT_BYTES, 'a'));
	const code =
		`const fs = require('fs'); for (let i = 1; i <= ${REWRITES}; i++)` +
		`fs.writeFileSync(${JSON.stringify(file)}, 'ab'[i % 2].repeat(${CONTENT_BYTES}));`;
	const args = [...(preload ? ['--require', PRELOAD] : []), '-e', code];
	const writer = spawn(process.execPath, args, { stdio: 'inherit' });
	let status = null;
	writer.on('exit', (exit) => (status = exit));
	let partial = 0;
	while (status === null) {
		const seen = fs.readFileSync(file);
		if (seen.length !== CONTENT_BYTES || seen[0] !== seen[seen.length - 1]) partial++;
		await new Promise(setImmediate);
	}
	assert.equal(status, 0);
	return partial;
}

(async () => {
	assert.ok((await partialReads(false)) > 0, 'the probe must see the plain write half done');
	assert.equal(await partialReads(true), 0, 'a reader must only ever see a whole file');
	const left = fs.readdirSync(folder).filter((name) => name.endsWith('.tmp'));
	assert.deepEqual(left, [], 'no temporary file may stay behind');

	for (const consumer of [
		'build/generators/gen-all.cjs',
		'dev/regen-staged.cjs',
		'test/test-features-manifest-no-drift.cjs'
	]) {
		const source = fs.readFileSync(path.join(__dirname, '..', consumer), 'utf8');
		assert.match(source, /\brunGenerator\(g\.script\)/, `${consumer} must use the launcher`);
	}
	// The domain build runs its generators through npm: they inherit the preload.
	const { generatorEnvironment } = require('../build/generators/run-generator.cjs');
	const inherited = path.join(folder, 'inherited.txt');
	fs.writeFileSync(inherited, 'same');
	fs.utimesSync(inherited, LONG_AGO, LONG_AGO);
	const code = `require('fs').writeFileSync(${JSON.stringify(inherited)}, 'same')`;
	const child = spawnSync(process.execPath, ['-e', code], {
		env: generatorEnvironment({ ...process.env, NODE_OPTIONS: '--no-deprecation' }),
		encoding: 'utf8'
	});
	assert.equal(child.status, 0, child.stderr);
	assert.equal(fs.statSync(inherited).mtimeMs, LONG_AGO.getTime());
	const domain = fs.readFileSync(
		path.join(__dirname, '..', 'build', 'generators/build-domain.cjs'),
		'utf8'
	);
	assert.match(domain, /env: generatorEnvironment\(\)/, 'build-domain.cjs must pass it on');
	console.log('[OK] generated files are replaced whole, and only when they change.');
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
