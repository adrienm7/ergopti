// tools/test/test-ahk-full-startup-smoke.cjs

/**
 * ==============================================================================
 * MODULE: Full AutoHotkey Startup Smoke
 * DESCRIPTION:
 * Executes the real ErgoptiPlus.ahk auto-execute path in a separate process,
 * with a unique wrapper identity and isolated configuration directory. The
 * driver exits itself only after publishing ready, so any load-order/runtime
 * startup exception becomes this test's non-zero child exit.
 *
 * FEATURES & RATIONALE:
 * 1. hardening-a-startup-zero-error: a boot that reaches ready may still have
 *    logged an ERROR, which opens the error window for the user. Every boot's
 *    logs must hold no ERROR or FATAL line and no suppressed error window.
 * 2. User states: a fresh folder, the neutral defaults the wizard writes,
 *    config.toml files older releases wrote (the shared migration corpus), and
 *    one too old to migrate: its boot reaches ready, says so and writes nothing.
 * 3. CI runs it in the Windows unit job with ERGOPTI_AHK_EXE set, which turns
 *    a missing interpreter into a failure instead of a skip.
 * 4. script-chords-switch-2026-09-30: after ready, every script chord of
 *    ScriptAltGrChordPlan exists under its criterion, and its slot runs an
 *    action in every configuration that does not switch it off: the four
 *    AltGr chords start on, a stored "none" keeps one off and the submenu's
 *    switch off leaves them all to the system.
 * 5. ai-off-variant-2026-12-13: a boot with the AI switch and the agent mode
 *    off publishes the IA submenu's settings rows greyed below its switch and
 *    keeps the agent row, the tray the AI-off include variant must reproduce.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');
const crypto = require('node:crypto');
const { parse: parseToml } = require('smol-toml');
const {
	createStartupCodeFixture,
	prepareStartupPersonalInclude
} = require('./lib/ahk-startup-fixture.cjs');
const { createStartupDiagnostics } = require('./lib/ahk-startup-diagnostics.cjs');
const AppDirs = require('./lib/app-dirs.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
const WINDOWS = path.join(ROOT, 'static', 'ergopti_plus', 'windows');
const ENTRY = path.join(WINDOWS, 'ErgoptiPlus.ahk');
// The smoke tree mirrors %LOCALAPPDATA%: its logs are <tree>\<logs.windows segments>.
const SMOKE_LOGS = AppDirs.segments('logs.windows', 'windows');
const CORPUS = path.join(
	ROOT,
	'static',
	'ergopti_plus',
	'_shared',
	'tests',
	'corpus',
	'config_migrations'
);
// config.toml files seeded before the boot: the wizard's neutral defaults, and
// every file an older Windows release wrote (the shipped cases of the shared
// migration corpus, found by name so a new case boots without an edit here).
const SEEDED_CONFIGS = {
	'neutral-defaults': path.join(WINDOWS, '_generated', 'config_template.toml')
};
for (const name of fs.readdirSync(CORPUS).sort()) {
	if (/^shipped_.+_on_windows(_and_linux)?$/.test(name)) {
		SEEDED_CONFIGS[`older-release-${name}`] = path.join(CORPUS, name, 'input.toml');
	}
}
// Every authored fixture climbs from the oldest supported version, as a file of
// 1.0.9 would: a file with no stamp would skip the steps these boots exercise.
const OLDEST_SCHEMA_VERSION = parseToml(
	fs.readFileSync(
		path.join(WINDOWS, '..', '_shared', 'settings', 'data', 'config_schema', 'migrations.toml'),
		'utf8'
	)
).registry.oldest_version;

/**
 * Writes a seeded config.toml, stamped unless the text carries its own version.
 * @param {string} file Destination.
 * @param {string} toml Fixture text.
 */
function writeSeededConfig(file, toml) {
	const stamped = /^schema_version\s*=/m.test(toml)
		? toml
		: `[_meta]\nschema_version = ${OLDEST_SCHEMA_VERSION}\n\n${toml}`;
	fs.writeFileSync(file, stamped);
}

// A config.toml ErgoptiPlus 1.0.8 stamped, below the squashed floor, seeded byte
// for byte: the one boot that must log its refusal, keep every byte and write
// no backup.
const TOO_OLD_FIXTURE = 'too-old-config';
const TOO_OLD_SOURCE =
	'# from ErgoptiPlus 1.0.8\n[_meta]\nschema_version = 16\n\n[gestures]\nenabled = true\n';

// config.toml files that change the script chords, and the slots each leaves
// running (every other fixture runs all four: they start with their preset).
const SCRIPT_CHORD_SLOTS = [
	'script_altgr_enter',
	'script_altgr_backspace',
	'script_altgr_delete',
	'script_altgr_escape'
];
const CHORD_CONFIGS = {
	'script-chords-off': {
		toml: '[shortcuts.script_control]\nchords_enabled = false\n',
		running: []
	},
	'script-chord-none': {
		toml: '[shortcuts.script_control]\nscript_altgr_enter = "none"\n',
		running: SCRIPT_CHORD_SLOTS.filter((slot) => slot !== 'script_altgr_enter')
	}
};
// perf-personal-metadata-2026-10-17: a maintainer-sized hotstrings setup. The
// staged boot render of the Hotstrings menu skips most of it; the full render
// after registration reparsed every personal file four times per section and
// took 9-45 s, which no default-config boot could reveal. Programmable
// hotstrings are on too: their owner was counted by the first render before its
// module had initialised, and the boot died before ready.
const REALISTIC_HOTSTRINGS_FIXTURE = 'realistic-hotstrings';
// ai-off-variant-2026-12-13: the AI switch and the agent mode both off, the
// configuration the AI-off include variant serves. Its IA and agent submenus
// keep their rows, greyed but for the switches, whichever graph is loaded.
const AI_OFF_FIXTURE = 'ai-and-agent-off';
const AI_OFF_CONFIG = '[llm]\nenabled = false\nagent_mode = "off"\n';
// The paused boot keeps the AI on: its deferred AI hotkeys are the resume proof.
const SUSPEND_MARKER_CONFIG = '[llm]\nenabled = true\n';
const REALISTIC_HOTSTRINGS_CONFIG =
	'[category_enabled]\nhotstrings = true\n[hotstrings.dynamic.user_code]\nenabled = true\n';
const REALISTIC_USER_CODE_SOURCE = 'ErgoptiDynamicHotstrings(api) {\n\treturn []\n}\n';

/**
 * One personal hotstrings file shaped like a long-lived user file: _meta,
 * section descriptions and several sections of inline-table entries.
 * @param {number} file Index used to keep triggers distinct across files.
 * @returns {string} TOML source of about 35 KB.
 */
function realisticPersonalHotstrings(file) {
	const sections = ['autocorrection', 'code', 'email', 'vocabulary', 'test'];
	let toml = `[_meta]\ndescription = "Personal ${file}"\nsections_order = [${sections.map((s) => `"${s}"`).join(', ')}]\n\n[_meta.sections]\n`;
	for (const section of sections) toml += `${section} = "Section ${section}"\n`;
	for (const section of sections) {
		toml += `\n[[${section}]]\n`;
		for (let entry = 0; entry < 53; entry += 1)
			toml += `"p${file}${section.slice(0, 3)}${entry}" = { output = "Personal output ${file} ${section} ${entry}", is_word = true, auto_expand = false, is_case_sensitive = true, final_result = false }\n`;
	}
	return toml;
}

/**
 * Whether a paused AI-on boot deferred its AI hotkeys and the resume activated
 * them; without both lines the resume check in the driver proved nothing.
 * @param {string} configRoot Exclusive startup fixture directory.
 * @returns {string} The missing evidence, or '' when both lines were logged.
 */
function aiHotkeyResumeProblem(configRoot) {
	const logs = path.join(configRoot, ...SMOKE_LOGS);
	let text = '';
	if (fs.existsSync(logs))
		for (const name of fs.readdirSync(logs))
			if (/^ErgoptiPlus_\d/.test(name)) text += fs.readFileSync(path.join(logs, name), 'utf8');
	if (!text.includes('AI hotkeys deferred to the resume: the driver is paused.'))
		return 'the paused AI-on boot did not defer its AI hotkeys';
	// A quarantined smoke stays paused and off the session's input: CI proves the resume.
	if (text.includes('Startup smoke quarantined from session input.')) return '';
	if (!text.includes('AI hotkeys deferred by the pause are active.'))
		return 'the resume did not activate the AI hotkeys its pause deferred';
	return '';
}

/**
 * The text of a boot's dated main logs.
 * @param {string} configRoot
 * @returns {string}
 */
/**
 * Judges the tray an AI-and-agent-off boot published. The receipt lists the
 * root rows and the IA submenu tree as section|depth|state|label. With the AI
 * off the IA submenu keeps every settings row, nested ones included, greyed
 * below its switch (the macOS parity rule of ai/ui/menu/menu_main.ahk), and
 * the agent keeps its tray row; the AI-off include variant must publish the
 * same, so this fixture gates it.
 * @param {string} configRoot The fixture's smoke folder.
 * @returns {string|null} The problem, or null.
 */
function aiOffMenusProblem(configRoot) {
	const receipt = path.join(configRoot, 'ai-off-menus.txt');
	const agentTitle = path.join(configRoot, 'ai-off-agent-title.txt');
	if (!fs.existsSync(receipt) || !fs.existsSync(agentTitle))
		return 'no IA and agent menu receipt was written';
	const read = (file) => fs.readFileSync(file, 'utf8').replace(/^﻿/, '');
	const rows = read(receipt)
		.split('\n')
		.filter(Boolean)
		.map((line) => {
			const [section, depth, state, ...label] = line.split('|');
			return { section, depth: Number(depth), state: Number(state), label: label.join('|') };
		});
	const MF_GRAYED_OR_DISABLED = 0x3;
	const MF_SEPARATOR = 0x800;
	const live = (row) => !(row.state & MF_GRAYED_OR_DISABLED) && !(row.state & MF_SEPARATOR);
	const llm = rows.filter((row) => row.section === 'llm' && row.depth === 0);
	if (llm.length < 3) return `the IA submenu holds ${llm.length} row(s), not its greyed settings`;
	const settingsLive = llm.slice(1).filter(live);
	if (settingsLive.length)
		return `the IA submenu has live settings rows with the AI off: ${settingsLive.map((row) => row.label).join(', ')}`;
	if (!rows.some((row) => row.section === 'llm' && row.depth > 0))
		return 'the IA submenu lost its nested settings rows';
	const title = read(agentTitle).trim();
	const agentRow = rows.find(
		(row) => row.section === 'root' && (row.label === title || row.label.startsWith(`${title} `))
	);
	if (!agentRow) return `the tray has no agent row (${title})`;
	return null;
}

