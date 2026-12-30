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

/**
 * Loads the readers.
 * @param {function(string, object): (string|string[]|void)} says What the reader says of
 *   a command, given its name; it is said through the client's own event.
 * @param {{x?: function(string[]): string, starts?: function(): void}} [more] What
 *   xdotool answers, and what a start does.
 */
export function playedReaders(
	says,
	{ x = () => '7\n', starts = () => {}, inFocusMode = () => false } = {}
) {
	const asked = [];
	const windows = [];
	const console_ = fakeConsole();
	let now = 0;
	const sleep = async (ms) => {
		now += ms;
		await new Promise((resolve) => setImmediate(resolve));
	};
	class Client {
		emit() {}
	}
	Client.prototype.service = {
		DocumentPresenter: { runtimeGetters: { InFocusMode: { get: async () => inFocusMode() } } }
	};
	const client = new Client();
	let last = '';
	const command = (event, kind) => async (given, options) => {
		const name =
			kind === 'perform'
				? pathOf(given)
				: kind === 'press' || kind === 'type'
					? `${kind} ${given}`
					: kind;
		asked.push([name, options ?? given]);
		for (const phrase of [says(name) ?? []].flat()) {
			last = phrase;
			client.emit(event, phrase);
		}
	};
	const readerOf = (event) => ({
		start: async (options) => {
			asked.push(['start', options]);
			starts();
			client.emit(event, 'welcome');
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
		globals: { setTimeout: (job, ms) => void sleep(ms).then(job) },
		fakes: {
			child_process: {
				execFileSync(program, args, options) {
					windows.push([program, ...args, ...(options ? [options.encoding] : [])]);
					return args[0] === 'search' ? x(args) : '';
				}
			},
			'./transcript.cjs': {
				...transcripts,
				createTranscript: () => transcripts.createTranscript({ now: () => now, sleep }),
				pollSpeech: (transcript, phrase) => transcripts.pollSpeech(transcript, phrase, { sleep })
			},
			...guidepup(readerOf, Client, { asked, last: () => last })
		}
	});
	return {
		...exports,
		asked,
		windows,
		console: console_,
		commands: () => asked.map(([name]) => name),
		say: (event, phrase) => client.emit(event, phrase),
		clock: () => now
	};
}

export { TOP };
