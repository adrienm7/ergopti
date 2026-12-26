// tools/test/mutation/tools/diagnostics/apple-shortcuts-bounds.test.js

/**
 * ==============================================================================
 * MODULE: Shortcuts Discovery Probe Boundary Tests
 * DESCRIPTION:
 * The exact limits of the probe: what its SDK projection, permission guard,
 * argument channel and catalogue rows admit, on a fake native bridge.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import vm from 'node:vm';

import repoPaths from '../../../../lib/repo-paths.cjs';

const SOURCE = fs.readFileSync(
	path.join(repoPaths.abs('tools'), 'diagnostics', 'apple_shortcuts_probe', 'discover.js'),
	'utf8'
);

/** The probe loaded on a bridge whose catalogue answers `rows` twice. */
function probe({ rows = [], bridge = {} } = {}) {
	const checkpoints = [];
	let censuses = 0;
	const context = vm.createContext({
		// Lets a mutation instrumentation read which mutant is active.
		process: { env: process.env },
		ObjC: { import: () => {} },
		Application: () => ({
			shortcuts: () => (Array.isArray(rows[0]) ? rows[censuses++] : rows)
		}),
		$: {
			NSUTF8StringEncoding: 4,
			NSFileHandle: {
				fileHandleWithStandardError: { writeData: (data) => checkpoints.push(data.text.trim()) }
			},
			NSString: {
				stringWithString: (text) => ({
					dataUsingEncoding: () => ({ length: Buffer.byteLength(text, 'utf8'), text })
				})
			},
			...bridge
		}
	});
	vm.runInContext(SOURCE, context);
	return { context, checkpoints };
}

/** A shortcut as the native catalogue describes it. */
const shortcut = (id, name = 'n', accepts = false) => ({
	id: () => id,
	name: () => name,
	acceptsInput: () => accepts
});
const ADMITTED = ['--native-permission-status', '0'];
const run = (rows, args = ADMITTED) => JSON.parse(probe({ rows }).context.run(args));
const refused = (stage, reason = 'native_refused', status = 'refused') => ({
	version: 1,
	status,
	stage,
	reason
});
const constants = (eventClass, eventID = 2, targetType = 3) =>
	JSON.stringify({
		event_class: eventClass,
		event_id: eventID,
		target_type: targetType,
		version: 1
	});

test('the SDK projection admits three unsigned 32-bit integers and nothing else', () => {
	const { context } = probe();
	const project = (raw) => context.sdkProjection(raw);
	for (const value of [0, 4294967295]) assert.equal(project(constants(value)).event_class, value);
	for (const value of [-1, 1.5, 4294967296, '1', null])
		for (const raw of [constants(value), constants(1, value), constants(1, 2, value)])
			assert.strictEqual(project(raw), null, raw);
	// Null, never undefined: the preflight would then use the bridge's own constants.
	for (const raw of ['{', 'null', '[]']) assert.strictEqual(project(raw), null, raw);
});

/** A permission bridge answering 0, with `change` applied to it. */
function permission(change = {}, eventClass = 1) {
	const loaded = probe({
		bridge: {
			kAECoreSuite: eventClass,
			kAEGetData: 2,
			typeApplicationBundleID: 3,
			AEDeterminePermissionToAutomateTarget: () => 0,
			NSAppleEventDescriptor: {
				descriptorWithBundleIdentifier: () => ({ descriptorType: 3, aeDesc: {} })
			},
			...change
		}
	});
	return { code: loaded.context.permissionPreflight(), checkpoints: loaded.checkpoints };
}

test('the permission guard names what the bridge lacks before any call', () => {
	assert.equal(permission().code, 0);
	const metadata = permission({ NSAppleEventDescriptor: {} });
	assert.deepEqual(metadata.checkpoints, ['ASCP:P:BEGIN', 'ASCP:B:METADATA', 'ASCP:P:UNAVAILABLE']);
	for (const value of [1.5, -1, 4294967296, Number.NaN])
		assert.deepEqual(
			permission({}, value).checkpoints,
			['ASCP:P:BEGIN', 'ASCP:B:CONSTANTS', 'ASCP:P:UNAVAILABLE'],
			String(value)
		);
});

test('only the three exact argument shapes can establish consent', () => {
	const { context } = probe();
	context.permissionPreflight = () => 0;
	const good = constants(1);
	assert.equal(context.consentEstablished(ADMITTED), true);
	assert.equal(context.consentEstablished(['--permission-preflight']), true);
	assert.equal(
		context.consentEstablished(['--permission-preflight', '--sdk-constants', good]),
		true
	);
	for (const args of [
		['--other', '0'],
		['--other', '--sdk-constants', good],
		['--permission-preflight', '--other', good]
	])
		assert.equal(context.consentEstablished(args), false, args.join(' '));
});

test('every refusal of the catalogue states its stage and reason', () => {
	assert.deepEqual(run({ length: 0 }), refused(1));
	assert.deepEqual(run([shortcut('a'), shortcut('a')]), refused(2));
	assert.deepEqual(run([shortcut('a', 'x'.repeat(4097))]), refused(3));
	assert.deepEqual(run([[shortcut('a')], []]), refused(4, 'native_refused', 'stale'));
	const huge = Array.from({ length: 20 }, (_, index) => shortcut(`id${index}`, 'x'.repeat(4000)));
	assert.deepEqual(run(huge), refused(5));
});

test('a row holds two strings without NUL, within their bounds', () => {
	for (const [id, name] of [
		['a', 'n'],
		['a'.repeat(256), 'n'],
		['a', 'x'.repeat(4096)]
	])
		assert.equal(run([shortcut(id, name)]).status, 'observed', `${id.length}/${name.length}`);
	for (const row of [
		shortcut('a'.repeat(257)),
		shortcut(''),
		shortcut(['abc']),
		shortcut('a', ['abc']),
		shortcut('a\u0000b'),
		shortcut('a', 'n\u0000')
	])
		assert.deepEqual(run([row]), refused(2));
});

test('exactly 64 shortcuts are all returned and a packet of 65536 bytes passes', () => {
	const many = Array.from({ length: 64 }, (_, index) => shortcut(`id${index}`));
	assert.equal(run(many).truncated, false);
	assert.equal(run([...many, shortcut('last')]).truncated, true);
	const sized = (last) =>
		probe({
			rows: Array.from({ length: 17 }, (_, index) =>
				shortcut(`id${index}`, 'x'.repeat(index < 16 ? 3800 : last))
			)
		}).context.run(ADMITTED);
	const room = 65536 - Buffer.byteLength(sized(0));
	assert.ok(room > 0 && room <= 4096, String(room));
	assert.equal(Buffer.byteLength(sized(room)), 65536);
	assert.equal(JSON.parse(sized(room + 1)).status, 'refused');
});