/**
 * Removes the AI-off variant the last boot selected from the private code
 * copy: every fixture but the variant's own boot parses the full graph.
 * @param {string} windows The code copy's Windows driver folder.
 */
function clearAiOffVariant(windows) {
	const generated = path.join(windows, '_generated');
	fs.rmSync(path.join(generated, 'ai_off'), { recursive: true, force: true });
	fs.rmSync(path.join(generated, 'ai_off_menus.txt'), { force: true });
}

/**
 * Judges the variant boot against the full boot that selected it: the full
 * boot wrote the snapshot and the forwarder, the variant loaded without the AI
 * runtime, and its IA and agent submenus hold the same rows, separators,
 * nesting and check marks, live only for the AI switch and the agent modes.
 * @param {string} windows The code copy's Windows driver folder.
 * @param {string} fullRoot The full boot's smoke folder.
 * @param {string} variantRoot The variant boot's smoke folder, or null before it ran.
 * @returns {string|null} The problem, or null.
 */
function aiOffVariantProblem(windows, fullRoot, variantRoot) {
	const read = (file) => fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '');
	const verdict = (root) => {
		const file = path.join(root, 'ai-off-variant.txt');
		return fs.existsSync(file) ? read(file).trim() : 'none';
	};
	if (!variantRoot) {
		if (verdict(fullRoot) !== 'full|1') return `the full boot settled ${verdict(fullRoot)}`;
		if (!fs.existsSync(path.join(windows, '_generated', 'ai_off', 'ai', 'graph.ahk')))
			return 'the full boot did not select the AI-off variant';
		if (!fs.existsSync(path.join(windows, '_generated', 'ai_off_menus.txt')))
			return 'the full boot wrote no AI-off menu snapshot';
		return null;
	}
	if (verdict(variantRoot) !== 'off|1')
		return `the variant boot settled ${verdict(variantRoot)}, not the AI-off graph`;
	const MF_GRAYED_OR_DISABLED = 0x3;
	const rows = (root) =>
		read(path.join(root, 'ai-off-menus.txt'))
			.split('\n')
			.filter((line) => /^(llm|agent)\|/.test(line))
			.map((line) => {
				const [section, depth, state, ...label] = line.split('|');
				return { section, depth, state: Number(state), label: label.join('|') };
			});
	const full = rows(fullRoot);
	const variant = rows(variantRoot);
	const shape = (row) => `${row.section}|${row.depth}|${row.state & 0x808}|${row.label}`;
	const fullShape = full.map(shape).join('\n');
	const variantShape = variant.map(shape).join('\n');
	if (fullShape !== variantShape)
		return `the variant's submenus differ from the full driver's:\n--- full\n${fullShape}\n--- variant\n${variantShape}`;
	const live = variant.filter(
		(row) => !(row.state & MF_GRAYED_OR_DISABLED) && !(row.state & 0x800)
	);
	const unexpected = live.filter(
		(row) =>
			!(row.section === 'llm' && row === variant.find((first) => first.section === 'llm')) &&
			!(row.section === 'agent' && row.depth !== '0') &&
			!(row.section === 'agent' && row === variant.find((first) => first.section === 'agent'))
	);
	if (unexpected.length)
		return `the variant has live rows besides the switches: ${unexpected.map((row) => row.label).join(', ')}`;
	// The switch is live exactly where the full menu leaves it live: a paused
	// driver or a configuration that cannot be saved greys it in both.
	const switchLive = (rows) =>
		!(rows.find((row) => row.section === 'llm').state & MF_GRAYED_OR_DISABLED);
	if (switchLive(full) !== switchLive(variant))
		return `the variant's AI switch is ${switchLive(variant) ? 'live' : 'greyed'}, the full driver's ${switchLive(full) ? 'live' : 'greyed'}`;
	return null;
}

function logText(configRoot) {
	const logs = path.join(configRoot, ...SMOKE_LOGS);
	if (!fs.existsSync(logs)) return '';
	return fs
		.readdirSync(logs)
		.filter((name) => /^ErgoptiPlus_\d/.test(name))
		.map((name) => fs.readFileSync(path.join(logs, name), 'utf8'))
		.join('\n');
}

/**
 * Every full Hotstrings menu render a boot logged, in milliseconds. The submenu
 * is built at its first open, so the render that costs is the deferred line; the
 * staged mark only times its publication.
 * @param {string} configRoot
 * @returns {number[]}
 */
function hotstringsRenderTimes(configRoot) {
	return [
		...logText(configRoot).matchAll(
			/MENU\/initMenu: hotstrings menu rendered: \+(\d+) ms|Deferred submenu 'hotstrings_menu' built in (\d+) ms/g
		)
	].map((match) => Number(match[1] ?? match[2]));
}

/**
 * Every deferred submenu build a boot logged: its list, wall time, the cycles
 * its thread ran, the native rows it produced and the driver's probe of it
 * (MenuDeferredProbe: its costliest calls, page faults, I/O and the modules it
 * loaded), which follows each build line. A boot whose probe lines do not pair
 * one to one with its build lines keeps every probe empty rather than a wrong one.
 * @param {string} configRoot
 * @returns {{list: string, ms: number, cycles: number, rows: number, probe: string}[]}
 */
function deferredMenuBuilds(configRoot) {
	const text = logText(configRoot);
	const builds = [
		...text.matchAll(
			/Deferred submenu '([a-z_]+)' built in (\d+) ms, (\d+) thread cycle\(s\) for (\d+) row\(s\)/g
		)
	].map((match) => ({
		list: match[1],
		ms: Number(match[2]),
		cycles: Number(match[3]),
		rows: Number(match[4]),
		probe: ''
	}));
	const probes = [...text.matchAll(/Deferred submenu '([a-z_]+)' probe: ([^\r\n]*)/g)];
	if (
		probes.length === builds.length &&
		probes.every((match, index) => match[1] === builds[index].list)
	)
		probes.forEach((match, index) => (builds[index].probe = match[2]));
	return builds;
}

/**
 * One build's probe as the console and a failure print it.
 * @param {{list: string, probe: string}} build
 * @returns {string}
 */
function deferredBuildProbe(build) {
	return `${build.list} probe: ${build.probe || '(not logged)'}`;
}

/**
 * Whether every deferred submenu build stayed off the locale fallbacks. Every
 * shipped catalogue carries en.json's key set, so a complete active catalogue
 * never needs one; on CI run 44983580030 the Layout submenu's first label
 * candidate, a key no catalogue has, loaded the whole French catalogue inside
 * its build (154 million cycles, 2174 page faults). A build without its probe
 * line cannot be judged and fails too.
 * @param {string} configRoot
 * @returns {string} The first offending build, or '' when there is none.
 */
function deferredBuildFallbackProblem(configRoot) {
	for (const build of deferredMenuBuilds(configRoot)) {
		if (!build.probe) return `the ${build.list} build logged no probe line to judge`;
		const loads = build.probe.match(/i18n\.fallback_loads\.[a-z]+\+\d+/g);
		if (loads)
			return `the ${build.list} build loaded a locale fallback catalogue (${loads.join(', ')}): ${deferredBuildProbe(build)}`;
	}
	return '';
}

// Shortcuts menu builds judged by sealedPendingRowsProblem over the whole run.
let sealedPendingRowsJudged = 0;

/**
 * Whether every Shortcuts menu build found the earlier pending submenus' rows
 * sealed. Its personal shortcuts frame holds receipts of every pending submenu
 * of the tray and checks them after each call out; with their rows in the
 * receipts, capturing and walking the 46 pending submenus made the personal row
 * about 310 million cycles (150 ms) of every build (2026-11-22). Sealed rows
 * leave a receipt with no open row, which the probe's counter moves show
 * without a cycle bound.
 * @param {string} configRoot
 * @returns {string} The first offending build, or '' when there is none.
 */
function sealedPendingRowsProblem(configRoot) {
	for (const build of deferredMenuBuilds(configRoot)) {
		if (build.list !== 'shortcuts_menu') continue;
		if (!build.probe) return `the ${build.list} build logged no probe line to judge`;
		sealedPendingRowsJudged += 1;
		const moves = build.probe.match(/menu\.frame_pending_open_rows\+\d+/g);
		if (moves)
			return `the ${build.list} build held open pending rows in its receipts (${moves.join(', ')}): ${deferredBuildProbe(build)}`;
	}
	return '';
}

/**
 * Whether every Hotstrings menu build stayed an ordinary menu build: none of
 * its rows may cost more thread cycles than a row of the costliest other menu
 * the same boot built. Cycles ignore the time the thread waited on the
 * scheduler or on another process's file scan, and a per-row cost holds when a
 * personal setup adds rows; the reference is measured, not tuned. Measured on
 * 2026-11-21 at 0.11 to 0.24 for the default fixtures and 0.32 for the
 * realistic one; a render that reparses the personal file per metadata
 * question measured 10.9.
 *
 * A thread's cycles still count what ran on it during the build: a timer
 * that interrupted it, the kernel's work for its first file reads. Dev CI
 * of 2026-11-21 (run 44911375064) logged such a stall of about 190 million
 * cycles on one build per boot, whichever menu it fell on: layout_menu at
 * 7.0 million cycles a row in cold boots against 1.2 in warm ones,
 * shortcuts_menu at 2.9 against 0.7 once, and the Hotstrings menu of
 * extension-master-off at 1.52 of a layout_menu row, against 0.10 to 0.16
 * for the same fixture in every other run. The caller boots the fixture a
 * second time before it fails: a cost of the menu's own code repeats there.
 * @param {string} fixture
 * @param {string} configRoot
 * @returns {{problem: string, overBound: boolean}} The problem ('' when every
 *     build is within its bound), and whether it is a cost over the bound
 *     rather than a boot that cannot be judged.
 */
