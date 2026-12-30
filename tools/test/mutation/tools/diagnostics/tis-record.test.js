// tools/test/mutation/tools/diagnostics/tis-record.test.js

/**
 * ==============================================================================
 * MODULE: TIS Evidence Record Tests
 * DESCRIPTION: The framing, closed JSON and event fields of one diagnostic
 * record in tis_evidence_transport.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const { record } = h.fresh('macos/xctest/tis_evidence_transport.cjs');

const PREFIX = 'TIS_TEST_EVIDENCE ';
const REFUSED = { name: 'Error', message: 'TIS diagnostic transport refused' };
const present = (value) => ({ state: 'present', value });
const source = () => ({
	id: present('com.apple.keylayout.US'),
	enabled: present(true),
	selected: present(false),
	selectCapable: present(true)
});
const EVENT = () => ({
	phase: 'select',
	uptime: 1.5,
	status: 0,
	snapshotID: present('s'),
	systemLayout: { state: 'missing' },
	original: source(),
	target: source(),
	current: source(),
	keyboardType: 40,
	unicodeDataBytes: 2
});
const RECEIPT = () => ({
	version: 1,
	test: present('testLayout'),
	pid: 42,
	events: [EVENT()],
	omittedEvents: 0
});
const frame = (text) => Buffer.from(PREFIX + text + '\n');
const admit = (receipt, pid = 42) => record(frame(JSON.stringify(receipt)), pid);
const refused = (receipt, why) =>
	assert.throws(() => admit(receipt), REFUSED, why ?? JSON.stringify(receipt)?.slice(0, 300));
const withEvent = (change) => {
	const receipt = RECEIPT();
	change(receipt.events[0]);
	return receipt;
};

test('a closed record is returned as decoded', () => {
	assert.deepEqual(admit(RECEIPT()), RECEIPT());
	const minimal = { ...RECEIPT(), events: [{ phase: 'p', uptime: 0 }] };
	assert.deepEqual(admit(minimal), minimal);
	assert.deepEqual(admit({ ...RECEIPT(), events: [] }).events, []);
});

test('the frame has one prefix, one line and a bounded size', () => {
	const good = frame(JSON.stringify(RECEIPT()));
	const refuse = (data) => assert.throws(() => record(data, 42), REFUSED);
	refuse(Buffer.from('X' + good.toString().slice(1)));
	refuse(good.subarray(0, -1));
	refuse(Buffer.concat([good, Buffer.from('x')]));
	refuse(Buffer.concat([good, Buffer.from('\n')]));
	refuse(frame('{\n' + JSON.stringify(RECEIPT()).slice(1)));
	refuse(Buffer.from(PREFIX));
	const sized = (size) => {
		const text = JSON.stringify(RECEIPT());
		return frame(text + ' '.repeat(size - PREFIX.length - text.length - 1));
	};
	assert.equal(sized(2097152).length, 2097152);
	assert.equal(record(sized(2097152), 42).pid, 42);
	refuse(sized(2097153));
});

test('the bytes must be valid UTF-8 and valid JSON', () => {
	const text = JSON.stringify(RECEIPT());
	const bad = frame(text.replace('testLayout', 'testLayouX'));
	bad[bad.indexOf('X')] = 0xff;
	assert.throws(() => record(bad, 42), REFUSED);
	assert.throws(() => record(frame('{'), 42), REFUSED);
	assert.throws(() => record(frame('nope'), 42), REFUSED);
	assert.equal(admit({ ...RECEIPT(), test: present('é€') }).test.value, 'é€');
});

test('repeated keys are refused at any depth, braces in strings are data', () => {
	const text = JSON.stringify(RECEIPT());
	const refuse = (changed) => assert.throws(() => record(frame(changed), 42), REFUSED, changed);
	refuse(text.replace('{', '{"pid":42,'));
	refuse(text.replace('"phase":"select"', '"phase":"a","phase":"select"'));
	refuse(text.replace('"phase":"select"', '"phase":"select","\\u0070hase":"select"'));
	refuse(text.replace('"uptime":1.5', '"uptime" : 1.5, "uptime":1.5'));
	// Sibling objects and nested objects may reuse names.
	const tricky = RECEIPT();
	tricky.events = [EVENT(), EVENT()];
	tricky.events[0].phase = '{"phase":1,"phase":[2]}';
	tricky.events[0].extra = [1e-3, -2.5e8, true, false, null, ['a', 'a'], { a: 1 }, { a: 1 }];
	tricky.events[1].phase = '\\"{';
	assert.deepEqual(admit(tricky), tricky);
	const after = '{"version":1,"test":{"state":"missing"},"pid":42,"events":[],"omittedEvents":0}';
	assert.equal(record(frame(after), 42).pid, 42);
	refuse(after.replace('"events":[]', '"events":[],"events":[]'));
});

test('the envelope is closed and bound to its producer', () => {
	for (const change of [
		{ version: 2 },
		{ pid: 43 },
		{ pid: '42' },
		{ events: {} },
		{ events: 'x' },
		{ omittedEvents: -1 },
		{ omittedEvents: 0.5 },
		{ omittedEvents: '0' },
		{ omittedEvents: Number.MAX_SAFE_INTEGER + 1 },
		{ extra: 1 },
		{ test: undefined },
		{ test: null }
	])
		refused({ ...RECEIPT(), ...change });
	const missing = RECEIPT();
	delete missing.omittedEvents;
	refused(missing);
	refused(null);
	refused([]);
	refused(1);
	admit({ ...RECEIPT(), omittedEvents: Number.MAX_SAFE_INTEGER });
	const events = (n) => Array.from({ length: n }, () => ({ phase: 'p', uptime: 0 }));
	assert.equal(admit({ ...RECEIPT(), events: events(64) }).events.length, 64);
	refused({ ...RECEIPT(), events: events(65) }, '65 events');
});

test('an identity is a closed state with a bounded string', () => {
	for (const state of ['missing', 'oversize', 'invalidType', 'sourceUnavailable']) {
		admit({ ...RECEIPT(), test: { state } });
		admit({ ...RECEIPT(), test: { state, value: null } });
		refused({ ...RECEIPT(), test: { state, value: '' } });
		refused({ ...RECEIPT(), test: { state, value: 0 } });
	}
	for (const identity of [
		'present',
		7,
		Object.assign([], { state: 'missing' }),
		[],
		{},
		{ state: 1 },
		{ state: 'absent' },
		{ state: 'present' },
		{ state: 'present', value: 1 },
		{ state: 'present', value: 'a'.repeat(1025) },
		{ state: 'present', value: 'é'.repeat(513) }
	])
		refused({ ...RECEIPT(), test: identity });
	admit({ ...RECEIPT(), test: present('é'.repeat(512)) });
	admit({ ...RECEIPT(), test: present('') });
});

test('each event needs a phase and a finite non-negative uptime', () => {
	for (const event of [null, 1, 'x', {}]) refused({ ...RECEIPT(), events: [event] });
	for (const change of [
		(e) => (e.phase = 1),
		(e) => delete e.phase,
		(e) => (e.uptime = -0.001),
		(e) => (e.uptime = '1'),
		(e) => delete e.uptime
	])
		refused(withEvent(change));
	assert.throws(
		() => record(frame(JSON.stringify(RECEIPT()).replace('"uptime":1.5', '"uptime":1e999')), 42),
		REFUSED
	);
});

test('numeric event fields are bounded on both sides', () => {
	for (const [key, min, max] of [
		['status', -2147483648, 2147483647],
		['keyboardType', 0, 4294967295],
		['unicodeDataBytes', 0, Number.MAX_SAFE_INTEGER]
	]) {
		admit(withEvent((e) => (e[key] = min)));
		admit(withEvent((e) => (e[key] = max)));
		refused(withEvent((e) => (e[key] = min - 1)));
		refused(withEvent((e) => (e[key] = max + 1)));
		refused(withEvent((e) => (e[key] = 0.5)));
		refused(withEvent((e) => (e[key] = null)));
		admit(withEvent((e) => delete e[key]));
	}
});

test('optional identities and sources are validated when present', () => {
	for (const key of ['snapshotID', 'systemLayout']) {
		refused(withEvent((e) => (e[key] = { state: 'bad' })));
		refused(withEvent((e) => (e[key] = null)));
		admit(withEvent((e) => delete e[key]));
	}
	for (const name of ['original', 'target', 'current']) {
		admit(withEvent((e) => delete e[name]));
		refused(withEvent((e) => (e[name].id = { state: 'bad' })));
		refused(withEvent((e) => delete e[name].id));
		for (const property of ['enabled', 'selected', 'selectCapable']) {
			const set = (value) => withEvent((e) => (e[name][property] = value));
			for (const state of ['missing', 'invalidType', 'sourceUnavailable']) {
				admit(set({ state }));
				admit(set({ state, value: null }));
				refused(set({ state, value: false }));
			}
			admit(set(present(false)));
			for (const bad of [
				null,
				undefined,
				1,
				{},
				{ state: 'oversize' },
				{ state: 'present' },
				{ state: 'present', value: 'true' },
				{ state: 'present', value: 0 }
			])
				refused(set(bad), `${name}.${property} ${JSON.stringify(bad)}`);
		}
	}
});

test('a record ends with its newline and nothing else', () => {
	const unterminated = Buffer.from(PREFIX + JSON.stringify(RECEIPT()) + ' ');
	assert.throws(() => record(unterminated, 42), REFUSED);
});

test('a record holding bytes that are not UTF-8 is refused', () => {
	const bytes = frame(JSON.stringify(RECEIPT()));
	bytes[bytes.indexOf('testLayout')] = 0xff;
	assert.throws(() => record(bytes, 42), REFUSED);
});

test('a value of another type never stands for an object or a digest', () => {
	for (const test of [null, 'present', 5, [], { state: 5 }]) refused({ ...RECEIPT(), test });
	for (const receipt of [null, 5, 'x', []])
		assert.throws(() => record(frame(JSON.stringify(receipt)), 42), REFUSED);
});
