// tools/test/mutation/tools/build/bundle-key-template.test.js

/**
 * ==============================================================================
 * MODULE: Bundle Files Shipped Without Their Keys Mutation Suite
 * DESCRIPTION:
 * The interface texts ship without the keys they share. An archive of the real
 * builder is read as an installation has it, by the shared rule and by the gate
 * of the executable. The Windows build of 2026-12-30 stopped on the first of
 * these texts, which is no JSON in the archive.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { require, source, temporary } from './lib/macos-release.js';

const repoPaths = require('#paths');
const { pythonExecutable } = require(repoPaths.abs('tools', 'lib/host/python.cjs'));
const { restoreKeys } = require(repoPaths.abs('tools', 'lib/product/bundle-key-template.cjs'));
const Gate = require(repoPaths.abs('tools.ci', 'security/windows-exe-av-surface.cjs'));
const { pe } = require(repoPaths.abs('tools.test', 'fixtures/planted-pe.cjs'));

const FRENCH = 'shipped/texts/fr.json';

/** Builds an archive of three texts: the first ships whole, the others without its keys. */
function planted(t) {
	const work = temporary(t);
	const repo = path.join(work, 'repo');
	const write = (rel, content) => {
		const at = path.join(repo, rel);
		fs.mkdirSync(path.dirname(at), { recursive: true });
		fs.writeFileSync(at, content);
	};
	const manifest = {
		schema_version: 1,
		include: [{ source: 'app', dest: 'shipped' }],
		exclude: [],
		not_shipped: [],
		required: [],
		key_template: { template: 'app/texts/de.json', globs: ['app/texts/*.json'], why: 'w' }
	};
	write(
		repoPaths.rel('tools.build', 'windows/windows_bundle_manifest.json'),
		JSON.stringify(manifest)
	);
	const texts = {
		'de.json': '{\n\t"send.keys": "Tasten",\n\t"b.c": "zwei: \\"x\\": y"\n}\n',
		'en.json': '{\n\t"send.keys": "SendInput",\n\t"b.c": ""\n}\n',
		'fr.json': '{\n\t"send.keys": "é 😀",\n\t"d": "trois",\n\t"e": "SendInput"\n}\n'
	};
	for (const [name, text] of Object.entries(texts)) write(`app/texts/${name}`, text);
	const output = path.join(work, 'keyless.zip');
	const builder = source('release/build_static_bundle.py');
	const built = spawnSync(pythonExecutable(), [builder, '--repo-root', repo, '--output', output], {
		encoding: 'utf8'
	});
	assert.equal(built.status, 0, built.stdout + built.stderr);
	const archive = fs.readFileSync(output);
	return { archive, manifest, members: Gate.readZip(archive), texts };
}

test('every member gets the bytes an installation has', (t) => {
	const { manifest, members, texts } = planted(t);
	const keyless = members.find(({ name }) => name === FRENCH);
	assert.throws(() => JSON.parse(keyless.data.toString('utf8')), SyntaxError);
	assert.deepEqual(
		Object.fromEntries(
			restoreKeys(members, manifest).map(({ name, data }) => [name, data.toString('utf8')])
		),
		Object.fromEntries(Object.entries(texts).map(([name, text]) => [`shipped/texts/${name}`, text]))
	);
});

test('the gate of the executable counts the texts as installed', (t) => {
	const { archive, manifest } = planted(t);
	const policy = {
		schema: 1,
		script: {},
		bundle: { ledgered: { api: 'SendInput' }, reported: { key: 'send\\.keys' } }
	};
	const reason = 'a word of the interface';
	const ledger = {
		schema: 1,
		script: {},
		bundle: {
			api: {
				'shipped/texts/en.json': { reason, sites: ['send.keys'] },
				'shipped/texts/fr.json': { reason, sites: ['e'] }
			}
		}
	};
	const image = pe([
		['BUILD\\STATIC_BUNDLE.ZIP', archive],
		[1, Buffer.from('; code\n')]
	]);
	const scanned = Gate.scanExecutable(image, policy, ledger, manifest);
	assert.deepEqual(scanned.errors, []);
	assert.deepEqual(scanned.counts.bundle, { key: 3, api: 2 }, 'the keys count as installed');
});

test('a member that cannot be restored is refused', (t) => {
	const { manifest, members } = planted(t);
	const damaged = members.map((member) =>
		member.name === FRENCH ? { name: member.name, data: Buffer.from('{\n"é",\n"b"\n') } : member
	);
	assert.throws(
		() => restoreKeys(damaged, manifest),
		/shipped\/texts\/fr\.json is not JSON once its keys are back/
	);
	assert.throws(
		() => restoreKeys(members.slice(1), manifest),
		/its keys are in one shipped template, not 0\./
	);
	const { key_template: _, ...plain } = manifest;
	assert.equal(restoreKeys(members, plain), members, 'a manifest without the rule changes nothing');
});
