// tools/test/test-site-hotstring-overlays.cjs

/**
 * ==============================================================================
 * MODULE: Site Hotstring Overlays From The Catalogue
 * DESCRIPTION:
 * The plus variant's « Virgule » and « Suffixes (À) » layers on the site are
 * read from the Ergopti layout extension's hotstring files (TODO, site
 * keyboards), not typed by hand. Runs the site's derivation on the real
 * .keylayout and hotstring files, then on planted drift.
 *
 * FEATURES & RATIONALE:
 * 1. Every two-key comma and À hotstring whose end a key types alone shows on
 *    that key, so the overlays hold exactly what the files say.
 * 2. A changed output reaches the overlay.
 * 3. An unreachable trigger with an output of its own, two outputs for one
 *    trigger and an empty overlay throw.
 * 4. The site offers both layers with their locale names, in all 21 locales.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { parse: parseToml } = require('smol-toml');
const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const SITE_LIB = path.join(ROOT, repoPaths.rel('site.lib'));
const REGISTRY = path.join(ROOT, repoPaths.rel('layouts.registry'));
const LOCALES = path.join(
	ROOT,
	repoPaths.rel('ergoptia.shared'),
	'core',
	'i18n',
	'data',
	'locales'
);

async function main() {
	const overlays = await import(
		pathToFileURL(path.join(SITE_LIB, 'keyboard', 'hotstringOverlays.js')).href
	);
	const { parseKeylayout } = await import('@ergopti/keyviz');
	const index = JSON.parse(fs.readFileSync(path.join(REGISTRY, 'index.json'), 'utf8'));
	const ergopti = index.layouts.find((entry) => entry.id === 'ergopti');
	const plusEntry = index.layouts.find(
		(entry) => ergopti.variants.includes(entry.id) && entry.geometry === ergopti.geometry
	);
	assert.ok(plusEntry, 'Ergopti has a plus variant of its geometry');
	const model = parseKeylayout(fs.readFileSync(path.join(REGISTRY, plusEntry.file), 'utf8'), {
		convention: plusEntry.keycode_convention
	});
	const extension = path.join(REGISTRY, path.dirname(ergopti.file));
	const bindings = overlays.extensionBindings(
		fs.readFileSync(path.join(extension, 'manifest.toml'), 'utf8')
	);
	const files = Object.fromEntries(
		bindings.map((id) => [
			id,
			fs.readFileSync(path.join(extension, 'hotstrings', `${id}.toml`), 'utf8')
		])
	);
	const derived = overlays.hotstringOverlayKeys(model, files);

	// 1. Each reachable two-key trigger shows its output on the key that ends it.
	const codeOf = new Map();
	for (const [code, cells] of Object.entries(model.keys))
		if (cells.base?.kind === 'text' && !codeOf.has(cells.base.text))
			codeOf.set(cells.base.text, code);
	for (const [id, { code }] of Object.entries(overlays.HOTSTRING_OVERLAYS)) {
		const opener = model.keys[code].base.text;
		let expected = 0;
		for (const [file, toml] of Object.entries(files))
			for (const [section, tables] of Object.entries(parseToml(toml))) {
				if (section.startsWith('_')) continue;
				for (const table of tables)
					for (const [trigger, entry] of Object.entries(table)) {
						const chars = Array.from(trigger);
						if (chars.length !== 2 || chars[0] !== opener || !codeOf.has(chars[1])) continue;
						expected += 1;
						assert.equal(
							derived[id][codeOf.get(chars[1])]?.symbol,
							entry.output,
							`${file}: ${trigger} shows ${entry.output} on the ${id} layer`
						);
					}
			}
		assert.ok(expected > 0, `the ${id} layer reads hotstrings`);
		assert.equal(
			Object.keys(derived[id]).length,
			expected,
			`the ${id} layer shows only its hotstrings`
		);
	}

	// 2. A changed output reaches the overlay.
	const [file, toml] = Object.entries(files).find(([, text]) =>
		text.includes('"àa" = { output = "aire"')
	);
	const changed = {
		...files,
		[file]: toml.replace('"àa" = { output = "aire"', '"àa" = { output = "planted"')
	};
	assert.equal(
		overlays.hotstringOverlayKeys(model, changed).suffixes_a[codeOf.get('a')].symbol,
		'planted'
	);

	// 3. Drift throws.
	const planted = (line) => ({ ...files, planted: `[[planted]]\n${line}\n` });
	assert.throws(
		() => overlays.hotstringOverlayKeys(model, planted('"àÿ" = { output = "unique" }')),
		/no key of the plus layout types/
	);
	assert.throws(
		() => overlays.hotstringOverlayKeys(model, planted('"àa" = { output = "other" }')),
		/two outputs/
	);
	assert.throws(
		() => overlays.hotstringOverlayKeys(model, { only: '[[x]]\n"zz" = { output = "y" }\n' }),
		/has no hotstring/
	);
	assert.throws(() => overlays.extensionBindings('[extension]\nid = "x"\n'), /binds no hotstring/);

	// 4. Both layers are offered and named in every locale.
	const site = fs.readFileSync(path.join(SITE_LIB, 'keyboard', 'siteKeyboard.js'), 'utf8');
	assert.ok(
		/HOTSTRING_LAYERS\)\s*choices\.push/.test(site),
		'the layer select offers the hotstring layers'
	);
	for (const name of fs.readdirSync(LOCALES).filter((entry) => entry.endsWith('.json'))) {
		const locale = JSON.parse(fs.readFileSync(path.join(LOCALES, name), 'utf8'));
		for (const id of Object.keys(overlays.HOTSTRING_OVERLAYS))
			assert.equal(typeof locale[`keyviz.layer.${id}`], 'string', `${name} names the ${id} layer`);
	}

	console.log('OK site hotstring overlays come from the layout extension hotstrings');
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
