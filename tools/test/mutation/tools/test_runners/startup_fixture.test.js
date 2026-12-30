// tools/test/mutation/tools/test_runners/startup_fixture.test.js

/**
 * ==============================================================================
 * MODULE: The Private Copy A Started Driver Runs From
 * DESCRIPTION:
 * What of the Windows driver is copied and what is only linked, how the links are
 * removed before anything is deleted, and the personal files the copy boots with.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, tool } from '../lib/load-source.js';

const require = createRequire(import.meta.url);
const { parse } = require('smol-toml');
const SCRIPT = tool('test', 'lib', 'ahk-startup-fixture.cjs');
const SHARED = repoPaths.rel('ergoptia.shared');
const DRIVER = repoPaths.rel('ergoptia.windows');

const fixture = (fakes = {}) => load(SCRIPT, { fakes: { fs: { ...fs, ...fakes } } }).exports;

/** A small checkout with a driver and the trees beside it, and an empty container. */
function checkout(t) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-startup-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const write = (name, text = name) => {
		fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
		fs.writeFileSync(path.join(root, name), text);
	};
	for (const name of [
		'main.ahk',
		'tests/run_all.ahk',
		'testsuite/kept.ahk',
		'ui/tests/kept.ahk',
		'.ergopti_cache/x',
		'ui/.ergopti_kept'
	])
		write(`repo/${DRIVER}/${name}`);
	write(`repo/${SHARED}/data.toml`);
	for (const id of ['layouts', 'site_img']) write(`repo/${repoPaths.rel(id)}/x`);
	const container = path.join(root, 'container');
	fs.mkdirSync(container);
	return { container, driver: path.join(root, 'repo', DRIVER), root };
}

const isLink = (file) => fs.lstatSync(file).isSymbolicLink();

test('the driver is copied without its tests, the trees beside it are linked', (t) => {
	const { container, driver } = checkout(t);
	const links = [];
	const { createStartupCodeFixture } = fixture({
		symlinkSync(...given) {
			links.push(given[2]);
			fs.symlinkSync(...given);
		}
	});
	const made = createStartupCodeFixture(container, driver);
	assert.equal(made.windows, path.join(container, DRIVER));
	assert.deepEqual(
		fs
			.readdirSync(made.windows, { recursive: true })
			.map((name) => name.split(path.sep).join('/'))
			.sort(),
		[
			'main.ahk',
			'testsuite',
			'testsuite/kept.ahk',
			'ui',
			'ui/.ergopti_kept',
			'ui/tests',
			'ui/tests/kept.ahk'
		]
	);
	const linked = [SHARED, repoPaths.rel('layouts'), repoPaths.rel('site_img')].map((name) =>
		path.join(container, name)
	);
	assert.ok(linked.every((file) => isLink(file) && fs.readdirSync(file).length === 1));
	assert.deepEqual(links, Array(3).fill('junction'));
	assert.deepEqual(
		fs.readFileSync(path.join(container, repoPaths.MANIFEST_REL)),
		fs.readFileSync(path.join(repoPaths.REPO_ROOT, repoPaths.MANIFEST_REL))
	);
	made.close();
	assert.ok(linked.every((file) => !fs.existsSync(file)));
	assert.ok(fs.existsSync(path.join(driver, '../common/data.toml')), 'what was linked is kept');
	const again = createStartupCodeFixture(container, driver);
	assert.ok(linked.every(isLink), 'the same container may be filled again');
	again.close();
});

test('a driver that boots twice has its own shared tree, never removed as a link', (t) => {
	const { container, driver } = checkout(t);
	const made = fixture().createStartupCodeFixture(container, driver, { ownShared: true });
	const shared = path.join(container, SHARED);
	assert.equal(isLink(shared), false);
	assert.equal(isLink(path.join(container, repoPaths.rel('layouts'))), true);
	made.close();
	assert.deepEqual(fs.readdirSync(shared), ['data.toml']);
});

test('a link that cannot be made takes back those that were', (t) => {
	const { container, driver } = checkout(t);
	const { createStartupCodeFixture } = fixture({
		symlinkSync(source, destination, kind) {
			if (destination.endsWith(repoPaths.rel('site_img'))) throw new Error('EPERM');
			fs.symlinkSync(source, destination, kind);
		}
	});
	assert.throws(() => createStartupCodeFixture(container, driver), /EPERM/);
	for (const name of [SHARED, repoPaths.rel('layouts')])
		assert.equal(fs.existsSync(path.join(container, name)), false);
});

test('a link that became a folder is not removed', (t) => {
	const { container, driver } = checkout(t);
	const made = fixture().createStartupCodeFixture(container, driver);
	const shared = path.join(container, SHARED);
	fs.unlinkSync(shared);
	fs.mkdirSync(shared);
	assert.throws(() => made.close(), {
		message: 'The private dependency junction changed identity.'
	});
	assert.ok(fs.existsSync(shared));
});

test('the copy includes the personal file its boot will own', (t) => {
	const { root } = checkout(t);
	fs.mkdirSync(path.join(root, '_generated'));
	fixture().prepareStartupPersonalInclude(root, '/config');
	assert.equal(
		fs.readFileSync(path.join(root, '_generated/personal_shortcuts.ahk'), 'utf8'),
		`\uFEFF; Private startup fixture forwarding include.\n#Include *i ${path.join('/config', 'autohotkey/personal_shortcuts.ahk')}\n`
	);
});

test('a personal hotstrings file is a whole one of five sections', () => {
	const whole = parse(fixture().realisticPersonalHotstrings(7));
	const { _meta, ...sections } = JSON.parse(JSON.stringify(whole));
	const names = ['autocorrection', 'code', 'email', 'vocabulary', 'test'];
	assert.deepEqual(_meta, {
		description: 'Personal 7',
		sections_order: names,
		sections: Object.fromEntries(names.map((name) => [name, `Section ${name}`]))
	});
	assert.deepEqual(Object.keys(sections), names);
	for (const [name, [entries]] of Object.entries(sections)) {
		assert.deepEqual(
			Object.keys(entries),
			Array.from({ length: 53 }, (_, at) => `p7${name.slice(0, 3)}${at}`)
		);
		assert.deepEqual(entries[`p7${name.slice(0, 3)}52`], {
			output: `Personal output 7 ${name} 52`,
			is_word: true,
			auto_expand: false,
			is_case_sensitive: true,
			final_result: false
		});
	}
});

test('a fixture is removed however long its files stay open', () => {
	assert.deepEqual(fixture().STARTUP_SCRATCH_REMOVAL, {
		recursive: true,
		force: true,
		maxRetries: 12,
		retryDelay: 100
	});
});
