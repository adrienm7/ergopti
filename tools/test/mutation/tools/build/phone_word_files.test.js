// tools/test/mutation/tools/build/phone_word_files.test.js

/**
 * ==============================================================================
 * MODULE: Where The Android App Finds Its Words Tests
 * DESCRIPTION:
 * Runs word-files.cjs ({ergoptia.android}/tools) with the environment of a release,
 * of a build by hand and of a wrong setting: where the app looks for its words.
 *
 * ROOT CAUSE ENCODED:
 * The app corrects nothing without its words. A release that names no address, or
 * one that carries files nobody can download again, shows only on a phone.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { fakeProcess, load } from '../lib/load-source.js';
import { toolOf } from './lib/phone-tools.js';

const ADDRESS = 'https://host.example/{tag}/{asset}';
const { exports: Words } = load(toolOf('android', 'word-files.cjs'), { process: fakeProcess() });

test('a release asks its own files of the server, and a build by hand none', () => {
	const release = { ANDROID_RELEASE_TAG: 'v1.2.3' };
	assert.equal(Words.placeOf(ADDRESS, release), 'https://host.example/v1.2.3/');
	assert.equal(Words.placeOf(ADDRESS, {}), 'none');
	assert.equal(Words.placeOf(ADDRESS, { ANDROID_CARRY_WORDS: '' }), 'none');
});

test('an app that carries its words reads them in itself, under a name aapt leaves alone', () => {
	const carrying = { ANDROID_CARRY_WORDS: '1' };
	assert.equal(Words.carries(carrying), true);
	// Languages.java looks for this very beginning and this very ending.
	assert.equal(Words.placeOf(ADDRESS, carrying), 'asset:words/');
	assert.equal(Words.carriedName('fr.words.gz'), 'fr.words.packed');
	assert.equal(Words.carriedName('fr.gz.txt'), 'fr.gz.txt', 'only the ending is replaced');
});

test('a wrong setting stops the build, and so does a release that would carry its words', () => {
	for (const value of ['0', 'yes', ' '])
		assert.throws(() => Words.carries({ ANDROID_CARRY_WORDS: value }), {
			message: 'ANDROID_CARRY_WORDS is 1, or not set'
		});
	const both = { ANDROID_CARRY_WORDS: '1', ANDROID_RELEASE_TAG: 'v1' };
	for (const ask of [() => Words.carries(both), () => Words.placeOf(ADDRESS, both)])
		assert.throws(ask, {
			message: 'ANDROID_CARRY_WORDS with ANDROID_RELEASE_TAG: a release downloads its words'
		});
	for (const env of [{}, { ANDROID_CARRY_WORDS: '' }, { ANDROID_RELEASE_TAG: 'v1' }])
		assert.equal(Words.carries(env), false);
});

test('a tool that measures the published app refuses one that carries its words', () => {
	assert.throws(() => Words.refuse({ ANDROID_CARRY_WORDS: '1' }), {
		message: 'ANDROID_CARRY_WORDS: the app is tested and measured without it'
	});
	assert.doesNotThrow(() => Words.refuse({ ANDROID_RELEASE_TAG: 'v1' }));
});
