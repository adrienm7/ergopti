// tools/test/mutation/healthcheck-model-problems.test.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Model Problems Behaviour Tests
 * DESCRIPTION:
 * The problems the summary lists, in order and with the action that fixes
 * each, and the verdict it gives when none is listed: how much of the
 * diagnostics really ran and whether every one of them was confirmed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadModel, plain, t } from './lib/healthcheck-scripts.js';

const model = loadModel();

/** The problems of a Linux snapshot, for a schema that declares what is given. */
function problems(snapshot, schema = {}) {
	return plain(model.problems({ driver: 'linux', ...snapshot }, schema));
}

/** One listed problem. */
function problem(name, args = [], action = null) {
	return { key: `healthcheck.problem.${name}`, args, action };
}

// ==================================
// ==================================
// ======= 1/ Recorded Values =======
// ==================================
// ==================================

test('an empty snapshot has no problem', () => {
	assert.deepEqual(problems({}), []);
	assert.deepEqual(problems({ sections: {} }), []);
	assert.deepEqual(problems({ sections: { input: null, permissions: 'x', issues: 3 } }), []);
});

test('a paused driver is a problem', () => {
	for (const paused of [true, 1])
		assert.deepEqual(problems({ sections: { input: { paused } } }), [problem('paused')]);
	for (const paused of [false, 0, 'yes'])
		assert.deepEqual(problems({ sections: { input: { paused } } }), []);
});

test('a missing or unavailable permission is a problem, with its settings when it has some', () => {
	const items = [
		{ id: 'input', state: 'missing' },
		{ id: 'guardian', state: 'unavailable' },
		{ id: 'screen', state: 'granted' },
		{ id: 'bluetooth', state: 'not_used' },
		{ id: 'other', state: 'missing' }
	];
	const permissions = { linux: { input: { settings: 'url' }, guardian: { fix: true } } };
	const listed = (action) => [
		problem('permission', [{ key: 'healthcheck.permission.input' }], action),
		problem('unavailable', [{ key: 'healthcheck.permission.guardian' }]),
		problem('permission', [{ key: 'healthcheck.permission.other' }])
	];
	const snapshot = { sections: { permissions: { items } } };
	assert.deepEqual(
		problems(snapshot, { permissions }),
		listed({ name: 'open_settings', id: 'input' })
	);
	assert.deepEqual(problems(snapshot, { permissions: { macos: permissions.linux } }), listed(null));
	assert.deepEqual(problems(snapshot), listed(null));
});

test('a failed network probe is a problem', () => {
	for (const state of ['error', 'timeout'])
		assert.deepEqual(problems({ probes: { github_api: { state } } }), [problem('network')]);
	for (const state of ['ok', 'cancelled'])
		assert.deepEqual(problems({ probes: { github_api: { state } } }), []);
});

test('a failed AI probe is a problem only while the AI is on', () => {
	const probes = { ai_health: { state: 'error' } };
	assert.deepEqual(problems({ probes, sections: { ai: { ai_enabled: 1 } } }), [problem('ai')]);
	assert.deepEqual(problems({ probes, sections: { ai: { ai_enabled: false } } }), []);
	assert.deepEqual(problems({ sections: { ai: { ai_enabled: true } } }), []);
});

test("the session's errors are counted and open today's error file", () => {
	const open = { name: 'open_path', id: 'errors_today' };
	assert.deepEqual(problems({ sections: { issues: { err_count: '3' } } }), [
		problem('errors', [3], open)
	]);
	assert.deepEqual(problems({ sections: { issues: { err_count: 1 } } }), [
		problem('errors', [1], open)
	]);
	for (const count of [0, 'many', undefined])
		assert.deepEqual(problems({ sections: { issues: { err_count: count } } }), []);
});

test('modules that failed to load are counted', () => {
	const failed = (modules) => problems({ sections: { developer: { modules_failed: modules } } });
	assert.deepEqual(failed(['a', 'b']), [problem('modules', [2])]);
	assert.deepEqual(failed([]), []);
	assert.deepEqual(failed('none'), []);
	assert.deepEqual(failed(undefined), []);
});

test('an unresolved keymap is a problem, an unknown one is not', () => {
	const keymap = (resolved) => problems({ sections: { input: { keymap_resolved: resolved } } });
	assert.deepEqual(keymap(false), [problem('keymap')]);
	assert.deepEqual(keymap(0), [problem('keymap')]);
	assert.deepEqual(keymap(true), []);
	assert.deepEqual(keymap(undefined), []);
});

test('the problems keep one order, the recorded checks last', () => {
	const found = problems(
		{
			diagnostic_checks: { model: { state: 'error' } },
			probes: { ai_health: { state: 'error' }, github_api: { state: 'timeout' } },
			sections: {
				developer: { modules_failed: ['a'] },
				issues: { err_count: 1 },
				ai: { ai_enabled: true },
				permissions: { items: [{ id: 'p', state: 'missing' }] },
				input: { paused: true, keymap_resolved: false }
			}
		},
		{ diagnostic_checks: { items: [{ id: 'model', label: 'l' }] } }
	);
	assert.deepEqual(
		found.map((entry) => entry.key.split('.').pop()),
		// Problem keys in the order the page lists them, not a list of source trees
		'paused permission network ai errors modules keymap diagnostic_check'.split(' ')
	);
});

// ==================================
// ==================================
// ======= 2/ Recorded Checks =======
// ==================================
// ==================================

const CHECKS = {
	diagnostic_checks: {
		items: [
			{ id: 'model', label: 'label.model' },
			{ id: 'export', label: 'label.export' }
		]
	}
};

/** The problem of a failed check, named by a label key or a bare id. */
function failedCheck(name) {
	return problem('diagnostic_check', [name]);
}

