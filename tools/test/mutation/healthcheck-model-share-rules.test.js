// tools/test/mutation/healthcheck-model-share-rules.test.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Model Sharing Rules Behaviour Tests
 * DESCRIPTION:
 * What may leave the machine: the grammar of every sharing rule on both sides
 * of its limits, the closed facts read from the error log, the refusal of a
 * snapshot without a policy or an identity.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { loadModel, plain } from './lib/healthcheck-scripts.js';

const model = loadModel();

/** Shares a snapshot whose policy projects the given fields. */
function share(snapshot, fields, schema = {}) {
	const projection = { kind: 'object', fields };
	return plain(
		model.shareSnapshot(
			{ driver: 'linux', ...snapshot },
			{ share_policy: { version: 1, projection }, ...schema }
		)
	);
}

/** What one rule lets out of one value; undefined when it drops it. */
function project(rule, value) {
	const shared = share({ field: value }, { field: rule });
	assert.equal('field' in shared, shared.field !== undefined, 'a dropped value leaves no key');
	return shared.field;
}

/** Asserts that a rule keeps some values as they are and drops others. */
function keepsAndDrops(rule, kept, dropped) {
	for (const value of kept)
		assert.deepEqual(project(rule, value), value, `kept: ${JSON.stringify(value)}`);
	for (const value of dropped)
		assert.equal(project(rule, value), undefined, `dropped: ${JSON.stringify(value)}`);
}

// ==============================
// ==============================
// ======= 1/ Value Rules =======
// ==============================
// ==============================

test('a rule nobody declared is an error, even for a value it would drop', () => {
	for (const value of ['x', undefined, 3])
		assert.throws(() => share({ field: value }, { field: { kind: 'text' } }), {
			message: 'Unknown diagnostic sharing rule'
		});
});

test('an object keeps its declared fields and leaves the absent ones out', () => {
	const fields = {
		kept: { kind: 'boolean' },
		absent: { kind: 'object', fields: {} },
		refused: { kind: 'boolean' },
		filled: { kind: 'enum', values: ['a'], default: 'none' }
	};
	const rule = { kind: 'object', fields };
	assert.deepEqual(project(rule, { kept: true, refused: 'x', secret: 's' }), {
		kept: true,
		filled: 'none'
	});
	assert.equal('refused' in project(rule, { refused: 'x' }), false);
	const fielded = (value) => Object.assign(value, { kept: true });
	for (const value of [null, 'text', 3, fielded([]), fielded(() => {})])
		assert.deepEqual(share({ field: value }, { field: rule }).field, {});
});

test('an array keeps the accepted items, up to its limit', () => {
	const item = { kind: 'boolean' };
	assert.deepEqual(project({ kind: 'array', item }, [true, 'x', false, true]), [true, false, true]);
	const limited = { kind: 'array', item, max_items: 2 };
	assert.deepEqual(project(limited, ['x', true, false, true]), [true, false]);
	assert.deepEqual(project(limited, [true]), [true]);
	for (const value of ['ab', null, { 0: true }]) assert.deepEqual(project(limited, value), []);
});

test('an enum keeps its listed texts, else its default', () => {
	keepsAndDrops({ kind: 'enum', values: ['a', 'b', 3] }, ['a', 'b'], ['c', 3, null, '']);
	assert.equal(project({ kind: 'enum', values: ['a'], default: 'none' }, 'c'), 'none');
});

test('a boolean keeps true and false, and the 1 and 0 AutoHotkey writes for them', () => {
	const rule = { kind: 'boolean' };
	keepsAndDrops(rule, [true, false], ['true', 2, null]);
	assert.equal(project(rule, 1), true);
	assert.equal(project(rule, 0), false);
});

test('a number stays finite, exact and within its limits', () => {
	const max = Number.MAX_SAFE_INTEGER;
	keepsAndDrops(
		{ kind: 'number' },
		[1.5, 0, -3, max, -max],
		['5', NaN, Infinity, -Infinity, max + 1, -max - 1]
	);
	keepsAndDrops({ kind: 'number', minimum: 1, maximum: 3 }, [1, 2.5, 3], [0.9, 3.1]);
	keepsAndDrops({ kind: 'integer', minimum: -1 }, [-1, 0, 2, max], [1.5, -2, '1', max + 1]);
	keepsAndDrops({ kind: 'integer', maximum: 3 }, [-9, 3], [4]);
});

test('a version is a dotted number, with a pre-release at most', () => {
	keepsAndDrops(
		{ kind: 'version' },
		['1.2', '10.20.30', '1.2.3.4', '1.2-dev.12', '1.2.3-beta12'],
		['1', '1.2.3.4.5', 'v1.2', '1.2x', '1.2-dev', '1.2-dev.x', '1.2-beta', '1.2-rc1', 5.1, '']
	);
});

