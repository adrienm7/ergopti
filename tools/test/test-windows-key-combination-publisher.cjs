// tools/test/test-windows-key-combination-publisher.cjs

/**
 * ==============================================================================
 * MODULE: Key Combination Probe Publisher Tests
 * DESCRIPTION:
 * Holds what the supplemental Windows probe accepts of the PAC helper its lane
 * published: the images, their receipts and the sources they were built from.
 *
 * ROOT CAUSE ENCODED:
 * These controls ran a copy cut out of the script in a virtual machine, in one
 * file with the digest of its text: a changed line failed for its spelling, and
 * nobody knew whether a control would have seen it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
	controls,
	digest,
	loadReceivers,
	withPac: pacFixture
} = require('./fixtures/windows-cohort-probe.cjs');
const { canRunSymlinkCase } = require('./lib/host-capabilities.cjs');

const { R } = loadReceivers();
const { test, refused, count } = controls();
test('PAC receiving accepts the unchanged modeled original-publisher frame', () =>
	pacFixture((f) => {
		const before = R.receivePublishedPac(f.directory, f.sourcePins, 'success');
		assert.equal(Object.keys(before).length, 5);
		assert.equal(before[`${f.vendor}.exe`], f.artifact.exe_sha256);
		assert.equal(before[`${f.vendor}.LICENSE.txt`], f.artifact.license_sha256);
		const after = R.receivePublishedPac(f.directory, f.sourcePins, 'success');
		R.receiveSourcePins(after, before, 'PAC final images changed');
	}));
test('PAC receiving refuses unknown or unsuccessful original publisher', () =>
	pacFixture((f) => {
		for (const outcome of [undefined, 'failure', 'cancelled', true]) {
			refused(
				() => R.receivePublishedPac(f.directory, f.sourcePins, outcome),
				'publisher did not succeed'
			);
		}
	}));
test('PAC receiving refuses vendor JSON differing only in bytes from its original receipt', () =>
	pacFixture((f) => {
		f.write(`${f.vendor}.json`, JSON.stringify(f.artifact) + '\n');
		refused(
			() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'),
			'Published PAC JSON differs'
		);
	}));
test('PAC receiving refuses executable-byte replacement', () =>
	pacFixture((f) => {
		f.write(`${f.vendor}.exe`, 'replacement executable');
		refused(
			() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'),
			'executable differs'
		);
	}));
test('PAC receiving refuses license-byte replacement', () =>
	pacFixture((f) => {
		f.write(`${f.vendor}.LICENSE.txt`, 'replacement license');
		refused(() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'), 'license differs');
	}));
test('PAC receiving refuses the original source fingerprint mismatch', () =>
	pacFixture((f) => {
		f.write(
			`${f.build}prepared/source_receipt.json`,
			JSON.stringify({ ...f.prepared, source_fingerprint: '3'.repeat(64) })
		);
		refused(
			() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'),
			'fingerprint differs'
		);
	}));
test('PAC receiving refuses a receipt of another schema', () => {
	for (const changed of ['artifact', 'prepared'])
		pacFixture((f) => {
			const receipt = JSON.stringify({ ...f[changed], schema_version: 2 });
			if (changed === 'artifact') f.write(`${f.vendor}.json`, receipt);
			const name = changed === 'artifact' ? 'artifact_receipt' : 'prepared/source_receipt';
			f.write(`${f.build}${name}.json`, receipt);
			refused(
				() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'),
				'receipt schema refused'
			);
		});
});
test('PAC receiving refuses an artifact built from another archive than its sources', () =>
	pacFixture((f) => {
		const receipt = JSON.stringify({ ...f.artifact, duktape_archive_sha256: '4'.repeat(64) });
		f.write(`${f.vendor}.json`, receipt);
		f.write(`${f.build}artifact_receipt.json`, receipt);
		refused(
			() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'),
			'canonical Duktape pin'
		);
	}));
test('PAC receiving refuses a folder in place of a source', () =>
	pacFixture((f) => {
		const source = path.join(f.directory, f.sourceNames[4]);
		fs.rmSync(source);
		fs.mkdirSync(source);
		refused(() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'), 'must be regular');
	}));
test('PAC receiving refuses archive receipts inconsistent with the admitted canonical catalog', () =>
	pacFixture((f) => {
		const changed = {
			network_runtime: { portable: { flatpak_sources: { duktape: { sha256: '4'.repeat(64) } } } }
		};
		const bytes = JSON.stringify(changed);
		f.write(f.sourceNames[0], bytes);
		f.sourcePins[f.sourceNames[0]] = digest(Buffer.from(bytes));
		refused(
			() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'),
			'canonical Duktape pin'
		);
	}));
test('PAC receiving refuses a publisher source missing from the received Git closure', () =>
	pacFixture((f) => {
		delete f.sourcePins[f.sourceNames[3]];
		refused(
			() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'),
			'received Git closure'
		);
	}));
test('PAC receiving refuses changed source bytes with the original receipt and pins', () =>
	pacFixture((f) => {
		f.write(f.sourceNames[4], 'changed production source');
		refused(
			() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'),
			'received Git closure'
		);
	}));
test('PAC receiving refuses a missing or extra original publisher source path', () =>
	pacFixture((f) => {
		f.write(
			`${f.build}prepared/source_receipt.json`,
			JSON.stringify({ ...f.prepared, inputs: f.sourceNames.slice(1) })
		);
		refused(
			() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'),
			'source input roster'
		);
		f.write(
			`${f.build}prepared/source_receipt.json`,
			JSON.stringify({ ...f.prepared, inputs: [...f.sourceNames, '../foreign'] })
		);
		refused(
			() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'),
			'source input roster'
		);
	}));
test('PAC terminal receiving refuses even internally consistent produced-image replacement', () =>
	pacFixture((f) => {
		const before = R.receivePublishedPac(f.directory, f.sourcePins, 'success');
		const changed = Buffer.from('different modeled executable');
		const artifact = { ...f.artifact, exe_sha256: digest(changed) };
		f.write(`${f.vendor}.exe`, changed);
		f.write(`${f.vendor}.json`, JSON.stringify(artifact));
		f.write(`${f.build}artifact_receipt.json`, JSON.stringify(artifact));
		const after = R.receivePublishedPac(f.directory, f.sourcePins, 'success');
		refused(
			() => R.receiveSourcePins(after, before, 'PAC final images changed'),
			'PAC final images changed'
		);
	}));
if (canRunSymlinkCase('PAC receiving refuses a same-byte source symlink'))
	test('PAC receiving refuses a same-byte source symlink', () =>
		pacFixture((f) => {
			const original = path.join(f.directory, f.sourceNames[4]);
			const copied = `${original}.owned-copy`;
			fs.renameSync(original, copied);
			fs.symlinkSync(copied, original);
			refused(() => R.receivePublishedPac(f.directory, f.sourcePins, 'success'), 'symlink refused');
		}));
console.log(`PASS key combination probe publisher: ${count()} controls`);
