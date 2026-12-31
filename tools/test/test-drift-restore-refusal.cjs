// tools/test/test-drift-restore-refusal.cjs

/** Exercise the real drift guard with isolated filesystem refusal boundaries. */
'use strict';

const assert = require('node:assert/strict');
const repoPaths = require('../lib/repo-paths.cjs');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const registry = require('../build/generators/generators.cjs');
const sourcePath = path.join(__dirname, 'test-features-manifest-no-drift.cjs');
const source = fs.readFileSync(sourcePath, 'utf8');
const root = repoPaths.REPO_ROOT;
const outputs = registry.allOutputs();
assert.ok(outputs.length >= 15, 'exercise the actual complete generator registry');

for (const mode of [
	'healthy',
	'healthy-read-only',
	'drift',
	'single-drift',
	'settled-drift',
	'in-order-drift',
	'write',
	'unlink',
	'read',
	'generator-write'
]) {
	const originals = new Map(
		outputs.map((rel) => [path.join(root, rel), Buffer.from(`original ${rel}`)])
	);
	const first = path.join(root, outputs[0]);
	if (mode === 'unlink') {
		originals.delete(first);
		originals.delete(path.join(root, outputs[1]));
	}
	const files = new Map(originals);
	const diagnostics = [];
	let generated = false;
	let exitCode = 0;
	let escaped;
	const exitSignal = {};
	const generate = () => {
		generated = true;
		if (!mode.startsWith('healthy')) {
			const written = mode === 'single-drift' ? outputs.slice(-1) : outputs;
			for (const rel of written) files.set(path.join(root, rel), Buffer.from('generated'));
		}
		if (mode === 'generator-write') throw new Error('original generator failure');
	};
	const io = {
		existsSync: (file) => files.has(file),
		readFileSync(file) {
			if (generated && file === first && mode === 'read') throw new Error('comparison refused');
			assert.ok(files.has(file), `fixture read requires an existing file: ${file}`);
			return Buffer.from(files.get(file));
		},
		writeFileSync(file, bytes) {
			assert.notEqual(mode, 'healthy-read-only', 'identical outputs must never be rewritten');
			if (file === first && (mode === 'write' || mode === 'generator-write'))
				throw new Error('restoration refused');
			files.set(file, Buffer.from(bytes));
		},
		unlinkSync(file) {
			if (file === first && mode === 'unlink') throw new Error('deletion refused');
			assert.ok(files.delete(file), 'fixture deletion requires an existing file');
		}
	};
	const context = {
		__dirname,
		console: { log: (line) => diagnostics.push(line), error: (line) => diagnostics.push(line) },
		process: {
			argv: mode === 'in-order-drift' ? ['--in-order'] : [],
			exit(code) {
				exitCode = code;
				throw exitSignal;
			}
		},
		require(name) {
			if (name === 'fs') return io;
			if (name === 'path') return path;
			if (name === '../build/generators/generators.cjs') return registry;
			if (name === '../build/generators/run-generator.cjs')
				return {
					runGenerator() {
						assert.notEqual(mode, 'settled-drift', 'a proved run is not repeated');
						generate();
					}
				};
			// A run of all at once writes the stale outputs too: they are still drift.
			if (name === '../build/generators/settle-generators.cjs')
				return {
					settleGenerators() {
						assert.notEqual(mode, 'in-order-drift', 'asked for the declared order');
						if (mode !== 'settled-drift') return false;
						generate();
						return true;
					}
				};
			if (name === '#paths' || name.endsWith('/repo-paths.cjs')) return repoPaths;
			throw new Error(`Unexpected boundary: ${name}`);
		}
	};
	try {
		vm.runInNewContext(source, context, { filename: sourcePath });
	} catch (error) {
		if (error !== exitSignal) escaped = error;
	}
	assert.ok(generated, `${mode}: the real guard must invoke the generator boundary`);
	for (const [file, bytes] of originals) {
		if (file === first && (mode === 'write' || mode === 'generator-write')) continue;
		assert.deepEqual(
			files.get(file),
			bytes,
			`${mode}: restore every writable original despite a sibling refusal`
		);
	}
	assert.equal(escaped, undefined, `${mode}: report all failures after independent restoration`);
	if (mode === 'unlink')
		assert.equal(
			files.has(path.join(root, outputs[1])),
			false,
			'continue deleting newly generated outputs after a sibling deletion refusal'
		);
	assert.equal(
		exitCode,
		mode.startsWith('healthy') ? 0 : 1,
		`${mode}: native refusal never becomes success`
	);
	// The end-to-end coverage perturbs its outputs together: that one alone is
	// enough, and is the only one named, is proved here on the same guard.
	if (mode === 'single-drift')
		assert.deepEqual(
			diagnostics.filter((line) => line.startsWith('  - ')).map((line) => line.split(' ')[3]),
			outputs.slice(-1)
		);
	if (!mode.startsWith('healthy') && !mode.endsWith('drift')) {
		assert.ok(
			diagnostics.some((line) => line.includes(outputs[0]) && line.includes('refused')),
			`${mode}: preserve the failed operation and exact target`
		);
	}
	if (mode === 'generator-write') {
		assert.ok(
			diagnostics.some((line) => line.includes('original generator failure')),
			'cleanup must not mask the original generator failure'
		);
	}
	console.log(`[OK] drift restoration: ${mode}`);
}

const { runIsolatedCoverage } = require('./test-drift-guard-covers-every-output.cjs');
const selected = outputs.slice(0, 2);
const untouched = selected.map((relative) => fs.readFileSync(path.join(root, relative)));
const fixtureFailure = new Error('isolated perturbation failure');
let observed;
assert.throws(
	() =>
		runIsolatedCoverage({
			files: selected,
			probe({ root: privateRoot }) {
				observed = privateRoot;
				assert.notEqual(privateRoot, root, 'the probe must never receive the working checkout');
				for (const [index, relative] of selected.entries()) {
					const destination = path.join(privateRoot, relative);
					assert.deepEqual(
						fs.readFileSync(destination),
						untouched[index],
						'copy exact current bytes'
					);
					fs.writeFileSync(destination, 'fixture-owned perturbation');
				}
				throw fixtureFailure;
			}
		}),
	(error) => error === fixtureFailure,
	'preserve the original probe failure'
);
assert.ok(observed, 'the real isolation helper must invoke the probe');
assert.equal(fs.existsSync(observed), false, 'remove the owned fixture after failure');
for (const [index, relative] of selected.entries())
	assert.deepEqual(
		fs.readFileSync(path.join(root, relative)),
		untouched[index],
		'never overwrite the source bytes'
	);
console.log(
	'[OK] drift coverage: isolated real perturbations preserve the working checkout after failure'
);
