// tools/test/mutation/tools/build/features-manifest-validate.test.js

/**
 * ==============================================================================
 * MODULE: Features Manifest Validation Mutation Suite
 * DESCRIPTION:
 * Pins every rule of validate() in build-features-manifest.js: the
 * row next to each refused one passes, and each refusal is read by its message.
 * The family rule, tested with its own module, accepts every row here.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { loadBuilder } from './lib/features-manifest.js';
import products from '../../../../lib/product/products.cjs';

// The layout variant the builder names beside the plain one: the app's former folder.
const PLUS_VARIANT = products.manifest.products.app.former[0].folder;

const { validate } = loadBuilder({ violations: () => [] });

/** A row every rule accepts, with some fields replaced; undefined removes one. */
function row(fields = {}) {
	const { id = 'toggle', ...rest } = fields;
	const base = {
		id,
		section: 'alpha',
		path: `alpha.${id}`,
		type: 'boolean',
		family: 'feature',
		default: false,
		recommended: true,
		platforms: ['ahk', 'hs'],
		...rest
	};
	return Object.fromEntries(Object.entries(base).filter(([, value]) => value !== undefined));
}

/** Checks that a row passes. */
function accepts(fields) {
	assert.equal(validate([row(fields)]), undefined);
}

/** Checks that a row is refused with exactly this message. */
function refuses(fields, message) {
	assert.throws(() => validate([row(fields)]), { name: 'Error', message });
}

test('the family rule runs first and its violations are listed one per line', () => {
	const seen = [];
	const builder = loadBuilder({
		violations: (rows) => {
			seen.push(rows);
			return ['one', 'two'];
		}
	});
	const rows = [row({ default: undefined })];
	assert.throws(() => builder.validate(rows), { message: 'feature family rule:\none\ntwo' });
	assert.equal(seen[0], rows);
});

test('two blocks of one path are refused, two paths are not', () => {
	assert.equal(validate([row(), row({ id: 'other' })]), undefined);
	assert.throws(
		() => validate([row(), row({ id: 'other' }), row()]),
		/^Error: duplicate feature "alpha\.toggle" — declare one block and use default_per_platform if the drivers disagree on the default$/
	);
});

test('a row has exactly one recommended source', () => {
	const message = 'feature alpha.toggle needs one recommended source';
	accepts({ recommended: undefined, recommended_per_platform: { ahk: true, hs: true } });
	refuses({ recommended: undefined }, message);
	refuses({ recommended_per_platform: { ahk: true, hs: true } }, message);
});

test('a row has exactly one default source', () => {
	const message = 'feature alpha.toggle must declare exactly one of default / default_per_platform';
	accepts({ default: undefined, default_per_platform: { ahk: false, hs: false } });
	refuses({ default: undefined }, message);
	refuses({ default_per_platform: { ahk: false, hs: false } }, message);
});

test('active_by_default is only true, over a default that is the preset', () => {
	const active = { active_by_default: true, default: true, cleared: false };
	accepts(active);
	refuses(
		{ ...active, active_by_default: false },
		'feature alpha.toggle: active_by_default is only "true"'
	);
	refuses(
		{ ...active, default: undefined, default_per_platform: { ahk: true, hs: false } },
		'feature alpha.toggle is active_by_default, so its hs default must be its recommended value'
	);
	// Only the row's own platforms count, and tables compare by content.
	accepts({
		...active,
		platforms: ['ahk'],
		default: undefined,
		default_per_platform: { ahk: true }
	});
	accepts({ ...active, default: { enabled: true }, recommended: { enabled: true } });
});

test('active_by_default needs the value a clear writes', () => {
	refuses(
		{ active_by_default: true, default: true },
		'feature alpha.toggle is active_by_default, so it declares "cleared"'
	);
});

test('cleared is for a feature active by default or a setting that starts on', () => {
	const message =
		'feature alpha.toggle declares "cleared" without being active_by_default or a setting that starts on';
	accepts({ family: 'setting', default: true, cleared: false });
	accepts({ family: 'setting', default: 'dark', recommended: 'dark', cleared: 'none' });
	refuses({ family: 'feature', default: true, cleared: false }, message);
	for (const off of [false, 'none', ''])
		refuses({ family: 'setting', default: off, cleared: false }, message);
	// The first platform's default decides.
	const split = { family: 'setting', cleared: false, default: undefined };
	accepts({ ...split, default_per_platform: { ahk: true, hs: false } });
	refuses({ ...split, default_per_platform: { ahk: false, hs: true } }, message);
});

