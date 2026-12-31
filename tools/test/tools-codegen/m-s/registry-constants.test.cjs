// tools/test/tools-codegen/m-s/registry-constants.test.cjs

/**
 * ==============================================================================
 * MODULE: Registry Constants Codegen Tests
 * DESCRIPTION:
 * Runs a copy of codegen-registry-constants.cjs on a fixture timing registry:
 * what each reader (LuaJIT, AutoHotkey, Swift, sh) receives, and the bounds
 * the generator refuses to go beyond.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const PRODUCTS = require('../../../lib/product/products.cjs').manifest;
const test = require('node:test');
const { bashExecutable } = require('../../../lib/host/git-bash.cjs');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { makeTree, loadLua } = require('../helpers/script-tree-site.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/app/codegen-registry-constants.cjs`;
const SRC = `${repoPath('{ergoptia}')}/src`;
const SOURCE = `${SRC}/common/core/timing/data/constants.toml`;
const OUT = {
	lua: `${SRC}/macos/_generated/registry_limits.lua`,
	ahk: `${SRC}/windows/_generated/registry_limits.ahk`,
	swift: `${SRC}/macos/launcher/Sources/${PRODUCTS.products.app.former[0].file_stem}/_generated/LauncherTimings.generated.swift`,
	sh: `${SRC}/linux/_generated/launch_timings.sh`
};
const MAX_MS = 4294967;

const EARLY = {
	adapters: [
		'uia_worker_start_backoff_max_ms',
		'uia_worker_spawn_max_memory_load_pct',
		'uia_worker_spawn_idle_ms'
	],
	keystats: ['warm_max_memory_load_pct', 'wifi_collect_delay_ms', 'wifi_answer_max_age_ms'],
	ui: [
		'user_quit_deadline_ms',
		'quit_handshake_margin_ms',
		'second_launch_poll_ms',
		'session_file_max_bytes'
	],
	tooltip: [
		'caret_layer_memory_ms',
		'caret_layer_budget_ms',
		'caret_follow_min_interval_ms',
		'caret_follow_retry_ms'
	]
};
const EARLY_PAIRS = Object.entries(EARLY).flatMap(([s, keys]) => keys.map((k) => [s, k]));

// ==========================
// ==========================
// ======= 1/ Fixture =======
// ==========================
// ==========================

/** A registry with a distinct value per key, so a swapped key shows. */
function registry() {
	let next = 100;
	const out = { limits: { a_bytes: 1, out2_bytes: 65536 } };
	for (const [section, keys] of Object.entries(EARLY))
		out[section] = Object.fromEntries(keys.map((k) => [k, next++]));
	out.launcher = { file_lock_retry_ms: 25, poll_2_ms: MAX_MS };
	out.llm = { managed_proxy_probe_timeout_ms: 700 };
	out.adapters.release_tag_characters = 64;
	out.adapters.update_consent_token_characters = 48;
	return out;
}

const toml = (value) =>
	Object.entries(value)
		.filter(([, rows]) => rows !== undefined)
		.map(
			([section, rows]) =>
				`[${section}]\n` +
				Object.entries(rows)
					.map(([k, v]) => `"${k}" = ${JSON.stringify(v)}\n`)
					.join('')
		)
		.join('');

function tree(t, edit = () => {}) {
	const value = registry();
	edit(value);
	const repo = makeTree(
		t,
		[SCRIPT, `${repoPath('{tools.lib}')}/repo-paths.cjs`, `${repoPath('{tools.lib}')}/paths.cjs`],
		{
			[SOURCE]: toml(value)
		}
	);
	// The generator writes into folders the checkout already holds.
	for (const file of Object.values(OUT))
		fs.mkdirSync(path.dirname(repo.at(file)), { recursive: true });
	return repo;
}

function generate(t, edit) {
	const repo = tree(t, edit);
	repo.result = repo.ok(SCRIPT);
	return repo;
}

function refused(t, edit, pattern) {
	const repo = tree(t, edit);
	const result = repo.refuses(SCRIPT, pattern);
	assert.equal(result.status, 1);
	assert.ok(result.stderr.startsWith('[ERROR] common/core/timing/data/constants.toml: '));
	for (const file of Object.values(OUT)) assert.equal(repo.exists(file), false, file);
}

/** Calls `count(section, key)` of the generated Lua module. */
function luaCount(repo, section, key) {
	const script = repo.at('call.lua');
	fs.writeFileSync(
		script,
		'local ok, v = pcall(dofile(arg[1]).count, arg[2], arg[3])\nio.write(tostring(ok), "|", tostring(v))'
	);
	const run = spawnSync('luajit', [script, repo.at(OUT.lua), section, key], { encoding: 'utf8' });
	assert.equal(run.status, 0, run.stderr);
	const [ok, value] = run.stdout.split('|');
	return { ok: ok === 'true', value };
}

