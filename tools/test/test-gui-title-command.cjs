// tools/test/test-gui-title-command.cjs

/**
 * ==============================================================================
 * MODULE: Window Title Audit Command
 * DESCRIPTION:
 * What the title audit reads, prints and returns on a planted checkout.
 *
 * ROOT CAUSE ENCODED:
 * A platform folder that yielded no source was audited as a platform without
 * any window: the gate reported no violation and stayed green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const { rel } = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const audit = require('../lint/audit-gui-titles.cjs');

const NAMES = [products.name('lab', 'display')];
const DOUBLE = 'branded input to a prefix-adding wrapper';

/** The command on a planted checkout. */
function command() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'gui-titles-'));
	const plant = (file, text) => {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), text);
	};
	const manifest = `${rel('ergoptia.shared')}/ui/apps.manifest.json`;
	const named = (names) =>
		plant(manifest, JSON.stringify({ window_title: { product_names: names } }));
	const run = () => {
		const lines = [];
		const { log, error } = console;
		console.log = console.error = (line) => lines.push(line);
		try {
			return { status: audit.main(root), lines };
		} finally {
			Object.assign(console, { log, error });
		}
	};
	const summary = (checked, dynamic, violations) =>
		`GUI title audit: ${checked} call sites across Windows/macOS/Linux; ${dynamic} dynamic inputs ` +
		`unresolved; 2 locales; ${violations} violations; 0 non-blocking raw-title review items.`;
	const windows = `${rel('ergoptia.windows')}/a.ahk`;
	const macos = `${rel('ergoptia.macos')}/deep/b.lua`;
	const linux = `${rel('ergoptia.linux')}/c.lua`;
	try {
		named(NAMES);
		const locales = rel('i18n', 'data/locales');
		plant(`${locales}/en.json`, JSON.stringify({ brand: '{@app} - Paths' }));
		plant(`${locales}/fr.json`, JSON.stringify({ brand: 'Chemins' }));
		plant(`${locales}/notes.txt`, 'not a catalogue');
		plant(windows, 'Gui_Create(o, "Paths")\n');
		plant(macos, 'set_title(Name())\n');
		plant(linux, 'window_title("Paths")\n');
		for (const folder of ['tests', 'vendor', '_generated', 'node_modules', '.git'])
			plant(`${rel('ergoptia.windows')}/${folder}/skipped.ahk`, 'Gui_Create(o, "Ergopti")');
		plant(`${rel('ergoptia.macos')}/skipped.txt`, 'window_title("Ergopti")');
		assert.deepEqual(run(), { status: 0, lines: [summary(3, 1, 0)] });

		// Only each driver's own language is read, below its own folder.
		plant(`${rel('ergoptia.windows')}/notes.txt`, 'Gui_Create(o, "Ergopti")');
		plant(`${rel('ergoptia.shared')}/aside.ahk`, 'Gui_Create(o, "Ergopti")');
		plant(`${rel('ergoptia.shared')}/aside.lua`, 'window_title("Ergopti")');
		assert.deepEqual(run(), { status: 0, lines: [summary(3, 1, 0)] });
		plant(`${locales}/fr.json`, JSON.stringify({ brand: 'Ergopti - Chemins' }));
		plant(windows, 'Gui_Create(o, t("brand"))\n');
		assert.equal(run().lines[0], `${windows}:1: Gui_Create: ${DOUBLE} (en:brand, fr:brand).`);
		plant(`${locales}/fr.json`, JSON.stringify({ brand: 'Chemins' }));
		plant(windows, 'Gui_Create(o, t("brand"))\nGui_Create(o, "Ergopti x")\n');
		plant(linux, '\nwindow_title(flag and "Ergopti b" or "Ergopti b")\n');
		const { status, lines } = run();
		assert.equal(status, 1);
		assert.deepEqual(lines, [
			`${windows}:1: Gui_Create: ${DOUBLE} (en:brand).`,
			`${windows}:2: Gui_Create: ${DOUBLE} ("Ergopti x").`,
			`${linux}:2: window_title: ${DOUBLE} ("Ergopti b").`,
			summary(4, 1, 3)
		]);
		// The delegate file is known by its place below the driver folder.
		plant(
			`${rel('ergoptia.windows')}/core/ui/engine/native_dialogs.ahk`,
			'Ui_MsgBox(Text, Title) {\nMsgBox(Text, WindowTitle(Title))\n}\n'
		);
		assert.equal(run().lines.at(-1), summary(6, 2, 3));
		started(root, summary);
		refusals({ root, plant, named, run, manifest, macos });
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** From the command line, on the checkout it is given. */
function started(root, summary) {
	const cli = require.resolve('../lint/audit-gui-titles.cjs');
	const given = spawnSync(process.execPath, [cli, root], { encoding: 'utf8' });
	assert.deepEqual([given.status, given.stdout], [1, `${summary(6, 2, 3)}\n`]);
	const loaded = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(cli)})`], {
		encoding: 'utf8'
	});
	assert.deepEqual([loaded.status, loaded.stdout], [0, '']);
	// Without a checkout it judges its own.
	const own = spawnSync(process.execPath, [cli], { encoding: 'utf8' });
	assert.equal(own.status, 0, own.stderr);
}

/** The manifest it refuses, and a platform it no longer finds. */
function refusals({ root, plant, named, run, manifest, macos }) {
	for (const names of [undefined, 'Ergopti', [''], [1]]) {
		named(names);
		assert.throws(() => audit.productNames(root), {
			name: 'TypeError',
			message: /window_title\.product_names must list non-empty names\.$/
		});
	}
	plant(manifest, '{}');
	assert.throws(() => run(), /must list non-empty names/);
	named([]);
	assert.deepEqual(audit.productNames(root), []);
	assert.throws(() => audit.isBranded('Ergopti', undefined), {
		message: 'isBranded requires the policy product names.'
	});
	// A platform folder without a source has moved: nothing was audited.
	fs.rmSync(path.join(root, macos));
	assert.throws(() => run(), {
		message: `audit-gui-titles: no .lua source under ${rel('ergoptia.macos')}.`
	});
}

command();
console.log('window title audit command: ok');
