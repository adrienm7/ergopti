// tools/test/test-ledger-row-format.cjs

/**
 * ==============================================================================
 * MODULE: Ledger Row Format Gate
 * DESCRIPTION:
 * Pins the single source of the typing ledger's row rule. The generated Lua and
 * AHK tables match ledger_rows.json, every boundary marker is a marker of the
 * shared token list, the corpus follows the catalog's format, and each driver's
 * keystroke metadata writer names only keys of the compact schema. The Lua and
 * AHK suites replay ledger_row_vectors.json on the rule itself.
 * ==============================================================================
 */
'use strict';

const assert = require('assert');
const { spawnSync } = require('child_process');
const fs = require('fs');
const path = require('path');
const repoPaths = require('../lib/repo-paths.cjs');
const { TREES_REL } = require('../lib/paths.cjs');

const APP = path.join(repoPaths.REPO_ROOT, TREES_REL);
const read = (relative) => fs.readFileSync(path.join(APP, relative), 'utf8');

const catalog = JSON.parse(
	fs.readFileSync(repoPaths.abs('metrics', 'catalog', 'common', 'ledger_rows.json'), 'utf8')
);
const tokens = JSON.parse(read('_shared/metrics/data/keystats_tokens.json'));
const vectors = JSON.parse(read('_shared/tests/corpus/keystats/ledger_row_vectors.json'));
const metaKeys = new Set(Object.keys(catalog.meta_keys));

const codegen = spawnSync(
	process.execPath,
	[repoPaths.abs('tools.codegen', 'metrics/codegen-ledger-rows.cjs'), '--check'],
	{
		encoding: 'utf8'
	}
);
assert.strictEqual(codegen.status, 0, `generated ledger row data is stale: ${codegen.stderr}`);

assert.strictEqual(
	vectors.format_version,
	catalog.format_version,
	'the corpus follows the catalog format'
);
// The header of data.sql and the store it is replayed into state one version.
const schema = fs.readFileSync(
	repoPaths.abs('metrics', 'catalog', 'common', 'db', 'schema.sql'),
	'utf8'
);
assert.strictEqual(
	/\('schema_version',\s*'(\d+)'\)/.exec(schema)?.[1],
	String(catalog.ledger_version),
	'schema.sql seeds the ledger version of ledger_rows.json'
);
const markers = new Set(tokens.markers);
for (const marker of [...catalog.boundary_markers, ...Object.values(catalog.control_tokens)])
	assert.ok(markers.has(marker), `${marker} must be a marker of keystats_tokens.json`);

/**
 * Collects the metadata keys one source writes, by the pattern its driver uses.
 * @param {string} relative Driver source path under {ergoptia}.
 * @param {RegExp} pattern Global pattern whose first group is a key.
 * @returns {string[]} The keys found.
 */
function writtenKeys(relative, pattern) {
	return [...read(relative).matchAll(pattern)].flatMap((match) =>
		match[1].includes('=')
			? [...match[1].matchAll(/\b([a-z]+)\s*=/g)].map((key) => key[1])
			: [match[1]]
	);
}

const writers = [
	// Windows: meta := Map("kc", …, "sk", …) and meta["s"] := 1.
	['windows/metrics/engine/capture/hook.ahk', /\bmeta\["([a-z]+)"\]\s*:=/g],
	['windows/metrics/engine/capture/hook.ahk', /\bmeta := Map\("([a-z]+)"/g],
	// macOS: the table handed to RowFormat.compact_meta.
	['macos/metrics/engine/init.lua', /RowFormat\.compact_meta\(\{([^}]*)\}/g],
	// Linux: meta.sk = … on the physical keystroke.
	['linux/metrics/engine/keystats.lua', /\bmeta\.([a-z]+)\s*=/g]
];
for (const [relative, pattern] of writers) {
	const keys = writtenKeys(relative, pattern);
	assert.ok(keys.length > 0, `${relative} must still write keystroke metadata the gate can read`);
	for (const key of keys)
		assert.ok(metaKeys.has(key), `${relative} writes "${key}", outside the compact schema`);
}

// The format 1 macOS fields must not come back on any driver.
for (const relative of ['macos/metrics/engine/init.lua', 'linux/metrics/engine/keystats.lua']) {
	assert.ok(
		!/\bdk\s*=\s*false\b|\bcp\s*=\s*false\b/.test(read(relative)),
		`${relative} writes a format 1 flag`
	);
}

console.log('[OK] The ledger row rule has one source and every driver writes its compact schema.');
