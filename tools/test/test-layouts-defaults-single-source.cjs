// tools/test/test-layouts-defaults-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Layout Registry Location Single Source
 * DESCRIPTION:
 * Pins where every driver downloads keyboard layouts from to one file,
 * common/layouts/data/defaults.json, and that file to the real repository
 * folder the index is committed in.
 *
 * WHY:
 * The registry URL is built from four facts (owner, repo, branch, folder). A
 * driver that retypes any of them keeps working until the folder moves or the
 * repository is renamed, then downloads a 404 on one OS only. So:
 *   1. the declared folder must exist and hold the declared index file;
 *   2. the URL template must take owner/repo from the updater defaults (the
 *      repository's one owner/repo source) instead of repeating them;
 *   3. no driver source outside tests may spell the raw-content host or the
 *      folder path, and each registry client must read defaults.json.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');
const os = require('os');
const { spawnSync } = require('child_process');
const { bashExecutable, bashPath } = require('../lib/host/git-bash.cjs');
const { scriptTokens } = require('../lib/drivers/script-source.cjs');
const { appPath } = require('../lib/paths.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const DEFAULTS_PATH = appPath('common', 'layouts', 'data', 'defaults.json');
const UPDATER_DEFAULTS_PATH = appPath('common', 'updater', 'data', 'defaults.json');

let failures = 0;

function check(name, fn) {
	try {
		fn();
		console.log(`  ok   ${name}`);
	} catch (err) {
		failures += 1;
		console.error(`  FAIL ${name}\n       ${err.message}`);
	}
}

// Registered generator outputs project the manifests (the repository paths
// table names the registry folder because the paths manifest defines it). A mounted
// copy of a package's source is authored code, and stands for it in the driver.
const MOUNTED = new Set(require('../build/build-module-mounts.cjs').mountOutputs('sources'));
const GENERATED = new Set(
	require('../build/generators.cjs')
		.allOutputs()
		.filter((rel) => !MOUNTED.has(rel))
		.map((rel) => path.join(require('#paths').REPO_ROOT, rel))
);

/** Lists driver sources, skipping tests, vendored code and generated output. */
function driverSources(dir, extensions, out = []) {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
		if (['tests', 'vendor', 'node_modules', '_generated', 'build'].includes(entry.name)) continue;
		const full = path.join(dir, entry.name);
		if (entry.isDirectory()) driverSources(full, extensions, out);
		else if (extensions.includes(path.extname(entry.name)) && !GENERATED.has(full)) out.push(full);
	}
	return out;
}

/** Drops comments so an explanatory note cannot hide or fake a literal. */
function stripComments(source, extension) {
	if (extension === '.ahk') {
		return source
			.replace(/\/\*[\s\S]*?\*\//g, '')
			.split('\n')
			.map((line) => line.replace(/(^|\s);.*$/, '$1'))
			.join('\n');
	}
	return source.replace(/--\[\[[\s\S]*?\]\]/g, '').replace(/--.*$/gm, '');
}

const defaults = JSON.parse(fs.readFileSync(DEFAULTS_PATH, 'utf8'));
const registry = defaults.registry;
const updater = JSON.parse(fs.readFileSync(UPDATER_DEFAULTS_PATH, 'utf8'));

console.log('Layout registry location single source');

check(
	'the source census retains authored clients and excludes generated bundle inventories',
	() => {
		const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-layout-source-census-'));
		assert.ok(path.resolve(fixture).startsWith(path.resolve(os.tmpdir()) + path.sep));
		try {
			const authored = path.join(fixture, 'infra', 'registry_client.ahk');
			const inventory = path.join(fixture, 'build', 'bundle_inventory.ahk');
			fs.mkdirSync(path.dirname(authored), { recursive: true });
			fs.mkdirSync(path.dirname(inventory), { recursive: true });
			fs.writeFileSync(
				authored,
				'\uFEFF; infra/registry_client.ahk\nRegistryClient() => "authored"\n'
			);
			fs.writeFileSync(
				inventory,
				'\uFEFF; Generated asset path data.\nInventory() => ["' + registry.folder + '"]\n'
			);
			assert.deepStrictEqual(driverSources(fixture, ['.ahk']), [authored]);
		} finally {
			fs.rmSync(fixture, { recursive: true, force: true });
		}
	}
);

check('the declared folder exists and holds the declared index', () => {
	const folder = path.join(ROOT, ...registry.folder.split('/'));
	assert.ok(fs.statSync(folder).isDirectory(), `${registry.folder} is not a folder`);
	assert.ok(
		fs.existsSync(path.join(folder, registry.index_file)),
		`${registry.index_file} is missing`
	);
});

check('the URL template takes every part from a placeholder', () => {
	for (const part of ['{owner}', '{repo}', '{branch}', '{folder}', '{path}']) {
		assert.ok(registry.raw_url_template.includes(part), `raw_url_template lacks ${part}`);
	}
	assert.ok(
		registry.raw_url_template.startsWith('https://'),
		'the registry must be fetched over HTTPS'
	);
	// The URL is built from the template and the fields it names; none of them
	// may carry owner or repo itself. Other values may coincide with the repo
	// name (the Ergopti family is called ergopti) without locating anything.
	for (const key of ['owner', 'repo', 'github']) {
		assert.ok(!(key in registry), `registry.${key} repeats the updater defaults`);
	}
	for (const key of ['raw_url_template', 'folder', 'branch', 'index_file']) {
		for (const part of [updater.github.owner, updater.github.repo]) {
			assert.ok(
				!registry[key].split(/[/{}.]/).includes(part),
				`registry.${key} spells ${part} instead of reading it from the updater defaults`
			);
		}
	}
});

check('the scalars are positive and the branch is a plain name', () => {
	assert.ok(Number.isInteger(registry.download_timeout_sec) && registry.download_timeout_sec > 0);
	assert.ok(Number.isInteger(registry.max_file_bytes) && registry.max_file_bytes > 0);
	assert.match(registry.branch, /^[A-Za-z0-9._-]+$/);
	// A folder name inside the configuration folder, never a path out of it.
	assert.match(registry.local_folder, /^[A-Za-z0-9_-]+$/);
});

check('no driver source spells the registry host or folder', () => {
	const files = [
		...driverSources(appPath('windows'), ['.ahk']),
		...driverSources(appPath('macos'), ['.lua']),
		...driverSources(appPath('linux'), ['.lua']),
		...driverSources(appPath('common'), ['.lua'])
	];
	assert.ok(files.length > 300, `scanned only ${files.length} driver files`);
	const offenders = [];
	for (const file of files) {
		const code = stripComments(fs.readFileSync(file, 'utf8'), path.extname(file));
		if (code.includes('raw.githubusercontent.com') || code.includes(registry.folder)) {
			offenders.push(path.relative(ROOT, file));
		}
	}
	assert.deepStrictEqual(offenders, [], 'these files retype the registry location');
});

/** Distinguishes a direct metadata lookup from a registry settings/client import. */
function usesRegistrySettings(source) {
	const tokens = scriptTokens(source, '.lua');
	for (let at = 0; at < tokens.length; at++) {
		if (tokens[at].kind !== 'identifier' || tokens[at].value !== 'require') continue;
		const parenthesized = tokens[at + 1]?.value === '(';
		const argument = tokens[at + (parenthesized ? 2 : 1)];
		if (argument?.kind !== 'string' || argument.value !== 'layouts.engine.registry.registry_core')
			continue;
		// Only the exact direct parenthesized metadata call is exempt; Lua import sugar stays a client.
		if (!parenthesized || tokens[at + 3]?.value !== ')') return true;
		const metadataOnly =
			tokens[at + 4]?.value === '.' &&
			tokens[at + 5]?.value === 'find_entry' &&
			tokens[at + 6]?.value === '(';
		if (!metadataOnly) return true;
	}
	return false;
}

check('registry metadata lookup does not become a URL settings client', () => {
	for (const source of [
		'local Registry = require("layouts.engine.registry.registry_core")',
		"local Registry = require 'layouts.engine.registry.registry_core'",
		'local Registry = require [[layouts.engine.registry.registry_core]]',
		'return require("layouts.engine.registry.registry_core").unknown(index)',
		'return (require("layouts.engine.registry.registry_core")).find_entry(index, id)',
		'local find = require("layouts.engine.registry.registry_core").find_entry; return find(index, id)',
		'local entry = require("layouts.engine.registry.registry_core").find_entry(index, id); return require("layouts.engine.registry.registry_core").unknown(entry)',
		'return require("layouts.engine.registry.registry_core", extra).find_entry(index, id)',
		"return require 'layouts.engine.registry.registry_core'",
		'return require [[layouts.engine.registry.registry_core]]',
		'return require("layouts.engine.registry.registry_core").resolve(layouts, updater)',
		'return require("layouts.engine.registry.registry_core").url(settings, file)',
		'return require("layouts.engine.registry.registry_core").find_entry',
		'local entry = require("layouts.engine.registry.registry_core").find_entry(index, id); local Registry = require("layouts.engine.registry.registry_core")'
	])
		assert.equal(usesRegistrySettings(source), true, source);
	for (const source of [
		'return require("layouts.engine.registry.registry_core").find_entry(index, id)',
		"return require ( 'layouts.engine.registry.registry_core' ) . find_entry ( index, id )",
		'-- require("layouts.engine.registry.registry_core")\nreturn entry',
		'return [[require("layouts.engine.registry.registry_core")]]'
	])
		assert.equal(usesRegistrySettings(source), false, source);
});

// The Lua drivers share one registry client, which receives the decoded
// defaults; each driver settings constructor reads the two files itself.
const SHARED_LUA_CLIENT = appPath('common', 'layouts', 'engine', 'registry', 'registry_core.lua');

/** Finds settings constructors through their real module binding, not pure lookups. */
function constructsLuaRegistrySettings(source) {
	const tokens = scriptTokens(source, '.lua');
	const owners = new Set();
	const closes = new Map(),
		stack = [];
	for (let at = 0; at < tokens.length; at++) {
		if (tokens[at].kind !== 'symbol') continue;
		if (tokens[at].value === '(') stack.push(at);
		else if (tokens[at].value === ')' && stack.length) {
			const open = stack.pop();
			closes.set(open, at);
		}
	}
	const envelope = (start, end) => {
		while (tokens[start - 1]?.value === '(' && closes.get(start - 1) === end + 1) {
			start--;
			end++;
		}
		return [start, end];
	};
	const assigns = (start) =>
		tokens[start - 1]?.value === '=' && tokens[start - 2]?.kind === 'identifier'
			? tokens[start - 2].value
			: null;
	const resolves = (end) =>
		(tokens[end + 1]?.value === '.' && tokens[end + 2]?.value === 'resolve') ||
		(tokens[end + 1]?.value === '[' &&
			tokens[end + 2]?.kind === 'string' &&
			tokens[end + 2].value === 'resolve' &&
			tokens[end + 3]?.value === ']');
	for (let at = 0; at < tokens.length; at++) {
		if (
			tokens[at].value !== 'require' ||
			tokens[at + 1]?.value !== '(' ||
			tokens[at + 2]?.kind !== 'string' ||
			tokens[at + 2].value !== 'layouts.engine.registry.registry_core' ||
			tokens[at + 3]?.value !== ')'
		)
			continue;
		const [start, end] = envelope(at, at + 3);
		const owner = assigns(start);
		if (owner) owners.add(owner);
		if (resolves(end)) return true;
	}
	// Conservatively follow simple aliases; rebinding cannot erase an earlier
	// settings owner from this source guard's necessary-defaults contract.
	let previous;
	do {
		previous = owners.size;
		for (let at = 0; at < tokens.length; at++) {
			if (tokens[at].kind !== 'identifier' || !owners.has(tokens[at].value)) continue;
			const [start, end] = envelope(at, at);
			if (resolves(end)) return true;
			const owner = assigns(start);
			if (owner) owners.add(owner);
		}
	} while (owners.size !== previous);
	return false;
}

/** A settings constructor must retain both independent shared configuration inputs. */
function assertRegistryDefaults(source, label) {
	assert.ok(
		source.includes('layouts/data/defaults.json'),
		`${label} does not read the layouts defaults`
	);
	assert.ok(
		source.includes('updater/data/defaults.json'),
		`${label} does not read owner/repo from the updater defaults`
	);
}

check('registry configuration ownership excludes pure lookup and decorative references', () => {
	assert.strictEqual(
		constructsLuaRegistrySettings(
			'return require("layouts.engine.registry.registry_core").find_entry(index, id)'
		),
		false
	);
	assert.strictEqual(
		constructsLuaRegistrySettings(
			'return require("layouts.engine.registry.registry_core")["find_entry"](index, id)'
		),
		false
	);
	assert.strictEqual(
		constructsLuaRegistrySettings(
			'local R = require("layouts.engine.registry.registry_core")\nreturn R.find_entry(index, id)'
		),
		false
	);
	assert.strictEqual(
		constructsLuaRegistrySettings(
			'-- local R = require("layouts.engine.registry.registry_core")\nreturn Other.resolve(settings)'
		),
		false
	);
	assert.strictEqual(
		constructsLuaRegistrySettings(
			'local text = [[require("layouts.engine.registry.registry_core").resolve(settings)]]'
		),
		false
	);
	assert.strictEqual(
		constructsLuaRegistrySettings(
			'local R = require("layouts.engine.registry.registry_core")\nreturn R.resolve(layouts, updater)'
		),
		true
	);
	assert.strictEqual(
		constructsLuaRegistrySettings(
			'return require("layouts.engine.registry.registry_core").resolve(layouts, updater)'
		),
		true
	);
	for (const source of [
		'local R = require("layouts.engine.registry.registry_core")\nreturn R["resolve"](layouts, updater)',
		'return (require("layouts.engine.registry.registry_core"))["resolve"](layouts, updater)',
		'local R = (require("layouts.engine.registry.registry_core"))\nreturn R.resolve(layouts, updater)',
		'return (require("layouts.engine.registry.registry_core")).resolve(layouts, updater)',
		'local R = ((require("layouts.engine.registry.registry_core")))\nlocal Other = (R)\nreturn (Other).resolve(layouts, updater)',
		'local R = require("layouts.engine.registry.registry_core")\nlocal Other = R\nreturn Other.resolve(layouts, updater)'
	])
		assert.strictEqual(constructsLuaRegistrySettings(source), true, source);
});

check('the actual settings owner refuses withdrawal of either shared defaults input', () => {
	const source = fs.readFileSync(appPath('macos/layouts/engine/registry/registry.lua'), 'utf8');
	assert.strictEqual(constructsLuaRegistrySettings(source), true);
	assertRegistryDefaults(source, 'actual macOS owner');
	for (const input of ['layouts/data/defaults.json', 'updater/data/defaults.json']) {
		const mutant = source.replaceAll(input, 'withdrawn/defaults.json');
		assert.notStrictEqual(mutant, source, `Withdraw the actual ${input} read`);
		assert.strictEqual(constructsLuaRegistrySettings(mutant), true);
		assert.throws(() => assertRegistryDefaults(mutant, 'withdrawn actual owner'), {
			code: 'ERR_ASSERTION'
		});
	}
});

check(
	'every registry client reads the URL template and owner/repo from the shared defaults',
	() => {
		const platforms = {
			windows: driverSources(appPath('windows'), ['.ahk']),
			macos: driverSources(appPath('macos'), ['.lua']),
			linux: driverSources(appPath('linux'), ['.lua'])
		};
		const shared = driverSources(appPath('common'), ['.lua']);
		const code = (file) =>
			stripComments(fs.readFileSync(file, 'utf8'), path.extname(file)).replace(/\\\\?/g, '/');
		const templateUsers = [...Object.values(platforms).flat(), ...shared].filter(
			(file) => file !== SHARED_LUA_CLIENT && code(file).includes('raw_url_template')
		);
		for (const [platform, files] of Object.entries(platforms)) {
			const clients = files.filter(
				(file) => constructsLuaRegistrySettings(code(file)) || templateUsers.includes(file)
			);
			assert.ok(clients.length >= 1, `the ${platform} driver has no registry client`);
			for (const file of clients) {
				const rel = path.relative(ROOT, file);
				assertRegistryDefaults(code(file), rel);
			}
		}
		const strays = templateUsers.filter((file) => !Object.values(platforms).flat().includes(file));
		assert.deepStrictEqual(
			strays.map((file) => path.relative(ROOT, file)),
			[],
			'only the shared client and the driver clients may expand the URL template'
		);
	}
);

// A registry id is also a file name on every OS, so each place that accepts
// one must accept exactly what the index builder lets into the registry.
check("every copy of the registry id rule is the index builder's", () => {
	const { ID_RE } = require('../build/build-layouts-index.cjs');
	const canonical = ID_RE.source;
	assert.ok(/^\^.+\$$/.test(canonical), `the builder's id rule ${canonical} is not anchored`);
	const copies = {
		'common/layouts/engine/registry/registry_core.lua': /M\.ID_PATTERN\s*=\s*"([^"]+)"/,
		'windows/layouts/engine/keylayout/registry.ahk': /LAYOUT_REGISTRY_ID_PATTERN\s*:=\s*"([^"]+)"/
	};
	for (const [rel, declaration] of Object.entries(copies)) {
		const match = declaration.exec(fs.readFileSync(appPath(...rel.split('/')), 'utf8'));
		assert.ok(match, `${rel} declares no registry id pattern`);
		assert.strictEqual(
			match[1],
			canonical,
			`${rel} disagrees with the index builder about what a registry id is`
		);
	}
	const schema = JSON.parse(
		fs.readFileSync(
			appPath('common', 'settings', 'data', 'config_schema', 'config.schema.json'),
			'utf8'
		)
	);
	const selection = schema.$defs.layout.properties.emulated_layout;
	assert.strictEqual(
		selection.pattern,
		`^(${canonical.slice(1, -1)})?$`,
		'config.schema.json must accept a registry id or "" (no layout) and nothing else'
	);
});

