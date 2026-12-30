// tools/test/tools-codegen/h-l/generator-bare-sources.test.cjs

/**
 * ==============================================================================
 * MODULE: Generators of h to l on Bare Sources
 * DESCRIPTION:
 * Gives a generator the smallest source it accepts, or one whose table is
 * missing, and expects the table it can write or the reason it stops.
 *
 * ROOT CAUSE ENCODED:
 * An optional table left out must not end in a JavaScript error about undefined:
 * whoever edits the source would look for the fault in the generator.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const repoPaths = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');
const { appPath, shared } = require('../../../lib/paths.cjs');

test('a withheld rule that is no table is refused by its number', () => {
	const source = appPath('common/core/logger/data/log_export.toml');
	const text = [
		'[archive]\ndays = 3\nname_prefix = "logs"\nextension = "zip"\ncrash_report_extension = "json"',
		'[scrub]\nwithheld = "<gone>"\nrules = [false]\n'
	].join('\n');
	const run = load('metrics/codegen-log-export.cjs', { files: { [source]: text } });
	assert.equal(run.exit, 1);
	assert.deepEqual(run.errors, [
		'[ERROR] log_export.toml: scrub.rules[0].marker must be a single-line non-empty string.'
	]);
	assert.equal(run.writes.size, 0);
});

/** Runs the usage table on these two sources. */
const usages = (registry, hid) => {
	const data = path.join('layouts', 'data', 'keycodes');
	return load('layouts/codegen-hid-key-identity-hs.cjs', {
		files: {
			[repoPaths.abs('ergoptia.shared', data, 'physical_keys.json')]: JSON.stringify(registry),
			[repoPaths.abs('ergoptia.shared', data, 'hid_usages.json')]: JSON.stringify(hid)
		}
	});
};

test('a registry without keys names no key, and leaves the unregistered ones', () => {
	const unregistered = { F13: { page: 7, usage: 104, hs: 105 } };
	const alone = usages({ forms: ['iso'] }, { unregistered });
	assert.equal(alone.exit, null, alone.errors.join('\n'));
	const [text] = alone.writes.values();
	assert.match(text, /\[104\] = \{ code = "F13", kc = 105 \}/);
	assert.equal(text.match(/code = /g).length, 1);

	const named = usages({ forms: ['iso'] }, { keys: { KeyA: { page: 7, usage: 4 } } });
	assert.equal(named.exit, 1);
	assert.deepEqual(named.errors, ['[ERROR] hid_usages.json names KeyA, not a registry key.']);
});

test('names without the application are refused by the name of the group', () => {
	const source = shared('core', 'text', 'data', 'identifiers.json');
	const { app: _, ...others } = JSON.parse(fs.readFileSync(source, 'utf8'));
	const run = load('app/codegen-identifiers.cjs', {
		files: { [source]: JSON.stringify(others) }
	});
	assert.equal(run.exit, 1);
	assert.deepEqual(run.errors, ['[ERROR] identifiers.json: "app" must be a non-empty object.']);
	assert.equal(run.writes.size, 0);
});

test('a hotstring file that lists what another one holds, or nothing, changes nothing', () => {
	const SCRIPT = 'hotstrings/codegen-hotstring-catalogue-js.cjs';
	const plain = (value) => JSON.parse(JSON.stringify(value));
	const real = load(SCRIPT, { expose: ['buildCatalogue', 'EXTENSION_DIR'] }).internals;
	const manifest = path.join(real.EXTENSION_DIR, 'manifest.toml');
	const kept = plain(real.buildCatalogue());
	const { group, section } = kept.sections.find((one) => !one.driver_rule);
	const binding = `[extension.hotstring_bindings.extra]\nfeature_section = "hotstrings.${group}"\nsource = "common"\n`;
	for (const text of [
		`[_meta]\nsections_order = ["${section}"]\n[_meta.sections]\n${section} = "Another label"\n`,
		'',
		'[_meta]\ndescription = "No section yet"\n'
	]) {
		const { internals } = load(SCRIPT, {
			expose: ['buildCatalogue'],
			files: {
				[manifest]: `${fs.readFileSync(manifest, 'utf8')}\n${binding}`,
				[path.join(real.EXTENSION_DIR, 'hotstrings', 'extra.toml')]: text
			}
		});
		assert.deepEqual(plain(internals.buildCatalogue()), kept);
	}
});
