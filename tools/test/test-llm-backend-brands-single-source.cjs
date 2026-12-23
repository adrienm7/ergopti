// tools/test/test-llm-backend-brands-single-source.cjs

/**
 * ==============================================================================
 * MODULE: AI Backend Brand Single-Source Guard
 * DESCRIPTION:
 * The brand and emoji of every AI backend live in
 * _shared/ai/data/backends.json. The tray's model button on Windows, macOS
 * and Linux reads "<emoji> <model>" from it, and the model selector page draws
 * the same emoji, injected by the drivers.
 *
 * ROOT CAUSE ENCODED:
 * Each driver typed its own "Ollama 🦙" (five copies on macOS alone), so a new
 * emoji would have reached one tray and not the others. This guard fails when a
 * production file types a brand with its emoji outside the reviewed log-label
 * sites, when a reader stops naming the shared file, when the three caption
 * builders stop putting the emoji first, or when the page hardcodes an emoji.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { appPath } = require('../lib/paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const SP = path.join(ROOT, 'apps', 'ergoptia', 'src');
const brands = JSON.parse(
	fs.readFileSync(appPath('_shared', 'ai', 'data', 'backends.json'), 'utf8')
);

// Log-label sites of the prediction engines: they name the backend in a log
// line, not in the UI, and are compared to the shared file below.
const REVIEWED_LITERAL_SITES = new Set([
	'macos/ai/engine/prediction/engine.lua',
	'windows/ai/engine/prediction/exec.ahk'
]);

const READERS = {
	'macos/ai/ui/menu/backend_labels.lua': 'ai/data/backends.json',
	'windows/ai/engine/settings/models.ahk': 'LLM_GetSharedPath("backends.json")',
	'linux/ai/engine/api/backend_brands.lua': 'ai/data/backends.json'
};

/** Collects the production sources of the three drivers and the shared tree. */
function collect(dir, acc) {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) {
			if (/^(tests|_generated|vendor|node_modules|locales)$/.test(entry.name)) continue;
			collect(full, acc);
		} else if (/\.(lua|ahk|js)$/.test(entry.name)) {
			acc.push(full);
		}
	}
	return acc;
}

const ids = brands.order;
assert.deepEqual(
	[...ids].sort(),
	Object.keys(brands.backends).sort(),
	'backends.json orders exactly the backends it declares'
);
for (const id of ids) {
	const entry = brands.backends[id];
	assert.equal(typeof entry.brand, 'string', `${id} has a brand`);
	assert.equal(typeof entry.emoji, 'string', `${id} has an emoji`);
	assert.ok(['local', 'remote'].includes(entry.kind), `${id} declares its kind`);
}

const literals = ids.map((id) => `${brands.backends[id].brand} ${brands.backends[id].emoji}`);
const offenders = [];
for (const file of collect(SP, [])) {
	const rel = path.relative(SP, file).split(path.sep).join('/');
	if (rel.startsWith('_shared/ui/vendor')) continue;
	const source = fs.readFileSync(file, 'utf8');
	for (const literal of literals) {
		if (!source.includes(literal)) continue;
		if (REVIEWED_LITERAL_SITES.has(rel)) continue;
		// A documentation comment that quotes the label is not a second copy.
		const codeLines = source
			.split(/\r?\n/)
			.filter((line) => line.includes(literal))
			.filter((line) => !/^\s*(--|;|\/\/|\*|\/\*)/.test(line));
		if (codeLines.length > 0) offenders.push(`${rel}: ${literal}`);
	}
}
assert.deepEqual(offenders, [], 'a backend brand and emoji are typed outside backends.json');

for (const rel of REVIEWED_LITERAL_SITES) {
	const source = fs.readFileSync(appPath(rel), 'utf8');
	for (const match of source.matchAll(/"(Ollama|MLX|API) ([^"\s]+)"/g)) {
		const id = Object.keys(brands.backends).find((key) => brands.backends[key].brand === match[1]);
		assert.equal(
			match[2],
			brands.backends[id].emoji,
			`${rel} names ${match[1]} with the shared emoji`
		);
	}
}

for (const [rel, needle] of Object.entries(READERS)) {
	const source = fs.readFileSync(appPath(rel), 'utf8');
	assert.ok(source.includes(needle), `${rel} reads the shared brand file`);
}

// The three button builders put the emoji first, then one space, then the model:
// the two Lua drivers through the shared caption, Windows in its own port.
const shared = fs.readFileSync(appPath('_shared/ai/engine/selector_caption.lua'), 'utf8');
assert.match(shared, /return emoji \.\. " " \.\. model_text/, 'shared Lua button: emoji first');
const mac = fs.readFileSync(appPath(READERS_KEY('macos')), 'utf8');
assert.match(
	mac,
	/return require\("ai\.engine\.selector_caption"\)\.compose\(emoji, model_text\)/,
	'macOS button: the shared caption'
);
const win = fs.readFileSync(appPath('windows/ai/engine/settings/models.ahk'), 'utf8');
assert.match(
	win,
	/return LLM_BackendEmoji\(BackendId\) \. " " \. ModelText/,
	'Windows button: emoji first'
);
const lin = fs.readFileSync(appPath('linux/ai/engine/api/backend_brands.lua'), 'utf8');
assert.match(
	lin,
	/return require\("ai\.engine\.selector_caption"\)\.compose\(M\.emoji\(backend\), model_text\)/,
	'Linux button: the shared caption'
);

// The page draws what the driver injects; it types no emoji of its own.
const page = fs.readFileSync(appPath('_shared/ui/model_browser/script.js'), 'utf8');
for (const id of ids) {
	assert.ok(!page.includes(brands.backends[id].emoji), `the page hardcodes the ${id} emoji`);
}

/** The macOS reader path. */
function READERS_KEY(driver) {
	return Object.keys(READERS).find((rel) => rel.startsWith(driver + '/'));
}

console.log(
	`[OK] backend brands: ${ids.length} backends from backends.json, ${Object.keys(READERS).length} readers, emoji-first buttons.`
);
