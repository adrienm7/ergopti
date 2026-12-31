// tools/test/mutation/tools/test_runners/lib/played_guidepup.js

/**
 * ==============================================================================
 * MODULE: Screen Readers The Test Plays
 * DESCRIPTION:
 * Loads readers.cjs with a Guidepup whose three readers record each command and
 * say what the test answers, on a clock that runs as fast as it is asked.
 * ==============================================================================
 */

import { createRequire } from 'node:module';

import { fakeConsole, load, tool } from '../../lib/load-source.js';

const require = createRequire(import.meta.url);
const transcripts = require('../../../../screen-reader/transcript.cjs');
const TOP = 'Screen reader walk start';

/** Names that stand for themselves: a key or a command is its own path. */
const names = (prefix = '') =>
	new Proxy(
		{},
		{
			get: (_, name) =>
				typeof name === 'string' ? named(prefix ? `${prefix}.${name}` : name) : undefined
		}
	);
const named = (path) =>
	new Proxy(
		{ path },
		{
			get: (own, name) =>
				name === 'path'
					? own.path
					: typeof name === 'string'
						? named(`${own.path}.${name}`)
						: undefined
		}
	);
const pathOf = (value) =>
	value?.path ? value.path : JSON.stringify(value, (_, one) => one?.path ?? one);

/**
 * A page that holds a title, a focus and a marker, and runs no script.
 * @param {{title?: string, focus?: string[]}} [options] `focus`: the element focused at
 *   each question, the body once the list is over.
 */
export function readPage({ title = 'My page', focus = [] } = {}) {
	const did = [];
	return {
		did,
		title: async () => title,
		bringToFront: async () => did.push('front'),
		locator: (name) => ({
			focus: async () => did.push(`focus ${name}`),
			click: async (where) => did.push(`click ${name} ${JSON.stringify(where)}`),
			blur: async () => did.push(`blur ${name}`),
			waitFor: async () => did.push(`wait ${name}`)
		}),
		async evaluate(job, ...given) {
			const source = String(job);
			if (source.includes('tagName')) return focus.shift() ?? 'BODY';
			did.push(
				source.includes('__sr_top__')
					? `mark ${given[0]}`
					: source.includes('?.remove()')
						? 'unmark'
						: source.includes('__sr_marker__')
							? 'marker'
							: source.includes('blur()')
								? 'leave'
								: 'other'
			);
			return undefined;
		}
	};
}

/** The package as the readers require it: its three readers, clients and commands. */
const guidepup = (readerOf, Client, { asked, last }) => ({
	'@guidepup/guidepup': {
		nvda: readerOf('speak'),
		orca: readerOf('speech'),
		voiceOver: readerOf('none'),
		NVDAKeyCodeCommands: names('nvda'),
		WindowsKeyCodes: names('key'),
		WindowsModifiers: names('with'),
		orcaKeyCodeCommands: names('orca'),
		voiceOverKeyCodeCommands: names('vo'),
		MacOSKeyCodes: names('key'),
		macOSActivateId: async (id) => asked.push([`activate ${id}`])
	},
	'@guidepup/guidepup/lib/windows/NVDA/NVDAClient': { NVDAClient: Client },
	'@guidepup/guidepup/lib/linux/Orca/OrcaClient': { OrcaClient: Client },
	'@guidepup/guidepup/lib/macOS/VoiceOver/lastSpokenPhrase': {
		lastSpokenPhrase: async () => last()
	},
	'@guidepup/guidepup/lib/macOS/VoiceOver/cleanSpokenPhrase': {
		cleanSpokenPhrase: (phrase) => phrase.replace('RAW ', '')
	}
});

/** A clock that runs as fast as it is asked, and what it was asked. */
function fastClock() {
	const slept = [];
	let now = 0;
	const sleep = async (ms) => {
		now += ms;
		slept.push(ms);
		await new Promise((resolve) => setImmediate(resolve));
	};
	return { sleep, slept, clock: () => now };
}

/** What a command is called in the tests. */
function nameOf(kind, given) {
	if (kind === 'perform') return pathOf(given);
	return kind === 'press' || kind === 'type' ? `${kind} ${given}` : kind;
}

/**
 * Loads the readers.
 * @param {function(string, object): (string|string[]|void)} says What the reader says of
 *   a command, given its name; it is said through the client's own event.
 * @param {{x?: function(string[]): string, starts?: function(): void, welcome?: string[],
 *   dom?: object, phraseOf?: function(string): string, slow?: string}} [more] What xdotool answers, what a
 *   start does and says, the globals of the page, what VoiceOver's last phrase reads as,
 *   and a command that takes a while.
 */
export function playedReaders(
	says,
	{ x = () => '7\n', starts = () => {}, inFocusMode = () => false, ...more } = {}
) {
	const { dom = {}, welcome = ['welcome'], phraseOf = (last) => last, slow } = more;
	const asked = [];
	const silences = [];
	const windows = [];
	const console_ = fakeConsole();
	const { sleep, slept, clock } = fastClock();
	let lastSaid = 0;
	class Client {
		emit() {
			lastSaid = clock();
		}
	}
	Client.prototype.service = {
		DocumentPresenter: { runtimeGetters: { InFocusMode: { get: async () => inFocusMode() } } }
	};
	const client = new Client();
	let last = '';
	const command = (event, kind) => async (given, options) => {
		const name = nameOf(kind, given);
		asked.push([name, options ?? given]);
		silences.push([name, clock() - lastSaid, clock()]);
		for (const phrase of [says(name) ?? []].flat()) {
			last = phrase;
			client.emit(event, phrase);
		}
		if (name === slow) for (let count = 0; count < 3; count++) await sleep(100);
	};
	const readerOf = (event) => ({
		start: async (options) => {
			asked.push(['start', options]);
			starts();
			for (const phrase of welcome) client.emit(event, phrase);
		},
		stop: async () => asked.push(['stop']),
		...Object.fromEntries(
			['nextHeading', 'nextLandmark', 'interact', 'press', 'type', 'perform'].map((kind) => [
				kind,
				command(event, kind)
			])
		)
	});
	const { exports } = load(tool('test', 'screen-reader', 'readers.cjs'), {
		console: console_,
		globals: { setTimeout: (job, ms) => void sleep(ms).then(job), ...dom },
		fakes: {
			child_process: {
				execFileSync(program, args, options) {
					windows.push([program, ...args, ...(options ? [options.encoding] : [])]);
					return args[0] === 'search' ? x(args) : '';
				}
			},
			'./transcript.cjs': {
				...transcripts,
				createTranscript: () => transcripts.createTranscript({ now: clock, sleep }),
				pollSpeech: (transcript, phrase) => transcripts.pollSpeech(transcript, phrase, { sleep })
			},
			...guidepup(readerOf, Client, { asked, last: () => phraseOf(last) })
		}
	});
	return {
		...exports,
		...{ asked, silences, slept, windows, console: console_ },
		commands: () => asked.map(([name]) => name),
		say: (event, phrase) => client.emit(event, phrase),
		/** When a command was last sent. */
		enteredAt: (name) => silences.findLast(([asked]) => asked === name)[2],
		clock
	};
}

export { TOP };
