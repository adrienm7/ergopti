// tools/test/mutation/tools/build/android-install-over.test.js

/**
 * ==============================================================================
 * MODULE: Each Android Application Over The Other Tests
 * DESCRIPTION:
 * Runs install-over.cjs ({ergoptia.android}/tools) on a phone held in a table of
 * files: what the tool places there, and what it says of an application that loses it.
 *
 * ROOT CAUSE ENCODED:
 * The complete application replaces one that downloaded a font of emojis and learned
 * words. Losing the words, or keeping the font twice, must end the test in red.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import { fakeProcess, load } from '../lib/load-source.js';
import { toolOf } from './lib/phone-tools.js';

const DATA = '/data/data/app';
const WORDS = 'files/language-files/words.fr.1.00.gz';

/** The tool on a phone whose applications do `more` when they are installed over another. */
function installed(more = () => {}, crashes = []) {
	const files = new Map();
	const asked = [];
	const Phone = {
		APP: 'app',
		listen: () => () => 'log',
		crashes: (log) => (assert.equal(log, 'log'), crashes),
		install: (apk) => {
			asked.push(`install ${apk}`);
			if (apk === 'test.apk') {
				for (const name of [...files.keys()]) if (/emojis-/.test(name)) files.delete(name);
				files.set(WORDS, 'words');
			}
			more(apk, files);
		},
		until: (what, ask) => {
			if (!ask()) throw new Error(`${what} never came`);
		},
		shell: (...args) => {
			const folder = new RegExp(`^ls ${DATA}/(\\S+) `).exec(args[0])?.[1];
			if (!folder) return '';
			const inside = [...files.keys()].filter((name) => name.startsWith(`${folder}/`));
			return inside.map((name) => name.slice(folder.length + 1).split('/')[0]).join('\n');
		}
	};
	let ended;
	const { console: said } = load(toolOf('android', 'install-over.cjs'), {
		main: true,
		process: fakeProcess(),
		fakes: {
			'./phone.cjs': Phone,
			'./libraries.cjs': {
				runTool: (main) => {
					try {
						main();
					} catch (error) {
						ended = error.message;
					}
				}
			},
			'./restore-backup.cjs': {
				DATA,
				beOwner: () => asked.push('owner'),
				held: (file) => files.get(file) ?? '',
				put: (file, text) => files.set(file, text),
				startOnce: () => asked.push('start'),
				uninstall: () => asked.push('uninstall')
			}
		}
	});
	return { ended, asked, files, said };
}

test('each application is installed over the other, the light one first on a phone without any', () => {
	const { ended, asked, files, said } = installed();
	assert.equal(ended, undefined);
	assert.deepEqual(asked, [
		...['owner', 'uninstall', 'install test-light.apk', 'start'],
		...['install test.apk', 'start', 'install test-light.apk', 'start']
	]);
	assert.match(files.get('shared_prefs/clavier.xml'), /name="words_fr" value="true"/);
	assert.ok(![...files.keys()].some((name) => path.posix.basename(name).startsWith('emojis-')));
	assert.equal(said.out.length, 1);
});

test('whatever is lost or left twice is told with its step', () => {
	const cases = [
		[
			'test.apk',
			(files) => files.set('files/emojis-noto-1.ttf', ''),
			/^complete over light: the font it carries is still there twice$/
		],
		[
			'test.apk',
			(files) => files.delete('shared_prefs/clavier.xml'),
			/complete over light: the settings are gone\n.*light over complete: the settings are gone/s
		],
		[
			'test.apk',
			(files) => files.set('files/mots-appris.json', '{}'),
			/complete over light: the learned words are gone/
		],
		['test.apk', (files) => files.delete(WORDS), /^Carried words never came$/]
	];
	for (const [apk, change, says] of cases)
		assert.match(installed((one, files) => one === apk && change(files)).ended, says);
	let lights = 0;
	const back = installed((one, files) => {
		if (one === 'test-light.apk' && ++lights === 2) files.delete(WORDS);
	});
	assert.equal(back.ended, 'light over complete: the words of the language are gone');
	assert.equal(installed(undefined, ['FATAL EXCEPTION']).ended, 'FATAL EXCEPTION');
});