test('a failed page check is a problem, a cancelled or absent one is not', () => {
	assert.deepEqual(
		problems(
			{ diagnostic_checks: { model: { state: 'timeout' }, export: { state: 'ok' } } },
			CHECKS
		),
		[failedCheck({ key: 'label.model' })]
	);
	assert.deepEqual(problems({ diagnostic_checks: { export: { state: 'error' } } }, CHECKS), [
		failedCheck({ key: 'label.export' })
	]);
	assert.deepEqual(problems({ diagnostic_checks: { model: { state: 'cancelled' } } }, CHECKS), []);
	assert.deepEqual(problems({}, CHECKS), []);
});

const PROBES = {
	probes: {
		github_api: { label: 'label.github' },
		ai_health: {},
		disk: { platforms: ['linux'] },
		mac_only: { platforms: ['macos'] },
		shell: { label: 'label.shell' }
	}
};

/** Every declared probe with one state. */
function allProbes(state) {
	return Object.fromEntries(Object.keys(PROBES.probes).map((id) => [id, { state }]));
}

test('a failed probe of the driver is a problem unless the summary already names it', () => {
	const own = [failedCheck('disk'), failedCheck({ key: 'label.shell' })];
	const on = { ai: { ai_enabled: true } };
	assert.deepEqual(problems({ probes: allProbes('error'), sections: on }, PROBES), [
		problem('network'),
		problem('ai'),
		...own
	]);
	assert.deepEqual(problems({ probes: allProbes('timeout') }, PROBES), [
		problem('network'),
		failedCheck('ai_health'),
		...own
	]);
	assert.deepEqual(problems({ probes: allProbes('ok'), sections: on }, PROBES), []);
	assert.deepEqual(problems({ sections: on }, PROBES), []);
});

test('a failed probe of an earlier run is named, network included', () => {
	const retired = [{ probes: allProbes('error') }, {}, { probes: { disk: { state: 'timeout' } } }];
	const on = { ai: { ai_enabled: true } };
	assert.deepEqual(problems({ retired_probes: retired, sections: on }, PROBES), [
		failedCheck({ key: 'label.github' }),
		failedCheck('ai_health'),
		failedCheck('disk'),
		failedCheck({ key: 'label.shell' }),
		failedCheck('disk')
	]);
});

// ===============================
// ===============================
// ======= 3/ The Coverage =======
// ===============================
// ===============================

const COVERED = {
	sections: [{ id: 'summary', kind: 'summary' }],
	diagnostic_checks: {
		items: [
			{ id: 'model', label: 'm' },
			{ id: 'export', label: 'e' },
			{ id: 'suites', label: 's', reason: 'not_embedded' }
		]
	},
	probes: { net: {}, disk: { platforms: ['linux'] }, mac: { platforms: ['macos'] } }
};
const OK = { state: 'ok' };

/** The verdict of an extensive run that went well, but for the given changes. */
function verdict(changes, schema = COVERED) {
	const snapshot = {
		driver: 'linux',
		extensive: true,
		diagnostic_checks: { model: OK, export: OK, suites: { state: 'not_run' } },
		probes: { net: OK, disk: { state: 'disabled' } },
		...changes
	};
	const html = model.renderHtml(snapshot, schema, t);
	const found = /<p class="(\w+)">([\w.]+)<\/p>/.exec(html);
	return `${found[1]} ${found[2]}`;
}

const OBSERVED = 'ok healthcheck.summary.observed';
const INCOMPLETE = 'muted healthcheck.summary.incomplete';

test('a run whose every diagnostic answered was observed', () => {
	assert.equal(verdict({}), OBSERVED);
	assert.equal(verdict({ extensive: 1 }), OBSERVED);
	const settled = { state: 'ok', cleanup: 'settled' };
	assert.equal(verdict({ probes: { net: settled, disk: settled } }), OBSERVED);
	assert.equal(verdict({ probes: undefined }, { ...COVERED, probes: undefined }), OBSERVED);
});

test('a quick run and a schema without checks say so', () => {
	assert.equal(verdict({ extensive: false }), 'muted healthcheck.summary.quick');
	assert.equal(
		verdict({}, { ...COVERED, diagnostic_checks: undefined }),
		'ok healthcheck.problem.none'
	);
});

const PENDING_CLEANUP = { state: 'ok', cleanup: 'pending' };
const HOLES = {
	'no page check': { diagnostic_checks: undefined },
	'one page check missing': { diagnostic_checks: { model: OK } },
	'one page check cancelled': { diagnostic_checks: { model: { state: 'cancelled' }, export: OK } },
	'one page check not cleaned up': { diagnostic_checks: { model: OK, export: PENDING_CLEANUP } },
	'no probe': { probes: undefined },
	'one probe missing': { probes: { net: OK } },
	'one probe cancelled': { probes: { net: { state: 'cancelled' }, disk: OK } },
	'one probe not cleaned up': { probes: { net: PENDING_CLEANUP, disk: OK } },
	'an earlier probe without a result': { retired_probes: [{ probes: { net: null } }] },
	'an earlier probe cancelled': { retired_probes: [{ probes: { net: { state: 'cancelled' } } }] },
	'an earlier probe not cleaned up': { retired_probes: [{ probes: { net: PENDING_CLEANUP } }] }
};

for (const [name, changes] of Object.entries(HOLES))
	test(`a run with ${name} is incomplete`, () => {
		assert.equal(verdict(changes), INCOMPLETE);
	});

test('an earlier run that ended well leaves the run observed', () => {
	const retired = [{ probes: { net: OK, disk: { state: 'disabled' } } }, {}];
	assert.equal(verdict({ retired_probes: retired }), OBSERVED);
});