function hotstringsRenderProblem(fixture, configRoot) {
	const builds = deferredMenuBuilds(configRoot).filter((build) => build.rows > 0);
	const others = builds.filter((build) => build.list !== 'hotstrings_menu');
	if (others.length === 0)
		return {
			problem: 'the boot built no other submenu to judge the Hotstrings menu against',
			overBound: false
		};
	const reference = others.reduce((costliest, build) =>
		build.cycles / build.rows > costliest.cycles / costliest.rows ? build : costliest
	);
	const referenceCost = reference.cycles / reference.rows;
	// The smoke opens the whole tray, so every boot builds the Hotstrings menu.
	const hotstrings = builds.filter((build) => build.list === 'hotstrings_menu');
	if (hotstrings.length === 0)
		return { problem: 'the boot logged no Hotstrings menu build with its cost', overBound: false };
	for (const build of hotstrings) {
		const ratio = build.cycles / build.rows / referenceCost;
		console.log(
			`${fixture} Hotstrings menu row cost: ${ratio.toFixed(2)} of a ${reference.list} row ` +
				`(${build.rows} rows in ${build.ms} ms)`
		);
		// Both probes, every boot: a CI stall is attributed from the job log alone.
		console.log(`${fixture} ${deferredBuildProbe(build)}`);
		console.log(`${fixture} ${deferredBuildProbe(reference)}`);
		if (ratio > 1)
			return {
				problem:
					`a Hotstrings menu row cost ${ratio.toFixed(2)} times a row of ${reference.list}, the ` +
					`costliest other menu of the boot (${build.cycles} cycles for ${build.rows} rows in ` +
					`${build.ms} ms; ${reference.cycles} cycles for ${reference.rows} rows); ` +
					`${deferredBuildProbe(build)}; ${deferredBuildProbe(reference)}`,
				overBound: true
			};
	}
	return { problem: '', overBound: false };
}

// boot-work-owners-2026-11-18: the boot's repeated work, judged by owner instead
// of by count. The driver publishes, for its first counter interval, who parsed
// again a text its reader had already parsed ("Document re-parses", "Flat
// re-parses"), who read the config.toml snapshot (each read compares the whole
// snapshot with its private shadow twice) and who deep-compared the migration
// registry with its shadow. Owners are "caller<parent" (the driver's Error().What
// frames; a closure has an empty name), a registry compare prefixed by its
// request ("!" marks a fresh check). This replaces the toml.flat_values,
// toml.document_parse, toml.document_slow_steps, config.snapshot_read and
// config_migrate.registry_deep_compares ceilings: the data-sized counts moved with
// every shared constant, and the read counts only said how many, never which
// reader was new. A boot fails on an owner this table does not name, whatever the
// size of the data; on a named owner doing its work twice, unless its reason
// starts with "each", naming the unit it repeats per; and, over the whole run, on
// a named owner no boot uses any more, so the table only shrinks. "Proof" owners
// need their own genuine read; "debt" owners could reuse an earlier one and are
// listed in TODO.md to be retired.
const BOOT_WORK_OWNERS = {
	'Document re-parses': {
		'ConfigMigrateRun<Func.Prototype.Call':
			'proof: the migration owner classifies the version of its own physical read',
		'ConfigMigratePlan<ConfigMigrateRun':
			'proof: the planner parses the exact bytes it backs up and migrates',
		'ConfigMigrateRespell<ConfigMigratePlan':
			'proof: a migration reads the physical records of hand-edited tables the flat model cannot see (a48bcf5642)',
		'_ConfigMigrateVariantSourceWitness<ConfigMigratePlan':
			'proof: the variant move witnesses the semantic owner of the planned source',
		'_ConfigMigrateVariantBootRefusal<Func.Prototype.Call':
			'proof: a refused or finished migration rereads the file it left',
		'Func.Prototype.Call<ClassifyImage':
			'proof: the migration journal classifies each genuine image it admits',
		'Func.Prototype.Call<ConfigMigrateBoot':
			'proof: the boot journal classifies the too-old image it refuses',
		'ConfigTomlDecodeSnapshot<ConfigTomlReadSnapshot':
			'proof: the served snapshot is decoded apart from its private shadow',
		'ConfigTomlDecodeSnapshot<Func.Prototype.Call':
			'proof: the private shadow the served snapshot is compared against'
	},
	'Flat re-parses': {
		'_ConfigMigrateParse<ConfigMigrateRun':
			'proof: the version check compares a second read against the first',
		'_ConfigMigrateParse<ConfigMigratePlan':
			'proof: the planner parses the exact bytes it backs up and migrates'
	},
	'Snapshot reads': {
		'ParseConfigTomlFile<Auto-execute': 'proof: the boot decodes and publishes the bootstrap cache',
		'ConfigTomlBootSnapshot<_FeatureStateAdmitBootCache':
			'proof: the boot read stretch serves every bootstrap consumer from this one read',
		'ConfigTomlBootReadsRelease<Auto-execute':
			'proof: the closing stretch proves the served snapshot is still the native generation',
		'_ConfigFullSaveCaptureOptionalBootSource<_ConfigFullSaveRequest':
			'proof: the boot full save captures the generation it is about to rewrite'
	},
	'Registry deep compares': {
		'prepare:ConfigMigrateBoot<ConfigSchemaPrepareSource':
			'proof: the boot prepares its source against the live registry',
		'prepare:ClassifyImage<ConfigMigrateBoot':
			'proof: the prepared image is classified with the live registry',
		'boot:ConfigMigrateBoot<Auto-execute':
			'each side of the migration: the boot request proves the registry before the migration runs and again before it admits the result',
		'boot:<Func.Prototype.Call':
			'each durable effect: every native write of the boot migration compares the registry afresh (MigrationRegistryAdmission)',
		'boot:ClassifyImage<ConfigMigrateBoot':
			'proof: the migrated image is classified with the live registry',
		'capture_read:ConfigMigrateBoot<Func.Prototype.Call':
			'proof: the first snapshot read of the boot read stretch proves the registry once',
		'capture_read:<Func.Prototype.Call':
			'proof: the admission of that first read, before the stretch memo holds the proof',
		'close_boot_reads!:ConfigMigrateBoot<ConfigMigrateBootReadsClose':
			'proof: the closing stretch compares once afresh, so a registry changed while it was open is reported'
	}
};
const SEEN_WORK_OWNERS = new Set();

// What a new owner of each kind of work should do instead of being named.
const BOOT_WORK_ADVICE = {
	'Document re-parses': 'reuse the first parse (a cached read, the admitted snapshot document)',
	'Flat re-parses': 'reuse the first parse (a cached read, the admitted snapshot document)',
	'Snapshot reads': 'read through the boot read stretch (ConfigTomlBootSnapshot)',
	'Registry deep compares':
		'share the open proof (ConfigMigrateWithRegistryProof or the boot read stretch)'
};

/**
 * Whether the boot published its first counter record: the interval flush that
 * publishes the owner records ran.
 * @param {string} configRoot
 * @returns {string} The problem, or '' when every boot flushed its counters.
 */
function bootCounterProblem(configRoot) {
	return /\[Perf\] Interval counters \(0 ms\): /.test(logText(configRoot))
		? ''
		: 'no boot counter record was logged';
}

/**
 * Every boot's work by owner, read from the driver's first owner records: one
 * entry per kind of work, record and owner.
 * @param {string} configRoot
 * @returns {Array<{kind: string, owner: string, count: number}>}
 */
function bootWorkOwners(configRoot) {
	const kinds = Object.keys(BOOT_WORK_OWNERS).join('|');
	const records = new RegExp(`\\[Perf\\] (${kinds}) by owner \\(0 ms\\): ([^\\n]*)`, 'g');
	const owners = [];
	for (const match of logText(configRoot).matchAll(records))
		for (const pair of match[2].replace(/\.\s*$/, '').split(' ')) {
			const split = pair.lastIndexOf('=');
			owners.push({
				kind: match[1],
				owner: pair.slice(0, split),
				count: Number(pair.slice(split + 1))
			});
		}
	return owners;
}

/**
 * Whether every boot's repeated work belongs to an owner named in
 * BOOT_WORK_OWNERS, each doing it once unless its reason says what it repeats per.
 * @param {string} fixture
 * @param {string} configRoot
 * @returns {string} The first unnamed or doubled owner, or '' when there is none.
 */
function bootWorkProblem(fixture, configRoot) {
	const owners = bootWorkOwners(configRoot);
	for (const kind of Object.keys(BOOT_WORK_OWNERS))
		console.log(
			`${fixture} boot ${kind.toLowerCase()}: ${
				owners
					.filter((entry) => entry.kind === kind)
					.map(({ owner, count }) => `${owner}=${count}`)
					.join(' ') || 'none'
			}`
		);
	for (const { kind, owner } of owners) SEEN_WORK_OWNERS.add(`${kind}:${owner}`);
	const unnamed = owners.find(({ kind, owner }) => !Object.hasOwn(BOOT_WORK_OWNERS[kind], owner));
	if (unnamed)
		return (
			`the boot's ${unnamed.kind.toLowerCase()} by owner include ${unnamed.owner} (${unnamed.count}), ` +
			`which BOOT_WORK_OWNERS does not name: ${BOOT_WORK_ADVICE[unnamed.kind]}, ` +
			'or name this owner and its reason there'
		);
	const doubled = owners.find(
		({ kind, owner, count }) => count > 1 && !BOOT_WORK_OWNERS[kind][owner].startsWith('each ')
	);
	if (doubled)
		return (
			`${doubled.owner} did its ${doubled.kind.toLowerCase()} work ${doubled.count} times in one boot, ` +
			`but its reason names one: ${BOOT_WORK_OWNERS[doubled.kind][doubled.owner]}`
		);
	return '';
}

