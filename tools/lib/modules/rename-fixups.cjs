// tools/lib/modules/rename-fixups.cjs

/**
 * ==============================================================================
 * MODULE: Rename Fixups
 * DESCRIPTION:
 * What a scripted folder rename (rename-shared-to-common.cjs) must carry
 * besides the paths it rewrites: the sha256 pins of every file it changes
 * (review receipts, fixed source images of tests) and the prints of the
 * French READMEs whose English page it changes. A folder name changes no
 * reviewed behavior and no translated sentence, so both follow the files;
 * a receipt or a translation already stale before the rename stops it or
 * waits for a person, never resealed by it.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');
const { readText } = require('../quality/literal-ratchet.cjs');
const { readmeParts } = require('../site/site-content.cjs');
const { stampReadme } = require('./readme-translation.cjs');

const ROOT = repoPaths.REPO_ROOT;

/** The review receipts that pin whole files by sha256: objects with `file` and `sha256`. */
const RECEIPTS = [repoPaths.rel('ergoptia.shared', 'settings/data/features/behaviors.json')];

const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const HEX64 = /(?<![0-9a-f])[0-9a-f]{64}(?![0-9a-f])/g;

/**
 * Refuses the rename while a review receipt of a file it rewrites awaits a
 * person's review: resealing it would stand in for that review.
 * @param {{source: string}[]} rewrites
 * @returns {number} The receipts the rename will reseal.
 */
function checkReceipts(rewrites) {
	const sources = new Set(rewrites.map((r) => r.source));
	let count = 0;
	for (const receipt of RECEIPTS)
		for (const owner of JSON.parse(fs.readFileSync(path.join(ROOT, receipt), 'utf8')).owners) {
			if (!sources.has(owner.file)) continue;
			if (sha256(fs.readFileSync(path.join(ROOT, owner.file))) !== owner.sha256)
				throw new Error(`${receipt}: ${owner.file} awaits review; review it before the rename.`);
			count++;
		}
	return count;
}

/**
 * Every sha256 pin of a file the rename rewrites: a review receipt, a fixed
 * source image of a test. The pin follows the file, which the rename changes
 * only by its folder name.
 * @param {{source: string, file: string}[]} rewrites
 * @param {string[]} files Tracked files outside history.
 * @param {(rel: string) => string} target Where a file lands after the folder move.
 * @returns {{holder: string, pinned: string, file: string}[]}
 */
function hashPins(rewrites, files, target) {
	const bySha = new Map(
		rewrites.map((r) => [sha256(fs.readFileSync(path.join(ROOT, r.source))), r.file])
	);
	const pins = [];
	for (const rel of files) {
		const text = readText(rel);
		if (text === null) continue;
		for (const [pinned] of text.matchAll(HEX64))
			if (bySha.has(pinned)) pins.push({ holder: target(rel), pinned, file: bySha.get(pinned) });
	}
	return pins;
}

/**
 * The French READMEs that follow an English README the rename rewrites and
 * were current before it: the rename changes a folder name, not what they
 * translate, so their prints are renewed. A stale one waits for a person.
 * @param {{source: string, file: string}[]} rewrites
 * @param {(rel: string) => string} target
 * @returns {string[]} Their folders after the move.
 */
function tiedTranslations(rewrites, target) {
	const tied = [];
	for (const { source } of rewrites) {
		if (path.posix.basename(source) !== 'README.md') continue;
		const french = path.posix.join(path.posix.dirname(source), 'README.fr.md');
		if (!fs.existsSync(path.join(ROOT, french))) continue;
		const text = fs.readFileSync(path.join(ROOT, french), 'utf8');
		const english = readmeParts(fs.readFileSync(path.join(ROOT, source), 'utf8'), source);
		if (stampReadme(english, text, french) === text) tied.push(path.posix.dirname(target(source)));
	}
	return tied;
}

/**
 * Renews the prints of the French READMEs tied to their English page.
 * @param {string[]} folders
 */
function restampTranslations(folders) {
	for (const dir of folders) {
		const english = path.join(ROOT, dir, 'README.md');
		const french = path.join(ROOT, dir, 'README.fr.md');
		const parts = readmeParts(fs.readFileSync(english, 'utf8'), `${dir}/README.md`);
		fs.writeFileSync(
			french,
			stampReadme(parts, fs.readFileSync(french, 'utf8'), `${dir}/README.fr.md`)
		);
	}
}

/**
 * Points every hash pin at its file as the rename and its fixes left it.
 * @param {{holder: string, pinned: string, file: string}[]} pins
 */
function resealPins(pins) {
	for (const { holder, pinned, file } of pins) {
		const abs = path.join(ROOT, holder);
		const now = sha256(fs.readFileSync(path.join(ROOT, file)));
		fs.writeFileSync(abs, fs.readFileSync(abs, 'utf8').split(pinned).join(now));
	}
}

module.exports = { checkReceipts, hashPins, resealPins, tiedTranslations, restampTranslations };
