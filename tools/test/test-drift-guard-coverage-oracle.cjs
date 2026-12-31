// tools/test/test-drift-guard-coverage-oracle.cjs

/**
 * Exercise the actual coverage orchestration with hostile guard receipts.
 * Native generator coverage stays in its own CLI test; these fixtures protect
 * its assertions and cleanup, without invoking a generator or touching disk.
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const path = require('node:path');
const { runCoverage } = require('./test-drift-guard-covers-every-output.cjs');
const root = path.resolve(__dirname, 'virtual-drift-repository');
const relatives = ['macos', 'windows', 'linux'].map(
	(driver) => `${repoPath('{ergoptia}')}/src/${driver}/_generated/config_template.toml`
);
relatives.push(repoPath('{ergoptia.linux}/_generated/features_manifest.lua'));

// An output of the registry the coverage leaves alone.
const UNPERTURBED = 'architecture.md';

for (const mode of [
	'healthy',
	'generator-failure',
	'corruption',
	'signal',
	'null',
	'spawn-error',
	'wrong-path',
	'missing-name',
	'extra-name',
	'wrong-status',
	'throw',
	'initial-deletion',
	'final-corruption',
	'neighbor-corruption',
	'throw-after-corruption'
]) {
	const originals = new Map(
		relatives.map((rel) => [path.join(root, rel), Buffer.from(`original ${rel}\n`)])
	);
	const files = new Map(originals);
	const seen = new Set();
	let calls = 0;
	const io = {
		existsSync: (file) => files.has(file),
		readFileSync: (file) => Buffer.from(files.get(file)),
		writeFileSync: (file, bytes) => files.set(file, Buffer.from(bytes)),
		unlinkSync: (file) => files.delete(file)
	};
	const forcedError = new Error('guard invocation failed');
	function runGuard() {
		calls++;
		const changed = relatives.filter(
			(rel) => !files.get(path.join(root, rel)).equals(originals.get(path.join(root, rel)))
		);
		if (changed.length === 0) {
			if (mode === 'final-corruption')
				files.set(path.join(root, relatives[0]), Buffer.from('clean control corrupted'));
			return { status: 0, out: 'clean' };
		}
		assert.deepEqual(changed, relatives, 'one pass must perturb every covered output');
		for (const rel of changed) {
			seen.add(rel);
			const abs = path.join(root, rel);
			const marker = rel.endsWith('.toml') ? '#' : '--';
			assert.deepEqual(
				files.get(abs),
				Buffer.concat([
					originals.get(abs),
					Buffer.from(`\n${marker} drift-guard coverage probe\n`)
				]),
				'the perturbation must be a valid comment'
			);
		}
		const reported = changed.map((rel) => (mode === 'wrong-path' ? rel + '.unrelated' : rel));
		if (mode === 'missing-name') reported.shift();
		if (mode === 'extra-name') reported.push(UNPERTURBED);
		const result = {
			status: 1,
			out:
				'\x1b[31m[ERROR] generated output has drifted from its source:\x1b[0m\n' +
				reported
					.map((rel) => `  - ${rel} differs from what \`npm run gen\` produces — refresh it.`)
					.join('\n')
		};
		if (mode === 'generator-failure') result.out = '[ERROR] failed to run a generator:';
		if (mode === 'initial-deletion') files.delete(path.join(root, relatives[0]));
		if (mode === 'corruption')
			for (const rel of changed)
				files.set(path.join(root, rel), Buffer.from('unrelated corruption\n'));
		if (mode === 'neighbor-corruption' || mode === 'throw-after-corruption')
			files.set(path.join(root, relatives[1]), Buffer.from('neighbor corruption\n'));
		if (mode === 'signal') result.signal = 'SIGTERM';
		if (mode === 'null') result.status = null;
		if (mode === 'spawn-error') result.error = forcedError;
		if (mode === 'wrong-status') result.status = 2;
		if (mode === 'throw' || mode === 'throw-after-corruption') throw forcedError;
		return result;
	}
	if (mode === 'throw' || mode === 'throw-after-corruption') {
		assert.throws(
			() => runCoverage({ fs: io, runGuard, root }),
			(error) => error === forcedError
		);
		assert.equal(calls, 1);
		assert.equal(seen.size, 4);
	} else {
		const errors = runCoverage({ fs: io, runGuard, root });
		assert.equal(calls, 2, `${mode}: a clean control must follow the dirty run`);
		assert.equal(seen.size, 4, `${mode}: every intended output must actually be perturbed`);
		if (mode === 'healthy') assert.deepEqual(errors, []);
		else if (mode === 'extra-name') {
			assert.equal(errors.length, 1);
			assert.match(errors[0], /names an output nobody perturbed/);
			assert.ok(errors[0].includes(UNPERTURBED));
		} else {
			const single = {
				'initial-deletion': relatives[0],
				'final-corruption': relatives[0],
				'neighbor-corruption': relatives[1],
				'missing-name': relatives[0]
			}[mode];
			const reason =
				mode.includes('corruption') || mode === 'initial-deletion'
					? 'exact edited bytes'
					: 'path-specific drift receipt';
			if (single) assert.equal(errors.length, 1, `${mode}: ${errors.join('\n')}`);
			for (const rel of single ? [single] : relatives) {
				assert.ok(
					errors.some((error) => error.startsWith(`${rel}:`) && error.includes(reason)),
					`${mode}: reject the actual faulty receipt for ${rel}`
				);
			}
		}
	}
	for (const [file, original] of originals) {
		assert.deepEqual(
			files.get(file),
			original,
			`${mode}: restore the original bytes even after guard failure`
		);
	}
	console.log(`[OK] coverage oracle: ${mode}`);
}

for (const refusal of ['write', 'read', 'unlink', 'throw-write']) {
	const originals = new Map(relatives.map((rel) => [path.join(root, rel), Buffer.from(rel)]));
	const first = path.join(root, relatives[0]);
	if (refusal === 'unlink') {
		originals.delete(first);
		originals.delete(path.join(root, relatives[1]));
	}
	const files = new Map(originals);
	const primary = new Error('primary guard failure');
	let invoked = false;
	const io = {
		existsSync: (file) => files.has(file),
		readFileSync(file) {
			if (invoked && file === first && refusal === 'read') throw new Error('comparison refused');
			return Buffer.from(files.get(file));
		},
		writeFileSync(file, bytes) {
			if (invoked && file === first && refusal.includes('write'))
				throw new Error('restoration refused');
			files.set(file, Buffer.from(bytes));
		},
		unlinkSync(file) {
			if (file === first && refusal === 'unlink') throw new Error('deletion refused');
			files.delete(file);
		}
	};
	let failure;
	try {
		runCoverage({
			fs: io,
			root,
			runGuard() {
				invoked = true;
				for (const rel of relatives) files.set(path.join(root, rel), Buffer.from('corrupted'));
				if (refusal === 'throw-write') throw primary;
				return { status: 0, out: 'false success' };
			}
		});
	} catch (error) {
		failure = error;
	}
	assert.ok(invoked, 'the fault must occur after the actual coverage snapshot');
	for (const [file, bytes] of originals) {
		if (file === first && refusal.includes('write')) continue;
		assert.deepEqual(files.get(file), bytes, `${refusal}: restore healthy siblings after refusal`);
	}
	assert.ok(failure instanceof AggregateError, `${refusal}: surface the recovery failures`);
	if (refusal === 'unlink')
		assert.equal(
			files.has(path.join(root, relatives[1])),
			false,
			'continue removing newly created neighbors after a deletion refusal'
		);
	assert.ok(
		failure.errors.some(
			(error) => error.message.includes(relatives[0]) && error.message.includes('refused')
		),
		'attribute the refusal to its exact target'
	);
	if (refusal === 'throw-write')
		assert.ok(failure.errors.includes(primary), 'retain primary failure identity');
	console.log(`[OK] coverage restoration refusal: ${refusal}`);
}

for (const throwsPrimary of [false, true]) {
	const originals = new Map(relatives.map((rel) => [path.join(root, rel), Buffer.from(rel)]));
	const files = new Map(originals);
	const first = path.join(root, relatives[0]);
	const neighbor = path.join(root, relatives[1]);
	const primary = new Error('primary perturbation failure');
	let calls = 0;
	const io = {
		existsSync: (file) => files.has(file),
		readFileSync: (file) => Buffer.from(files.get(file)),
		writeFileSync(file, bytes) {
			if (calls === 1 && file === first && bytes.equals(originals.get(first)))
				throw new Error('original restoration refused');
			files.set(file, Buffer.from(bytes));
		},
		unlinkSync: (file) => files.delete(file)
	};
	let failure;
	try {
		runCoverage({
			fs: io,
			root,
			runGuard() {
				calls++;
				files.set(neighbor, Buffer.from('neighbor corruption'));
				if (throwsPrimary) throw primary;
				return {
					status: 1,
					out:
						'[ERROR] generated output has drifted from its source:\n' +
						`  - ${relatives[0]} differs from what \`npm run gen\` produces`
				};
			}
		});
	} catch (error) {
		failure = error;
	}
	assert.equal(calls, 1, 'do not run further passes after incomplete original recovery');
	assert.deepEqual(
		files.get(neighbor),
		originals.get(neighbor),
		'restore the damaged neighbor first'
	);
	assert.ok(failure instanceof AggregateError);
	assert.ok(
		failure.errors.some(
			(error) => error.message.includes(relatives[0]) && error.message.includes('refused')
		)
	);
	if (throwsPrimary)
		assert.ok(failure.errors.includes(primary), 'outer finally preserves the original failure');
	console.log(`[OK] perturbation restoration refusal: primary=${throwsPrimary}`);
}