test('a hash is seven to sixty-four hexadecimal digits', () => {
	keepsAndDrops(
		{ kind: 'hash' },
		['aF09bcd', 'a'.repeat(64)],
		['abcdef', 'a'.repeat(65), 'xabcdef1', 'abcdef1 ', 'ghijklm', 1234567]
	);
});

test('a time is a full UTC stamp', () => {
	const time = '2026-11-24T10:20:30';
	keepsAndDrops(
		{ kind: 'utc' },
		[`${time}Z`, `${time}.1Z`, `${time}.123456789Z`],
		[
			time,
			`${time}.Z`,
			`${time}.1234567890Z`,
			` ${time}Z`,
			`${time}Z `,
			`${time}+01:00`,
			'2026-11-24'
		]
	);
	for (let at = 0; at < time.length; at += 1) {
		const broken = `${time.slice(0, at)}x${time.slice(at + 1)}Z`;
		assert.equal(project({ kind: 'utc' }, broken), undefined, broken);
	}
	assert.equal(project({ kind: 'utc' }, `${time}.xZ`), undefined);
});

test('a commit is shared without the note on where it was read', () => {
	const rule = { kind: 'commit' };
	keepsAndDrops(
		rule,
		['aF09bcd', 'a'.repeat(64)],
		['abcdef', 'a'.repeat(65), 'ghijklm', 'abcdef1 (other)', 'abcdef1 (git) x', 'x abcdef1', 7]
	);
	assert.equal(project(rule, 'abcdef1 (git)'), 'abcdef1');
	assert.equal(project(rule, 'abcdef1 (build)'), 'abcdef1');
});

test('a runtime is shared as its version alone', () => {
	const rule = { kind: 'runtime', prefixes: ['Lua ', 'AutoHotkey '], suffixes: ['', ' 64-bit'] };
	assert.equal(project(rule, 'Lua 5.4'), '5.4');
	assert.equal(project(rule, 'AutoHotkey 2.0.19 64-bit'), '2.0.19');
	for (const value of ['Foo 5.1', '5.1', 'Lua 5.1 9999999', 'Lua 5.1 32-bit', 'Lua x', 5.1])
		assert.equal(project(rule, value), undefined, String(value));
});

test('a platform name is a known family and harmless characters', () => {
	keepsAndDrops(
		{ kind: 'platform_name', families: ['macOS', 'Windows'] },
		['macOS', 'windows 11 Home', 'WINDOWS 10.0 +/:(x),!-', `Windows ${'1'.repeat(56)}`],
		[
			`Windows ${'1'.repeat(57)}`,
			'Windowsill',
			'Windows @11',
			'Windows 11@',
			'Linux 5',
			'My Windows',
			5
		]
	);
});

// ===============================
// ===============================
// ======= 2/ Setting Rows =======
// ===============================
// ===============================

/** Asserts which texts a setting of one type may carry. */
function settingValues(type, kept, dropped) {
	const row = (value) => ({ setting: 'a.b', type, value });
	keepsAndDrops({ kind: 'setting_row' }, kept.map(row), dropped.map(row));
}

test('a setting row is rebuilt from its three fields', () => {
	const row = { setting: 'a', type: 'boolean', value: 'true' };
	assert.deepEqual(project({ kind: 'setting_row' }, { ...row, path: '/home/x' }), row);
	const fielded = (value) => Object.assign(value, row);
	for (const value of [null, undefined, 'text', fielded([])])
		assert.equal(project({ kind: 'setting_row' }, value), undefined);
	const callable = share({ field: fielded(() => {}) }, { field: { kind: 'setting_row' } });
	assert.deepEqual(callable, {});
});

test('the name of a setting is a dotted identifier', () => {
	const row = (setting) => ({ setting, type: 'text', value: '3' });
	keepsAndDrops(
		{ kind: 'setting_row' },
		['a', 'aZ_9-', 'ab.cd.e_f', 'a'.repeat(96)].map(row),
		['', '.a', 'a.', 'a..b', 'a b', ' a', 'a ', 'a.b!', 'a'.repeat(97), 5, undefined].map(row)
	);
});

