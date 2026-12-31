// tools/test/test-screen-reader-transcript.cjs

/**
 * ==============================================================================
 * MODULE: Screen Reader Transcript Tests
 * DESCRIPTION:
 * Proves, with a fake clock and a fake Guidepup client, the bounds that make
 * the real NVDA and Orca walks say the same thing twice
 * ({tools.test}/screen-reader/transcript.cjs): speech said while no command
 * captures (a live region, Orca's late « Finished loading ») is kept; a move
 * holds every utterance until the reader is silent, so a phrase said after
 * Guidepup's one-second capture is not lost nor counted in the next move; a
 * reader that never falls silent throws instead of being judged. VoiceOver,
 * with no speech event, is heard by polling its last phrase: each change is
 * one utterance, said with or without a command, and a failed read stops the
 * walk instead of leaving it deaf.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { EventEmitter } = require('node:events');
const fs = require('node:fs');
const { abs } = require('#paths');
const { headingsHeard } = require('./lib/fake-voiceover.cjs');
const { readerHealth } = require('./screen-reader/reader-health.cjs');
const {
	FIRST_SPEECH_MS,
	QUIET_MS,
	SETTLE_MAX_MS,
	createTranscript,
	pollSpeech,
	tapClient
} = require('./screen-reader/transcript.cjs');

let checks = 0;
const check = (condition, label) => {
	checks++;
	assert.ok(condition, label);
};

/** A pause of one event-loop turn: the polled reader's fake sleep. */
const nextTurn = () => new Promise((resolve) => setImmediate(resolve));

/** A fake clock whose sleep says the utterances scheduled before its end. */
function fakeReader() {
	let time = 0;
	const scheduled = [];
	const transcript = createTranscript({
		now: () => time,
		sleep: async (milliseconds) => {
			const end = time + milliseconds;
			for (;;) {
				scheduled.sort((a, b) => a.at - b.at);
				if (!scheduled.length || scheduled[0].at > end) break;
				const next = scheduled.shift();
				time = Math.max(time, next.at);
				transcript.hear(next.text);
			}
			time = end;
		}
	});
	return {
		transcript,
		now: () => time,
		say: (delay, text) => scheduled.push({ at: time + delay, text })
	};
}

