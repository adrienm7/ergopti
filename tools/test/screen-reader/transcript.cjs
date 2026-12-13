// tools/test/screen-reader/transcript.cjs

/**
 * ==============================================================================
 * MODULE: Screen Reader Transcript
 * DESCRIPTION:
 * Everything a screen reader says, from its start, each utterance with the
 * time it was said. Guidepup's NVDA and Orca clients keep only the speech
 * said while one of their own commands is in flight, closed one second after
 * the command's last utterance: a live region said after a page action (no
 * reader command), the « Finished loading » Orca says once a page is done,
 * or a heading said after that second were either lost or counted in the
 * next move. The walk instead reads one transcript tapped on the client's
 * speech event, and bounds each move by explicit conditions: the reader is
 * silent before the move (settle), and the move's speech is every utterance
 * until the reader has been silent again for a fixed time (collect). A
 * condition not met in its bound throws, so the walk retries the target
 * rather than judging a cut phrase. VoiceOver has no speech event: its last
 * phrase is polled into the same transcript (pollSpeech).
 * ==============================================================================
 */

'use strict';

// Silence that closes a move: longer than the gap between the utterances of
// one announcement (Orca says a heading's name and its role apart, NVDA a
// landmark and its content), shorter than a reader's pause between commands.
const QUIET_MS = 1500;
// Time a move may take before its first utterance: a reader answers a key
// within it, or it said nothing for that move.
const FIRST_SPEECH_MS = 3000;
// Longest a reader may keep talking before it counts as never settling.
const SETTLE_MAX_MS = 20000;
// Pause between two looks at the transcript.
const POLL_MS = 100;
// Pause between two reads of a polled reader's last phrase (VoiceOver): one
// AppleScript read takes about as long, and a phrase is said for longer.
const SPEECH_POLL_MS = 100;

const sleepFor = (milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds));

/**
 * A transcript fed by hear(); its clock and pause are injected so the tests
 * prove the bounds with a fake clock.
 * @param {{now?: function(): number, sleep?: function(number): Promise<void>}} [clock]
 */
function createTranscript({ now = Date.now, sleep = sleepFor } = {}) {
	const heard = [];
	const lastAt = () => (heard.length ? heard[heard.length - 1].at : -Infinity);

	/**
	 * Waits until the reader has been silent for QUIET_MS since its last
	 * utterance or, observed, since this call too (speech a page load still
	 * owes, not begun yet), or throws past SETTLE_MAX_MS.
	 * @param {{observe?: boolean}} [options]
	 */
	async function quiet({ observe = false } = {}) {
		const quietMs = QUIET_MS;
		const maxMs = SETTLE_MAX_MS;
		const started = now();
		while (now() - Math.max(lastAt(), observe ? started : -Infinity) < quietMs) {
			if (now() - started >= maxMs)
				throw new Error('The screen reader kept talking for ' + maxMs + ' ms: it never settled');
			await sleep(POLL_MS);
		}
	}

	return {
		/** Records one utterance. Empty ones (a cancelled phrase) are dropped. */
		hear(text) {
			const said = String(text ?? '').trim();
			if (said) heard.push({ text: said, at: now() });
		},
		/** The mark of the next utterance. */
		mark: () => heard.length,
		/** The utterances said since a mark. */
		since: (mark) => heard.slice(mark).map((entry) => entry.text),
		quiet,
		/**
		 * The speech of one move begun at mark: waits up to firstMs for its first
		 * utterance (none said: an empty move), then until the reader is silent.
		 * @param {number} mark
		 * @param {number} [minimumMs] - A wait the move always takes (a polite
		 *   live region is queued behind the reader's current phrase).
		 */
		async collect(mark, minimumMs = 0) {
			const started = now();
			while (heard.length === mark && now() - started < Math.max(FIRST_SPEECH_MS, minimumMs))
				await sleep(POLL_MS);
			while (now() - started < minimumMs) await sleep(POLL_MS);
			if (heard.length > mark) await quiet();
			return heard.slice(mark).map((entry) => entry.text);
		}
	};
}

// The client classes already tapped: a second tap would hear each phrase twice.
const tapped = new Set();

/**
 * Feeds a transcript from every speech event a Guidepup client emits, whether
 * or not one of its commands is capturing.
 * @param {Function} Client - The client class (NVDAClient, OrcaClient).
 * @param {string} event - Its speech event name.
 * @param {ReturnType<typeof createTranscript>} transcript
 * @returns {function(): object} The client instance that spoke, once one did:
 *   its D-Bus service reads states the commands do not say (Orca's mode).
 */
function tapClient(Client, event, transcript) {
	if (typeof Client !== 'function' || typeof Client.prototype.emit !== 'function')
		throw new Error('The Guidepup client has no event emitter to tap: its internals changed');
	if (tapped.has(Client)) throw new Error('The screen reader client is already tapped');
	tapped.add(Client);
	const emit = Client.prototype.emit;
	let speaker = null;
	Client.prototype.emit = function emitAndRecord(name, ...args) {
		if (name === event) {
			speaker = this;
			transcript.hear(args[0]);
		}
		return emit.call(this, name, ...args);
	};
	return () => {
		if (!speaker) throw new Error('The screen reader has not spoken yet: no client to read');
		return speaker;
	};
}

/**
 * Feeds a transcript from a reader with no speech event (VoiceOver): its last
 * phrase is read in a loop from start to stop, and each change is one
 * utterance, whether or not a command is in flight. Guidepup's own capture
 * polls only after its commands, waits a phrase's estimated length before
 * looking again and stops once the phrase looks stable, so a heading said in
 * several phrases was cut differently from run to run (two complete
 * VoiceOver walks of 2026-12-13 differed by five heading rows). A phrase
 * said twice in a row is heard once: the reader shows no other sign of it.
 * @param {ReturnType<typeof createTranscript>} transcript
 * @param {function(): Promise<string>} lastPhrase - Reads the last phrase.
 * @param {{sleep?: function(number): Promise<void>}} [clock]
 * @returns {{start(): Promise<void>, stop(): Promise<void>, check(): void}}
 */
function pollSpeech(transcript, lastPhrase, { sleep = sleepFor } = {}) {
	let running = false;
	let loop = null;
	let failure = null;
	let previous = '';
	const read = async () => String((await lastPhrase()) ?? '').trim();
	return {
		/** Starts the loop; what was said before it is not heard again. */
		async start() {
			if (running) throw new Error('The speech poll is already running');
			failure = null;
			previous = await read();
			running = true;
			loop = (async () => {
				while (running) {
					try {
						const phrase = await read();
						if (phrase && phrase !== previous) transcript.hear(phrase);
						previous = phrase;
					} catch (error) {
						failure = error;
						running = false;
						return;
					}
					await sleep(SPEECH_POLL_MS);
				}
			})();
		},
		/** Stops the loop once its current read is done. */
		async stop() {
			running = false;
			if (loop) await loop;
			loop = null;
		},
		/** Throws the read that stopped the loop: a deaf walk is not judged. */
		check() {
			if (failure)
				throw new Error("The reader's last phrase could not be read: " + failure.message, {
					cause: failure
				});
			if (!running) throw new Error('The speech poll is not running');
		}
	};
}

module.exports = {
	FIRST_SPEECH_MS,
	QUIET_MS,
	SETTLE_MAX_MS,
	SPEECH_POLL_MS,
	createTranscript,
	pollSpeech,
	tapClient
};