test('the value of a setting follows the grammar of its type', () => {
	settingValues('boolean', ['true', 'false'], ['yes', 'True', '', true]);
	settingValues(
		'number',
		['5', '-5', '55', '12.5', '1.25', '1e5', '12E+30', '1e-5', '1'.repeat(24)],
		['1'.repeat(25), ' 5', '5 ', '+5', '.5', '0x1F', '1.2.3', '1e999', 'x', '', 5]
	);
	settingValues(
		'enum',
		['a', 'aZ09_+-', 'a'.repeat(40)],
		['a'.repeat(41), '', 'a b', ' a', 'a ', '/a']
	);
	for (const type of ['text', 'list'])
		settingValues(type, ['0', '123456'], ['1234567', '', 'a', '1a', 'a1', 12]);
	for (const type of ['path', undefined, '']) settingValues(type, [], ['true', '5', 'a']);
});

// ==================================
// ==================================
// ======= 3/ The Error Facts =======
// ==================================
// ==================================

const OWNER = 'Karabiner lease ';
const FAILED = ' fail: ';
const FACT_RULES = {
	recent_error_facts: {
		owner_prefix: OWNER,
		failure_marker: FAILED,
		rules: [
			{ code: 'ready', literal: 'no READY' },
			{ code: 'exit', prefix: 'exit ', suffix: '):', field: 'exit_code', minimum: -9, maximum: 99 },
			{ code: 'pong', prefix: 'pong ', suffix: '', field: 'sequence', minimum: 1 },
			{
				code: 'import',
				message_prefix: 'MLX (exit=0) import',
				number_marker: '(exit=',
				prefix: '(exit=',
				suffix: ', ',
				field: 'exit_code'
			},
			{ code: 'server', message_prefix: 'MLX server', literal: 'MLX server down.' },
			{ message_prefix: 'code=', codes: ['layout_7', 'webkit'] }
		]
	}
};
const ISSUES = { sections: { kind: 'object', fields: { issues: { kind: 'object', fields: {} } } } };

/** The facts shared from the recent lines of the error log. */
function facts(recent, source = 'ring') {
	const issues = { recent, recent_source: source };
	return share({ sections: { issues } }, ISSUES, FACT_RULES).sections.issues.recent_error_facts;
}

/** The event read from one line, without its position; undefined when none is. */
function event(line) {
	const found = facts([line]);
	assert.equal(found.examined_entries, 1);
	assert.equal(found.excluded_entries, 1 - found.events.length);
	if (found.events.length === 0) return undefined;
	const { entry_index: index, ...rest } = found.events[0];
	assert.equal(index, 1);
	return rest;
}

test('the log facts count every entry and keep the recognised ones in order', () => {
	const entries = [`${OWNER}a${FAILED}no READY`, 'private text', 3, 'code=webkit: /home/x', null];
	assert.deepEqual(facts(entries), {
		observed: true,
		source: 'ring',
		qualification: 'log_observation_only',
		examined_entries: 5,
		excluded_entries: 3,
		events: [
			{ entry_index: 1, code: 'ready' },
			{ entry_index: 4, code: 'webkit' }
		]
	});
});

test('an unread log is not an empty one, and an unknown source has no name', () => {
	assert.deepEqual(facts('code=webkit', 'errors_file'), {
		observed: false,
		source: 'errors_file',
		qualification: 'log_observation_only',
		examined_entries: 0,
		excluded_entries: 0,
		events: []
	});
	assert.equal(facts([], '/home/x').source, 'unavailable');
	assert.equal(facts([]).observed, true);
});

