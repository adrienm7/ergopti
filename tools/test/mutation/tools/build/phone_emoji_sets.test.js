// tools/test/mutation/tools/build/phone_emoji_sets.test.js

/**
 * ==============================================================================
 * MODULE: Free Sets Of Emojis Tests
 * DESCRIPTION:
 * Holds each set of emoji-font-sources.mjs ({ergoptia.android}/tools) to what makes a
 * font of it: a source at one version with its digest, a license that lets anyone publish
 * it again, and how its drawings must be read.
 *
 * ROOT CAUSE ENCODED:
 * The credits are shown in the app and the license is written in the font: a set without
 * them is published against its license. Fluent names two skin tones the other way round.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import repoPaths from '../../../../lib/repo-paths.cjs';

const TOOL = repoPaths.abs('ergoptia.android', 'tools', 'emoji-font-sources.mjs');
const { SETS } = await import(pathToFileURL(TOOL).href);

const SOURCES = ['published', 'archive', 'fonts'];
/** Every file of a set. */
const filesOf = (set) => SOURCES.flatMap((kind) => set[kind] ?? []);
const [OFL, MIT] = ['SIL Open Font License 1.1', 'MIT License'];

test('a set has one kind of source, at one version, with its whole digest', () => {
	for (const set of SETS) {
		assert.equal(SOURCES.filter((kind) => set[kind]).length, 1, set.id);
		for (const { url, hash } of filesOf(set)) {
			assert.match(hash, /^sha512-[A-Za-z0-9+/]{86}==$/, set.id);
			// A branch would change under us: a version, a tag or a commit does not.
			assert.match(url, /^https:\/\/[a-z.]+\/.*(?:\d+\.\d+|[0-9a-f]{40})/, set.id);
		}
	}
	const urls = SETS.flatMap(filesOf).map(({ url }) => url);
	assert.equal(new Set(urls).size, urls.length);
});

test('each file comes from the one who publishes it', () => {
	const hosts = Object.fromEntries(
		SETS.map((set) => [
			set.id,
			filesOf(set).map(({ url }) => `${new URL(url).host} ${path.posix.basename(url)}`)
		])
	);
	assert.deepEqual(hosts, {
		noto3d: ['noflags', 'flagsonly'].map(
			(part) => `android.googlesource.com Noto-3D-192-${part}.ttf?format=TEXT`
		),
		noto: ['raw.githubusercontent.com NotoColorEmoji.ttf'],
		fluent3d: ['registry.npmjs.org fluent-emoji-3d-1.1.0.tgz'],
		fluent: ['registry.npmjs.org fluent-emoji-modern-1.0.0.tgz'],
		fluentflat: ['registry.npmjs.org fluent-emoji-flat-1.1.0.tgz'],
		twemoji: ['codeload.github.com v17.0.2'],
		openmoji: ['registry.npmjs.org openmoji-17.0.0.tgz'],
		blob: ['raw.githubusercontent.com Blobmoji.ttf']
	});
});

test('the app shows who drew each set, under the license its font says', () => {
	const shown = SETS.map(({ id, name, credit, license }) => [id, name, credit, license]);
	const microsoft = 'Microsoft, licence MIT';
	assert.deepEqual(shown, [
		['noto3d', 'Noto 3D', 'Google, licence OFL', OFL],
		['noto', 'Noto Color', 'Google, licence OFL', OFL],
		['fluent3d', 'Fluent 3D', microsoft, MIT],
		['fluent', 'Fluent Color', microsoft, MIT],
		['fluentflat', 'Fluent plat', microsoft, MIT],
		[
			...['twemoji', 'Twemoji', 'Twitter et jdecked, licence CC BY 4.0'],
			'Creative Commons Attribution 4.0'
		],
		[
			...['openmoji', 'OpenMoji', 'OpenMoji, licence CC BY-SA 4.0'],
			'Creative Commons Attribution-ShareAlike 4.0'
		],
		['blob', 'Blobmoji', 'Google et C1710, licence OFL', OFL]
	]);
});

test('each set is read as its drawings are stored', () => {
	const read = SETS.map(({ id, folder, swapped, trimmed, fonts }) => [
		...[id, folder, swapped, trimmed],
		// googlesource gives a file as a text.
		fonts?.map(({ base64 }) => base64)
	]);
	const fluent = ['package/assets', true, undefined, undefined];
	assert.deepEqual(read, [
		['noto3d', undefined, undefined, undefined, [true, true]],
		['noto', undefined, undefined, undefined, undefined],
		...['fluent3d', 'fluent', 'fluentflat'].map((id) => [id, ...fluent]),
		['twemoji', 'twemoji-17.0.2/assets/svg', undefined, undefined, undefined],
		['openmoji', 'package/color/svg', undefined, true, undefined],
		['blob', undefined, undefined, undefined, undefined]
	]);
});
