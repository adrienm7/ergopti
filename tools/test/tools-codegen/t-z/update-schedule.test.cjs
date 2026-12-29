// tools/test/tools-codegen/t-z/update-schedule.test.cjs

/**
 * ==============================================================================
 * MODULE: Update Schedule Codegen Behaviour Tests
 * DESCRIPTION:
 * Reads the generated AutoHotkey data functions back into objects and compares
 * them with fixture defaults, then drives the writing command in a tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { REPO, repoPaths, withTree, runScript, read, put } = require('../helpers/script-tree.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/network/codegen-update-schedule.cjs`;
const { renderOutputs } = require(path.join(REPO, SCRIPT));
const APP = path.posix.dirname(repoPaths.rel('ergoptia.shared'));
const SOURCE = `${APP}/_shared/updater/data/defaults.json`;
const SCHEDULE = `${APP}/_shared/updater/data/schedule.js`;
const OUTPUT = `${APP}/windows/_generated/update_schedule.ahk`;

// ==========================================
// ==========================================
// ======= 1/ Fixtures =====================
// ==========================================
// ==========================================

const fixture = () => ({
	timing: {
		default_check_interval_sec: 3600,
		boot_check_delay_sec: 31,
		check_interval_presets: [
			{ code: '1h', seconds: 3600 },
			{ code: 'a"`b""``', seconds: 7200 },
			{ code: 'never', seconds: 0 }
		],
		jitter_percent: 11,
		jitter_max_sec: 1201,
		failure_backoff_sec: [301, 901, 3601],
		reevaluate_sec: 302,
		stale_success_sec: 604801
	},
	check_state: { storage_key: 'state."key"' },
	archive_transfer: { archive_idle_timeout_ms: 1111, phase_timeout_ms: { archive: 2222 } },
	executable_swap: { windows: { replace_attempts: 61, replace_retry_ms: 62 } },
	former_name_migration: {
		windows: {
			former_exe: 'Old.exe',
			former_mutex: 'Local\\Old`Mutex',
			retire_env: 'RETIRE',
			parent_env: 'PARENT',
			handoff_delay_ms: 51,
			parent_wait_ms: 52,
			delete_attempts: 53,
			delete_retry_ms: 54
		}
	}
});

/** Parses the AHK literals the generator emits: Map(), arrays, strings, integers. */
function parseAhk(text) {
	let at = 0;
	const skip = () => {
		while (/[\s,]/.test(text[at])) at++;
	};
	const value = () => {
		skip();
		if (text.startsWith('Map(', at)) {
			at += 4;
			const items = list(')');
			assert.equal(items.length % 2, 0);
			const out = {};
			for (let i = 0; i < items.length; i += 2) out[items[i]] = items[i + 1];
			return out;
		}
		if (text[at] === '[') {
			at++;
			return list(']');
		}
		if (text[at] === '"') {
			let out = '';
			for (at++; text[at] !== '"'; at++) out += text[at] === '`' ? text[++at] : text[at];
			at++;
			return out;
		}
		const number = /^-?\d+/.exec(text.slice(at));
		assert.ok(number, `unreadable AHK at: ${text.slice(at, at + 30)}`);
		at += number[0].length;
		return Number(number[0]);
	};
	const list = (end) => {
		const out = [];
		for (skip(); text[at] !== end; skip()) out.push(value());
		at++;
		return out;
	};
	return value();
}

/** The object a generated data function returns. */
function returned(source, name) {
	const match = new RegExp(`\\n${name}\\(\\) \\{\\n\\treturn (Map\\([\\s\\S]*?\\))\\n\\}\\n`).exec(
		source
	);
	assert.ok(match, `${name} is defined`);
	return parseAhk(match[1]);
}

// ==========================================
// ==========================================
// ======= 2/ Rendering ====================
// ==========================================
// ==========================================

