// tools/test/mutation/tools/modules/menu-root-binding.test.js

/**
 * ==============================================================================
 * MODULE: Badge And Menu Root Reader Tests
 * DESCRIPTION:
 * The refusals of menu-native-root-binding.cjs ({tools.lib}/menu) on the
 * committed macOS menu, and of the reader it came from on the frozen sources
 * that one was written for.
 *
 * ROOT CAUSE ENCODED:
 * Both readers track which declaration of a name a statement reaches. A name
 * that a parameter, an index or an inner function writes is still written.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import Previous from '../../../../lib/menu/menu-native-root-binding-predecessor.cjs';
import Current from '../../../../lib/menu/menu-native-root-binding.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { driverFile, edited, MENU } from '../lib/driver-owners.js';

const INIT = 'macos/menu/ui/init.lua';
const BUILDER = 'macos/menu/ui/builder/builder.lua';
const BADGE = 'macos/menu/ui/builder/canvas_badge.lua';
const DOWNLOAD = 'macos/ai/ui/menu/init.lua';
const frozen = (file) =>
	fs.readFileSync(repoPaths.abs('tools.test', 'fixtures/badge-root-predecessor', file), 'utf8');

const OWNERS = {
	current: {
		reader: Current.nativeBadgeRootComposition,
		menu: MENU,
		sources: Object.fromEntries(
			[INIT, BUILDER, BADGE, DOWNLOAD].map((file) => [
				file,
				driverFile('ergoptia.macos', file.replace('macos/', ''))
			])
		)
	},
	previous: {
		reader: Previous.nativeBadgeRootComposition,
		menu: JSON.parse(frozen('menu_manifest.json')),
		sources: Object.fromEntries(
			[INIT, BUILDER, BADGE].map((file) => [file, frozen(`${file.replaceAll('/', '_')}.txt`)])
		)
	}
};
const PAUSED = 'local paused = ctx and ctx.paused';
const PREPEND = 'function M.prepend_to(items, ctx, on_click';

/** What a reader answers with one file of its sources changed by a function. */
const changed = ({ reader, menu, sources }, file, change) =>
	reader({ ...sources, [file]: change(sources[file]) }, menu, 'hs');
const inBadge = (statement) => (source) => edited(source, PAUSED, `${statement}\n${PAUSED}`);
const before = (statement) => (source) => `${statement}\n${source}`;

const REFUSED = [
	['a block closed twice', BADGE, before('end')],
	['a loop closed as a block', BADGE, before('repeat end')],
	['a block left open', BADGE, before('do')],
	['a table left open', BADGE, before('local other = {')],
	[
		'a table opened in the owner and closed after it',
		BADGE,
		(source) => `${inBadge('local other = {')(source)}\nother = }`
	],
	[
		'an owner declared inside a block',
		BADGE,
		(source) => `${edited(source, PREPEND, `do ${PREPEND}`)}\nend`
	],
	[
		'parameters that never close',
		INIT,
		(source) => edited(source, 'function M.start(base_dir,', 'function M.start((base_dir,')
	],
	['a parameter that hides the host', BADGE, inBadge('local function other(first, hs) end')],
	['a field of the host behind a nested index', BADGE, inBadge('hs[other[1]].canvas = nil')],
	[
		'a write in a function with a long name',
		BADGE,
		before('function one.two.three.four() hs = nil end')
	],
	['an empty file', BUILDER, () => ''],
	['no file', BUILDER, () => undefined]
];

const ACCEPTED = [
	[
		'the same name local to another function',
		BADGE,
		before('local function other() local function hs() end end')
	],
	[
		'the same name as a parameter of another function',
		BADGE,
		before('local function other(first, hs) hs = nil end')
	],
	['an index that never closes writes nothing', BADGE, before('other = hs[1')],
	['a loop and a block of its own', BADGE, before('do while other do other() end end')]
];

for (const [name, owner] of Object.entries(OWNERS)) {
	test(`the ${name} reader refuses each way to replace what the badge relies on`, () => {
		assert.equal(owner.reader(owner.sources, owner.menu, 'hs'), true);
		for (const [why, file, change] of REFUSED)
			assert.equal(changed(owner, file, change), false, why);
	});

	test(`the ${name} reader leaves alone what cannot reach the badge`, () => {
		for (const [why, file, change] of ACCEPTED)
			assert.equal(changed(owner, file, change), true, why);
	});

	test(`the ${name} reader answers for one system and one menu`, () => {
		const { reader, menu, sources } = owner;
		assert.equal(reader(sources, menu, 'linux'), false);
		for (const own of [
			null,
			{ ...menu, top_level: undefined },
			{ ...menu, top_level: [] },
			{ ...menu, macos_canvas_badge_frame: menu.macos_canvas_badge_frame.slice(1) }
		])
			assert.equal(reader(sources, own, 'hs'), false);
	});
}

test('a menu root read without the separator facade is still one of the two known roots', () => {
	const builder = OWNERS.current.sources[BUILDER];
	const owner = builder.match(/^local function load_top_level\(\)\n[^]*?^end\n/mu)[0];
	const shared = (from, to) => owner.slice(owner.indexOf(from), owner.indexOf(to));
	const direct = [
		'local function load_top_level()',
		'if _top_level_cache then return _top_level_cache end',
		'local data = load_manifest()',
		'if not data or type(data.top_level) ~= "table" then',
		shared('Logger.error(', 'local result'),
		'local result = {}',
		'for _, entry in ipairs(data.top_level) do',
		shared('if type(entry) ~=', 'if not separator_facade_current() or').replace(
			', declared_entry = entry',
			''
		),
		shared('Logger.debug(', '_top_level_cache, _top_level'),
		'_top_level_cache = result',
		'return _top_level_cache',
		'end\n'
	].join('\n');
	const whole = edited(
		builder.replace(owner, () => direct),
		'local rendered = separator_render(items, "top_level")',
		'local rendered = ManifestMenu.render_rows(items, "top_level")'
	);
	const read = (source) => changed(OWNERS.current, BUILDER, () => source);
	assert.equal(read(whole), true);
	for (const [from, into] of [
		['local data = load_manifest()', 'local data = other()'],
		['_top_level_cache = result return', '_top_level_cache = other return'],
		['ManifestMenu.render_rows(items, "top_level")', 'separator_render(items, "top_level")']
	])
		assert.equal(read(edited(whole, from, into)), false, into);
});
