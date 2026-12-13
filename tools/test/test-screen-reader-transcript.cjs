// tools/test/test-screen-reader-transcript.cjs

/**
 * ==============================================================================
 * MODULE: Screen Reader Transcript Tests
 * DESCRIPTION:
 * Proves, with a fake clock and a fake Guidepup client, the bounds that make
 * the real NVDA and Orca walks say the same thing twice
 * (tools/test/screen-reader/transcript.cjs): speech said while no command
 * captures (a live region, Orca's late « Finished loading ») is kept; a move
 * holds every utterance until the reader is silent, so a phrase said after
 * Guidepup's one-second capture is not lost nor counted in the next move; a
 * reader that never falls silent throws instead of being judged.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { EventEmitter } = require('node:events');
const {
	FIRST_SPEECH_MS,
	QUIET_MS,
	SETTLE_MAX_MS,
	createTranscript,
	tapClient
} = require('./screen-reader/transcript.cjs');

let checks = 0;
const check = (condition, label) => {
	checks++;
	assert.ok(condition, label);
};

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

	console.log(`test-screen-reader-transcript: ${checks} checks passed.`);
})().catch((error) => {
	console.error(error);
	process.exit(1);
});
