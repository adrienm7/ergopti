// tools/test/mutation/tools/fixes/personal-section.test.js

/**
 * ==============================================================================
 * MODULE: Personal Section Removal Without A Separator
 * DESCRIPTION:
 * With nothing between sections 2 and 3, no banner line is written twice.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { load, tool, fakeFs, fakeConsole } from '../lib/load-source.js';

const BAR = '; =====';
const banner = (title) => `${BAR}\n${BAR}\n; === ${title} ===\n${BAR}\n${BAR}\n`;

test('adjacent banners come out as they went in, run after run', () => {
	const folder = repoPaths.rel('ergoptia.windows');
	const file = `${folder}/a.ahk`;
	const content = `${banner('2/ PERSONAL SHORTCUTS')}\n${banner('3/ LAYOUT MODIFICATION')}\n#InputLevel 2\n`;
	const fs = fakeFs({ [file]: content });
	fs.readdirSync = () => ['a.ahk'];
	load(tool('dev', 'ahk/remove_ahk_personal_configuration.js'), {
		console: fakeConsole(),
		fakes: { fs, path }
	});
	assert.equal(fs.files.get(file), content);
});

test('a banner line that ends a code line opens no section', () => {
	const folder = repoPaths.rel('ergoptia.windows');
	const file = `${folder}/a.ahk`;
	const titles = ['2/ PERSONAL SHORTCUTS', '3/ LAYOUT MODIFICATION'];
	const content = titles
		.map((title) => `x := 1 ${BAR}\n${BAR}\n; === ${title} ===\n${BAR}\n${BAR}\n`)
		.join('');
	const fs = fakeFs({ [file]: content });
	fs.readdirSync = () => ['a.ahk'];
	const console = fakeConsole();
	load(tool('dev', 'ahk/remove_ahk_personal_configuration.js'), {
		console,
		fakes: { fs, path }
	});
	assert.equal(fs.files.get(file), content);
});

test('each of the two section banners must open its own line', () => {
	const folder = repoPaths.rel('ergoptia.windows');
	const file = `${folder}/a.ahk`;
	const whole = (title) => banner(title);
	const half = (title) => `x := 1 ${BAR}\n${BAR}\n; === ${title} ===\n${BAR}\n${BAR}\n`;
	const personal = '2/ PERSONAL SHORTCUTS';
	const layout = '3/ LAYOUT MODIFICATION';
	for (const content of [
		`${half(personal)}mine\n${whole(layout)}`,
		`${whole(personal)}mine\n${half(layout)}`
	]) {
		const fs = fakeFs({ [file]: content });
		fs.readdirSync = () => ['a.ahk'];
		load(tool('dev', 'ahk/remove_ahk_personal_configuration.js'), {
			console: fakeConsole(),
			fakes: { fs, path }
		});
		assert.equal(fs.files.get(file), content);
	}
});
