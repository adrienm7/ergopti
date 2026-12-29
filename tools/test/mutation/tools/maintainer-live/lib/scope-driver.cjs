// tools/test/mutation/tools/maintainer-live/lib/scope-driver.cjs

/**
 * ==============================================================================
 * MODULE: Fake Clear And Restore Rows
 * DESCRIPTION:
 * A scripted driver whose Clear and Restore rows rewrite its configuration as a
 * sound driver does (one exact backup per change, its own keys only, the private
 * touchpad key), with one knob per way of being wrong.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../../../../lib/repo-paths.cjs');
const configKeys = require('../../../../../lib/_generated/config_keys.cjs');
const {
	buildContract,
	SOURCE
} = require('../../../../../codegen/actions/codegen-touchpad-registry.cjs');

// Where the driver keeps what a row changes, under its configuration folder.
const CONFIG = 'autohotkey/config.toml';
const TAP = 'autohotkey/tap_hold.toml';
const PERSONAL = 'hotstrings/personal_hotstrings.toml';
const PRIVATE_LOG = 'Isolated profile: the touchpad values go to the private key';
const AI_PREVIEW = configKeys.KEY.HOTSTRINGS_PREVIEW_AI_ENABLED;
const SENTINELS = {
	'zz_live_unknown.keep': '"unknown key"',
	'llm.trigger_shortcut': '"^!a"'
};

/** A TOML file holding the given dotted keys. */
const toml = (entries) =>
	Object.entries(entries)
		.map(([key, value]) => {
			const dotted = key.split('.').map((part) => `"${part}"`);
			return `${dotted.join('.')} = ${value}\n`;
		})
		.join('');

/** The private touchpad key a driver writes, `wrong` names set off the factory. */
function privateKey(wrong = []) {
	const contract = buildContract(require('smol-toml').parse(fs.readFileSync(SOURCE, 'utf8')));
	const rows = contract.factoryDefaults.map(
		(entry) =>
			`${entry.name} REG_DWORD ${wrong.includes(entry.name) ? entry.value + 1 : entry.value}`
	);
	return ['ergopti-touchpad-private-key 1', 'written by the fake', ...rows, ''].join('\n');
}

const firstFactoryName = () =>
	buildContract(require('smol-toml').parse(fs.readFileSync(SOURCE, 'utf8'))).factoryDefaults[0]
		.name;

const NAMESPACE = {
	'Tap-Holds': 'tap_hold',
	Shortcuts: 'shortcuts',
	Gestures: 'gestures',
	Layout: 'layout',
	Hotstrings: 'hotstrings',
	Metrics: 'metrics'
};

/** The category a menu path belongs to. */
function nameOf(menu) {
	if (menu.startsWith('t:')) return 'Layout';
	if (menu.includes('Configuration')) return 'Global';
	return Object.keys(NAMESPACE).find((name) => menu.includes(name));
}

/** The settings and tap-hold text after one click. */
function nextState(state, name, label, restore) {
	const next = { config: { ...state.config }, tap: state.tap };
	const spaces = name === 'Global' ? Object.values(NAMESPACE) : [NAMESPACE[name]];
	for (const space of spaces) {
		if (restore) next.config[`${space}.on`] = 'true';
		else delete next.config[`${space}.on`];
	}
	if (name === 'Tap-Holds') next.tap = restore ? 'delay = 1\n' : 'delay = 0\n';
	if (label === 'Hotstrings Restore') next.config[AI_PREVIEW] = 'true';
	if (label === 'Hotstrings Clear') delete next.config[AI_PREVIEW];
	return next;
}

/** The backups the driver writes before it changes the settings. */
function writeBackups(session, o, { label, before, beforeTap, backups }) {
	const files = o.backup?.(label, before, beforeTap) ?? {
		[`config.backup-${backups}`]: before,
		...(session.read(TAP) !== beforeTap ? { [`tap_hold.backup-${backups}`]: beforeTap } : {})
	};
	for (const [file, text] of Object.entries(files)) session.write(`autohotkey/${file}`, text);
}

/** What a click writes beside the settings: personal entries and the touchpad key. */
function writeSideEffects(session, o, label) {
	if (label === 'Global Restore' && o.personal) session.write(PERSONAL, o.personal);
	if (label !== 'Gestures Clear' && label !== 'Global Clear') return;
	const text = o.key ? o.key(label) : privateKey();
	if (text !== null)
		fs.writeFileSync(path.join(session.root, 'touchpad_registry_private.txt'), text);
}

/**
 * The world of the clear-restore-categories check.
 * @param {object} [o] Knobs: `mutate(label, state)` bends one click's outcome;
 *   `backup(label, before)` names the backup files a change writes; `dialog`,
 *   `key(label)`, `registry`, `personal`, `rewrite`, `logs`, `errors`.
 */
function scopeWorld(o = {}) {
	const state = { config: { ...SENTINELS }, tap: null };
	const clicks = [];
	let restores = 0;
	let backups = 0;
	const registries = [...(o.registry || ['same', 'same'])];
	const apply = (session, menu, row) => {
		const name = nameOf(menu);
		const restore = !row.includes('Clear all');
		const again = restore && clicks.includes(`${name} Restore`) ? ' again' : '';
		const label = `${name} ${restore ? 'Restore' : 'Clear'}${again}`;
		clicks.push(label);
		const before = session.read(CONFIG);
		const next = nextState(state, name, label, restore);
		if (restore) restores += 1;
		o.mutate?.(label, next, state);
		const beforeTap = session.read(TAP);
		Object.assign(state, next);
		session.write(CONFIG, toml(state.config));
		if (state.tap !== null) session.write(TAP, state.tap);
		if (session.read(CONFIG) !== before) {
			backups += 1;
			writeBackups(session, o, { label, before, beforeTap, backups });
		}
		writeSideEffects(session, o, label);
	};
	return {
		clicks,
		spawn: (file) => (file === 'reg.exe' ? { status: 0, stdout: registries.shift() } : undefined),
		script: {
			seeded: (relative, session) => {
				session.write(CONFIG, toml(state.config));
				session.write(PERSONAL, 'mine\n');
			},
			logs: o.logs ?? [PRIVATE_LOG],
			errors: o.errors,
			run: {
				rows: (args) => `Menu > ${args[0].slice(1)}  [checked]`,
				click_confirming: (args, session) => apply(session, args[1], args[2]),
				dialogs: () => o.dialog?.(clicks.at(-1)) ?? 'dialogs='
			},
			restart: (session) => {
				if (o.rewrite) session.write(CONFIG, 'rewritten = 1\n');
				return 200;
			}
		}
	};
}

module.exports = { AI_PREVIEW, firstFactoryName, privateKey, repoPaths, scopeWorld, toml };
