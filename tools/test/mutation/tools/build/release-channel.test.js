// tools/test/mutation/tools/build/release-channel.test.js

/**
 * ==============================================================================
 * MODULE: Release Channel Resolver Mutation Suite
 * DESCRIPTION:
 * Pins tag ownership, the replaced Sparkle feeds and the whole command line of
 * the release-channel build script against the shared registry.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';

import { cli, require, source } from './lib/macos-release.js';

const channel = require(source('release/release-channel.cjs'));
const compare = await channel.loadCompare();

const run = (t, args, preload) => cli(t, 'release/release-channel.cjs', args, { preload });

test('the registry and the comparison are the shared ones', () => {
	assert.equal(channel.REGISTRY_PATH, repoPaths.abs('updater', 'data', 'channels.json'));
	const channels = channel.loadChannels();
	assert.equal(channels.channelForTag('v1.0.0'), 'main');
	assert.equal(channels.channelForTag('v1.0.0-dev.2'), 'dev');
	assert.ok(compare('1.0.1', '1.0.0') > 0);
});

/** The feeds as an array of this realm (the matcher runs in a vm context). */
const feeds = (tag, listed) => {
	const found = channel.feedsFor(tag, listed, compare);
	return found && [...found];
};

test('a release replaces the feeds whose latest it is, in registry order', () => {
	assert.deepEqual(feeds('v1.0.0', []), ['appcast-main.xml', 'appcast-dev.xml']);
	assert.deepEqual(feeds('v1.0.1-dev.1', ['v1.0.0']), ['appcast-dev.xml']);
	assert.deepEqual(feeds('v1.0.0', ['v1.0.1-dev.1']), ['appcast-main.xml']);
	assert.deepEqual(feeds('v0.9.0', ['v1.0.0']), []);
	assert.deepEqual(feeds('v1.0.0', ['v1.0.0']), ['appcast-main.xml', 'appcast-dev.xml']);
	assert.equal(feeds('nightly', ['v1.0.0']), null);
});

test('the command line prints the owning channel', (t) => {
	assert.deepEqual(run(t, ['v2.0.0']), { status: 0, stdout: 'main\n', stderr: '' });
	assert.deepEqual(run(t, ['v2.0.0-dev.3']), { status: 0, stdout: 'dev\n', stderr: '' });
});

test('an unowned tag fails on stderr only', (t) => {
	const refusal = 'release-channel: no update channel owns the tag "nightly".\n';
	assert.deepEqual(run(t, ['nightly']), { status: 1, stdout: '', stderr: refusal });
	assert.deepEqual(run(t, ['feeds', 'nightly', 'v1.0.0']), {
		status: 1,
		stdout: '',
		stderr: refusal
	});
});

test('a wrong argument count or an empty tag prints the usage', (t) => {
	const usage = `usage: node ${repoPaths.rel('tools.build', 'release/release-channel.cjs')} <tag>\n`;
	for (const args of [[], [''], ['v1.0.0', 'v1.0.1']])
		assert.deepEqual(run(t, args), { status: 1, stdout: '', stderr: usage });
	for (const args of [['feeds'], ['feeds', '']])
		assert.deepEqual(run(t, args), {
			status: 1,
			stdout: '',
			stderr: `usage: node ${repoPaths.rel('tools.build', 'release/release-channel.cjs')} feeds <tag> [<listed tag>...]\n`
		});
});

test('feeds prints one feed per line, considering every listed tag', (t) => {
	assert.deepEqual(run(t, ['feeds', 'v1.0.0']), {
		status: 0,
		stdout: 'appcast-main.xml\nappcast-dev.xml\n',
		stderr: ''
	});
	assert.deepEqual(run(t, ['feeds', 'v1.0.0', 'v0.9.0', 'v1.0.1-dev.1']), {
		status: 0,
		stdout: 'appcast-main.xml\n',
		stderr: ''
	});
	assert.deepEqual(run(t, ['feeds', 'v0.9.0', 'v1.0.0']), { status: 0, stdout: '', stderr: '' });
});

test('a failure while reading the registry is reported by name', (t) => {
	const preload = `
		const fs = require('fs');
		const read = fs.readFileSync;
		fs.readFileSync = (file, ...rest) => {
			if (String(file).endsWith('channels.json')) throw new Error('unreadable');
			return read(file, ...rest);
		};`;
	assert.deepEqual(run(t, ['v1.0.0'], preload), {
		status: 1,
		stdout: '',
		stderr: 'release-channel: unreadable\n'
	});
});