test('cleared is an off value', () => {
	for (const cleared of [false, 'none', '']) accepts({ family: 'setting', default: true, cleared });
	for (const cleared of [true, 'off', 0, null])
		refuses(
			{ family: 'setting', default: true, cleared },
			'feature alpha.toggle: "cleared" must be an off value (false, "none" or "")'
		);
});

/** A number row over preset_values. */
const preset = (preset_values, fields = {}) => ({
	type: 'number',
	default: 1,
	recommended: 2.5,
	preset_values,
	...fields
});

test('preset values are ascending finite numbers on a plain number feature', () => {
	const message =
		'feature alpha.toggle: preset_values must be strictly ascending finite numbers on a number feature without choice_values';
	accepts(preset([1, 2.5]));
	accepts(preset([-4, 1, 2.5, 100]));
	refuses(preset([1, 2.5], { type: 'enum' }), message);
	refuses(preset([1, 2.5], { choice_values: [1, 2] }), message);
	for (const values of [
		null,
		{ length: 3, 0: 1, 1: 2, 2: 3 },
		[],
		[1],
		[1, 1, 2.5],
		[2.5, 1],
		[1, 2.5, 2],
		['1', 2.5],
		[1, 2.5, Infinity],
		[1, 2.5, NaN]
	])
		refuses(preset(values), message);
});

test('preset values contain the default and the recommendation of every platform', () => {
	const message = 'feature alpha.toggle: preset_values must contain default and recommended values';
	refuses(preset([1, 2]), message);
	refuses(preset([2, 2.5]), message);
	const defaults = (ahk, hs) => ({ default: undefined, default_per_platform: { ahk, hs } });
	accepts(preset([1, 2, 2.5], defaults(1, 2)));
	refuses(preset([1, 2, 2.5], defaults(1, 7)), message);
	const recommended = { recommended: undefined, recommended_per_platform: { ahk: 1, hs: 7 } };
	refuses(preset([1, 2], recommended), message);
});

/** A number row over choice_values. */
const choice = (choice_values, fields = {}) => ({
	type: 'number',
	default: 0,
	recommended: 1,
	choice_values,
	...fields
});

test('choice values are contiguous integers on a number feature', () => {
	const message =
		'feature alpha.toggle: choice_values must be an ordered contiguous integer catalogue on a number feature';
	accepts(choice([0, 1]));
	accepts(choice([-2, -1, 0, 1, 2]));
	refuses(choice([0, 1], { type: 'enum' }), message);
	for (const values of [
		null,
		{ length: 2, 0: 0, 1: 1 },
		[],
		[0],
		[0, 1, 1],
		[0, 1, 3],
		[1, 0],
		[0.5, 1.5],
		['0', '1']
	])
		refuses(choice(values), message);
});

test('choice values contain the default and the recommendation of every platform', () => {
	const message =
		'feature alpha.toggle: numeric choices must contain default and recommended values';
	refuses(choice([0, 1], { recommended: 2 }), message);
	refuses(choice([1, 2]), message);
	const split = (ahk, hs) => ({ default: undefined, default_per_platform: { ahk, hs } });
	accepts(choice([0, 1], split(0, 1)));
	refuses(choice([0, 1], split(0, 2)), message);
});

test('an enum lists its values', () => {
	const enumeration = { type: 'enum', default: 'none', recommended: 'a' };
	accepts({ ...enumeration, enum_values: ['none'] });
	accepts({ type: 'boolean', enum_values: [] });
	for (const enum_values of [undefined, []])
		refuses(
			{ ...enumeration, enum_values },
			'feature alpha.toggle has type=enum but no enum_values'
		);
});

