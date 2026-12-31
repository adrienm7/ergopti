// tools/test/tools-codegen/h-l/linux-menu-icons.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Tray Menu Row Icon Generator Tests
 * DESCRIPTION:
 * Runs a copy of codegen-linux-menu-icons.cjs with the real rasteriser on
 * fixture flags and app drawings: what is copied, rendered, kept, removed, and
 * what --check refuses without touching anything.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');
const { makeTree, REPO } = require('../helpers/script-tree-site.cjs');

const repoPaths = require(path.join(REPO, `${repoPath('{tools.lib}')}/repo-paths.cjs`));
const SCRIPT = `${repoPath('{tools.codegen}')}/menu/codegen-linux-menu-icons.cjs`;
const FLAGS = repoPaths.rel('site_img', 'flags');
const LOCALES = `${repoPath('{i18n}')}/data/locales`;
const OUT = `${repoPath('{ergoptia.shared}')}/menu/_generated/row_icons`;

// ==========================
// ==========================
// ======= 1/ Fixture =======
// ==========================
// ==========================

// Opaque and solid, so a decoded pixel is known exactly.
const SVG =
	'<svg xmlns="http://www.w3.org/2000/svg" width="128" height="64"><rect width="128" height="64" fill="#646464"/></svg>';

// The bundled apps come from the Windows generator, replaced here by two rows.
const APPS_STUB = `'use strict';
const path = require('node:path');
exports.appIcons = () => ['app-one', 'app-two'].map((id) => ({
	id,
	svg: path.join(__dirname, '..', '..', '..', 'svg', id + '.svg'),
	output: 'unused'
}));
`;

function tree(t) {
	const repo = makeTree(t, [SCRIPT, `${repoPath('{tools.lib}')}/repo-paths.cjs`], {
		[`${repoPath('{tools.codegen}')}/app/codegen-windows-app-icons.cjs`]: APPS_STUB,
		'svg/app-one.svg': SVG,
		'svg/app-two.svg': SVG,
		[`${LOCALES}/fr.json`]: {},
		[`${LOCALES}/de.json`]: {},
		[`${LOCALES}/README.md`]: 'not a locale',
		[`${FLAGS}/fr.png`]: 'french bytes',
		[`${FLAGS}/de.png`]: 'german bytes',
		[`${FLAGS}/xx.png`]: 'no locale'
	});
	return repo;
}

const EXPECTED = [
	`${OUT}/flags/de.png`,
	`${OUT}/flags/fr.png`,
	`${OUT}/apps/app-one.png`,
	`${OUT}/apps/app-two.png`
];

/** Every file below the output folder. */
function written(repo) {
	if (!repo.exists(OUT)) return [];
	return fs
		.readdirSync(repo.at(OUT), { recursive: true, withFileTypes: true })
		.filter((e) => e.isFile())
		.map((e) => path.relative(repo.root, path.join(e.parentPath, e.name)))
		.sort();
}

/** Decodes an output to raw RGBA with its size. */
async function decode(repo, rel) {
	const { data, info } = await sharp(fs.readFileSync(repo.at(rel)))
		.ensureAlpha()
		.raw()
		.toBuffer({ resolveWithObject: true });
	return { data, width: info.width, height: info.height };
}

/** Replaces an output by its own picture with the first channel moved. */
async function shift(repo, rel, delta) {
	const { data, width, height } = await decode(repo, rel);
	data[0] += delta;
	// Another compression level, so an untouched file is told from a rewritten one.
	const png = await sharp(data, { raw: { width, height, channels: 4 } })
		.png({ compressionLevel: 0 })
		.toBuffer();
	fs.writeFileSync(repo.at(rel), png);
	return png;
}

// =============================
// =============================
// ======= 2/ Generation =======
// =============================
// =============================

test('outputs() lists one flag per locale and one icon per app', (t) => {
	const repo = tree(t);
	const generator = require(repo.at(SCRIPT));
	assert.equal(generator.APP_ICON_SIZE, 32);
	assert.deepEqual(generator.outputs(), EXPECTED);
	assert.deepEqual(written(repo), []);
});

test('a run copies the flags byte for byte and renders 32 px RGBA icons', async (t) => {
	const repo = tree(t);
	const result = repo.ok(SCRIPT);
	assert.deepEqual(written(repo), [...EXPECTED].sort());
	assert.equal(repo.read(`${OUT}/flags/fr.png`), 'french bytes');
	assert.equal(repo.read(`${OUT}/flags/de.png`), 'german bytes');
	for (const rel of EXPECTED.slice(2)) {
		const meta = await sharp(fs.readFileSync(repo.at(rel))).metadata();
		assert.deepEqual([meta.format, meta.width, meta.height, meta.channels], ['png', 32, 32, 4]);
		const { data } = await decode(repo, rel);
		// "fill" stretches the 2:1 drawing over the whole square.
		assert.deepEqual([...data.subarray(0, 4)], [100, 100, 100, 255]);
		assert.deepEqual([...data.subarray(-4)], [100, 100, 100, 255]);
	}
	for (const rel of EXPECTED) assert.ok(result.stdout.includes(`[OK] Generated ${rel}.\n`), rel);
	assert.match(result.stdout, /\[OK\] Linux tray menu row icons are current\./);
});

