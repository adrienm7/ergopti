// tools/ci/release/phone-files-admission.cjs

/**
 * ==============================================================================
 * MODULE: Phone Files Admission
 * DESCRIPTION:
 * Decides whether a run may publish what the phone keyboards download: the
 * language files and the fonts of the emojis.
 *
 * FEATURES & RATIONALE:
 * 1. By itself, only for a stable release of main: a prerelease publishes nothing,
 *    and an older run started again never puts back the words of before.
 * 2. By hand, only its owner and only from main: a phone never gets what a branch
 *    tries.
 * 3. A missing secret is an error and not a silence, which would read as done.
 *
 * USAGE (publish-language-files.yml, publish-emoji-fonts.yml):
 *   git ls-remote --tags origin | node <this file> SECRET_NAME...
 *   writes publish=true|false to GITHUB_OUTPUT.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');

const MAIN = 'refs/heads/main';
const TAGS = 'refs/tags/';
const STABLE = /^v(\d+)\.(\d+)\.(\d+)$/;

/** Orders two versions, each a list of three numbers. */
function compare(a, b) {
	const at = a.findIndex((part, i) => part !== b[i]);
	return at < 0 ? 0 : a[at] - b[at];
}

/** The numbers of a stable release, or undefined for any other tag. */
const versionOf = (tag) => STABLE.exec(tag)?.slice(1).map(Number);

/**
 * Whether a stable release newer than this one is published.
 * @param {number[]} version The numbers of the release this run is about to publish.
 * @param {string} refs What `git ls-remote --tags` printed.
 */
function isOutdated(version, refs) {
	return refs
		.split('\n')
		.map((line) => versionOf(line.split('\t')[1]?.replace(TAGS, '') ?? ''))
		.some((other) => other && compare(other, version) > 0);
}

/**
 * Whether this run publishes.
 * @param {{ event: string, ref: string, actor: string, owner: string, tag: string,
 *     refs: string, missing: string[] }} run Its event, the release it is about to publish, the tags of
 *     the repository and the secrets that are not set.
 * @returns {{ publish: boolean, why: string }}
 */
function admit({ event, ref, actor, owner, tag, refs, missing }) {
	let why = 'started by hand';
	if (event === 'workflow_dispatch') {
		if (ref !== MAIN) throw new Error('The files of the phones are published from main only.');
		if (actor !== owner) throw new Error('Only the owner of the repository starts it by hand.');
	} else {
		if (event !== 'push') throw new Error(`No publication on the event ${event}.`);
		const version = versionOf(tag);
		if (ref !== MAIN || !version) return { publish: false, why: `${tag} is no stable release` };
		if (isOutdated(version, refs))
			return { publish: false, why: `a stable release newer than ${tag} is published` };
		why = `the stable release ${tag}`;
	}
	if (missing.length > 0)
		throw new Error(`Not set in the secrets of the repository: ${missing.join(', ')}.`);
	return { publish: true, why };
}

function main(names, env) {
	const { publish, why } = admit({
		event: env.GITHUB_EVENT_NAME,
		ref: env.GITHUB_REF,
		actor: env.GITHUB_ACTOR,
		owner: env.GITHUB_REPOSITORY_OWNER,
		tag: env.RELEASE_TAG,
		refs: fs.readFileSync(0, 'utf8'),
		missing: names.filter((name) => !env[name])
	});
	console.log(`::notice::${publish ? 'Publishing' : 'Nothing to publish'}: ${why}.`);
	fs.appendFileSync(env.GITHUB_OUTPUT, `publish=${publish}\n`);
}

if (require.main === module) {
	try {
		main(process.argv.slice(2), process.env);
	} catch (error) {
		console.log(`::error::${error.message}`);
		process.exitCode = 1;
	}
}

module.exports = { admit };