// Every registry request announces itself the same way, under the product's present
// name: both clients went on sending the former one because each had it by hand.
check("every copy of the registry user agent is the shared client's", () => {
	const read = (rel) => fs.readFileSync(appPath(...rel.split('/')), 'utf8');
	const shared =
		/^M\.USER_AGENT = require\("core\.text\.engine\.identifiers"\)\.product_names\.app \.\. "([^"]+)"$/m.exec(
			read('common/layouts/engine/registry/registry_core.lua')
		);
	assert.ok(shared, 'registry_core.lua declares no M.USER_AGENT that starts with the product name');
	const catalogue = stripComments(read('common/layouts/engine/composer/catalogue.lua'), '.lua');
	assert.ok(
		!catalogue.includes(shared[1]),
		'catalogue.lua repeats the user agent instead of Registry.USER_AGENT'
	);
	assert.ok(
		catalogue.includes('Registry.USER_AGENT'),
		'catalogue.lua does not announce itself as the registry client'
	);
	const windows =
		/^global LAYOUT_REGISTRY_USER_AGENT := Identifiers\.App\.NAME \. "([^"]+)"$/m.exec(
			read('windows/layouts/engine/keylayout/registry.ahk')
		);
	assert.ok(windows, 'registry.ahk declares no agent that starts with the product name');
	assert.strictEqual(
		windows[1],
		shared[1],
		'the Windows registry client announces another user agent'
	);
});