test('an id is snake case or a shortcut sequence trigger', () => {
	for (const id of [
		'a',
		'swipe_3_up',
		'a9',
		'double',
		'double-x',
		'double-a_1-b',
		'tap2-x',
		'tap10-x',
		'tap123-xyz',
		'seq-a-b_1',
		'release-0'
	])
		accepts({ id });
	for (const id of [
		'A',
		'Aab',
		'aB',
		'a.b',
		'9a',
		'_a',
		'a-b',
		'double-',
		'double-A',
		'double-aB',
		'xdouble-a',
		'tap-a',
		'tap0-a',
		'tap1x-a',
		'seq-é',
		'release a'
	])
		refuses(
			{ id },
			`feature alpha.${id} has invalid id "${id}" (must be snake case or a shortcut sequence trigger)`
		);
});

test('a reason needs a platform without the feature', () => {
	accepts({ reason_key: 'reason.x' });
	accepts({ platforms: ['ahk', 'hs', 'linux'] });
	refuses(
		{ reason_key: 'reason.x', platforms: ['ahk', 'hs', 'linux'] },
		'feature alpha.toggle declares reason_key but is available on every platform — there is no absence to explain'
	);
});

test('a degraded table names, for an OS the feature is on, why it is limited', () => {
	accepts({
		platforms: ['ahk', 'hs', 'linux'],
		degraded: { windows: 'reason.x_1', macos: 'r', linux: 'reason.z' }
	});
	for (const degraded of [null, false, 'windows', {}, []])
		refuses({ degraded }, 'feature alpha.toggle has an empty or invalid degraded table');
	refuses(
		{ degraded: { windows: 'reason.x', linux: 'reason.y' } },
		'feature alpha.toggle is degraded on linux, which it is not declared for'
	);
	refuses(
		{ degraded: { ahk: 'reason.x' } },
		'feature alpha.toggle is degraded on ahk, which it is not declared for'
	);
	for (const key of ['', 'Reason', 'xReason', 'reason x', '9x', '.x', 5, ['reason']])
		refuses(
			{ degraded: { macos: key } },
			'feature alpha.toggle has an invalid degraded reason for macos'
		);
});

test('a superseded reason is a locale key', () => {
	accepts({ superseded_reason_key: 'reason.x_1' });
	accepts({ superseded_reason_key: 'r' });
	for (const key of ['', 'Reason', 'xReason', 'reason x', '9x', '.x', null, ['reason']])
		refuses(
			{ superseded_reason_key: key },
			'feature alpha.toggle has an invalid superseded_reason_key'
		);
});

test('a superseded reason is for a Windows boolean or the exact layout variant', () => {
	const variant = {
		id: 'ergopti_variant',
		path: 'layout.ergopti_variant',
		type: 'enum',
		enum_values: ['none', 'ergopti', PLUS_VARIANT],
		default: 'none',
		recommended: PLUS_VARIANT,
		superseded_reason_key: 'reason.x'
	};
	const refusal = (path) =>
		`feature ${path} declares superseded_reason_key but is not a Windows boolean or the exact helper-backed variant`;
	accepts(variant);
	accepts({ superseded_reason_key: 'reason.x', platforms: ['ahk'] });
	refuses(
		{ superseded_reason_key: 'reason.x', platforms: ['hs', 'linux'] },
		refusal('alpha.toggle')
	);
	refuses({ superseded_reason_key: 'reason.x', platforms: 'ahk' }, refusal('alpha.toggle'));
	refuses({ ...variant, platforms: ['hs'] }, refusal(variant.path));
	refuses({ ...variant, path: 'layout.other' }, refusal('layout.other'));
	for (const change of [
		{ type: 'string' },
		{ enum_values: ['none', 'ergopti'] },
		{ enum_values: `none,ergopti,${PLUS_VARIANT}` },
		{ default: 'ergopti' },
		{ recommended: 'ergopti' }
	])
		refuses({ ...variant, ...change }, refusal(variant.path));
	refuses({ ...variant, type: 'string', enum_values: undefined }, refusal(variant.path));
	// A variant whose list only looks like one: join would answer the right text.
	refuses(
		{ ...variant, enum_values: { length: 3, join: () => `none,ergopti,${PLUS_VARIANT}` } },
		refusal(variant.path)
	);
});