(async () => {
	// A heading said in two utterances 1.2 s apart (beyond Guidepup's 1 s
	// capture) belongs to its move, and the next move starts after it.
	{
		const { transcript, say } = fakeReader();
		const mark = transcript.mark();
		say(200, 'Ergopti, niveau base');
		say(1400, 'heading 2');
		const said = await transcript.collect(mark);
		check(said.join(' | ') === 'Ergopti, niveau base | heading 2', 'a split heading is one move');
		const next = transcript.mark();
		say(300, 'no next heading');
		check(
			(await transcript.collect(next)).join(' | ') === 'no next heading',
			'the next move holds only its own phrase'
		);
	}

	// A late « Finished loading » is drained by an observed settle before the
	// walk, not counted in its first move.
	{
		const { transcript, say } = fakeReader();
		say(500, 'Finished loading Essayer une disposition');
		await transcript.quiet({ observe: true });
		const mark = transcript.mark();
		say(100, 'Essayer une disposition, heading, level 1');
		const said = await transcript.collect(mark);
		check(said.length === 1 && said[0].startsWith('Essayer'), 'page-load speech settled first');
	}

	// A move the reader answers with silence is empty after FIRST_SPEECH_MS.
	{
		const { transcript, now } = fakeReader();
		const started = now();
		const said = await transcript.collect(transcript.mark());
		check(said.length === 0, 'a silent move is empty');
		check(now() - started >= FIRST_SPEECH_MS, 'a silent move waits for the first utterance');
	}

	// A live region queued behind the reader's phrase, said after 2.5 s, is
	// heard within the live wait.
	{
		const { transcript, say } = fakeReader();
		const mark = transcript.mark();
		say(2500, 'Saisissez un nombre de 0 à 1,3.');
		const said = await transcript.collect(mark, 4000);
		check(said.includes('Saisissez un nombre de 0 à 1,3.'), 'a queued live region is heard');
	}

	// A reader that never stops talking throws: no move is judged on it.
	{
		const { transcript, say } = fakeReader();
		for (let at = 0; at < SETTLE_MAX_MS + 5000; at += QUIET_MS / 2) say(at, 'chatter');
		await assert.rejects(transcript.quiet({ observe: true }), /never settled/);
		checks++;
	}

	// The tap hears speech emitted with no command capturing, once, and a
	// second tap of the same client is refused.
	{
		class Client extends EventEmitter {}
		const transcript = createTranscript();
		const speaker = tapClient(Client, 'speak', transcript);
		assert.throws(speaker, /not spoken yet/);
		checks++;
		const client = new Client();
		client.emit('speak', 'Polite status');
		client.emit('cancel');
		client.emit('speak', '');
		check(transcript.since(0).join('|') === 'Polite status', 'speech outside a command is kept');
		check(speaker() === client, 'the client that spoke is the one read');
		assert.throws(() => tapClient(Client, 'speak', transcript), /already tapped/);
		checks++;
		assert.throws(() => tapClient({}, 'speak', transcript), /no event emitter/);
		checks++;
	}

	// VoiceOver's last phrase, polled: the phrase said before the start is not
	// heard, each later change is one utterance (a heading said in three
	// phrases, a live region said with no command), and polling stops cleanly.
	{
		const phrases = [
			'Welcome to macOS',
			'Welcome to macOS',
			'Ergopti',
			'heading level 2',
			'heading level 2',
			'Polite status'
		];
		let reads = 0;
		const transcript = createTranscript();
		const recorder = pollSpeech(
			transcript,
			async () => phrases[Math.min(reads++, phrases.length - 1)],
			{ sleep: nextTurn }
		);
		assert.throws(() => recorder.check(), /not running/);
		checks++;
		await recorder.start();
		while (reads < phrases.length + 2) await nextTurn();
		recorder.check();
		await recorder.stop();
		check(
			transcript.since(0).join(' | ') === 'Ergopti | heading level 2 | Polite status',
			'each change of the last phrase is one utterance, the phrase before the start is not'
		);
		assert.throws(() => recorder.check(), /not running/);
		checks++;
	}

	// A read that fails stops the poll and fails the next move.
	{
		let reads = 0;
		const recorder = pollSpeech(
			createTranscript(),
			async () => {
				if (reads++ === 2) throw new Error('AppleScript timed out');
				return 'VoiceOver on';
			},
			{ sleep: nextTurn }
		);
		await recorder.start();
		while (reads < 3) await nextTurn();
		await recorder.stop();
		assert.throws(() => recorder.check(), /could not be read: AppleScript timed out/);
		checks++;
	}

	// The live calibration: a reader whose transcript holds no live-region
	// announcement (VoiceOver's last phrase, 2026-12-13) has its live states
	// reported as not measured; any other reader that hears none fails, and a
	// reader that hears one is measured.
	{
		const { CALIBRATION_TEXTS, liveCalibration } = require('./screen-reader/run.cjs');
		const fakeBrowser = {
			newContext: async () => ({
				route: async () => {},
				newPage: async () => ({ goto: async () => {}, evaluate: async () => {} }),
				close: async () => {}
			})
		};
		const calibrated = (name, said, liveUnheard) =>
			liveCalibration(
				{ name, liveUnheard, toContent: async () => {}, during: async () => said },
				fakeBrowser,
				'http://127.0.0.1:1'
			);
		const heard = await calibrated('nvda', [CALIBRATION_TEXTS.alert], false);
		check(heard.measurable === true, 'a reader that says the alert is measured');
		const half = await calibrated('voiceover', [CALIBRATION_TEXTS.alert], true);
		assert.equal(half.measurable, false, 'an alert alone proves no polite text is heard');
		const whole = await calibrated('voiceover', Object.values(CALIBRATION_TEXTS), true);
		assert.equal(whole.measurable, true, 'both texts do');
		const deaf = await calibrated('voiceover', ['You are currently in web content.'], true);
		check(deaf.measurable === false, 'a transcript that holds no announcement is not measured');
		await assert.rejects(
			calibrated('orca', [], false),
			/orca said no live region of the calibration page/
		);
		checks++;
	}

	// A reader silent from its start (VoiceOver on one Intel Mac, run 52863378620) is
	// started again once, then ends the run at the second target, not at the eighteenth.
	{
		const dead = readerHealth('voiceover', 18);
		assert.equal(dead.missed('window/a', 'silent'), 'restart');
		assert.equal(dead.missed('window/a', 'silent'), 'next', 'one page alone may be at fault');
		assert.throws(
			() => dead.missed('window/b', 'silent'),
			/reached nothing.*not working \(silent\)/
		);
		assert.deepEqual(dead.unreached, ['window/a: silent', 'window/b: silent']);

		// The start again repaired it: a later loss is counted, never a second start.
		const repaired = readerHealth('voiceover', 18);
		assert.equal(repaired.missed('window/a', 'silent'), 'restart');
		repaired.reached();
		for (const id of ['window/b', 'window/c', 'window/d'])
			assert.equal(
				repaired.missed(id, 'lost'),
				'next',
				'three of eighteen are the timing of a reader'
			);
		assert.throws(() => repaired.missed('window/e', 'lost'), /4 of 18 targets/);

		// A reader that works is not started again for the first page it loses.
		const working = readerHealth('orca', 18);
		working.reached();
		assert.equal(working.missed('window/b', 'lost'), 'next');
		checks += 3;
	}

	// A baseline seeded from a hosted report keeps the rows of a target that run
	// could not reach: window/layout_manager, unreached while its fixture was
	// stale, would otherwise come back as new problems once reached again.
	{
		const { baselineFromReport } = require('./screen-reader/run.cjs');
		const rows = baselineFromReport(
			{
				'calibration/live': { measurable: true },
				'window/a': { problems: { headings: ['fresh'], landmarks: [] } },
				'window/b': { unreached: 'locator.waitFor: Timeout 30000ms exceeded.' }
			},
			['window/a | headings | stale', 'window/b | headings | kept', 'window/c | live | gone']
		);
		assert.deepEqual(rows, ['window/a | headings | fresh', 'window/b | headings | kept']);
		checks++;
	}

	// Orca says « heading 3 » apart from the text: two in a row are two headings, the
	// same move twice is the end, and a text without its role is asked about.
	{
		const { ended, walkMoves } = require('./screen-reader/run.cjs');
		const { headingIsWhole } = require('./screen-reader/readers.cjs');
		assert.equal(ended(['Ergo-L', 'heading 3'], 'AZERTY AFNOR, heading 3'), false);
		assert.equal(ended(['Ergo-L', 'heading 3'], 'Ergo-L, heading 3'), true);
		const walked = async (moves) => {
			const left = [...moves];
			return (await walkMoves(async () => left.shift() ?? [], 9)).phrases;
		};
		assert.deepEqual(await walked([['main'], [], ['search']]), ['main', 'search']);
		assert.deepEqual(await walked([['main'], [], [], ['late']]), ['main']);
		assert.deepEqual(await walked([['a'], ['b', 'c'], ['b', 'c'], ['d']]), ['a', 'b, c']);
		assert.equal(ended(['No more headings.'], 'One'), true);
		assert.equal(headingIsWhole(['The comma']), false);
		assert.equal(headingIsWhole([]), false);
		assert.equal(headingIsWhole(['Rolls', 'heading 2']), true);
		checks++;
	}

	// A page that begins by its title: VoiceOver's cursor entered on that title once the
	// walk's field was removed, and its next heading was the second one.
	for (const onTitle of [false, true]) {
		const walk = await headingsHeard(['Model catalog', 'Ollama', 'OpenAI'], { onTitle });
		assert.deepEqual(
			walk.heard,
			['Model catalog', 'Ollama', 'OpenAI', 'No more headings'],
			'the title of a page is heard first, wherever the cursor entered'
		);
		assert.equal(
			walk.entered.at(-1),
			'Screen reader walk start',
			'the report keeps where the walk began'
		);
	}
	checks++;

	// Eight machines share a walk of seven hours: together they hear every target
	// once, and the workflow starts each of the parts it names.
	{
		const { partOf } = require('./screen-reader/run.cjs');
		const targets = Array.from({ length: 21 }, (_, index) => index);
		const parts = Array.from({ length: 8 }, (_, index) => partOf(targets, `${index + 1}/8`));
		assert.deepEqual(
			parts.flat().sort((one, other) => one - other),
			targets
		);
		assert.ok(parts.every((part) => part.length === 2 || part.length === 3));
		assert.deepEqual(partOf(targets), targets);
		for (const wrong of ['0/8', '9/8', '1', '1/0', 'a/b'])
			assert.throws(() => partOf(targets, wrong), /--part=<n>\/<parts> is expected/);
		const workflow = fs.readFileSync(abs('github.workflows', 'accessibility.yml'), 'utf8');
		const walks = [...workflow.matchAll(/--part=\$\{\{ matrix\.part \}\}\/(\d+)/g)];
		const cells = [...workflow.matchAll(/^ {8}part: \[([\d, ]+)\]$/gm)];
		assert.equal(walks.length, 3, 'every real reader walks in parts');
		assert.deepEqual(
			cells.map(([, list]) => list.split(', ').map(Number)),
			walks.map(([, count]) => Array.from({ length: Number(count) }, (_, index) => index + 1))
		);
		// The site is built once, then received by each reader before its walk.
		const jobs = Object.fromEntries(
			workflow
				.split(/^(?= {2}[a-z]+:\n {4}name:)/m)
				.slice(1)
				.map((job) => [job.trim().split(':')[0], job])
		);
		assert.deepEqual(Object.keys(jobs), ['dry', 'site', 'nvda', 'voiceover', 'orca']);
		assert.equal(workflow.match(/run: npm run build$/gm).length, 1, 'one build of the site');
		assert.match(jobs.site, /npm run build\n[^]*name: screen-reader-site\n +path: build\/\n/);
		for (const reader of ['nvda', 'voiceover', 'orca']) {
			assert.match(jobs[reader], /^ {4}needs: \[dry, site\]$/m, reader);
			assert.match(
				jobs[reader],
				/download-artifact@v4\n +with:\n +name: screen-reader-site\n +path: build\n[^]*--site=build /,
				reader
			);
		}
		checks++;
	}

	console.log(`test-screen-reader-transcript: ${checks} checks passed.`);
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
