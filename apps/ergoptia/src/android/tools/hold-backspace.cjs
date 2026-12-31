// apps/ergoptia/src/android/tools/hold-backspace.cjs

/**
 * ==============================================================================
 * MODULE: Backspace Held On A Phone
 * DESCRIPTION:
 * On a running Android, fills a web page then a field that shows nothing of its
 * text, holds Backspace as a finger does, and counts what is gone after 1, 2 and
 * 3 seconds. Red when the key gives up, or when no word went where words show.
 *
 * FEATURES & RATIONALE:
 * 1. Both fields are pages of the probe (tests/device), which say how long their
 *    text is: a real web engine, and an editor that answers no question.
 * 2. An emulated phone is slow and its shell slower: the least that must be gone is
 *    far under what the shared cases expect (erase_vectors.json), and yet over what
 *    the key removed when the first word took two seconds.
 *
 * USAGE:  node {ergoptia.android}/tools/hold-backspace.cjs   (after build-probe.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const Phone = require('./phone.cjs');
const { middle } = require('./key-places.cjs');
const { SETTLE_MS, ask, look, start } = require('./type-on-systems.cjs');
const { OUT, adb, openPage, shell, sleep, until } = Phone;

const HELD = path.join(OUT, 'held');
const BACKSPACE = 'Effacer';
/** What is held and what must be gone, beside the cases both phones answer. */
const { word, emulated } = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('packages', 'features/touch-keyboard/tests/android/unit/erase_vectors.json'),
		'utf8'
	)
);
const LETTERS = emulated.words * word.length;
const PAGES = [
	{ page: 'Page', action: 'PAGE', least: 'shown' },
	{ page: 'Silent', action: 'SILENT', least: 'hidden' }
];

/** Holds the key in a full field; how many characters are gone. */
function hold(action, ms) {
	const full = until(`The text of ${action}`, () => {
		ask(action, `fill-${emulated.words}`);
		sleep(SETTLE_MS);
		return Number(ask(action, 'length')) === LETTERS && look();
	});
	const key = full.keys.find(({ says }) => says === BACKSPACE);
	if (!key) throw new Error(`no « ${BACKSPACE} » among ${full.keys.map(({ says }) => says)}`);
	const { x, y } = middle(key.place);
	shell('input', 'swipe', ...[x, y, x, y, ms].map(String));
	sleep(SETTLE_MS);
	return LETTERS - Number(ask(action, 'length'));
}

function main() {
	fs.rmSync(HELD, { recursive: true, force: true });
	fs.mkdirSync(HELD, { recursive: true });
	start(() => Phone.install('test.apk'), HELD);
	const problems = [];
	for (const { page, action, least } of PAGES) {
		openPage(page);
		for (const { ms, [least]: wanted } of emulated.holds) {
			const gone = hold(action, ms);
			console.log(`${page}, held ${ms} ms: ${gone} characters gone, at least ${wanted} wanted`);
			if (gone < wanted) problems.push(`${page}: only ${gone} characters gone after ${ms} ms`);
		}
		fs.writeFileSync(path.join(HELD, `${page}.png`), adb(['exec-out', 'screencap', '-p']));
	}
	if (problems.length > 0) throw new Error(problems.join('\n'));
}

if (require.main === module) main();