/**
 * The named owners no boot of this run used: retired work whose name must leave
 * BOOT_WORK_OWNERS, so the table only ever shrinks.
 * @returns {string[]}
 */
function staleWorkOwners() {
	return Object.entries(BOOT_WORK_OWNERS).flatMap(([kind, owners]) =>
		Object.keys(owners)
			.filter((owner) => !SEEN_WORK_OWNERS.has(`${kind}:${owner}`))
			.map((owner) => `${kind}:${owner}`)
	);
}

// These fields are foreign data after the dedicated Metrics bindings retired.
// The real boot and its existing acknowledged full save must retain both their
// values and their independently written source comments.
// Valid TOML literal settings and a numeric-looking editor section exercise
// both typed admission and the single-key consumer across the real full save.
const CONFIG_TYPES_FIXTURE = 'literal-config-types';
const CONFIG_TYPES_SOURCE =
	"[script]\nlocale = 'en'\nlog_level = 'DEBUG'\n" + '[personal_editor]\ndefault_section = "001"\n';

const RETIRED_METRICS_SOURCE =
	'# retained legacy dashboard bindings\n[metrics]\n' +
	'metrics_shortcut_typing = "Ctrl+Alt+M" # retained typing\n' +
	'metrics_shortcut_apps = { future = { keep = 9 }, enabled = false } # retained apps\n';
if (Object.keys(SEEDED_CONFIGS).length < 4) {
	throw new Error(
		'full AHK startup smoke: the migration corpus holds fewer than three Windows releases'
	);
}
const AHK_CANDIDATES = [
	'C:\\Program Files\\AutoHotkey\\v2\\AutoHotkey64.exe',
	'C:\\Program Files\\AutoHotkey\\v2\\AutoHotkey.exe',
	'C:\\Program Files (x86)\\AutoHotkey\\v2\\AutoHotkey.exe'
];

function fail(message) {
	console.error(`\x1b[31m[ERROR] full AHK startup smoke: ${message}\x1b[0m`);
	return 1;
}

/**
 * Every line of a boot's logs a user would have been shown as an error.
 * @param {string} configRoot
 * @returns {string[]}
 */
function loggedErrors(configRoot) {
	const logs = path.join(configRoot, ...SMOKE_LOGS);
	if (!fs.existsSync(logs)) return [];
	const found = [];
	for (const name of fs.readdirSync(logs)) {
		const file = path.join(logs, name);
		// ErgoptiPlus_errors_*.log repeats every WARNING and ERROR of the main log.
		if (!name.endsWith('.log') || name.includes('errors_') || !fs.statSync(file).isFile()) continue;
		for (const line of fs.readFileSync(file, 'utf8').split(/\r?\n/)) {
			if (/\[(ERROR|FATAL)\]/.test(line) || line.includes('the error window for')) {
				found.push(`${name}: ${line.trim()}`);
			}
		}
	}
	return found;
}

/**
 * Fails a boot that reached ready with an error logged (hardening-a).
 * @param {string} label
 * @param {string} configRoot
 * @returns {number|null} exit code, or null when the logs are clean
 */
function failOnLoggedErrors(label, configRoot) {
	const errors = loggedErrors(configRoot);
	if (errors.length === 0) return null;
	return fail(
		`${label} reached ready with ${errors.length} error line(s):\n${errors.slice(0, 12).join('\n')}`
	);
}

/**
 * Checks the script-chord receipt a ready boot wrote: every hotkey of the plan
 * exists under its criterion, and exactly the expected slots run an action.
 * @param {string} configRoot
 * @param {string[]|null} running Slots expected to run, or null to skip that part.
 * @returns {string|null} The problem, or null when the receipt holds.
 */
function scriptChordReceiptProblem(configRoot, running) {
	const receipt = path.join(configRoot, 'script-chords.txt');
	if (!fs.existsSync(receipt)) return 'the boot wrote no script-chord receipt';
	const rows = fs
		.readFileSync(receipt, 'utf8')
		.replace(/^\uFEFF/, '')
		.split(/\r?\n/)
		.filter(Boolean)
		.map((line) => line.split('|'));
	if (rows.length !== 3 * SCRIPT_CHORD_SLOTS.length)
		return `expected ${3 * SCRIPT_CHORD_SLOTS.length} script chord hotkeys, the plan registered ${rows.length}`;
	const missing = rows.filter((row) => row[2] !== '1');
	if (missing.length > 0)
		return `script chords not registered: ${missing.map((r) => r.join('|')).join(', ')}`;
	if (running === null) return null;
	for (const [hotkey, slot, , runs] of rows) {
		const expected = running.includes(slot) ? '1' : '0';
		if (runs !== expected)
			return `${hotkey} (${slot}) runs=${runs}, expected ${expected}: the chord ${expected === '1' ? 'must run its preset' : 'must stay with the system'}`;
	}
	return null;
}

/**
 * Checks the existing native startup publisher's fresh source-process receipt.
 * @param {string} configRoot Exclusive smoke directory.
 * @param {number} pid Native PID returned by the synchronous launcher.
 * @param {string} nonce Current launch's private nonce.
 * @param {string} ahk Selected interpreter.
 * @returns {string|null} Refusal reason, or null for complete source readiness.
 */
function startupReceiptProblem(configRoot, pid, nonce, ahk) {
	const file = path.join(configRoot, 'ready.json');
	if (!fs.existsSync(file)) return 'the boot published no fresh readiness receipt';
	let receipt;
	try {
		receipt = JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, ''));
	} catch (error) {
		return 'the readiness receipt cannot be read: ' + error.message;
	}
	if (
		!receipt ||
		typeof receipt !== 'object' ||
		Array.isArray(receipt) ||
		Object.keys(receipt).sort().join('|') !==
			[
				'schema_version',
				'nonce',
				'pid',
				'executable',
				'compiled',
				'build_commit',
				'bundle_identity',
				'phase',
				'driver_ready',
				'menu_ready',
				'logs_flushed'
			]
				.sort()
				.join('|') ||
		receipt.schema_version !== 1 ||
		receipt.nonce !== nonce ||
		!Number.isSafeInteger(pid) ||
		pid <= 0 ||
		receipt.pid !== pid ||
		receipt.compiled !== false ||
		receipt.phase !== 'ready' ||
		receipt.driver_ready !== true ||
		receipt.menu_ready !== true ||
		receipt.logs_flushed !== true ||
		typeof receipt.executable !== 'string' ||
		path.win32.normalize(receipt.executable).toLowerCase() !==
			path.win32.normalize(path.resolve(ahk)).toLowerCase()
	)
		return 'the readiness receipt is foreign or incomplete';
	return null;
}

/**
 * Requires a committed existing full-save generation from this exact launch.
 * @param {string} configRoot Exclusive smoke directory.
 * @param {number} pid Launched native PID.
 * @param {string} nonce Current launch nonce, including warm reloads.
 * @returns {string|null} Refusal reason, or null for a committed generation.
 */
function fullSaveReceiptProblem(configRoot, pid, nonce) {
	const file = path.join(configRoot, 'full-save.json');
	if (!fs.existsSync(file)) return 'the boot published no fresh full-save receipt';
	let receipt;
	try {
		receipt = JSON.parse(fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, ''));
	} catch (error) {
		return 'the full-save receipt cannot be read: ' + error.message;
	}
	if (
		!receipt ||
		typeof receipt !== 'object' ||
		Array.isArray(receipt) ||
		Object.keys(receipt).sort().join('|') !==
			['schema_version', 'nonce', 'pid', 'requested', 'committed', 'settled', 'pending']
				.sort()
				.join('|') ||
		receipt.schema_version !== 1 ||
		!/^[0-9a-f]{32}$/.test(nonce) ||
		receipt.nonce !== nonce ||
		!Number.isSafeInteger(pid) ||
		pid <= 0 ||
		receipt.pid !== pid ||
		!Number.isSafeInteger(receipt.requested) ||
		receipt.requested <= 0 ||
		!Number.isSafeInteger(receipt.committed) ||
		receipt.committed < receipt.requested ||
		!Number.isSafeInteger(receipt.settled) ||
		receipt.settled < receipt.requested ||
		receipt.pending !== false
	)
		return 'the full-save receipt is foreign or its generation is not committed';
	return null;
}

/**
 * Checks the actual saved image after the boot generation has committed.
 * @param {string} configRoot Exclusive startup fixture directory.
 * @returns {string | null} Closed refusal text, without configuration contents.
 */
function retiredMetricsProblem(configRoot) {
	let saved;
	let decoded;
	try {
		// The native ordinary writer emits a UTF-8 BOM; it is encoding metadata,
		// outside the unknown logical records checked below.
		saved = fs
			.readFileSync(path.join(configRoot, 'config/autohotkey/config.toml'), 'utf8')
			.replace(/^\uFEFF/, '');
		decoded = parseToml(saved);
	} catch {
		return 'the retired Metrics full-save image is missing or invalid';
	}
	const rows = saved.split('\n');
	for (const record of RETIRED_METRICS_SOURCE.trimEnd().split('\n')) {
		if (rows.filter((row) => row === record).length !== 1)
			return 'the retired Metrics full save did not preserve an unowned source record exactly once';
	}
	const metrics = decoded.metrics;
	if (
		metrics?.metrics_shortcut_typing !== 'Ctrl+Alt+M' ||
		metrics?.metrics_shortcut_apps?.future?.keep !== 9 ||
		metrics?.metrics_shortcut_apps?.enabled !== false
	)
		return 'the retired Metrics full save changed an unowned typed value';
	return null;
}

/**
 * Receives live string types and independently parses the acknowledged disk image.
 * @param {string} configRoot Exclusive startup fixture directory.
 * @param {number} pid Current launch PID.
 * @param {string} nonce Current launch nonce.
 * @returns {string|null} Refusal reason, or null for matching live and saved data.
 */