const LINES = {
	// The owner, then its failure, anywhere in the first line
	[`${OWNER}${FAILED}no READY`]: { code: 'ready' },
	[`[ERR] ${OWNER}7${FAILED}no READY`]: { code: 'ready' },
	[`${OWNER}7${FAILED}no READY\nmore`]: { code: 'ready' },
	[`${OWNER}7${FAILED}no READY\rmore`]: { code: 'ready' },
	[`more\n${OWNER}7${FAILED}no READY`]: undefined,
	[`${OWNER}7${FAILED}no READY yet`]: undefined,
	[`7${FAILED}no READY`]: undefined,
	[`${'x'.repeat(OWNER.length)}${FAILED}no READY`]: undefined,
	[`${FAILED}exit 3):${OWNER}`]: undefined,
	[`${OWNER}7 no READY`]: undefined,
	// Neither marker: nothing may be read at a fixed offset instead
	[`${'x'.repeat(FAILED.length - 1)}no READY`]: undefined,
	[`${'x'.repeat(FAILED.length + 1)}no READY`]: undefined,
	[`${OWNER.slice(0, FAILED.length - 1)}no READY`]: undefined,
	// A number between a prefix and a suffix
	[`${OWNER}${FAILED}exit 3): x`]: { code: 'exit', exit_code: 3 },
	[`${OWNER}${FAILED}exit -9): x): y`]: { code: 'exit', exit_code: -9 },
	[`${OWNER}${FAILED}exit 99):`]: { code: 'exit', exit_code: 99 },
	[`${OWNER}${FAILED}exit 100):`]: undefined,
	[`${OWNER}${FAILED}exit -10):`]: undefined,
	[`${OWNER}${FAILED}exit 007):`]: undefined,
	[`${OWNER}${FAILED}exit +3):`]: undefined,
	[`${OWNER}${FAILED}exit ):`]: undefined,
	[`${OWNER}${FAILED}exit 35`]: undefined,
	[`${OWNER}${FAILED}an exit 3):`]: undefined,
	[`${OWNER}${FAILED}3):exit `]: undefined,
	// A number up to the end of the line
	[`${OWNER}${FAILED}pong 12`]: { code: 'pong', sequence: 12 },
	[`${OWNER}${FAILED}pong 0`]: undefined,
	[`${OWNER}${FAILED}pong 12 `]: undefined,
	// A message without an owner, whose number follows a later marker
	'MLX (exit=0) import (exit=-4, x': { code: 'import', exit_code: -4 },
	'[ERR] MLX (exit=0) import failed (exit=12, x': { code: 'import', exit_code: 12 },
	'MLX (exit=0) import failed': undefined,
	'(exit=12, x': undefined,
	// A message that is the whole end of the line
	'MLX server down.': { code: 'server' },
	'[ERR] MLX server down.': { code: 'server' },
	'MLX server down. Path /home/x': undefined,
	// A code of the closed list, never the sentence after it
	'code=layout_7: /home/x': { code: 'layout_7' },
	'[diagnosis] code=webkit': { code: 'webkit' },
	'code= webkit': undefined,
	'code=webkit_2': undefined,
	'code=': undefined,
	webkit: undefined
};

for (const [line, expected] of Object.entries(LINES))
	test(`the line ${JSON.stringify(line)} gives ${JSON.stringify(expected) || 'no fact'}`, () => {
		assert.deepEqual(event(line), expected);
	});

test('a missing marker is no marker at all', () => {
	// The owner is there and the text sits where a marker found at -1 would end
	const rules = { owner_prefix: 'ab ', failure_marker: ' failed: ', rules: [] };
	rules.rules.push({ code: 'ready', literal: 'no READY' });
	const read = (line) =>
		share({ sections: { issues: { recent: [line] } } }, ISSUES, { recent_error_facts: rules })
			.sections.issues.recent_error_facts.events;
	assert.deepEqual(plain(read('ab 12345no READY')), []);
	assert.deepEqual(plain(read('ab  failed: no READY')), [{ entry_index: 1, code: 'ready' }]);
});

test('one line gives one fact, by the first rule that reads it', () => {
	const rule = (code) => ({ code, message_prefix: 'down', literal: 'down' });
	const rules = { ...FACT_RULES.recent_error_facts, rules: [rule('first'), rule('second')] };
	const shared = share({ sections: { issues: { recent: ['down'] } } }, ISSUES, {
		recent_error_facts: rules
	});
	assert.deepEqual(shared.sections.issues.recent_error_facts.events, [
		{ entry_index: 1, code: 'first' }
	]);
});

// ==================================
// ==================================
// ======= 4/ Shared Snapshot =======
// ==================================
// ==================================

test('nothing is shared without a policy or a known driver', () => {
	const refusal = { message: 'Diagnostic sharing policy or identity unavailable' };
	const policy = { version: 1, projection: { kind: 'object', fields: {} } };
	const refused = [
		[{ driver: 'linux' }, {}],
		[{ driver: 'linux' }, { share_policy: { ...policy, version: 2 } }],
		[null, { share_policy: policy }],
		[{ driver: 'bsd' }, { share_policy: policy }],
		[{}, { share_policy: policy }]
	];
	for (const [snapshot, schema] of refused)
		assert.throws(() => model.shareSnapshot(snapshot, schema), refusal);
	for (const driver of ['windows', 'macos', 'linux'])
		assert.deepEqual(plain(model.shareSnapshot({ driver }, { share_policy: policy })), {});
});

test('the log facts are added only to an issues section the host sent', () => {
	const shared = (snapshot) => share(snapshot, ISSUES, FACT_RULES);
	assert.deepEqual(shared({}), {});
	assert.deepEqual(shared({ sections: {} }), { sections: {} });
	for (const issues of [null, 'text', [], 3])
		assert.deepEqual(shared({ sections: { issues } }), { sections: { issues: {} } });
	assert.equal(
		shared({ sections: { issues: {} } }).sections.issues.recent_error_facts.observed,
		false
	);
});