/** The flat pairs of the Map literal of one AutoHotkey function. */
function ahkMap(text, name) {
	const body = new RegExp(
		`^${name}\\(Section, Key\\) \\{\\n\\tstatic Values := Map\\(\\n([\\s\\S]*?)\\)\\n`,
		'm'
	).exec(text);
	assert.ok(body, `${name} holds no Map`);
	return body[1].split(',\n').map((row) => {
		const m = /^\t\t"([^"]+)", (\d+)$/.exec(row);
		assert.ok(m, row);
		return [m[1], Number(m[2])];
	});
}

// ==============================
// ==============================
// ======= 2/ Projections =======
// ==============================
// ==============================

test('Lua answers every limit and refuses another section or key', (t) => {
	const repo = generate(t);
	assert.deepEqual(luaCount(repo, 'limits', 'a_bytes'), { ok: true, value: '1' });
	assert.deepEqual(luaCount(repo, 'limits', 'out2_bytes'), { ok: true, value: '65536' });
	const section = luaCount(repo, 'ui', 'a_bytes');
	assert.equal(section.ok, false);
	assert.match(section.value, /only \[limits\] is generated, not \[ui\]/);
	const key = luaCount(repo, 'limits', 'nope_bytes');
	assert.equal(key.ok, false);
	assert.match(key.value, /missing key \[limits\]\.nope_bytes in constants\.toml/);
});

test('AutoHotkey carries the limits and the early keys, BOM first', (t) => {
	const ahk = generate(t).read(OUT.ahk);
	assert.equal(ahk.charCodeAt(0), 0xfeff);
	assert.deepEqual(ahkMap(ahk, 'RegistryLimitsCount'), [
		['a_bytes', 1],
		['out2_bytes', 65536]
	]);
	const source = registry();
	assert.deepEqual(
		ahkMap(ahk, 'RegistryEarlyGet'),
		EARLY_PAIRS.map(([s, k]) => [`${s}.${k}`, source[s][k]])
	);
});

test('Swift names each launcher duration and the shared budgets', (t) => {
	const swift = generate(t).read(OUT.swift);
	const durations = [
		...swift.matchAll(
			/static let (\w+) = RegistryDuration\(section: "(\w+)", key: "(\w+)", milliseconds: (\d+)\)/g
		)
	].map((m) => [m[1], m[2], m[3], Number(m[4])]);
	assert.deepEqual(durations, [
		['fileLockRetry', 'launcher', 'file_lock_retry_ms', 25],
		['poll2', 'launcher', 'poll_2_ms', MAX_MS],
		['managedProxyProbeTimeout', 'llm', 'managed_proxy_probe_timeout_ms', 700],
		['userQuitDeadline', 'ui', 'user_quit_deadline_ms', registry().ui.user_quit_deadline_ms],
		[
			'quitHandshakeMargin',
			'ui',
			'quit_handshake_margin_ms',
			registry().ui.quit_handshake_margin_ms
		]
	]);
	assert.match(swift, /static let releaseTagCharacters = 64\n/);
	assert.match(swift, /static let updateConsentTokenCharacters = 48\n/);
});

test('the Linux launcher reads the quit deadline and its margin', (t) => {
	const repo = generate(t);
	const sh = spawnSync(
		bashExecutable(),
		[
			'-c',
			'. "$1"; echo "$ERGOPTI_USER_QUIT_DEADLINE_MS $ERGOPTI_QUIT_HANDSHAKE_MARGIN_MS"',
			'sh',
			repo.at(OUT.sh)
		],
		{ encoding: 'utf8' }
	);
	const { ui } = registry();
	assert.equal(sh.stdout, `${ui.user_quit_deadline_ms} ${ui.quit_handshake_margin_ms}\n`);
});

test('the report names the outputs and how many values they hold', (t) => {
	const { stdout } = generate(t).result;
	assert.match(stdout, /\[OK\] .*registry_limits\.lua \(2 limit\(s\)\)/);
	assert.match(stdout, /\[OK\] .*registry_limits\.ahk \(2 limit\(s\)\)/);
	assert.match(stdout, /\[OK\] .*launch_timings\.sh \(the Linux relaunch bound\)/);
	// Two launcher keys and the three shared budgets.
	assert.match(stdout, /\[OK\] .*LauncherTimings\.generated\.swift \(5 duration\(s\)\)/);
});

test('the bounds themselves are accepted', (t) => {
	generate(t, (r) => {
		r.limits.a_bytes = 1;
		r.llm.managed_proxy_probe_timeout_ms = MAX_MS;
		r.ui.user_quit_deadline_ms = 1;
		r.ui.quit_handshake_margin_ms = MAX_MS;
		r.launcher.file_lock_retry_ms = 1;
		r.adapters.release_tag_characters = 2;
		r.adapters.update_consent_token_characters = 32;
		r.adapters.uia_worker_spawn_idle_ms = 1;
	});
});

// ===========================
// ===========================
// ======= 3/ Refusals =======
// ===========================
// ===========================