test('a second run and --check touch nothing and report only that all is current', (t) => {
	const repo = tree(t);
	repo.ok(SCRIPT);
	for (const args of [[], ['--check']]) {
		const result = repo.ok(SCRIPT, args);
		assert.equal(result.stdout, '[OK] Linux tray menu row icons are current.\n');
		assert.equal(result.stderr, '');
	}
});

test('a picture within two levels per channel is kept, beyond it is rewritten', async (t) => {
	const repo = tree(t);
	repo.ok(SCRIPT);
	const rel = EXPECTED[2];
	for (const delta of [2, -2]) {
		repo.ok(SCRIPT);
		const png = await shift(repo, rel, delta);
		repo.ok(SCRIPT, ['--check']);
		repo.ok(SCRIPT);
		assert.ok(fs.readFileSync(repo.at(rel)).equals(png), `${delta} must be kept`);
		fs.rmSync(repo.at(rel));
	}
	for (const delta of [3, -3]) {
		repo.ok(SCRIPT);
		await shift(repo, rel, delta);
		repo.refuses(SCRIPT, /apps\/app-one\.png is stale/, ['--check']);
		repo.ok(SCRIPT);
		assert.equal((await decode(repo, rel)).data[0], 100, `${delta} must be rewritten`);
	}
});

test('an icon of another size is rewritten', async (t) => {
	const repo = tree(t);
	repo.ok(SCRIPT);
	const rel = EXPECTED[3];
	const small = await sharp(fs.readFileSync(repo.at(rel)))
		.resize(16, 16)
		.png()
		.toBuffer();
	fs.writeFileSync(repo.at(rel), small);
	repo.ok(SCRIPT);
	assert.equal((await decode(repo, rel)).width, 32);
});

test('a changed flag is copied again and a stray file is removed', (t) => {
	const repo = tree(t);
	repo.ok(SCRIPT);
	repo.write(`${FLAGS}/fr.png`, 'new bytes');
	repo.write(`${OUT}/flags/old.png`, 'x');
	repo.write(`${OUT}/apps/gone.png`, 'x');
	const result = repo.ok(SCRIPT);
	assert.equal(repo.read(`${OUT}/flags/fr.png`), 'new bytes');
	assert.deepEqual(written(repo), [...EXPECTED].sort());
	assert.ok(result.stdout.includes(`[OK] Removed ${OUT}/flags/old.png.\n`));
	assert.ok(result.stdout.includes(`[OK] Removed ${OUT}/apps/gone.png.\n`));
});

// ===========================
// ===========================
// ======= 3/ Refusals =======
// ===========================
// ===========================

test('--check names every stale, missing and stray file and changes nothing', (t) => {
	const repo = tree(t);
	repo.ok(SCRIPT);
	repo.write(`${FLAGS}/fr.png`, 'new bytes');
	fs.rmSync(repo.at(`${OUT}/apps/app-two.png`));
	repo.write(`${OUT}/apps/gone.png`, 'x');
	const before = written(repo);
	const result = repo.run(SCRIPT, ['--check']);
	assert.equal(result.status, 1);
	const hint = `; run node ${repoPath('{tools.codegen}')}/menu/codegen-linux-menu-icons.cjs`;
	assert.deepEqual(result.stderr.trim().split('\n'), [
		`[ERROR] ${OUT}/flags/fr.png is stale${hint}`,
		`[ERROR] ${OUT}/apps/app-two.png is stale${hint}`,
		`[ERROR] ${OUT}/apps/gone.png is stray${hint}`
	]);
	assert.equal(result.stdout, '');
	assert.deepEqual(written(repo), before);
	assert.equal(repo.read(`${OUT}/flags/fr.png`), 'french bytes');
});

test('--check on a tree never generated writes nothing', (t) => {
	const repo = tree(t);
	repo.refuses(SCRIPT, /flags\/de\.png is stale/, ['--check']);
	assert.deepEqual(written(repo), []);
});

test('a locale without a flag stops the run', (t) => {
	const repo = tree(t);
	repo.write(`${LOCALES}/it.json`, {});
	const result = repo.refuses(SCRIPT, /^\[ERROR\] locale 'it' has no flag at .*flags\/it\.png/);
	assert.equal(result.status, 1);
	assert.deepEqual(written(repo), []);
});
