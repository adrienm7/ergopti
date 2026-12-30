// tools/test/mutation/tools/bench-ahk/ahk-used-config.test.js

/**
 * ==============================================================================
 * MODULE: Used Driver Configuration Tests
 * DESCRIPTION:
 * Which switches dev/lib/ahk-used-config.cjs turns on in the shipped
 * template, and the folder it writes for a benchmarked driver.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { parse } from 'smol-toml';
import usedConfig from '../../../../dev/lib/ahk-used-config.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { realisticPersonalHotstrings } from '../../../lib/ahk-startup-fixture.cjs';

const { usedConfiguration, writeUsedConfiguration } = usedConfig;

test('every switch of the categories, the hotstrings and the metrics is turned on', () => {
	const off = 'enabled = false\nfoo_enabled = false\nbar = false\nenabled = true';
	const on = 'enabled = true\nfoo_enabled = true\nbar = false\nenabled = true';
	for (const section of ['hotstrings', 'hotstrings.x.y', 'metrics', 'metrics.z'])
		assert.equal(usedConfiguration(`[${section}]\n${off}`), `[${section}]\n${on}`, section);
	assert.equal(
		usedConfiguration('[category_enabled]\nbar = false\nenabled = false\n# x = false\n\tc = false'),
		'[category_enabled]\nbar = true\nenabled = true\n# x = false\n\tc = false'
	);
	assert.equal(
		usedConfiguration('[category_enabled.sub]\nbar = false\nfoo_enabled = false'),
		'[category_enabled.sub]\nbar = false\nfoo_enabled = true'
	);
});

test('other sections, look-alike names and other values are left alone', () => {
	for (const section of ['llm', 'metricsx', 'xmetrics', 'x.hotstrings', 'category_enabled_old'])
		assert.equal(
			usedConfiguration(`[${section}]\nenabled = false`),
			`[${section}]\nenabled = false`,
			section
		);
	// Before any header there is no section.
	assert.equal(usedConfiguration('enabled = false'), 'enabled = false');
	const kept =
		'[metrics]\nenabled_at = false\nxenabled = false\n  enabled = false\n# enabled = false';
	assert.equal(usedConfiguration(kept), kept);
	// A bracket inside a line is no header.
	assert.equal(
		usedConfiguration('[metrics]\nx = "[llm]"\nenabled = false'),
		'[metrics]\nx = "[llm]"\nenabled = true'
	);
});

test('the packs of the language are gated on, each once, and no other', () => {
	const sections =
		'[hotstrings.french_magickey.a]\n[hotstrings.french_magickey.b]\n[hotstrings.french_autocorrection.c]\n' +
		'[hotstrings.english_magickey.a]\n[hotstrings.xfrench_a.b]\n[hotstrings.french_x]\n# [hotstrings.french_y.z]';
	assert.equal(
		usedConfiguration(`[category_enabled]\nrolls = false\n${sections}`),
		`[category_enabled]\nfrench_magickey = true\nfrench_autocorrection = true\nrolls = true\n${sections}`
	);
	// Without the section of the gates there is nowhere to write them.
	assert.equal(usedConfiguration(sections), sections);
});

test('the shipped template gives the gates of every French pack of the catalogue', () => {
	const read = (...file) => parse(fs.readFileSync(repoPaths.abs(...file), 'utf8'));
	const { languages } = read('hotstrings.catalog', 'common', 'catalogue', '_index.toml');
	const used = parse(
		usedConfiguration(
			fs.readFileSync(
				repoPaths.abs('ergoptia.windows', '_generated', 'config_template.toml'),
				'utf8'
			)
		)
	);
	for (const stem of languages.french.categories_order)
		assert.equal(used.category_enabled[`french_${stem}`], true, stem);
	assert.deepEqual(
		Object.keys(used.category_enabled).filter((key) => key.startsWith('english_')),
		[]
	);
});

test('only a leading byte-order mark is removed', () => {
	assert.equal(usedConfiguration('\uFEFF[metrics]\nenabled = false'), '[metrics]\nenabled = true');
	assert.equal(usedConfiguration('a\uFEFF'), 'a\uFEFF');
});

test('the used folder holds the configuration and three personal files', (t) => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'used-config-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const windows = path.join(root, 'windows');
	fs.mkdirSync(path.join(windows, '_generated'), { recursive: true });
	fs.writeFileSync(
		path.join(windows, '_generated', 'config_template.toml'),
		'[metrics]\nenabled = false\n'
	);
	const folder = path.join(root, 'deep', 'config');
	writeUsedConfiguration(folder, windows);
	assert.equal(
		fs.readFileSync(path.join(folder, 'autohotkey', 'config.toml'), 'utf8'),
		'[metrics]\nenabled = true\n'
	);
	assert.deepEqual(fs.readdirSync(path.join(folder, 'hotstrings')).sort(), [
		'personal_1.toml',
		'personal_2.toml',
		'personal_3.toml'
	]);
	for (const file of [1, 2, 3])
		assert.equal(
			fs.readFileSync(path.join(folder, 'hotstrings', `personal_${file}.toml`), 'utf8'),
			realisticPersonalHotstrings(file)
		);
});