test('the four data functions return exactly the values of the defaults', () => {
	const data = fixture();
	const [output, ...rest] = renderOutputs(data);
	assert.equal(rest.length, 0);
	assert.equal(path.resolve(output.path), path.join(REPO, OUTPUT));
	assert.deepEqual(returned(output.content, 'UpdateScheduleData'), {
		...data.timing,
		state_storage_key: data.check_state.storage_key
	});
	assert.deepEqual(returned(output.content, 'UpdateArchiveTransferData'), {
		archive_idle_timeout_ms: 1111,
		archive_phase_timeout_ms: 2222
	});
	assert.deepEqual(
		returned(output.content, 'UpdateExecutableSwapData'),
		data.executable_swap.windows
	);
	assert.deepEqual(
		returned(output.content, 'UpdateFormerNameData'),
		data.former_name_migration.windows
	);
	assert.equal(output.content.indexOf('\uFEFF'), 0);
	assert.equal(output.content.lastIndexOf('\uFEFF'), 0);
	assert.match(output.content, /\n#Requires AutoHotkey v2\.0\n/);
});

const NUMBERS = [
	['preset 1h', (d, v) => (d.timing.check_interval_presets[0].seconds = v)],
	['failure_backoff_sec', (d, v) => (d.timing.failure_backoff_sec[1] = v)],
	['default_check_interval_sec', (d, v) => (d.timing.default_check_interval_sec = v)],
	['boot_check_delay_sec', (d, v) => (d.timing.boot_check_delay_sec = v)],
	['jitter_percent', (d, v) => (d.timing.jitter_percent = v)],
	['jitter_max_sec', (d, v) => (d.timing.jitter_max_sec = v)],
	['reevaluate_sec', (d, v) => (d.timing.reevaluate_sec = v)],
	['stale_success_sec', (d, v) => (d.timing.stale_success_sec = v)],
	['archive_idle_timeout_ms', (d, v) => (d.archive_transfer.archive_idle_timeout_ms = v)],
	['phase_timeout_ms.archive', (d, v) => (d.archive_transfer.phase_timeout_ms.archive = v)],
	...['handoff_delay_ms', 'parent_wait_ms', 'delete_attempts', 'delete_retry_ms'].map((key) => [
		key,
		(d, v) => (d.former_name_migration.windows[key] = v)
	]),
	...['replace_attempts', 'replace_retry_ms'].map((key) => [
		key,
		(d, v) => (d.executable_swap.windows[key] = v)
	])
];

for (const [name, set] of NUMBERS) {
	test(`${name} must be a whole number`, () => {
		for (const [bad, shown] of [
			[1.5, '1.5'],
			['9', '"9"'],
			[null, 'null']
		]) {
			const data = fixture();
			set(data, bad);
			assert.throws(() => renderOutputs(data), {
				message: `${name} must be a whole number, got ${shown}`
			});
		}
	});
}

// ==========================================
// ==========================================
// ======= 3/ Command ======================
// ==========================================
// ==========================================

const tree = (data) => ({
	copy: [SCRIPT, SCHEDULE],
	files: { [SOURCE]: JSON.stringify(data) }
});

test('the command writes the AHK file with LF only and names what it wrote', () => {
	const data = fixture();
	data.check_state.storage_key = 'a\r\nb';
	data.timing.check_interval_presets[1] = { code: '2h', seconds: 7200 };
	withTree(tree(data), (root) => {
		const run = runScript(root, SCRIPT);
		assert.equal(run.status, 0, run.stderr);
		assert.equal(
			run.stdout,
			`  wrote ${OUTPUT}\n[OK] update-check schedule generated: 3 preset(s).\n`
		);
		const written = read(root, OUTPUT);
		assert.equal(written, renderOutputs(data)[0].content.replace(/\r\n/g, '\n'));
		assert.ok(written.includes('"state_storage_key", "a\nb")'));
	});
});

for (const [name, change] of [
	['timing the schedule module refuses', (d) => (d.timing.jitter_percent = 101)],
	[
		'a value that is not a whole number',
		(d) => (d.former_name_migration.windows.parent_wait_ms = 'x')
	]
]) {
	test(`${name} fails the command and writes nothing`, () => {
		const data = fixture();
		data.timing.check_interval_presets[1] = { code: '2h', seconds: 7200 };
		change(data);
		withTree(tree(data), (root) => {
			const run = runScript(root, SCRIPT);
			assert.equal(run.status, 1);
			assert.match(run.stderr, /^\[ERROR\] \S/);
			assert.ok(!fs.existsSync(path.join(root, OUTPUT)));
		});
	});
}

test('requiring the module writes nothing', () => {
	withTree(tree(fixture()), (root) => {
		put(root, 'load.cjs', `require('./${SCRIPT}');\n`);
		const run = runScript(root, 'load.cjs');
		assert.equal(run.status, 0, run.stderr);
		assert.equal(run.stdout, '');
		assert.ok(!fs.existsSync(path.join(root, OUTPUT)));
	});
});

test('the shipped defaults regenerate the committed file', () => {
	const data = JSON.parse(fs.readFileSync(path.join(REPO, SOURCE), 'utf8'));
	assert.equal(fs.readFileSync(path.join(REPO, OUTPUT), 'utf8'), renderOutputs(data)[0].content);
});
