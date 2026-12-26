// tools/test/test-lib-feature-requirements.cjs

/**
 * ==============================================================================
 * MODULE: Feature Requirements Derivation Test
 * DESCRIPTION:
 * Derives the requirements of planted features from planted sources, and names every
 * disagreement between a declaration, a detection and the code.
 *
 * ROOT CAUSE ENCODED:
 * The table tells a user what a feature needs before it is turned on. A use the
 * derivation misses, or credits to another feature, is a promise the app breaks.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const requirements = require('../lib/features/feature-requirements.cjs');

const feature = (section, id, oses = ['macos', 'linux', 'windows'], requires) => ({
	path: `${section}.${id}`,
	section,
	oses,
	requires
});

// ================================
// ======= 1/ The derivation ======
// ================================

/** A tree where the three systems agree with their declarations. */
const agreed = () => ({
	features: [
		feature('t', 'keys', ['macos', 'linux'], { macos: ['karabiner'], linux: ['grab', 'tool'] }),
		feature('t', 'menu', ['macos', 'windows'], { macos: ['karabiner'], windows: ['tool'] }),
		feature('t', 'plain', undefined, { macos: [], linux: [], windows: [] })
	],
	vocabulary: {
		requirements: {
			grab: { kind: 'permission', summary: 'Grabs.' },
			karabiner: { kind: 'program', summary: 'Remaps.' },
			tool: { kind: 'program', summary: 'Runs.' }
		},
		drivers: { macos: {}, linux: {}, windows: {} },
		detection: {
			macos: { karabiner: { source: 'karabiner_generator', content: ['_karabiner'] } },
			linux: {
				grab: { content: ['EVIOCGRAB'], owners: { 'engine/': ['t.keys'] }, plumbing: {} },
				tool: {
					content: ['run\\("tool'],
					file_name: '^tool_',
					owners: { 'keys/': ['t.keys'] },
					plumbing: { 'lib/': 'only starts it' }
				}
			},
			windows: { tool: { file_name: '\\.ps1$', owners: { 'menu/a.ps1': ['t.menu'] } } }
		}
	},
	generator: `M.REQUIREMENT_STATE_FEATURES = {
	layer = { "t.keys" },
	debug = { why = "only traced" },
}
M.REQUIREMENT_FACADE_FEATURES = {
	["menu/panel.lua"] = { "t.menu" },
	["core/boot.lua"] = { why = "starts it" },
}
-- state.commented
local a = state.layer .. state.debug
`,
	files: {
		macos: {
			'menu/panel.lua': 'self._karabiner:set()',
			'core/boot.lua': 'x = _karabiner',
			'core/other.lua': '-- _karabiner'
		},
		linux: {
			'engine/grab.lua': 'ioctl(EVIOCGRAB)',
			'engine/doc.lua': '-- EVIOCGRAB',
			'keys/tool_a.lua': '',
			'keys/b.lua': 'run("tool")',
			'lib/run.lua': 'run("tool")'
		},
		windows: { 'menu/a.ps1': 'x', 'menu/a.ahk': 'x' }
	}
});
const { errors, derived, byOs, features } = requirements.derive(agreed());
assert.deepEqual(errors, []);
assert.equal(features.length, 3);
assert.deepEqual(
	[...byOs],
	[
		['macos', ['karabiner']],
		['linux', ['grab', 'tool']],
		['windows', ['tool']]
	]
);
const plain = (value) =>
	value instanceof Map
		? Object.fromEntries([...value].map(([key, item]) => [key, plain(item)]))
		: value;
assert.deepEqual(plain(derived), {
	macos: {
		't.keys': { karabiner: ['generator state.layer'] },
		't.menu': { karabiner: ['facade menu/panel.lua'] }
	},
	linux: { 't.keys': { grab: ['engine/grab.lua'], tool: ['keys/b.lua', 'keys/tool_a.lua'] } },
	windows: { 't.menu': { tool: ['menu/a.ps1'] } }
});
assert.deepEqual(requirements.derivedList(derived, 'linux', 't.keys'), ['grab', 'tool']);
for (const [os, name] of [
	['linux', 't.plain'],
	['bsd', 't.keys']
])
	assert.deepEqual(requirements.derivedList(derived, os, name), []);
assert.deepEqual(
	requirements.derivedList(
		new Map([
			[
				'o',
				new Map([
					[
						'f',
						new Map([
							['z', []],
							['a', []]
						])
					]
				])
			]
		]),
		'o',
		'f'
	),
	['a', 'z']
);

/** The errors of the agreed tree after one change. */
const after = (change) => {
	const sources = agreed();
	change(sources);
	return requirements.derive(sources).errors;
};
const only = (said, change) => {
	const found = after(change);
	assert.equal(found.length, 1, `${said}: ${found.join(' | ')}`);
	assert.match(found[0], said);
};
const linux = (s) => s.vocabulary.detection.linux;
const facade = (s, from, to) => {
	const next = s.generator.replace(from, to);
	assert.notEqual(next, s.generator);
	s.generator = next;
};