// The compiled Windows driver reads its Ergopti tables from the registry folder
// extracted next to it (LayoutRegistry_BundledDir: the declared folder, taken
// from the parent of the static folder), so the bundle must copy that folder to
// the same path and refuse to build without the files the emulation reads.
check('the compiled Windows driver ships the registry folder the Ergopti emulation reads', () => {
	const manifest = JSON.parse(
		fs.readFileSync(path.join(ROOT, 'tools', 'build', 'windows_bundle_manifest.json'), 'utf8')
	);
	const trees = manifest.include.map((entry) => [entry.source, entry.dest]);
	assert.ok(trees.length >= 5, `found only ${trees.length} bundle include entries`);
	assert.ok(
		trees.some(([src, dst]) => src === registry.folder && dst === registry.folder),
		`windows_bundle_manifest.json must copy ${registry.folder} to the same path`
	);
	const required = manifest.required
		.filter((entry) => entry.source === entry.dest)
		.map((entry) => entry.source);
	const ergopti = fs.readFileSync(
		appPath('windows', 'layouts', 'engine', 'registry', 'ergopti.ahk'),
		'utf8'
	);
	const ids = [...ergopti.matchAll(/^global ERGOPTI_(?:PLUS_)?LAYOUT_ID := "([a-z_]+)"$/gm)].map(
		(m) => m[1]
	);
	assert.strictEqual(
		ids.length,
		2,
		'layout_ergopti.ahk must declare the Ergopti and Ergopti+ registry ids'
	);
	for (const file of [registry.index_file, ...ids.map((id) => `${id}/${id}.keylayout`)]) {
		assert.ok(
			required.includes(`${registry.folder}/${file}`),
			`the bundle manifest's required list must name ${registry.folder}/${file}`
		);
	}
});

