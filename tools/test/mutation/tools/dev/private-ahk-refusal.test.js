// tools/test/mutation/tools/dev/private-ahk-refusal.test.js

/**
 * ==============================================================================
 * MODULE: Private AHK Publication Refusal Tests
 * DESCRIPTION:
 * `npm run sync:ahk` writes nothing at all when the personal section of the
 * private file cannot be delimited for certain: a banner missing, damaged,
 * repeated or out of order, or code the removal would have kept. All data here
 * is made up.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, tool, exitCode, fakeFs, fakeConsole } from '../lib/load-source.js';

const WINDOWS = repoPaths.rel('ergoptia.windows');
const LOCAL = `${WINDOWS}/.local_ahk_path`;
const PUBLIC = `${WINDOWS}/Main.ahk`;
const BAR = '; =====';
const banner = (title) => `${BAR}\n${BAR}\n; === ${title} ===\n${BAR}\n${BAR}\n`;
const TWO = banner('2/ PERSONAL SHORTCUTS');
const THREE = banner('3/ LAYOUT MODIFICATION');
const SECRET = '::zz::jane.example@invalid.test';
const PERSONAL = `#InputLevel 2\n${SECRET}\n`;
const OLD = '\uFEFF; Created on 1\nold\n';

/** Runs the sync over a private file, with a public file already there. */
function sync(mine, theirs = OLD) {
	const fs = fakeFs({ [LOCAL]: '/p', '/p': mine, [PUBLIC]: theirs });
	const console_ = fakeConsole();
	const code = exitCode(() =>
		load(tool('dev', 'ahk/sync-private-ahk.js'), {
			console: console_,
			fakes: {
				fs,
				path,
				module: { createRequire: () => () => ({ app: { ahk: 'Main.ahk' } }) }
			}
		})
	);
	return { fs, code, text: console_.lines.map((line) => line[1]).join('\n') };
}

/** Runs the removal over the given folder files. */
function remove(files) {
	const fs = fakeFs(
		Object.fromEntries(Object.entries(files).map(([n, c]) => [`${WINDOWS}/${n}`, c]))
	);
	fs.readdirSync = () => Object.keys(files);
	const console_ = fakeConsole();
	const code = exitCode(() =>
		load(tool('dev', 'ahk/remove_ahk_personal_configuration.js'), {
			console: console_,
			fakes: { fs, path }
		})
	);
	return { fs, code, text: console_.lines.map((line) => line[1]).join('\n') };
}

/** Private files whose personal section cannot be delimited, and what is said. */
const REFUSED = {
	'no banner at all': [PERSONAL, /2\/ PERSONAL SHORTCUTS » banner is missing/],
	'no opening banner': [`${PERSONAL}${THREE}`, /2\/ PERSONAL SHORTCUTS » banner is missing/],
	'no closing banner': [`${TWO}${PERSONAL}`, /3\/ LAYOUT MODIFICATION » banner is missing/],
	'two opening banners': [
		`${TWO}${PERSONAL}${THREE}${TWO}${PERSONAL}`,
		/2\/ PERSONAL SHORTCUTS » title appears 2 times/
	],
	'two closing banners': [
		`${TWO}${PERSONAL}${THREE}${PERSONAL}${THREE}`,
		/3\/ LAYOUT MODIFICATION » title appears 2 times/
	],
	'a second, damaged opening banner': [
		`${TWO}${PERSONAL}${THREE}; === 2/ Personal Shortcuts ===\n${PERSONAL}`,
		/2\/ PERSONAL SHORTCUTS » title appears 2 times/
	],
	'a damaged opening banner': [
		`; === 2/ PERSONAL SHORTCUTS ===\n${PERSONAL}${THREE}`,
		/2\/ PERSONAL SHORTCUTS » banner is damaged/
	],
	'banners in the wrong order': [`${THREE}${PERSONAL}${TWO}${PERSONAL}`, /comes before/],
	'code above the first #InputLevel': [
		`${TWO}; why\n${SECRET}\n#InputLevel 2\n${THREE}`,
		/line 7 is code above/
	],
	'a directive on the first line, then a second one': [
		`${TWO}${PERSONAL}${SECRET}\n\n#InputLevel 0\n${THREE}`,
		null
	],
	'old Mac line endings': [
		`${TWO}; why\r${SECRET}\r#InputLevel 2\r${THREE}`.replace(/\n/g, '\r'),
		/line 7 is code above/
	],
	'code inside a block comment': [
		`${TWO}/*\n${SECRET}\n*/\n#InputLevel 2\n${THREE}`,
		/is code above/
	]
};

test('the sync writes nothing when the personal section is not certain', () => {
	for (const [name, [mine, said]] of Object.entries(REFUSED)) {
		const run = sync(mine);
		if (said === null) {
			// A directive on the first line closes the preserved part there.
			assert.doesNotMatch(run.fs.files.get(PUBLIC), /jane/, name);
			continue;
		}
		assert.equal(run.code, 1, name);
		assert.deepEqual(run.fs.log, [], name);
		assert.match(run.text, said, name);
		assert.match(run.text, /Nothing was written/, name);
		assert.match(run.text, /« 2\/ PERSONAL SHORTCUTS » banner, then/, name);
		assert.doesNotMatch(run.text, /jane/, name);
	}
});

test('the sync itself never writes the personal section', () => {
	const run = sync(`top\n${TWO}${PERSONAL}${THREE}tail\n`);
	assert.equal(run.fs.log.length, 1);
	const written = run.fs.files.get(PUBLIC);
	assert.doesNotMatch(written, /jane/);
	assert.match(written, /top\n[\s\S]*#InputLevel 2\n[\s\S]*tail\n/);
});

test('the sync numbers the comments it publishes above #InputLevel, never their text', () => {
	const run = sync(`top\n${TWO}; jane one\n\n; jane two\n${PERSONAL}${THREE}tail\n`);
	assert.match(run.text, /read them: lines 7, 9 of the private file/);
	assert.doesNotMatch(run.text, /jane/);
	assert.doesNotMatch(sync(`${TWO}${PERSONAL}${THREE}`).text, /read them/);
});

test('a public file left unstripped is replaced, not compared as equal', () => {
	const mine = `${TWO}${PERSONAL}${THREE}`;
	const run = sync(mine, `\uFEFF${mine}`);
	assert.doesNotMatch(run.fs.files.get(PUBLIC), /jane/);
});

test('one doubtful file stops the removal from writing any file', () => {
	const good = `${TWO}${PERSONAL}${THREE}`;
	for (const [name, [content, said]] of Object.entries(REFUSED)) {
		// A file with neither title is not a file with a personal section.
		if (said === null || name === 'no banner at all') continue;
		// The removal reads the file as it is, so it cannot find banners there.
		const wanted = name === 'old Mac line endings' ? /banner is damaged/ : said;
		const run = remove({ 'a.ahk': good, 'b.ahk': content });
		assert.equal(run.code, 1, name);
		assert.deepEqual(run.fs.log, [], name);
		assert.match(run.text, /b\.ahk/, name);
		assert.match(run.text, wanted, name);
		assert.match(run.text, /Nothing was written/, name);
		assert.doesNotMatch(run.text, /jane/, name);
	}
});

test('files without any section title are left alone', () => {
	const run = remove({ 'a.ahk': 'code\n; see « 2/ PERSONAL SHORTCUTS » there\n' });
	assert.equal(run.code, -1);
	assert.deepEqual(run.fs.log, []);
});
