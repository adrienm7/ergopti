// tools/test/screen-reader/reader-proof.cjs

/**
 * ==============================================================================
 * MODULE: Screen Reader Proof
 * DESCRIPTION:
 * Hears a reader read one heading before the first target. On two of eight Intel
 * Macs VoiceOver was silent from its start (run 52863378620): the run asked it for
 * 18 targets, three times each, held the machine for forty minutes and kept nothing
 * that told why. A silent reader is now described, ended and started again, a few
 * times, each said; one still silent ends the run before any target. It never makes
 * a run green.
 * ==============================================================================
 */

'use strict';

// Starts of a reader before a silent one ends the run.
const READER_STARTS = 3;
// The proof page: what a reader that works says before the first target.
const PROOF_HEADING = 'The proof heading of this run';
const PROOF_PAGE =
	'<!doctype html><html lang="en"><head><title>Reader check</title></head><body><main>' +
	`<h1>${PROOF_HEADING}</h1></main></body></html>`;
// Pages asked of one start: the first page of a fresh browser is the one a
// working reader most often misses.
const PROOF_PAGES = 2;

/**
 * Whether the reader reads the one heading of the proof page.
 * @param {object} reader
 * @param {object} browser
 * @param {string} origin
 * @param {object} options
 * @param {{width: number, height: number}} options.viewport
 * @param {function(): void} options.describe - Called while the last page the
 *   reader did not read is still in front.
 * @returns {Promise<string>} Why it did not, or an empty text.
 */
async function readerProof(reader, browser, origin, { viewport, describe }) {
	const url = origin + '/__screen-reader-proof__.html';
	let failure = '';
	for (let left = PROOF_PAGES; left > 0; left--) {
		const context = await browser.newContext({
			viewport: { ...viewport },
			reducedMotion: 'reduce'
		});
		try {
			await context.route(url, (route) =>
				route.fulfill({ contentType: 'text/html', body: PROOF_PAGE })
			);
			const page = await context.newPage();
			await page.goto(url);
			try {
				await reader.toContent(page);
				const said = (await reader.nextHeading()).join(', ');
				if (said.includes(PROOF_HEADING)) return '';
				failure = 'it said: ' + (said || 'nothing');
			} catch (error) {
				failure = error.message;
			}
			if (left === 1) describe();
		} finally {
			await context.close();
		}
	}
	return failure;
}

/**
 * What the machine shows of a silent reader, printed and returned for the report.
 * @param {object} reader
 * @param {string} [picture] - The file its screen goes to.
 * @returns {{state: Record<string, string[]>}}
 */
function silentState(reader, picture) {
	const state = reader.state?.(picture) ?? {};
	for (const [question, answer] of Object.entries(state))
		for (const line of answer) console.log(`    ${question}: ${line}`);
	return { state };
}

/**
 * Ends a reader for good: by force when it does not stop, and this system can.
 * @param {string} name
 * @param {object} reader - The Guidepup reader.
 * @param {{recorder?: object, kill?: function(): void}} hooks
 */
async function endReader(name, reader, { recorder, kill }) {
	if (recorder) await recorder.stop();
	try {
		await reader.stop();
	} catch (error) {
		if (!kill) throw error;
		console.log(`  ${name} did not stop, it is killed: ${error.message}`);
		kill();
		await reader.stop();
	}
}

/**
 * Hears the reader read one heading, or starts it again.
 * @param {object} asked
 * @param {string} asked.name - The reader, for the messages.
 * @param {function(number): Promise<string>} asked.prove - Why the reader of
 *   this start read nothing, or an empty text once it read the heading.
 * @param {function(): Promise<void>} asked.restart - Ends the reader and starts another.
 * @param {function(string): void} [asked.say]
 * @returns {Promise<void>}
 * @throws {Error} When no start gave a reader that reads.
 */
async function provenReader({ name, prove, restart, say = console.log }) {
	for (let start = 1; ; start++) {
		const failure = await prove(start);
		if (!failure) return;
		say(`  ${name}, start ${start} of ${READER_STARTS}: it did not read one heading: ${failure}`);
		if (start === READER_STARTS)
			throw new Error(
				`${name} did not read a page of one heading, started ${READER_STARTS} times: ` +
					`no target was walked (${failure})`
			);
		await restart();
	}
}

module.exports = {
	PROOF_HEADING,
	READER_STARTS,
	endReader,
	provenReader,
	readerProof,
	silentState
};
