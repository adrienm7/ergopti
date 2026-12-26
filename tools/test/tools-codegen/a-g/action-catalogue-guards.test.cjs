// tools/test/tools-codegen/a-g/action-catalogue-guards.test.cjs

/**
 * ==============================================================================
 * MODULE: Action Catalogue Codegen Guards
 * DESCRIPTION:
 * The row a model builder names when a platform is unreadable, the chord block
 * ahead of any heading, one id meaning two things per driver, and the command
 * line: silent when required, writing nothing after a refusal.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const toml = require('smol-toml');
const catalogue = require('../../../codegen/actions/codegen-action-catalogue.cjs');
const {
	generateShared,
	NOT_HS,
	hsOnly,
	pcOnly,
	fixture,
	source,
	model,
	ENGLISH,
	SCRIPT,
	SHARED,
	tree
} = require('../helpers/action-catalogue-output-fixture.cjs');

const unreadable = (where) => new RegExp(`^Error: ${where}: platform must be a non-empty string$`);

for (const [label, where, damage] of [
	['an action', 'sg_actions\\.copy', (data) => (data.sg_actions.copy.platform = '')],
	['an axis', 'ax_actions\\.zoom', (data) => (data.ax_actions.zoom.platform = '')],
	[
		'the chord placeholder',
		'sg_actions\\._modifier_chords_placeholder',
		(data) => (data.sg_actions._modifier_chords_placeholder.platform = '')
	],
	[
		'a header row',
		'sg_actions\\.title',
		(data) => (data.sg_actions.title = { is_header: true, platform: '' })
	],
	[
		'a header row read ahead as a tap-hold target',
		'sg_actions\\.later',
		(data) => {
			data.sg_actions.mac_only = {
				platform: 'hs',
				equivalent_ahk: ['later'],
				equivalent_linux: ['later']
			};
			data.sg_actions.later = { is_header: true, platform: '' };
		}
	]
])
	test(`a model names ${label} whose platform is unreadable`, () => {
		const data = fixture();
		damage(data);
		assert.throws(() => catalogue.buildModel(data, 'hs'), unreadable(where));
	});

test('a chord block ahead of every heading sits on the first level', () => {
	const data = fixture();
	const placeholder = '_modifier_chords_placeholder';
	data.sg_order.items = [
		placeholder,
		...data.sg_order.items.filter((item) => item !== placeholder)
	];
	assert.equal(model('hs', data).sgItems[0].level, 1);
});

test('one id naming an sg action on macOS and an axis on Linux is refused', () => {
	const data = fixture();
	data.sg_actions.twice = hsOnly();
	data.sg_order.items.push('twice');
	data.ax_actions.twice = pcOnly({ reason_hs: NOT_HS });
	data.ax_order.items.push('twice');
	assert.throws(
		() => generateShared(toml.stringify(data)),
		/^Error: action "twice" differs between the Lua drivers$/
	);
});

test('requiring the generator writes and prints nothing', (t) => {
	const repo = tree(t, source());
	const run = spawnSync(process.execPath, ['-e', `require('./${SCRIPT}')`], {
		cwd: repo.dir,
		encoding: 'utf8'
	});
	assert.equal(run.status, 0, run.stderr);
	assert.equal(run.stdout, '');
	assert.ok(!repo.exists(catalogue.SHARED_LUA_OUTPUT));
});

test('a refusal met last still stops the command before any write', (t) => {
	const repo = tree(t, source());
	repo.write(
		`${SHARED}/core/i18n/data/locales/en.json`,
		JSON.stringify({ ...ENGLISH, [NOT_HS]: '' })
	);
	const run = repo.run(SCRIPT);
	assert.equal(run.status, 1);
	assert.equal(
		run.stderr,
		`[ERROR] sg_actions.pc_only: reason key "${NOT_HS}" has no English text in en.json\n`
	);
	assert.equal(run.stdout, '');
	assert.ok(!repo.exists(catalogue.SHARED_LUA_OUTPUT));
});
