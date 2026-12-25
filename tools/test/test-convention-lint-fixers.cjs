// tools/test/test-convention-lint-fixers.cjs

/**
 * ==============================================================================
 * MODULE: Convention Lint Fixers
 * DESCRIPTION:
 * What --fix-banners, --fix-unbalanced and --fix-spacing write on a planted
 * checkout. test-convention-lint.cjs covers the checks.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const { withScratchRepository } = require('./lib/scratch-repository.cjs');
const { main } = require('../lint/lint-conventions.js');
const { LUA, OK, banner, plant, rule, runner } = require('./lib/convention-lint-fixture.cjs');

const lint = runner(main);

const blank = (count) => '\n'.repeat(count);

/** Each fixer rewrites what its check reports, and keeps the mark and the endings. */
function fixes(repo) {
	const { root, write, read } = repo;
	plant(repo);
	const fixed = (flag, file, before, after, what) => {
		write(file, before);
		const run = lint(root, flag);
		assert.ok(
			run.printed.includes(`  Fixed ${what} in ${before === after ? 0 : 1} file(s).`),
			run.printed.join('\n')
		);
		assert.equal(read(file), after, `${flag} ${JSON.stringify(before)}`);
		return run;
	};
	const banners = (before, after) => fixed('--fix-banners', LUA, before, after, 'banners');
	const top = `-- lua/b.lua\n${blank(5)}`;
	const good = banner('--', 'T', 7).trimStart();
	const title = '-- ======= T =======';
	const fill = rule('--', 'T', 7);
	banners(`${top}${title}\n`, `${top}${good}\n`);
	banners(`${top}--- ${'='.repeat(3)}\n${title}\n${fill}\n-- =\nx\n`, `${top}${good}\nx\n`);
	// Two titles: each gets its own rules, the first one's do not move the second.
	banners(`${top}${title}\n${blank(5)}${title}\n`, `${top}${good}\n${blank(5)}${good}\n`);
	const minor = '-- ===== T =====';
	banners(`${top}${minor}\n`, `${top}${banner('--', 'T', 5).trimStart()}\n`);
	// A surplus rule stays, to be read by a person; an unbalanced title is left.
	const surplus = `${top}${fill}\n${good}\n`;
	banners(surplus, surplus);
	banners(`${top}-- ======= T =====\n`, `${top}-- ======= T =====\n`);
	banners(
		`\uFEFF${top}${title}\n`.replace(/\n/g, '\r\n'),
		`\uFEFF${top}${good}\n`.replace(/\n/g, '\r\n')
	);

	const balance = (before, after) =>
		fixed('--fix-unbalanced', LUA, before, after, 'unbalanced = counts');
	balance(`${top}-- =\n-- ===== T =======\n-- =\n`, `${top}${fill}\n${title}\n${fill}\n`);
	balance(`${top}-- ======= T =====\nx\n`, `${top}${title}\nx\n`);
	balance(`-- ===== T =======`, title);
	balance(`${top}${good}\n`, `${top}${good}\n`);

	// Every fixer says what it did, between the counts and the checks.
	write(LUA, '-- lua/b.lua\n');
	assert.deepEqual(lint(root, '--fix-banners').printed.slice(4), [
		'',
		'  Fixed banners in 0 file(s).',
		'',
		'',
		OK
	]);

	const space = (before, after) => fixed('--fix-spacing', LUA, before, after, 'section spacing');
	const head = '-- lua/b.lua';
	const two = `${fill}\n${fill}\n${title}`;
	const one = `${rule('--', 'T', 5)}\n${minor}`;
	space(`${head}\n${two}\n${blank(1)}${one}\n`, `${head}\n${blank(5)}${two}\n${blank(3)}${one}\n`);
	space(`${head}\n${blank(5)}${two}\n`, `${head}\n${blank(5)}${two}\n`);
	// A title without the room for its rules is not a section.
	space(`${title}\n`, `${title}\n`);
}

/** The fixers on the shapes a first pass can miss. */
function awkward(repo) {
	const { root, write, read } = repo;
	plant(repo);
	const fixed = (flag, before, after) => {
		write(LUA, before);
		lint(root, flag);
		assert.equal(read(LUA), after, `${flag} ${JSON.stringify(before)}`);
	};
	const banners = (before, after) => fixed('--fix-banners', before, after);
	const long = rule('--', 'T', 7);
	const short = rule('--', 'T', 5);
	const major = '-- ======= T =======';
	const minor = '-- ===== T =====';
	const full = [long, long, major, long, long].join('\n');
	banners(`${major}\n`, `${full}\n`);
	banners([long, long, major, '-- =', long].join('\n'), full);
	banners(['-- =', long, major, long, long].join('\n'), full);
	// Only the rule below is missing.
	banners([long, long, major, long].join('\n'), full);
	// Lines inserted above a title move it, and the next title is still reached.
	banners(
		[short, minor, minor, 'x'].join('\n'),
		[short, minor, short, minor, short, 'x'].join('\n')
	);
	// One section short of its blank lines is enough to write.
	const one = `-- lua/b.lua\n${short}\n${minor}\n`;
	fixed('--fix-spacing', one, `-- lua/b.lua\n\n\n\n${short}\n${minor}\n`);
}

for (const body of [fixes, awkward]) withScratchRepository(body);
console.log('convention lint fixers: ok');
