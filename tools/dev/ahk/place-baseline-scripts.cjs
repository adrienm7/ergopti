// tools/dev/ahk/place-baseline-scripts.cjs

/**
 * ==============================================================================
 * MODULE: Baseline Bench Scripts
 * DESCRIPTION:
 * A comparison runs the bench scripts of another commit's checkout. A commit from
 * before the split of the dev tools (2026-12-25) keeps them one folder up; this
 * copies them to where this commit has them, their relative paths re-pointed, so
 * every job names one place. A commit from before the names took underscores
 * (2026-12-30) spells them with hyphens: its scripts get this commit's names. A
 * checkout that already has them all is left alone.
 *
 * USAGE:
 *   node place-baseline-scripts.cjs <checkout>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { rootedPatterns, rewriteFile } = require('../../lib/modules/path-rewrites.cjs');

const BEFORE = repoPaths.rel('tools', 'dev');
const NOW = `${BEFORE}/ahk`;

const spelled = (name) => name.replaceAll('-', '_');

/** The name this commit gives a script, whichever of the two spellings it has. */
const ourName = (name) =>
	fs.readdirSync(__dirname).find((own) => spelled(own) === spelled(name)) ?? name;

/**
 * Gives a checkout its own bench scripts at their present place.
 * @param {string} checkout Its root.
 * @returns {string[]} The scripts copied, from its root; none when it had them.
 */
function placeScripts(checkout) {
	const folder = fs.existsSync(path.join(checkout, NOW)) ? NOW : BEFORE;
	const names = fs
		.readdirSync(path.join(checkout, folder))
		.filter((name) => /^(?:bench[-_]ahk|ahk[-_]reload)[-_].+\.cjs$/.test(name));
	const places = new Map(
		names
			.map((name) => [`${folder}/${name}`, `${NOW}/${ourName(name)}`])
			.filter(([, to]) => !fs.existsSync(path.join(checkout, to)))
	);
	const context = {
		places,
		patterns: rootedPatterns(places, repoPaths.ids),
		exists: (file) => fs.existsSync(path.join(checkout, file))
	};
	const texts = [...places].map(([from, to]) => [
		to,
		rewriteFile(fs.readFileSync(path.join(checkout, from), 'utf8'), from, to, context)
	]);
	fs.mkdirSync(path.join(checkout, NOW), { recursive: true });
	for (const [to, text] of texts) fs.writeFileSync(path.join(checkout, to), text);
	return [...places.values()];
}

if (require.main === module) {
	const [checkout] = process.argv.slice(2);
	if (!checkout) throw new Error('Give the checkout.');
	console.log(`${placeScripts(checkout).length} bench script(s) placed.`);
}

module.exports = { placeScripts };