// The declarations.
for (const declared of [undefined, null, 'x', ['karabiner']])
	only(
		/^t\.plain: declares no requires = \{ macos = \[\.\.\.\], linux = \[\.\.\.\], windows = \[\.\.\.\] \}$/,
		(s) => {
			s.features[2].requires = declared;
		}
	);
only(
	/^t\.menu: requires\.linux is declared but .* not available on linux \(its platforms and reason_key say so\)$/,
	(s) => {
		s.features[1].requires.linux = [];
	}
);
only(/^t\.plain: requires\.linux is missing/, (s) => {
	delete s.features[2].requires.linux;
});
for (const list of [
	['tool', 'grab'],
	['grab', 'grab', 'tool']
])
	only(/^t\.keys: requires\.linux must be sorted and without duplicates$/, (s) => {
		s.features[0].requires.linux = list;
	});
only(/^t\.plain: requires\.windows names "grab", outside the windows vocabulary \(tool\)$/, (s) => {
	s.features[2].requires.windows = ['grab'];
});
only(/^t\.plain: requires\.linux names "karabiner", outside .* vocabulary \(grab, tool\)$/, (s) => {
	s.features[2].requires.linux = ['karabiner'];
});
only(
	/^t\.keys: reaches tool on linux without declaring it .* evidence: keys\/b\.lua; keys\/tool_a\.lua$/,
	(s) => {
		s.features[0].requires.linux = ['grab'];
	}
);
only(
	/^t\.plain: declares tool on linux but nothing derived reaches it .*requirements\.toml, or drop it$/,
	(s) => {
		s.features[2].requires.linux = ['tool'];
	}
);
only(
	/^t\.plain: declares karabiner on macos .*requirements\.toml or generator\.lua, or drop it$/,
	(s) => {
		s.features[2].requires.macos = ['karabiner'];
	}
);

// The signatures.
only(
	/^linux\/tool: new\/c\.lua reaches the requirement but is neither an owner nor plumbing .*name the features/,
	(s) => {
		s.files.linux['new/c.lua'] = 'run("tool")';
	}
);
{
	const found = after((s) => {
		linux(s).tool.owners['lib/run'] = ['t.keys'];
	});
	assert.match(
		found[0],
		/^linux\/tool: lib\/run\.lua matches several entries \(lib\/run, lib\/\)$/
	);
	assert.match(found[1], /owner "lib\/run" matches no file/);
	assert.match(found[2], /plumbing "lib\/" matches no file/);
	assert.equal(found.length, 3);
}
for (const [kind, entry] of [
	['owner', ['t.keys']],
	['plumbing', 'a reason']
])
	only(
		new RegExp(`^linux/tool: ${kind} "gone/" matches no file reaching the requirement$`),
		(s) => {
			linux(s).tool[kind === 'owner' ? 'owners' : kind]['gone/'] = entry;
		}
	);
for (const reason of ['', 5])
	only(/^linux\/tool: plumbing "lib\/" must state its reason$/, (s) => {
		linux(s).tool.plumbing['lib/'] = reason;
	});
only(
	/^linux\/grab owner engine\/: selector "t\.menu" selects no feature available on this OS$/,
	(s) => {
		linux(s).grab.owners['engine/'].push('t.menu');
	}
);
{
	const found = after((s) => {
		s.vocabulary.detection.windows.tool = { owners: {} };
	});
	assert.match(
		found[0],
		/^windows\/tool: a detection needs content patterns or a file_name pattern$/
	);
	assert.match(found[1], /^t\.menu: declares tool on windows/);
	assert.equal(found.length, 2);
}
assert.ok(
	after((s) => {
		delete s.files.windows;
	}).some((line) => /^windows\/tool: owner "menu\/a\.ps1" matches no file/.test(line))
);

// The generator.
only(
	/^macos\/karabiner: the generator reads state\.new_1 but M\.REQUIREMENT_STATE_FEATURES/,
	(s) => {
		s.generator += 'local b = state.new_1 + xstate.no + state.new_1\n';
	}
);
only(/STATE_FEATURES\.debug: the generator never reads state\.debug$/, (s) =>
	facade(s, ' .. state.debug', '')
);
for (const [from, to] of [
	['why = "only traced"', 'why = ""'],
	['why = "only traced"', 'reason = "x"']
])
	only(/STATE_FEATURES\.debug: a field that feeds no feature states/, (s) => facade(s, from, to));
for (const [from, to] of [
	['why = "starts it"', 'why = ""'],
	['why = "starts it"', 'reason = "x"']
])
	only(/FACADE_FEATURES\["core\/boot\.lua"\]: a caller that serves no feature states/, (s) =>
		facade(s, from, to)
	);