function configTypesProblem(configRoot, pid, nonce) {
	let receipt, saved;
	try {
		receipt = JSON.parse(
			fs.readFileSync(path.join(configRoot, 'config-types.json'), 'utf8').replace(/^\uFEFF/, '')
		);
		saved = parseToml(
			fs
				.readFileSync(path.join(configRoot, 'config/autohotkey/config.toml'), 'utf8')
				.replace(/^\uFEFF/, '')
		);
	} catch {
		return 'the configuration type receipt or saved image is missing or invalid';
	}
	if (
		receipt?.pid !== pid ||
		receipt?.nonce !== nonce ||
		receipt?.locale !== 'en' ||
		receipt?.level !== 'DEBUG' ||
		receipt?.section !== '001'
	)
		return 'the configuration type receipt is foreign or the live strings changed';
	if (
		saved.script?.locale !== 'en' ||
		saved.script?.log_level !== 'DEBUG' ||
		saved.personal_editor?.default_section !== '001'
	)
		return 'the configuration full save changed a typed string';
	return null;
}

function logTail(configRoot) {
	// Under the smoke, boot puts the default logs folder at
	// <smoke dir>\<AppDirsWindowsLogsRelative()>.
	const logs = path.join(configRoot, ...SMOKE_LOGS);
	if (!fs.existsSync(logs)) return '';
	const files = fs
		.readdirSync(logs)
		.filter((name) => name.includes('errors_') || /^ErgoptiPlus_\d/.test(name))
		.map((name) => path.join(logs, name));
	return files
		.map((file) => {
			const lines = fs.readFileSync(file, 'utf8').trim().split(/\r?\n/);
			const omitted =
				lines.length > 12
					? `${lines.length - 12} earlier lines omitted from this console preview; inspect the startup diagnostic receipt for capture completeness.\n`
					: '';
			return `${path.basename(file)}:\n${omitted}${lines.slice(-12).join('\n')}`;
		})
		.join('\n');
}

