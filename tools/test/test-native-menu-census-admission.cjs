// tools/test/test-native-menu-census-admission.cjs

/**
 * ==============================================================================
 * MODULE: Native Menu Census Migration Admission Tests
 * DESCRIPTION:
 * Exercises the real census child against compact source fixtures. Migrating
 * handwritten rows below twenty and ultimately to zero must preserve the frozen
 * historical detector proof and complete production-source traversal. Invalid
 * inputs and an increased debt ledger must fail before either mode can write.
 * Fixture source files are scanner controls, not driver runtime evidence.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const { loadInventory } = require('./lib/js-feature-inventory.cjs');
const { MANIFEST_DEPENDENCIES } = require('./lib/manifest-fixture.cjs');
const products = require('../lib/product/products.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const FORMER_ENTRY = new RegExp(
	`^windows/(?:${products.manifest.products.app.former.map((f) => f.file_stem).join('|')})\\.ahk$`
);

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { TREES_REL } = require('../lib/paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const DRIVERS = ['windows', 'macos', 'linux'];
const RETIRED = 'macos/ui/menu/menu_llm/live_mode_panel.lua';
// The tray model list retired with the model selector page (2026-10-27), the
// Windows chord switches with schema v19, the macOS Karabiner switch rows with
// the owned runtime default, the Windows navigation layer editor host with
// Ergopti Studio, the macOS magic key source menu with the ★ slot model.
const RETIRED_SOURCES = new Set([
	RETIRED,
	'macos/ui/menu/menu_llm/models_selector.lua',
	'macos/ui/menu/remap_switch.lua',
	'macos/hotstrings/ui/menu/magic_key_source_menu.lua',
	'windows/shortcuts/engine/ctrl.ahk',
	'windows/ui/layer_editor/init.ahk'
]);
const TOOL = repoPaths.expand('{tools.test}/test-native-menu-rows.cjs');
const CORPUS = repoPaths.expand('{tools.test}/fixtures/native-menu-census-legacy.json');
const BASELINE = repoPaths.expand('{tools.test}/native-menu-rows-baseline.json');
const tool = fs.readFileSync(path.join(ROOT, TOOL), 'utf8');
const corpusBytes = fs.readFileSync(path.join(ROOT, CORPUS));
const legacy = JSON.parse(corpusBytes);
// The frozen oracle keeps the pre-rename spellings; the tree under test uses the new ones
// (the Linux tray root took the macOS name once its sections moved to menu_*.lua).
const currentName = (rel) =>
	rel
		.replace(/keylogger/g, 'keystats')
		.replace(/^linux\/ui\/menu\/menu_builder\.lua$/, 'linux/menu/ui/builder/builder.lua')
		.replace(
			/^windows\/modules\/llm\/prediction_keystats\.ahk$/,
			'windows/ai/engine/prediction/keystats.ahk'
		)
		.replace(
			/^windows\/shortcuts\/engine\/magic_editor\.ahk$/,
			'windows/keyboard/engine/star_slot.ahk'
		)
		// The v1.2.0 rename gave the Windows entry script the app's new file stem.
		.replace(FORMER_ENTRY, `windows/${products.name('app', 'file_stem')}.ahk`);
const currentTree = JSON.parse(JSON.stringify(legacy).replace(/keylogger/g, 'keystats'));
for (const driver of DRIVERS)
	currentTree.drivers[driver].sourceFiles =
		currentTree.drivers[driver].sourceFiles.map(currentName);
const registry = loadInventory(ROOT).checks;
for (const name of ['test-native-menu-rows.cjs', 'test-native-menu-census-admission.cjs']) {
	const entries = registry.filter((check) =>
		check.args.includes(repoPaths.expand('{tools.test}/') + name)
	);
	assert.equal(entries.length, 1, `${name}: exactly one normal JS-suite registration`);
	assert.equal(entries[0].cmd, 'node', 'the exact command owner remains mandatory');
	assert.deepEqual(
		entries[0].args,
		[repoPaths.expand('{tools.test}/') + name],
		'the exact argument vector remains mandatory'
	);
	assert.equal(entries[0].platforms, undefined, 'the mandatory model cannot become conditional');
}

const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-native-census-admission-'));
const sourceRoot = path.join(fixture, repoPaths.expand('{ergoptia}'), 'src');
const childPath = path.join(fixture, TOOL);
const baselinePath = path.join(fixture, BASELINE);
let checks = 0;

function write(rel, bytes) {
	const dest = path.join(fixture, rel);
	fs.mkdirSync(path.dirname(dest), { recursive: true });
	fs.writeFileSync(dest, bytes);
}

function reset() {
	fs.rmSync(sourceRoot, { recursive: true, force: true });
	for (const driver of DRIVERS) {
		for (const rel of currentTree.drivers[driver].sourceFiles) {
			if (RETIRED_SOURCES.has(rel)) continue;
			// Independent path coverage metadata supplies stand-ins only for the
			// traversal precondition; the real child still reads every actual file.
			write(`${TREES_REL}/${rel}`, driver === 'windows' ? 'Anchor() {\n}\n' : 'return {}\n');
		}
	}
	write(TOOL, tool);
	write(CORPUS, corpusBytes);
	write(BASELINE, JSON.stringify(legacy.baseline, null, '\t') + '\n');
	// Current retirement needs real declaration and lexer inputs on every reset.
	// The menu declarations live in the tray-menu source, read through its owner.
	write(repoPaths.expand('{ergoptia.shared}/menu/data/menu.toml'), '[menu]\nowner = "retained"\n');
	for (const owner of [
		repoPaths.expand('{tools.lib}/menu/menu-source.cjs'),
		repoPaths.expand('{tools.lib}/paths.cjs'),
		// The tool escapes literals through the shared helper (text-escape).
		repoPaths.rel('tools.lib', 'text/text-escape.cjs'),
		...MANIFEST_DEPENDENCIES,
		repoPaths.expand('{docs}/design/structure-plan/move-map.tsv')
	])
		write(owner, fs.readFileSync(path.join(ROOT, owner)));
	write(
		repoPaths.expand('{ergoptia.shared}/menu/_generated/menu_manifest.json'),
		JSON.stringify({
			top_level: [{ id: 'llm' }],
			llm_menu: [{ id: 'llm_toggle' }]
		})
	);
	write(
		repoPaths.expand('{tools.lib}/drivers/script-source.cjs'),
		fs.readFileSync(repoPaths.abs('tools.lib', 'drivers/script-source.cjs'))
	);
}

function rows(driver, count) {
	const known = legacy.drivers[driver].excerpts
		.flatMap((excerpt) =>
			excerpt.lines.map((entry) => ({ rel: currentName(excerpt.path), source: entry.source }))
		)
		.filter((entry) => {
			// The immutable legacy classifier still receives every original excerpt.
			// Current fixture actors cannot resurrect retired menu identities.
			const retired =
				/\b(?:models_selector|ModelsSelector|remap_switch|live_mode_panel|LiveModePanel|llm_live_mode(?:_off)?|llm_live_controls|llm_live_is_off|llm_live_off_ready|llm_live_off_boundary|LLM_Menu_BuildLiveModeMenu|_LLM_Menu_LiveModeRows|_LLM_Menu_MakeLiveModeHandler)\b/i;
			return !RETIRED_SOURCES.has(entry.rel) && !retired.test(entry.source);
		});
	assert.ok(
		known.length > 0,
		'current native count fixtures have actual retained classifier inputs'
	);
	for (let i = 0; i < count; i++) {
		const entry = known[i % known.length];
		fs.appendFileSync(path.join(sourceRoot, entry.rel), entry.source + '\n');
	}
}

function ledger(counts) {
	const baseline = structuredClone(legacy.baseline);
	for (const driver of DRIVERS) {
		baseline[driver].count = counts[driver];
		baseline[driver].sites = baseline[driver].sites.slice(0, counts[driver]);
	}
	write(BASELINE, JSON.stringify(baseline) + '\n');
}

function child(update = false) {
	return spawnSync(process.execPath, [childPath, ...(update ? ['--update-baseline'] : [])], {
		cwd: fixture,
		encoding: 'utf8',
		timeout: HANG_BOUND_MS
	});
}

function accepts(counts) {
	for (const driver of DRIVERS) rows(driver, counts[driver]);
	const before = fs.readFileSync(baselinePath);
	const normal = child();
	assert.equal(normal.status, 0, normal.stdout + normal.stderr);
	assert.deepEqual(fs.readFileSync(baselinePath), before, 'ordinary mode is read-only');
	for (const driver of DRIVERS) {
		assert.ok(
			normal.stdout.includes(`${driver} ${counts[driver]}/${legacy.baseline[driver].count}`),
			`${driver}: real child reports the intended migrated count`
		);
	}
	const update = child(true);
	assert.equal(update.status, 0, update.stdout + update.stderr);
	const recorded = JSON.parse(fs.readFileSync(baselinePath, 'utf8'));
	for (const driver of DRIVERS) {
		assert.equal(recorded[driver].count, counts[driver]);
		assert.equal(recorded[driver].sites.length, counts[driver]);
	}
	const repeat = child();
	assert.equal(repeat.status, 0, repeat.stdout + repeat.stderr);
	assert.deepEqual(
		fs.readFileSync(baselinePath),
		Buffer.from(JSON.stringify(recorded, null, '\t') + '\n'),
		'normal mode succeeds without modifying the newly lowered ledger'
	);
	checks += 3;
}

function refusesBoth(reason) {
	const before = fs.existsSync(baselinePath) ? fs.readFileSync(baselinePath) : null;
	for (const update of [false, true]) {
		const result = child(update);
		assert.equal(result.error, undefined, `${reason}: child must execute and terminate`);
		assert.equal(result.signal, null, `${reason}: failure must be an actual guard refusal`);
		assert.notEqual(result.status, 0, `${reason}: ${update ? 'update' : 'ordinary'} must refuse`);
		assert.match(result.stdout + result.stderr, reason);
		if (before === null)
			assert.equal(fs.existsSync(baselinePath), false, 'missing ledger stays missing');
		else
			assert.deepEqual(
				fs.readFileSync(baselinePath),
				before,
				'refusal precedes every ledger write'
			);
		checks++;
	}
}

try {
	for (const counts of [
		{ windows: 19, macos: 19, linux: 19 },
		{ windows: 26, macos: 19, linux: 25 },
		{ windows: 0, macos: 0, linux: 0 }
	]) {
		reset();
		accepts(counts);
	}

	for (const driver of DRIVERS) {
		// The census reads each driver's menu sources wherever its feature folders
		// keep them, so the driver folder is the root it refuses to lose.
		const scanRoot = path.join(sourceRoot, driver);
		reset();
		fs.renameSync(scanRoot, scanRoot + '-wrong');
		refusesBoth(/mandatory source root must exist/);

		reset();
		fs.rmSync(scanRoot, { recursive: true });
		fs.mkdirSync(scanRoot, { recursive: true });
		refusesBoth(/source coverage .* is incomplete/);

		reset();
		const mandatory = path.join(sourceRoot, currentTree.drivers[driver].sourceFiles[0]);
		fs.rmSync(mandatory);
		refusesBoth(/source coverage .* is incomplete/);

		reset();
		fs.renameSync(
			mandatory,
			path.join(path.dirname(mandatory), 'replacement.' + (driver === 'windows' ? 'ahk' : 'lua'))
		);
		refusesBoth(/mandatory production source was not traversed/);

		for (const bytes of [
			'',
			driver === 'windows'
				? '; only comments\n/* block */\n'
				: '-- only comments\n--[=[ block ]=]\n'
		]) {
			reset();
			fs.writeFileSync(mandatory, bytes);
			refusesBoth(/production source must be nonempty/);
		}

		reset();
		// Restricting the old scanner to self-test paths still passes every
		// original small example; the independent legacy oracle must catch it.
		const historicalPath = legacy.drivers[driver].excerpts[0].path;
		const needle = 'if (comment.test(line)) return;';
		assert.equal(tool.split(needle).length - 1, 1, 'mutation targets exactly the scanner');
		write(
			TOOL,
			tool.replace(
				needle,
				`if (comment.test(line) || rel === ${JSON.stringify(historicalPath)}) return;`
			)
		);
		refusesBoth(/every recorded b06 legacy site must retain its original classification/);

		reset();
		rows(driver, legacy.baseline[driver].count + 1);
		refusesBoth(/native menu row site\(s\), baseline/);

		reset();
		ledger({ windows: 0, macos: 0, linux: 0 });
		rows(driver, 1);
		refusesBoth(/native menu row site\(s\), baseline 0/);

		reset();
		const raised = structuredClone(legacy.baseline);
		raised[driver].count++;
		raised[driver].sites.push(
			`${driver}/ui/menu/extra.${driver === 'windows' ? 'ahk' : 'lua'}:1 static`
		);
		write(BASELINE, JSON.stringify(raised));
		refusesBoth(/valid non-increasing count/);

		for (const mutate of [
			(recorded) => {
				recorded.count++;
			},
			(recorded) => {
				recorded.count = String(recorded.count);
			},
			(recorded) => {
				recorded.sites[0] = 'not a site';
			},
			(recorded) => {
				recorded.sites[1] = recorded.sites[0];
			}
		]) {
			reset();
			const bad = structuredClone(legacy.baseline);
			mutate(bad[driver]);
			write(BASELINE, JSON.stringify(bad));
			refusesBoth(/the baseline must/);
		}
	}

	// The frozen historical paths remain unchanged. Only the recorded orphan
	// may be absent, with independently authored current declaration controls.
	const retired = 'macos/ui/menu/menu_llm/live_mode_panel.lua';
	// The menu declarations live in the tray-menu source.
	const menuSource = repoPaths.expand('{ergoptia.shared}/menu/data/menu.toml');
	const generated = repoPaths.expand('{ergoptia.shared}/menu/_generated/menu_manifest.json');
	const lexer = repoPaths.expand('{tools.lib}/drivers/script-source.cjs');
	const retiredFixture = () => {
		reset();
		write(menuSource, '[menu]\nowner = "retained"\n');
		write(
			generated,
			JSON.stringify({
				top_level: [{ id: 'llm' }],
				llm_menu: [{ id: 'llm_toggle' }]
			})
		);
		write(lexer, fs.readFileSync(path.join(ROOT, lexer)));
	};
	retiredFixture();
	accepts({ windows: 0, macos: 0, linux: 0 });
	for (const symbol of [
		'live_mode_panel',
		'ui.menu.menu_llm.live_mode_panel',
		'LiveModePanel',
		'llm_live_mode',
		'llm_live_controls',
		'llm_live_mode_off',
		'llm_live_is_off',
		'llm_live_off_ready',
		'llm_live_off_boundary',
		'LLM_Menu_BuildLiveModeMenu',
		'_LLM_Menu_LiveModeRows',
		'_LLM_Menu_MakeLiveModeHandler'
	]) {
		retiredFixture();
		write(menuSource, `[menu]\nowner = "${symbol}"\n`);
		refusesBoth(/retired live-menu declaration reappeared/);
		retiredFixture();
		const m = { top_level: [{ id: 'llm' }], llm_menu: [{ id: symbol }] };
		write(generated, JSON.stringify(m));
		refusesBoth(/retired live-menu compiled owner reappeared/);
		for (const platform of ['macos', 'windows', 'linux']) {
			retiredFixture();
			const rel = currentTree.drivers[platform].sourceFiles.find(
				(p) => p.includes('/ui/menu/') && p !== retired
			);
			assert.ok(rel, 'real independently frozen menu path for executable control');
			fs.appendFileSync(path.join(sourceRoot, rel), `\nOwner = "${symbol}"\n`);
			refusesBoth(/retired live-menu executable owner reappeared/);
		}
	}
	// Exact retired AHK provider identities are case-insensitive, and Lua
	// require accepts the same module through a slash-delimited name.
	for (const name of [
		'LLM_Menu_BuildLiveModeMenu',
		'_LLM_Menu_LiveModeRows',
		'_LLM_Menu_MakeLiveModeHandler'
	]) {
		for (const spelling of [name.toUpperCase(), name.toLowerCase()]) {
			retiredFixture();
			const rel = currentTree.drivers.windows.sourceFiles.find((p) => p.includes('/ui/menu/'));
			fs.appendFileSync(path.join(sourceRoot, rel), `\n${spelling}() {\n}\n`);
			refusesBoth(/retired live-menu executable owner reappeared/);
		}
	}
	for (const platform of ['macos', 'linux']) {
		retiredFixture();
		const rel = currentTree.drivers[platform].sourceFiles.find((p) => p !== retired);
		fs.appendFileSync(
			path.join(sourceRoot, rel),
			'\nlocal panel = require("ui/menu/menu_llm/live_mode_panel")\n'
		);
		refusesBoth(/retired live-menu executable owner reappeared/);
	}
	for (const key of ['llm_live_controls', 'llm_live_off_boundary']) {
		retiredFixture();
		write(
			generated,
			JSON.stringify({
				top_level: [{ id: 'llm' }],
				llm_menu: [{ id: 'llm_toggle' }],
				[key]: []
			})
		);
		refusesBoth(/retired live-menu compiled declaration reappeared/);
	}
	for (const damaged of [
		'missing-features',
		'empty-features',
		'comment-only-features',
		'missing-compiled',
		'malformed-compiled',
		'empty-compiled'
	]) {
		retiredFixture();
		if (damaged === 'missing-features') fs.rmSync(path.join(fixture, menuSource));
		if (damaged === 'empty-features') write(menuSource, '');
		if (damaged === 'comment-only-features') write(menuSource, '# no declarations\n');
		if (damaged === 'missing-compiled') fs.rmSync(path.join(fixture, generated));
		if (damaged === 'malformed-compiled') write(generated, '{ malformed');
		if (damaged === 'empty-compiled') write(generated, '{}');
		refusesBoth(/ENOENT|SyntaxError|retired live-menu admission requires/);
	}
	retiredFixture();
	fs.rmSync(
		path.join(
			sourceRoot,
			currentTree.drivers.macos.sourceFiles.find((p) => p !== retired)
		)
	);
	refusesBoth(/source coverage .* is incomplete/);
	retiredFixture();
	write(menuSource, '[menu]\nowner = "llm_live_prompt_toggle"\n# llm_live_mode is retired\n');
	const retained = currentTree.drivers.macos.sourceFiles.find((p) => p !== retired);
	fs.appendFileSync(
		path.join(sourceRoot, retained),
		'\n-- LiveModePanel is retired\nlocal action = "llm_live_prompt_toggle"\n'
	);
	accepts({ windows: 0, macos: 0, linux: 0 });

	reset();
	write(TOOL, tool.replace('/\\bRegisterMenuItem\\(/', '/NEVER_A_MENU_ROW/'));
	assert.notEqual(
		fs.readFileSync(childPath, 'utf8'),
		tool,
		'literal matcher mutation actually applied'
	);
	refusesBoth(/AssertionError/);

	reset();
	write(CORPUS, Buffer.concat([corpusBytes, Buffer.from(' ')]));
	refusesBoth(/independent b06 legacy oracle must remain unchanged/);

	reset();
	write(`${TREES_REL}/${RETIRED}`, 'return {}\n');
	refusesBoth(/retired production source must remain absent/);
	reset();
	fs.rmSync(path.join(sourceRoot, 'macos/ai/ui/menu/init.lua'));
	refusesBoth(/source coverage .* is incomplete/);

	reset();
	fs.rmSync(baselinePath);
	refusesBoth(/ENOENT/);

	reset();
	write(BASELINE, '{ malformed');
	refusesBoth(/SyntaxError/);

	reset();
	const missingDriver = structuredClone(legacy.baseline);
	delete missingDriver.macos;
	write(BASELINE, JSON.stringify(missingDriver));
	refusesBoth(/the baseline must record/);

	console.log(
		`Native menu census admission: ${checks} real-child controls passed; 19 and zero admit, damaged coverage/detection/ledger refuse before writes.`
	);
} finally {
	fs.rmSync(fixture, { recursive: true, force: true });
}