// The macOS layout manager installs the Ergopti layouts offline from the
// registry folder it resolves below the packaged app's static tree
// (modules/keymap/layout_registry.lua: <shared>/../../../<folder>), so the
// build must copy it there and refuse to build without its index.
check('the packaged macOS app ships the registry folder the layout manager reads', () => {
	const script = fs.readFileSync(path.join(ROOT, 'tools', 'build', 'build_macos_app.sh'), 'utf8');
	const fn = /^bundle_layout_registry\(\) \{\n[\s\S]*?\n\}\n/m.exec(script);
	assert.ok(fn, 'build_macos_app.sh defines no bundle_layout_registry()');
	const assemble = /^assemble_app\(\) \{\n[\s\S]*?\n\}\n/m.exec(script);
	assert.ok(
		assemble && /^\tbundle_layout_registry "\$static_root"$/m.test(assemble[0]),
		'assemble_app() must call bundle_layout_registry "$static_root"'
	);
	const run = (withIndex) => {
		const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-registry-pack-'));
		const source = path.join(fixture, 'repo', ...registry.folder.split('/'));
		// The build reads the registry's manifest path from the generated paths.env.
		const pathsEnv = require('../lib/repo-paths.cjs').rel('tools.lib', '_generated', 'paths.env');
		fs.mkdirSync(path.join(fixture, 'repo', path.dirname(pathsEnv)), { recursive: true });
		fs.copyFileSync(path.join(ROOT, pathsEnv), path.join(fixture, 'repo', pathsEnv));
		fs.mkdirSync(path.join(source, 'ergol'), { recursive: true });
		fs.writeFileSync(path.join(source, 'ergol', 'ergol.keylayout'), 'layout');
		// A layout the app only downloads stays out of the package.
		fs.mkdirSync(path.join(source, 'nonfree'));
		const layouts = [{ id: 'ergol' }, { id: 'nonfree', distribution: 'download' }];
		if (withIndex)
			fs.writeFileSync(path.join(source, registry.index_file), JSON.stringify({ layouts }));
		const checker = require('../lib/repo-paths.cjs').rel(
			'tools.build',
			'check_layout_extension_payload.py'
		);
		fs.mkdirSync(path.join(fixture, 'repo', path.dirname(checker)), { recursive: true });
		fs.copyFileSync(path.join(ROOT, checker), path.join(fixture, 'repo', checker));
		const staticRoot = path.join(fixture, 'app', 'static');
		fs.mkdirSync(staticRoot, { recursive: true });
		const bash = [
			'set -euo pipefail',
			'log() { :; }',
			'fail() { printf "FAIL: %s\\n" "$*" >&2; exit 1; }',
			fn[0],
			'bundle_layout_registry "$1"'
		].join('\n');
		const result = spawnSync(bashExecutable(), ['-c', bash, 'fixture', bashPath(staticRoot)], {
			encoding: 'utf8',
			env: { ...process.env, REPO_ROOT: bashPath(path.join(fixture, 'repo')) }
		});
		// Contents/Resources, the static root's parent, mirrors the repository root.
		const packaged = path.join(staticRoot, '..', ...registry.folder.split('/'));
		const outcome = {
			status: result.status,
			index: fs.existsSync(path.join(packaged, registry.index_file)),
			layout: fs.existsSync(path.join(packaged, 'ergol', 'ergol.keylayout')),
			downloadOnly: fs.existsSync(path.join(packaged, 'nonfree'))
		};
		fs.rmSync(fixture, { recursive: true, force: true });
		return outcome;
	};
	const shipped = run(true);
	assert.deepStrictEqual(
		shipped,
		{ status: 0, index: true, layout: true, downloadOnly: false },
		'the registry must land at <static root>/../<folder>'
	);
	assert.notStrictEqual(run(false).status, 0, 'a build without the registry index must fail');
});

if (failures > 0) process.exit(1);
console.log('All layout registry location checks passed.');