async function main() {
	if (process.platform !== 'win32') {
		console.log('\x1b[33m[SKIP] full AHK startup smoke — AutoHotkey is Windows-only.\x1b[0m');
		return 0;
	}
	// CI names its interpreter: a missing one there is a failure, not a skip.
	const named = process.env.ERGOPTI_AHK_EXE || '';
	if (named && !fs.existsSync(named))
		return fail(`ERGOPTI_AHK_EXE names a missing interpreter: ${named}`);
	const ahk = named || AHK_CANDIDATES.find((candidate) => fs.existsSync(candidate));
	if (!ahk) {
		console.log('\x1b[33m[SKIP] full AHK startup smoke — AutoHotkey v2 is not installed.\x1b[0m');
		return 0;
	}
	if (!fs.existsSync(ENTRY)) return fail(`entry point missing: ${ENTRY}`);

	const productionForwarder = path.join(WINDOWS, '_generated/personal_shortcuts.ahk');
	const official = process.env.GITHUB_ACTIONS === 'true';
	if (official && !process.env.RUNNER_TEMP)
		throw new Error('Official startup diagnostics require RUNNER_TEMP.');
	const diagnostics = createStartupDiagnostics(
		process.env.RUNNER_TEMP || os.tmpdir(),
		official ? 'github' : 'local',
		{
			owner: path.join(__dirname, 'test-ahk-full-startup-smoke.cjs'),
			fixture_helper: path.join(__dirname, 'lib/ahk-startup-fixture.cjs'),
			entry: ENTRY,
			observer: path.join(WINDOWS, 'tests/fixtures/startup_full_save_observer.ahk'),
			interpreter: ahk
		},
		official
			? {
					source_sha: process.env.GITHUB_SHA,
					run_id: process.env.GITHUB_RUN_ID,
					run_attempt: process.env.GITHUB_RUN_ATTEMPT,
					job: process.env.GITHUB_JOB
				}
			: null
	);
	let scratch, code, wrapper, originalForwarder;
	let forwarderObserved = false;
	let passed = false;
	let cleanupComplete = false;
	let stage = 'setup';
	try {
		scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-full-startup-'));
		originalForwarder = fs.existsSync(productionForwarder)
			? fs.readFileSync(productionForwarder)
			: null;
		forwarderObserved = true;
		code = createStartupCodeFixture(path.join(scratch, 'code'), WINDOWS);
		wrapper = path.join(code.windows, `.ergopti_startup_smoke_${process.pid}.ahk`);
		// The private entry preserves relative includes without sharing writable
		// generated code. Its identity cannot replace the maintainer's live driver.
		fs.writeFileSync(
			wrapper,
			'\uFEFF#Requires AutoHotkey v2.0+\n_DriverStartupSmokeInspect := _StartupSmokeReceipts\n_DriverStartupSmokeInspectShell := _StartupSmokeShellReceipt\n_DriverStartupSmokeInspectAdmission := _StartupSmokeAdmissionReceipt\n_DriverStartupSmokeInspectBootstrap := _StartupSmokeEarlyClick\n#Include ErgoptiPlus.ahk\n' +
				'_StartupSmokeEarlyClick(*) {\n\tglobal _TrayStartupClick\n\t_TrayStartupClick.PopupFn := (*) => SetTimer(_StartupSmokePumpReceipt, -1)\n\tPostMessage(0x404, 0, 0x205, , A_ScriptHwnd)\n}\n' +
				'_StartupSmokePumpReceipt(*) {\n\tglobal _TrayStartupClick, _DriverReady\n\tif !_TrayStartupClick.Pending || (IsSet(_DriverReady) && _DriverReady) || _TrayStartupClick.MenuLoopOpen\n\t\tthrow Error("the retained probe must leave bootstrap and timers running")\n\tFileAppend("pumped", EnvGet("ERGOPTI_STARTUP_SMOKE_DIR") . "\\startup-pump.txt", "UTF-8")\n}\n' +
				'_StartupSmokeReceipts(*) {\n\tif EnvGet("ERGOPTI_STARTUP_SMOKE_EXPECT_READ_ONLY") != "1"\n\t\t_StartupSmokeFullSaveReceipt()\n\t_StartupSmokeConfigTypesReceipt()\n\t_ScriptChordSmokeReceipt()\n\t_LayoutExtensionSmokeReceipt()\n\t_StartupSmokeOpenTray(A_TrayMenu.Handle, Map())\n\tif EnvGet("ERGOPTI_STARTUP_SMOKE_EXPECT_AI_OFF") == "1"\n\t\t_StartupSmokeAiOffMenus()\n}\n' +
				'_StartupSmokeAiOffMenus() {\n\tLines := _StartupSmokeMenuDump("root", A_TrayMenu.Handle, 0, 0)\n\tLines .= _StartupSmokeMenuDump("llm", _StartupSmokeMenuFind(A_TrayMenu.Handle, t("menu.llm.title")), 0)\n\tLines .= _StartupSmokeMenuDump("agent", _AiOffVariant_TrayChild(t("menu.agent.title")), 0)\n\tFileAppend(t("menu.agent.title") . "`n", EnvGet("ERGOPTI_STARTUP_SMOKE_DIR") . "\\ai-off-agent-title.txt", "UTF-8")\n\tFileAppend(Lines, EnvGet("ERGOPTI_STARTUP_SMOKE_DIR") . "\\ai-off-menus.txt", "UTF-8")\n\tSettled := AiOffVariant_Refresh()\n\tFileAppend((AiGraph_IsOff() ? "off" : "full") . "|" . (Settled ? 1 : 0), EnvGet("ERGOPTI_STARTUP_SMOKE_DIR") . "\\ai-off-variant.txt", "UTF-8")\n}\n' +
				'_StartupSmokeMenuFind(Handle, Title) {\n\tloop TrayMenuHandleItemCount(Handle) {\n\t\tSub := TrayMenuSubmenuHandle(Handle, A_Index - 1)\n\t\tif !Sub\n\t\t\tcontinue\n\t\tif _StartupSmokeMenuText(Handle, A_Index - 1) == Title\n\t\t\treturn Sub\n\t\tif Found := _StartupSmokeMenuFind(Sub, Title)\n\t\t\treturn Found\n\t}\n\treturn 0\n}\n' +
				'_StartupSmokeMenuText(Handle, Position) {\n\tText := Buffer(2048, 0)\n\tDllCall("GetMenuStringW", "ptr", Handle, "uint", Position, "ptr", Text, "int", 1024, "uint", 0x400)\n\treturn StrGet(Text, "UTF-16")\n}\n' +
				'_StartupSmokeMenuDump(Section, Handle, Depth, MaxDepth := 99) {\n\tif !Handle || Depth > MaxDepth\n\t\treturn ""\n\tLines := ""\n\tloop TrayMenuHandleItemCount(Handle) {\n\t\tState := DllCall("GetMenuState", "ptr", Handle, "uint", A_Index - 1, "uint", 0x400, "uint")\n\t\tLines .= Section . "|" . Depth . "|" . (State & 0xFFFF) . "|" . _StartupSmokeMenuText(Handle, A_Index - 1) . "`n"\n\t\tLines .= _StartupSmokeMenuDump(Section, TrayMenuSubmenuHandle(Handle, A_Index - 1), Depth + 1, MaxDepth)\n\t}\n\treturn Lines\n}\n' +
				'_StartupSmokeOpenTray(Handle, Seen) {\n\tif Seen.Has(Handle)\n\t\treturn\n\tSeen[Handle] := true\n\tMenuPopulation_OnInitPopup(Handle)\n\tloop TrayMenuHandleItemCount(Handle) {\n\t\tSub := TrayMenuSubmenuHandle(Handle, A_Index - 1)\n\t\tif Sub\n\t\t\t_StartupSmokeOpenTray(Sub, Seen)\n\t}\n}\n' +
				'_StartupSmokeShellReceipt(*) {\n\tglobal _TrayRootBootDetailsPending, _TrayStartupClick, _DriverReady, _DriverMenuReady, _MenuStartupCommands, _BootHotstringsReceipt\n\tif _DriverReady || !_DriverMenuReady || _TrayRootBootDetailsPending\n\t\tthrow Error("the complete configured root must be published before input readiness")\n\tif !IsSet(_BootHotstringsReceipt) || !HookDispatcher._started\n\t\tthrow Error("the keyboard must be registered before the configured root is built")\n\tif _TrayStartupClick.RequestCount != 1\n\t\tthrow Error("the early native context request was lost")\n\tglobal _StartupSmokeSelections\n\tSelections := []\n\t_StartupSmokeSelections := Selections\n\tMenuCommandRun((*) => Selections.Push(1), [])\n\tif Selections.Length || _MenuStartupCommands.Pending.Length != 1\n\t\tthrow Error("an early feature command bypassed startup admission")\n\tRows := Map()\n\tloop TrayMenuItemCount(A_TrayMenu) {\n\t\tText := Buffer(2048, 0)\n\t\tDllCall("GetMenuStringW", "ptr", A_TrayMenu.Handle, "uint", A_Index - 1, "ptr", Text, "int", 1024, "uint", 0x400)\n\t\tRows[StrGet(Text, "UTF-16")] := DllCall("GetMenuState", "ptr", A_TrayMenu.Handle, "uint", A_Index - 1, "uint", 0x400, "uint")\n\t}\n\tFeatures := 0\n\tfor _, Entry in MenuManifest_LoadTopLevel() {\n\t\tif !(Entry is Map) || !Entry.Get("boot_deferred", false) || !Entry.Has("i18n") || !_MR_IsForAhk(Entry)\n\t\t\tcontinue\n\t\tTitle := t(Entry["i18n"])\n\t\tfor Label in Rows {\n\t\t\tif (Label == Title || InStr(Label, Title . " ") == 1) {\n\t\t\t\tFeatures += 1\n\t\t\t\tbreak\n\t\t\t}\n\t\t}\n\t}\n\tif Features < 4\n\t\tthrow Error("the complete configured root must carry its boot-deferred feature rows")\n\tif Rows.Has(t("common.loading")) || Rows.Has(t("menu.global.starting"))\n\t\tthrow Error("the usable root still advertises driver startup")\n\tfor Key in ["menu.global.suspend", "menu.global.reload", "menu.global.quit"] {\n\t\t; The row may carry its script chord after a tab (ScriptShortcutTrayLabel).\n\t\tTitle := t(Key), Label := ""\n\t\tfor Row in Rows\n\t\t\tif (Row == Title || InStr(Row, Title . "`t") == 1)\n\t\t\t\tLabel := Row\n\t\tif Label == "" || (Rows[Label] & 3) || (Rows[Label] & 0x10)\n\t\t\tthrow Error("the configured root has no enabled command for " . Key)\n\t}\n\tFileAppend("ready", EnvGet("ERGOPTI_STARTUP_SMOKE_DIR") . "\\tray-shell.txt", "UTF-8")\n}\n' +
				'_StartupSmokeAdmissionReceipt(*) {\n\tglobal _StartupSmokeSelections\n\tExpected := (EnvGet("ERGOPTI_STARTUP_SMOKE_EXPECT_SUSPENDED") == "1" || _DriverSmokeInputQuarantined) ? 0 : 1\n\tStarted := A_TickCount\n\tif Expected\n\t\twhile !_StartupSmokeSelections.Length && !TickExpired(Started, 1000)\n\t\t\tSleep(10)\n\telse\n\t\tSleep(50)\n\tif _StartupSmokeSelections.Length != Expected\n\t\tthrow Error("retained startup selection did not obey restored pause or execute exactly once")\n}\n' +
				'_StartupSmokeFullSaveReceipt() {\n\tglobal DriverPid\n\t_StartupSmokeRequireFullSaveAcknowledged()\n\tSaveState := _ConfigFullSaveCoordinator()\n\tPreviousCritical := Critical("On")\n\ttry {\n\t\tRequested := SaveState.requested_generation\n\t\tCommitted := SaveState.committed_generation\n\t\tSettled := SaveState.settled_generation\n\t\tPending := _ConfigFullSaveHasPending()\n\t} finally Critical(PreviousCritical)\n\tNonce := EnvGet("ERGOPTI_STARTUP_SMOKE_NONCE")\n\tif !RegExMatch(Nonce, "^[0-9a-f]{32}$")\n\t\tthrow ValueError("Invalid startup full-save nonce.")\n\tReceipt := \'{"schema_version":1,"nonce":\' . JsonStringLiteral(Nonce)\n\t\t. \',"pid":\' . DriverPid . \',"requested":\' . Requested\n\t\t. \',"committed":\' . Committed . \',"settled":\' . Settled\n\t\t. \',"pending":\' . (Pending ? "true" : "false") . \'}\' . "`n"\n\tif !FSWriteCreateDurable(EnvGet("ERGOPTI_STARTUP_SMOKE_DIR") . "\\full-save.json", Receipt)\n\t\tthrow Error("The startup full-save receipt could not be created durably.")\n}\n' +
				'_ScriptChordSmokeReceipt() {\n' +
				'\tglobal _ScriptAltGrChordRows\n' +
				'\tLines := ""\n' +
				'\tfor Row in _ScriptAltGrChordRows {\n' +
				'\t\tHotIf(Row["criterion"])\n' +
				'\t\ttry {\n\t\t\tHotkey(Row["hotkey"], "On")\n\t\t\tRegistered := 1\n' +
				'\t\t} catch as Missing {\n\t\t\tRegistered := "0 (" . Missing.Message . ")"\n\t\t}\n' +
				'\t\tHotIf()\n' +
				'\t\tLines .= Row["hotkey"] . "|" . Row["slot"] . "|" . Registered . "|" . (ScriptShortcutSlotRunsAction(Row["slot"], false) ? 1 : 0) . "`n"\n' +
				'\t}\n' +
				'\tFileAppend(Lines, EnvGet("ERGOPTI_STARTUP_SMOKE_DIR") . "\\script-chords.txt", "UTF-8")\n}\n' +
				'_LayoutExtensionSmokeReceipt(*) {\n' +
				'\tglobal Features, HSE_RegistryByGroup\n' +
				'\tif !IsSet(Features) || !IsSet(HSE_RegistryByGroup)\n\t\treturn\n' +
				'\tDesired := MasterGateDesiredFeatures(Features)["hotstrings"]\n' +
				'\tCategory := "ext:startup_probe:words"\n' +
				'\tif !Desired.Has("groups") || !Desired["groups"].Has(Category)\n\t\treturn\n' +
				'\tState := Desired["groups"][Category] . "|" . Desired["modules"][Category]["wanted"]\n' +
				'\tState .= "|" . HSE_RegistryByGroup.Has(Category . ".wanted") . "|" . HSE_RegistryByGroup.Has(Category . ".hidden")\n' +
				'\tFileAppend(State, EnvGet("ERGOPTI_STARTUP_SMOKE_DIR") . "\\extension-receipt.txt", "UTF-8")\n}\n' +
				fs
					.readFileSync(path.join(WINDOWS, 'tests/fixtures/startup_full_save_observer.ahk'), 'utf8')
					.replace(/^\uFEFF/, '') +
				fs
					.readFileSync(
						path.join(WINDOWS, 'tests/fixtures/startup_config_types_observer.ahk'),
						'utf8'
					)
					.replace(/^\uFEFF/, ''),
			'utf8'
		);
		for (const fixture of [
			'fresh-config',
			'existing-config',
			'suspend-marker',
			'extension-neutral',
			'extension-enabled',
			'extension-master-off',
			'retired-metrics-config',
			TOO_OLD_FIXTURE,
			AI_OFF_FIXTURE,
			CONFIG_TYPES_FIXTURE,
			REALISTIC_HOTSTRINGS_FIXTURE,
			...Object.keys(CHORD_CONFIGS),
			...Object.keys(SEEDED_CONFIGS)
		]) {
			// A local run may name one fixture; CI never sets it.
			if (
				process.env.ERGOPTI_STARTUP_SMOKE_ONLY &&
				fixture !== process.env.ERGOPTI_STARTUP_SMOKE_ONLY
			)
				continue;
			clearAiOffVariant(code.windows);
			stage = `${fixture}/setup`;
			const configRoot = path.join(scratch, fixture);
			fs.mkdirSync(configRoot, { recursive: true });
			if (fixture === CONFIG_TYPES_FIXTURE) {
				const config = path.join(configRoot, 'config', 'autohotkey');
				fs.mkdirSync(config, { recursive: true });
				writeSeededConfig(path.join(config, 'config.toml'), CONFIG_TYPES_SOURCE);
			}
			if (fixture === 'retired-metrics-config') {
				const config = path.join(configRoot, 'config', 'autohotkey');
				fs.mkdirSync(config, { recursive: true });
				writeSeededConfig(path.join(config, 'config.toml'), RETIRED_METRICS_SOURCE);
			}
			if (fixture === AI_OFF_FIXTURE) {
				const config = path.join(configRoot, 'config', 'autohotkey');
				fs.mkdirSync(config, { recursive: true });
				writeSeededConfig(path.join(config, 'config.toml'), AI_OFF_CONFIG);
			}
			if (fixture === REALISTIC_HOTSTRINGS_FIXTURE) {
				const config = path.join(configRoot, 'config');
				fs.mkdirSync(path.join(config, 'autohotkey'), { recursive: true });
				fs.mkdirSync(path.join(config, 'hotstrings'), { recursive: true });
				writeSeededConfig(
					path.join(config, 'autohotkey', 'config.toml'),
					REALISTIC_HOTSTRINGS_CONFIG
				);
				fs.writeFileSync(
					path.join(config, 'personal_dynamic_hotstrings.ahk'),
					REALISTIC_USER_CODE_SOURCE
				);
				for (let file = 1; file <= 3; file += 1)
					fs.writeFileSync(
						path.join(config, 'hotstrings', `personal_${file}.toml`),
						realisticPersonalHotstrings(file)
					);
			}
			if (fixture === 'suspend-marker') {
				// ai-disabled-runtime-inert-2026-10-20 (#97): a boot with the AI off
				// binds no AI hotkey, so only an AI-on paused boot still proves that
				// the hotkeys its pause deferred are activated on resume.
				const config = path.join(configRoot, 'config', 'autohotkey');
				fs.mkdirSync(config, { recursive: true });
				writeSeededConfig(path.join(config, 'config.toml'), SUSPEND_MARKER_CONFIG);
			}
			if (SEEDED_CONFIGS[fixture]) {
				const config = path.join(configRoot, 'config', 'autohotkey');
				fs.mkdirSync(config, { recursive: true });
				writeSeededConfig(
					path.join(config, 'config.toml'),
					fs.readFileSync(SEEDED_CONFIGS[fixture], 'utf8')
				);
			}
			if (CHORD_CONFIGS[fixture]) {
				const config = path.join(configRoot, 'config', 'autohotkey');
				fs.mkdirSync(config, { recursive: true });
				writeSeededConfig(path.join(config, 'config.toml'), CHORD_CONFIGS[fixture].toml);
			}
			if (fixture === TOO_OLD_FIXTURE) {
				const config = path.join(configRoot, 'config', 'autohotkey');
				fs.mkdirSync(config, { recursive: true });
				fs.writeFileSync(path.join(config, 'config.toml'), TOO_OLD_SOURCE);
			}
			const extensionFixture = fixture.startsWith('extension-');
			const selected = fixture !== 'extension-neutral';
			const effective = fixture === 'extension-enabled';
			if (extensionFixture) {
				const pack = path.join(configRoot, 'config', 'extensions', 'startup_probe');
				fs.mkdirSync(path.join(pack, 'hotstrings'), { recursive: true });
				fs.writeFileSync(path.join(pack, 'manifest.toml'), '[extension]\nname = "Startup probe"\n');
				fs.writeFileSync(
					path.join(pack, 'hotstrings', 'words.toml'),
					'[[wanted]]\n"ergopti_startup_probe_wanted" = "Wanted"\n[[hidden]]\n"ergopti_startup_probe_hidden" = "Hidden"\n'
				);
				const config = path.join(configRoot, 'config', 'autohotkey');
				fs.mkdirSync(config, { recursive: true });
				writeSeededConfig(
					path.join(config, 'config.toml'),
					'[category_enabled]\nhotstrings = ' +
						effective +
						'\n' +
						(selected
							? '[hotstrings.groups]\n"ext:startup_probe:words" = true\n' +
								'[hotstrings.modules."ext:startup_probe:words"]\nwanted = true\n'
							: '')
				);
			}
			const markerBearing = fixture === 'suspend-marker';
			const marker = path.join(configRoot, 'suspend_restore.marker');
			if (markerBearing) fs.writeFileSync(marker, '1\n', 'utf8');
			prepareStartupPersonalInclude(code.windows, path.join(configRoot, 'config'));
			// The fixture as it stands before its first boot: a Hotstrings menu cost
			// over its bound is measured again by booting this copy.
			const confirmationRoot = path.join(scratch, 'confirmation', fixture);
			fs.cpSync(configRoot, confirmationRoot, { recursive: true });
			// The AI-off variant boots this seed again once the full boot selected it.
			const variantRoot = path.join(scratch, 'ai-off-variant');
			if (fixture === AI_OFF_FIXTURE) fs.cpSync(configRoot, variantRoot, { recursive: true });
			const bootEnv = (root, nonce) => ({
				...process.env,
				LOCALAPPDATA: root,
				ERGOPTI_STARTUP_SMOKE_DIR: root,
				ERGOPTI_STARTUP_SMOKE_NONCE: nonce,
				ERGOPTI_STARTUP_SMOKE_EXPECT_SUSPENDED: markerBearing ? '1' : '',
				ERGOPTI_STARTUP_SMOKE_EXPECT_CONFIG_TYPES: fixture === CONFIG_TYPES_FIXTURE ? '1' : '',
				ERGOPTI_STARTUP_SMOKE_EXPECT_AI_OFF: fixture === AI_OFF_FIXTURE ? '1' : '',
				// A refused file's session accepts no full save, by design.
				ERGOPTI_STARTUP_SMOKE_EXPECT_READ_ONLY: fixture === TOO_OLD_FIXTURE ? '1' : ''
			});
			const nonce = crypto.randomBytes(16).toString('hex');
			const result = spawnSync(ahk, ['/ErrorStdOut', wrapper], {
				cwd: code.windows,
				timeout: 120000,
				env: bootEnv(configRoot, nonce)
			});
			stage = `${fixture}/cold-verdict`;
			if (result.error || result.status !== 0)
				console.error(
					`Startup child failed before diagnostic receiving: ${fixture}; exit=${result.status}; error=${result.error?.code || 'none'}.`
				);
			diagnostics.capture(fixture, 'cold', configRoot, nonce, result);
			if (result.error)
				return fail(
					`${fixture}: ${result.error.message}\n${(result.stdout || '').slice(-5000)}\n${logTail(configRoot)}`
				);
			if (result.status !== 0) {
				const output = `${result.stdout || ''}${result.stderr || ''}`.trim();
				const logs = logTail(configRoot);
				return fail(
					`${fixture} exited ${result.status}.${output ? `\n${output}` : ''}${logs ? `\n${logs}` : ''}`
				);
			}
			const readiness = startupReceiptProblem(configRoot, result.pid, nonce, ahk);
			if (readiness) return fail(fixture + ': ' + readiness);
			const fullSave =
				fixture === TOO_OLD_FIXTURE
					? fs.existsSync(path.join(configRoot, 'full-save.json')) &&
						'the read-only session published a full save'
					: fullSaveReceiptProblem(configRoot, result.pid, nonce);
			if (fullSave) return fail(fixture + ': ' + fullSave);
			if (fixture === CONFIG_TYPES_FIXTURE) {
				const types = configTypesProblem(configRoot, result.pid, nonce);
				if (types) return fail(fixture + ': ' + types);
			}

			if (fixture === AI_OFF_FIXTURE) {
				const menus = aiOffMenusProblem(configRoot);
				if (menus) return fail(`${fixture}: ${menus}`);
				const selected = aiOffVariantProblem(code.windows, configRoot, null);
				if (selected) return fail(`${fixture}: ${selected}`);
				stage = `${fixture}/variant`;
				prepareStartupPersonalInclude(code.windows, path.join(variantRoot, 'config'));
				const variantNonce = crypto.randomBytes(16).toString('hex');
				const variant = spawnSync(ahk, ['/ErrorStdOut', wrapper], {
					cwd: code.windows,
					timeout: 120000,
					env: bootEnv(variantRoot, variantNonce)
				});
				diagnostics.capture(fixture, 'variant', variantRoot, variantNonce, variant);
				if (variant.error || variant.status !== 0)
					return fail(
						`${fixture} (AI-off variant) exited ${variant.status}.\n${`${variant.stdout || ''}${variant.stderr || ''}`.trim()}\n${logTail(variantRoot)}`
					);
				const variantReady = startupReceiptProblem(variantRoot, variant.pid, variantNonce, ahk);
				if (variantReady) return fail(`${fixture} (AI-off variant): ${variantReady}`);
				const variantMenus =
					aiOffMenusProblem(variantRoot) ||
					aiOffVariantProblem(code.windows, configRoot, variantRoot);
				if (variantMenus) return fail(`${fixture} (AI-off variant): ${variantMenus}`);
				const variantErrors = failOnLoggedErrors(`${fixture}/variant`, variantRoot);
				if (variantErrors !== null) return variantErrors;
				const rowCount = fs
					.readFileSync(path.join(variantRoot, 'ai-off-menus.txt'), 'utf8')
					.split('\n')
					.filter((line) => /^(llm|agent)\|/.test(line)).length;
				console.log(
					`${fixture} AI-off variant: booted without the AI runtime; its ${rowCount} IA and agent row(s) match the full driver's.`
				);
				clearAiOffVariant(code.windows);
			}
			if (fixture === 'retired-metrics-config') {
				const retiredMetrics = retiredMetricsProblem(configRoot);
				if (retiredMetrics) return fail(fixture + ': ' + retiredMetrics);
			}
			if (markerBearing) {
				const deferred = aiHotkeyResumeProblem(configRoot);
				if (deferred) return fail(`${fixture}: ${deferred}`);
			}
			if (!fs.existsSync(path.join(configRoot, 'startup-pump.txt')))
				return fail(
					`${fixture}: timers did not progress while the headless tray request was retained`
				);
			// keyboard-before-tray-2026-11-03: the maintainer chose to register the keyboard first
			// and to build the configured root after it, still before readiness.
			if (!fs.existsSync(path.join(configRoot, 'tray-shell.txt')))
				return fail(
					`${fixture}: no configured root was published between input registration and readiness`
				);
			if (extensionFixture) {
				const receipt = path.join(configRoot, 'extension-receipt.txt');
				const expected = [selected, selected, effective, false].map(Number).join('|');
				const actual = fs.existsSync(receipt)
					? fs
							.readFileSync(receipt, 'utf8')
							.replace(/^\uFEFF/, '')
							.trim()
					: '(missing)';
				if (actual !== expected)
					return fail(
						fixture + ': desired/group registration expected ' + expected + ', got ' + actual
					);
			}
			const chords = scriptChordReceiptProblem(
				configRoot,
				CHORD_CONFIGS[fixture]
					? CHORD_CONFIGS[fixture].running
					: fixture.startsWith('older-release-')
						? null
						: SCRIPT_CHORD_SLOTS
			);
			if (chords) return fail(`${fixture}: ${chords}`);
			if (markerBearing && fs.existsSync(marker)) {
				return fail(`${fixture}: startup reached ready without consuming the suspend marker.`);
			}
			if (fixture === TOO_OLD_FIXTURE) {
				const config = path.join(configRoot, 'config', 'autohotkey');
				// The refused session may only report the migration's own refusal of this
				// file as unsupported, and that its saves were refused.
				const foreign = loggedErrors(configRoot).filter(
					(line) =>
						!/\[ConfigMigrate\] Config migration of '[^']*config\.toml' refused \(unsupported\)|Refusing full-state persistence|identical line|error window for 'ConfigIO'/.test(
							line
						)
				);
				if (foreign.length > 0) return fail(`${fixture}: ${foreign[0]}`);
				const logs = path.join(configRoot, ...SMOKE_LOGS);
				const text = fs
					.readdirSync(logs)
					.filter((name) => name.endsWith('.log'))
					.map((name) => fs.readFileSync(path.join(logs, name), 'utf8'))
					.join('');
				if (!text.includes('is too old for this build to migrate'))
					return fail(`${fixture}: the session did not name its cause`);
				if (fs.readFileSync(path.join(config, 'config.toml'), 'utf8') !== TOO_OLD_SOURCE)
					return fail(`${fixture}: the refused file changed`);
				if (fs.readdirSync(config).some((name) => /^config\.pre-v/.test(name)))
					return fail(`${fixture}: a migration backup was written`);
			} else {
				const logged = failOnLoggedErrors(fixture, configRoot);
				if (logged !== null) return logged;
			}
			// Every boot renders the Hotstrings menu at least twice: the staged
			// first render and the full one after registration. Both stay a menu
			// build, not a stall of the only input thread.
			const renders = hotstringsRenderTimes(configRoot);
			if (fixture === REALISTIC_HOTSTRINGS_FIXTURE && renders.length < 2)
				return fail(
					`${fixture}: expected the staged and the full Hotstrings menu renders, got ${renders.length}`
				);
			if (
				fixture === REALISTIC_HOTSTRINGS_FIXTURE &&
				!logText(configRoot).includes("Deferred submenu 'hotstrings_menu' built in")
			)
				return fail(`${fixture}: no real Hotstrings submenu render was logged`);
			const fallback = deferredBuildFallbackProblem(configRoot);
			if (fallback) return fail(`${fixture}: ${fallback}`);
			const personalFrame = sealedPendingRowsProblem(configRoot);
			if (personalFrame) return fail(`${fixture}: ${personalFrame}`);
			const { problem: render, overBound } = hotstringsRenderProblem(fixture, configRoot);
			if (render && !overBound) return fail(`${fixture}: ${render}`);
			if (render) {
				// A cost the Hotstrings menu's own code adds comes back in every boot;
				// a stall the runner put on one build does not. The same fixture boots
				// again from its seed and only its second measurement is the verdict.
				stage = `${fixture}/confirmation`;
				prepareStartupPersonalInclude(code.windows, path.join(confirmationRoot, 'config'));
				const confirmationNonce = crypto.randomBytes(16).toString('hex');
				clearAiOffVariant(code.windows);
				const again = spawnSync(ahk, ['/ErrorStdOut', wrapper], {
					cwd: code.windows,
					timeout: 120000,
					env: bootEnv(confirmationRoot, confirmationNonce)
				});
				diagnostics.capture(fixture, 'confirm', confirmationRoot, confirmationNonce, again);
				prepareStartupPersonalInclude(code.windows, path.join(configRoot, 'config'));
				if (again.error || again.status !== 0)
					return fail(
						`${fixture}: ${render}; its confirmation boot exited ${again.status} (${again.error?.code || 'no error'})`
					);
				const confirmationReady = startupReceiptProblem(
					confirmationRoot,
					again.pid,
					confirmationNonce,
					ahk
				);
				if (confirmationReady)
					return fail(`${fixture}: ${render}; its confirmation boot: ${confirmationReady}`);
				const { problem: repeated } = hotstringsRenderProblem(
					`${fixture}/confirmation`,
					confirmationRoot
				);
				if (repeated)
					return fail(`${fixture}: ${render}; a second boot of the fixture: ${repeated}`);
				console.log(
					`${fixture}: a one-off stall, not the menu's cost: ${render}; a second boot of the fixture stayed within its bound`
				);
				stage = `${fixture}/cold-verdict`;
			}
			const counters = bootCounterProblem(configRoot);
			if (counters) return fail(`${fixture}: ${counters}`);
			const work = bootWorkProblem(fixture, configRoot);
			if (work) return fail(`${fixture}: ${work}`);
			// Reuse fresh defaults and authored typed settings to prove warm boots.
			if (fixture === 'fresh-config' || fixture === CONFIG_TYPES_FIXTURE) {
				if (fixture === CONFIG_TYPES_FIXTURE)
					fs.unlinkSync(path.join(configRoot, 'config-types.json'));
				fs.unlinkSync(path.join(configRoot, 'ready.json'));
				fs.unlinkSync(path.join(configRoot, 'full-save.json'));
				const warmNonce = crypto.randomBytes(16).toString('hex');
				clearAiOffVariant(code.windows);
				const second = spawnSync(ahk, ['/ErrorStdOut', wrapper], {
					cwd: code.windows,
					timeout: 120000,
					env: {
						...process.env,
						LOCALAPPDATA: configRoot,
						ERGOPTI_STARTUP_SMOKE_DIR: configRoot,
						ERGOPTI_STARTUP_SMOKE_NONCE: warmNonce,
						ERGOPTI_STARTUP_SMOKE_EXPECT_CONFIG_TYPES: fixture === CONFIG_TYPES_FIXTURE ? '1' : ''
					}
				});
				stage = `${fixture}/warm-verdict`;
				if (second.error || second.status !== 0)
					console.error(
						`Startup child failed before diagnostic receiving: ${fixture}/warm; exit=${second.status}; error=${second.error?.code || 'none'}.`
					);
				diagnostics.capture(fixture, 'warm', configRoot, warmNonce, second);
				if (second.error || second.status !== 0) {
					const output = `${second.stdout || ''}${second.stderr || ''}`.trim();
					const logs = logTail(configRoot);
					return fail(
						`reloaded-config exited ${second.status}.${output ? `\n${output}` : ''}${logs ? `\n${logs}` : ''}`
					);
				}
				const warmReadiness = startupReceiptProblem(configRoot, second.pid, warmNonce, ahk);
				if (warmReadiness) return fail('reloaded-config: ' + warmReadiness);
				const warmFullSave = fullSaveReceiptProblem(configRoot, second.pid, warmNonce);
				if (warmFullSave) return fail('reloaded-config: ' + warmFullSave);
				if (fixture === CONFIG_TYPES_FIXTURE) {
					const types = configTypesProblem(configRoot, second.pid, warmNonce);
					if (types) return fail(fixture + '/warm: ' + types);
				}

				const reloaded = failOnLoggedErrors('reloaded-config', configRoot);
				if (reloaded !== null) return reloaded;
				const warmCounters = bootCounterProblem(configRoot);
				if (warmCounters) return fail(`${fixture}/warm: ${warmCounters}`);
				const warmWork = bootWorkProblem(`${fixture}/warm`, configRoot);
				if (warmWork) return fail(`${fixture}/warm: ${warmWork}`);
			}
		}
		// One named fixture cannot judge the whole run's coverage checks.
		if (process.env.ERGOPTI_STARTUP_SMOKE_ONLY) {
			console.log(
				`\x1b[32m[OK] full AHK startup smoke: ${process.env.ERGOPTI_STARTUP_SMOKE_ONLY} alone reached ready with no error logged.\x1b[0m`
			);
			passed = true;
			return 0;
		}
		if (sealedPendingRowsJudged === 0)
			return fail('no boot built the Shortcuts menu, so its pending receipts went unjudged');
		const stale = staleWorkOwners();
		if (stale.length > 0)
			return fail(
				`no boot does the work of ${stale.join(', ')} any more: remove it from BOOT_WORK_OWNERS`
			);
		console.log(
			'\x1b[32m[OK] full AHK startup smoke: fresh, reloaded, independent, suspend-marker, extension opt-in, ' +
				'script-chord, literal-config-types, retired-Metrics, AI-and-agent-off, realistic-hotstrings, neutral-defaults and older-release boots reached ' +
				'ready with no error logged, every Hotstrings menu row within the cost of the costliest other menu row and every script chord registered.\x1b[0m'
		);
		passed = true;
		return 0;
	} finally {
		const verdictStage = stage;
		let cleanupFailed = false;
		try {
			stage = 'cleanup';
			// A setup failure has no acquired close handle; retain its partial tree.
			if (code) {
				code.close();
				fs.rmSync(wrapper, { force: true });
				await new Promise((resolve) => setImmediate(resolve));
				await fs.promises.rm(scratch, {
					recursive: true,
					force: true,
					maxRetries: 12,
					retryDelay: 100
				});
			}
			stage = 'forwarder-invariant';
			if (forwarderObserved) {
				const currentForwarder = fs.existsSync(productionForwarder)
					? fs.readFileSync(productionForwarder)
					: null;
				if (
					originalForwarder === null
						? currentForwarder !== null
						: !originalForwarder.equals(currentForwarder || Buffer.alloc(0))
				)
					throw new Error('The startup smoke modified the production personal-shortcuts include.');
			}
			cleanupComplete = Boolean(code) || !scratch;
		} catch (error) {
			cleanupFailed = true;
			throw error;
		} finally {
			let retained;
			try {
				retained = diagnostics.finish(
					passed,
					cleanupComplete,
					cleanupFailed ? stage : verdictStage
				);
			} catch (error) {
				console.error('Startup diagnostic retention is unavailable or incomplete.');
				if (passed && cleanupComplete) throw error;
			}
			if (retained) {
				console.error('Startup diagnostic observations retained: ' + retained);
				if (passed && cleanupComplete)
					throw new Error('Startup diagnostic source or capture receiving is incomplete.');
			}
		}
	}
}

main().then(
	(code) => {
		process.exitCode = code;
	},
	(error) => {
		if (error.retainedStartupDiagnostics)
			console.error(
				'Startup diagnostic observations retained: ' + error.retainedStartupDiagnostics
			);
		if (error.startupDiagnosticsUnavailable)
			console.error('Startup diagnostic retention is unavailable or incomplete.');
		console.error(error);
		process.exitCode = 1;
	}
);