only(/STATE_FEATURES\.layer: selector "t\.none" selects no feature/, (s) =>
	facade(s, '"t.keys" }', '"t.keys", "t.none" }')
);
only(/FACADE_FEATURES\["menu\/panel\.lua"\]: selector "t\.none" selects no feature/, (s) =>
	facade(s, '"t.menu" }', '"t.menu", "t.none" }')
);
only(/^macos\/karabiner: new\.lua calls the remap facade .* does not list it$/, (s) => {
	s.files.macos['new.lua'] = 'a._karabiner()';
});
only(/FACADE_FEATURES\["core\/boot\.lua"\]: the file does not call the remap facade$/, (s) => {
	s.files.macos['core/boot.lua'] = 'x = 1';
});
{
	const found = after((s) => facade(s, 'REQUIREMENT_FACADE_FEATURES', 'OTHER'));
	assert.match(
		found[0],
		/^macos\/karabiner: generator\.lua defines no M\.REQUIREMENT_FACADE_FEATURES/
	);
	assert.equal(found.length, 3, 'then the two features it cannot credit');
	assert.ok(
		after((s) => {
			delete s.files.macos;
		}).some((line) => /menu\/panel\.lua"\]: the file does not call/.test(line))
	);
}

// The vocabulary.
only(/^linux\/tool: unknown source "other"$/, (s) => {
	s.features[0].requires.linux = ['grab'];
	linux(s).tool = { source: 'other' };
});
only(/^windows\/tool: the Karabiner generator is macOS only$/, (s) => {
	s.features[1].requires.windows = [];
	s.vocabulary.detection.windows.tool = { source: 'karabiner_generator' };
});
for (const field of ['kind', 'summary'])
	for (const value of [undefined, '', 5])
		only(new RegExp(`^requirement grab has no ${field}$`), (s) => {
			s.vocabulary.requirements.grab[field] = value;
		});
only(/^requirement unused has no \[detection\.<os>\.unused\]: no OS can derive it$/, (s) => {
	s.vocabulary.requirements.unused = { kind: 'k', summary: 's' };
});
only(/^\[detection\.linux\.ghost\] names no \[requirements\.ghost\]$/, (s) => {
	linux(s).ghost = {};
});
only(/^requirements\.toml has no \[drivers\.linux\]$/, (s) => {
	delete s.vocabulary.drivers.linux;
});
assert.equal(
	after((s) => {
		delete s.vocabulary.drivers;
	}).filter((line) => /has no \[drivers\./.test(line)).length,
	3
);
for (const id of ['Tool', '1tool', 'tool-x', 'x tool'])
	assert.ok(
		after((s) => {
			s.vocabulary.requirements[id] = { kind: 'k', summary: 's' };
		}).includes(`requirement id "${id}" is not lower snake case`)
	);
assert.deepEqual(
	requirements.derive({
		features: [],
		vocabulary: { drivers: { macos: {}, linux: {}, windows: {} } }
	}).errors,
	['requirements.toml declares no [requirements.<id>]']
);

// ================================
// ======= 2/ The page ============
// ================================

const page = requirements.renderTable(agreed()).split('\n');
const rows = page.filter((line) => line.startsWith('|'));
assert.deepEqual(rows, [
	'| Requirement | Kind       | OS             | What it is |',
	'| ----------- | ---------- | -------------- | ---------- |',
	'| `grab`      | permission | linux          | Grabs.     |',
	'| `karabiner` | program    | macos          | Remaps.    |',
	'| `tool`      | program    | linux, windows | Runs.      |',
	'| Feature   | macOS       | Linux          | Windows |',
	'| --------- | ----------- | -------------- | ------- |',
	'| `t.keys`  | `karabiner` | `grab`, `tool` | n/a     |',
	'| `t.menu`  | `karabiner` | n/a            | `tool`  |',
	'| `t.plain` | —           | —              | —       |'
]);
assert.deepEqual([page.at(-1), page[page.indexOf(rows[0]) - 1]], ['', '']);
assert.match(page[1], /do not edit/);
const narrow = agreed();
narrow.vocabulary.requirements = { a: { kind: 'k', summary: 's' } };
narrow.vocabulary.detection = undefined;
narrow.features = [feature('f', 'x', ['linux'])];
assert.deepEqual(
	requirements
		.renderTable(narrow)
		.split('\n')
		.filter((line) => line.startsWith('|'))
		.filter((_, index) => [0, 2, 5].includes(index)),
	[
		'| Requirement | Kind | OS  | What it is |',
		'| `a`         | k    |     | s          |',
		'| `f.x`   | n/a   | —     | n/a     |'
	]
);

// A file name alone needs no reading: the driver may hold files of any kind.
assert.deepEqual(
	after((s) => {
		s.files.windows['notes.txt'] = 'text';
	}),
	[]
);

// The real tree is read from its files, with every driver.
const sources = requirements.loadSources();
assert.deepEqual(Object.keys(sources.files).sort(), [...requirements.OS_ORDER].sort());
for (const [os, driver] of Object.entries(sources.vocabulary.drivers)) {
	const files = Object.keys(sources.files[os]);
	assert.ok(files.length > 100, os);
	for (const file of files) {
		assert.ok(
			driver.extensions.some((extension) => file.endsWith(extension)),
			file
		);
		assert.ok(!driver.skip.some((skip) => file.startsWith(skip)), file);
	}
	assert.deepEqual(files, [...files].sort());
}
assert.ok(sources.generator.includes('REQUIREMENT_STATE_FEATURES') && sources.features.length > 50);
console.log('[OK] feature requirements: every use is credited, and every disagreement is named.');