test('the limits section must hold positive byte counts', async (t) => {
	const cases = [
		['no section', (r) => delete r.limits, /\[limits\] must be a non-empty section\./],
		['empty', (r) => (r.limits = {}), /\[limits\] must be a non-empty section\./],
		[
			'no suffix',
			(r) => (r.limits.size = 1),
			/\[limits\]\.size must be snake_case and end in _bytes\./
		],
		['upper case', (r) => (r.limits.A_bytes = 1), /\[limits\]\.A_bytes must be snake_case/],
		['suffix inside', (r) => (r.limits.a_bytes_x = 1), /a_bytes_x must be snake_case/],
		['leading digit', (r) => (r.limits['1_bytes'] = 1), /1_bytes must be snake_case/],
		['zero', (r) => (r.limits.a_bytes = 0), /\[limits\]\.a_bytes must be a positive integer\./],
		[
			'fraction',
			(r) => (r.limits.a_bytes = 1.5),
			/\[limits\]\.a_bytes must be a positive integer\./
		],
		['text', (r) => (r.limits.a_bytes = '4'), /\[limits\]\.a_bytes must be a positive integer\./]
	];
	for (const [name, edit, pattern] of cases) await t.test(name, (st) => refused(st, edit, pattern));
});

test('every early key must be a positive integer', async (t) => {
	for (const [section, key] of EARLY_PAIRS)
		for (const [label, value] of [
			['missing', undefined],
			['zero', 0]
		])
			await t.test(`${section}.${key} ${label}`, (st) =>
				refused(
					st,
					(r) => {
						if (value === undefined) delete r[section][key];
						else r[section][key] = value;
					},
					new RegExp(
						`\\[${section}\\]\\.${key} must be a positive integer \\(read by RegistryEarlyGet\\)`
					)
				)
			);
	await t.test('whole section missing', (st) =>
		refused(st, (r) => delete r.tooltip, /\[tooltip\]\.caret_layer_memory_ms must be a positive/)
	);
});

test('launcher durations are bounded to what usleep can carry', async (t) => {
	const range = new RegExp(`must be an integer from 1 to ${MAX_MS} milliseconds\\.`);
	const cases = [
		['no section', (r) => delete r.launcher, /\[launcher\] must be a non-empty section\./],
		['empty', (r) => (r.launcher = {}), /\[launcher\] must be a non-empty section\./],
		[
			'no suffix',
			(r) => (r.launcher.wait = 1),
			/\[launcher\]\.wait must be snake_case and end in _ms\./
		],
		['suffix inside', (r) => (r.launcher.a_ms_x = 1), /a_ms_x must be snake_case/],
		['upper case', (r) => (r.launcher.A_ms = 1), /A_ms must be snake_case/],
		['zero', (r) => (r.launcher.poll_2_ms = 0), range],
		['too long', (r) => (r.launcher.poll_2_ms = MAX_MS + 1), range],
		['fraction', (r) => (r.launcher.poll_2_ms = 2.5), range]
	];
	for (const [name, edit, pattern] of cases) await t.test(name, (st) => refused(st, edit, pattern));
});

test('each shared budget is validated where the launcher reads it', async (t) => {
	for (const [section, key] of [
		['llm', 'managed_proxy_probe_timeout_ms'],
		['ui', 'user_quit_deadline_ms'],
		['ui', 'quit_handshake_margin_ms']
	])
		for (const value of [0, MAX_MS + 1])
			await t.test(`${key} ${value}`, (st) => {
				// A quit key of 0 is first refused as an early key.
				const pattern =
					section === 'ui' && value === 0
						? new RegExp(`\\[ui\\]\\.${key} must be a positive integer`)
						: new RegExp(`\\[${section}\\]\\.${key} must be an integer from 1 to ${MAX_MS}`);
				refused(st, (r) => (r[section][key] = value), pattern);
			});
	await t.test('no llm section', (st) =>
		refused(st, (r) => delete r.llm, /\[llm\]\.managed_proxy_probe_timeout_ms must be an integer/)
	);
});

test('the release tag and consent token lengths are bounded', async (t) => {
	const tag = /\[adapters\]\.release_tag_characters must be an integer of at least 2 characters\./;
	const consent =
		/\[adapters\]\.update_consent_token_characters must be an even integer of at least 32 characters\./;
	const cases = [
		['tag 1', 'release_tag_characters', 1, tag],
		['tag fraction', 'release_tag_characters', 2.5, tag],
		['tag missing', 'release_tag_characters', undefined, tag],
		['consent 30', 'update_consent_token_characters', 30, consent],
		['consent odd', 'update_consent_token_characters', 33, consent],
		['consent fraction', 'update_consent_token_characters', 34.5, consent],
		['consent missing', 'update_consent_token_characters', undefined, consent]
	];
	for (const [name, key, value, pattern] of cases)
		await t.test(name, (st) =>
			refused(
				st,
				(r) => {
					if (value === undefined) delete r.adapters[key];
					else r.adapters[key] = value;
				},
				pattern
			)
		);
});
