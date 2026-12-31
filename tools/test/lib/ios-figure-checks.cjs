// tools/test/lib/ios-figure-checks.cjs

/**
 * ==============================================================================
 * MODULE: iOS Keyboard Figure Checks
 * DESCRIPTION:
 * What test-ios-app.cjs asks of the figures of the iOS keyboard: read from what it
 * writes in its log, refused when one is missing, and written by no other build.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { builtIn, figuresOf, tableOf } = require('../../lib/ios-figures.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

/** What a keyboard says of one opening, its memory first, as iOS stamps each line of its log. */
const opened = (which, ground, milliseconds, [rest, most]) =>
	[
		'memory at start: 9000 KB, at most 9000 KB',
		`memory shown: 12000 KB, at most ${most} KB`,
		`opening ${which} over ${ground}: ${milliseconds} ms`,
		`memory two seconds later: ${rest} KB, at most 12000 KB`
	].map((line) => `2026-12-30 12:00:00.000 Df Keyboard[1:2] [app.keyboard:keyboard] ${line}`);
const typed = (key, drawing) => [
	`pace of key: ${key} ms, at most 9.5 ms, 5 times`,
	`pace of drawing: ${drawing} ms, at most 4.0 ms, 12 times`
];

/** The figures of a run are read from the log of the keyboard, each with what was behind the keys. */
function checkFigures() {
	const alone = [
		...['a line of iOS', ...opened('first', 'color', 400, [20480, 30720])],
		...opened('again', 'color', 90, [20480, 20480]),
		...opened('again', 'color', 70, [20480, 20480]),
		...opened('again', 'color', 80, [21504, 20480]),
		...opened('first', 'picture', 600, [40960, 51200]),
		...opened('again', 'picture', 120, [40960, 40960])
	];
	// The UI tests load the accessibility of iOS in the keyboard: neither its openings nor its memory count.
	const tested = [
		...[...opened('first', 'color', 900, [71680, 81920]), ...typed('2.0', '1.0')],
		...[
			...opened('again', 'color', 900, [71680, 81920]),
			...typed('3.0', '1.5'),
			...typed('8.0', '1.2')
		],
		...[...opened('again', 'picture', 900, [71680, 81920]), ...typed('2.5', '3.0')]
	];
	const { mac, grounds } = figuresOf(alone.join('\n'), tested.join('\n'), 'Intel');
	assert.equal(mac, 'Intel');
	assert.deepEqual(grounds.color, {
		first: { median: 400, slowest: 400, times: 1 },
		again: { median: 80, slowest: 90, times: 3 },
		key: { median: 3, slowest: 9.5, times: 15 },
		drawing: { median: 1.2, slowest: 4, times: 36 },
		memory: { rest: 20, last: 21, most: 30 }
	});
	// What a keyboard says before it is drawn goes with its own opening, not with the one before.
	assert.deepEqual(grounds.picture.memory, { rest: 40, last: 40, most: 50 });
	assert.match(tableOf({ mac, grounds }), /^## iOS keyboard, .*, Intel Mac$/m);
	assert.match(
		tableOf({ mac, grounds }),
		/^\| Later openings \| 80 ms, at most 90 ms \(3\) \| 120 ms, /m
	);
	for (const [word, missing] of [
		['opening first over picture', /over a picture for: first$/],
		['pace of drawing', /over a color for: drawing$/],
		['two seconds later', /over a color for: rest$/]
	]) {
		const without = [alone, tested].map((log) =>
			log.filter((line) => !line.includes(word)).join('\n')
		);
		assert.throws(() => figuresOf(...without, mac), missing, word);
	}
	// A test that could not type takes its own figures away, not those of the openings before it.
	const untyped = figuresOf(alone.join('\n'), null, mac);
	assert.equal(untyped.grounds.color.key, null);
	assert.deepEqual(untyped.grounds.color.again, grounds.color.again);
	assert.match(tableOf(untyped), /^\| Drawing \| not measured \| not measured \|$/m);
	assert.throws(() => figuresOf('', null, mac), /no figure over a color for: first, /);
	assert.throws(() => figuresOf('', '', mac), /no figure over a color/);
	assert.throws(() => figuresOf('opening first over sand: 3 ms', '', mac), /unknown ground: sand/);
	assert.throws(() => figuresOf('', ''), /name no Mac/, 'two kinds of Mac do not compare');
	const said = [300, 150, 160].map((time) => `keyboard: built in ${time} ms`).join('\n');
	assert.deepEqual(builtIn(said), { median: 160, slowest: 300, times: 3 });
	assert.throws(() => builtIn('built at last'), /no « built in »/);
}

/** The keyboard says what those figures read, and the package people receive says nothing. */
function checkMeasured() {
	const read = (...parts) => fs.readFileSync(repoPaths.abs('ergoptia.ios', ...parts), 'utf8');
	const [opening, pace, memory] = [
		['src', 'keyboard', 'Opening.swift'],
		['src', 'shared', 'Pace.swift'],
		['src', 'keyboard', 'Memory.swift']
	].map((parts) => read(...parts));
	assert.match(opening, /"opening \\\(which, privacy: \.public\) over \\\(ground, .*\)\) ms"/);
	assert.match(pace, /"pace of .* ms, at most .* ms, .* times"/);
	assert.match(memory, /"memory .* KB, at most .* KB"/);
	assert.match(
		read('src', 'core', 'SystemBackup.swift'),
		/case own\n[^}]*case group\n[^}]*case apart\n[^}]*case again\n/
	);
	assert.match(
		read('src', 'keyboard', 'KeyboardViewController.swift'),
		/log\("two seconds later"\)/
	);
	for (const swift of [opening, pace, memory]) {
		const free = swift.replace(/^\t*#if DEBUG \|\| MEASURED\n[^]*?^\t*#endif$/gm, '');
		assert.doesNotMatch(free, /Store\.log/, 'only a build made for it writes in the log');
	}
	assert.match(read('tools', 'run-simulator.mjs'), /CONDITIONS=\$\(inherited\) MEASURED/);
	// What the typing leaves is kept before its fault is thrown: it is all that says why no keyboard came.
	const typing = read('tools', 'run-simulator.mjs').split("'figures-typing',")[1];
	const thrown = typing.indexOf('throw fault');
	for (const kept of [
		"keyboardLog('figures-typed'",
		'pictures(',
		"diagnose('figures'",
		'figures.json'
	]) {
		const at = typing.indexOf(kept);
		assert.ok(at >= 0 && at < thrown, `${kept} is kept when the typing fails`);
	}
	const diagnosed = /^function diagnose\([^]*?^}$/m.exec(read('tools', 'run-simulator.mjs'))[0];
	for (const kept of ['crashes(name)', '`${name}-keyboard`', '`${name}-lost-${i + 1}.log`'])
		assert.ok(diagnosed.includes(kept), `${kept} is kept of a keyboard that did not come`);
	for (const given of [['project.yml'], ['tools', 'make-ipa.mjs'], ['tools', 'make-project.mjs']])
		assert.doesNotMatch(read(...given), /MEASURED/, given.join('/'));
}

module.exports = { checkFigures, checkMeasured };
