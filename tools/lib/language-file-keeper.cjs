// tools/lib/language-file-keeper.cjs

/**
 * ==============================================================================
 * MODULE: What A Phone Keeps Of The Language Files
 * DESCRIPTION:
 * The rules both phone keyboards apply to the files of their languages: which
 * come, which leave, which serve meanwhile, when to look for newer ones and on
 * which network. It is the reference of the shared cases, which each keyboard
 * replays in its own language; no phone runs this file.
 *
 * FEATURES & RATIONALE:
 * 1. A file leaves only once the one that replaces it is there, whole: whatever
 *    is cut, altered or refused, the words of yesterday still serve.
 * 2. Only files named as language-file-catalog.cjs names them are ever removed, so what the user
 *    taught the keyboard is out of reach.
 * 3. What an application carries is a catalog like any other: it counts only when it
 *    is newer than the one held, so an application never brings back older words.
 * 4. One transfer at a time, the look at the catalog included: two updates asked
 *    at once are one, and no file is written by two hands.
 * ==============================================================================
 */

'use strict';

const Catalog = require('./language-file-catalog.cjs');

/**
 * What the user needs now, in the order it comes: « words.fr », « words.en », « hotstrings.fr »…
 * @param {object} policy language_files.json.
 * @param {string[]|Record<string, string[]>} languages Those the user chose, for every kind or for each: the words of a
 *   language are turned off without the hotstrings of that language, which have switches of their own.
 */
function wantedSlots(policy, languages) {
	return Object.entries(policy.kinds).flatMap(([kind, { by_language: each }]) => {
		const chosen = Array.isArray(languages) ? languages : (languages[kind] ?? []);
		return (each ? chosen : [Catalog.ALL]).map((language) => Catalog.slotOf({ kind, language }));
	});
}

/**
 * What to do with the files of a phone.
 * @param {object} policy language_files.json.
 * @param {object|null} catalog The catalog last accepted.
 * @param {string[]} held The names of the files on the phone, whole.
 * @param {string[]|Record<string, string[]>} languages The languages the user chose, as wantedSlots() takes them.
 * @param {object[]} inside The entries of the files the application carries; none in a light one.
 * @returns {{take: object[], fetch: object[], remove: string[], serve: Record<string,string>, lacks: Record<string,string>}}
 * The entries to copy from the application, those to download, the files to delete, the file each need is served by, and what no file can
 * be downloaded for: « not_published », or « needs_app » when only a newer application reads it.
 */
function plan(policy, catalog, held, languages, inside = []) {
	const listed = catalog ? catalog.files : [];
	const mine = held
		.map((name) => ({ name, ...Catalog.readName(name) }))
		.filter(({ kind }) => kind !== undefined)
		.sort((a, b) => (a.name < b.name ? -1 : 1));
	const wanted = wantedSlots(policy, languages);
	const remove = mine
		.filter((file) => !wanted.includes(Catalog.slotOf(file)))
		.map(({ name }) => name);
	const [take, fetch, serve, lacks] = [[], [], {}, {}];
	for (const slot of wanted) {
		const offers = listed.filter((entry) => Catalog.slotOf(entry) === slot);
		const target = offers.find((entry) => Catalog.isKnown(policy, entry));
		const own = mine.filter((file) => Catalog.slotOf(file) === slot);
		if (target && own.some(({ name }) => name === target.file)) {
			serve[slot] = target.file;
			remove.push(...own.map(({ name }) => name).filter((name) => name !== target.file));
			continue;
		}
		const old = own.find((file) => Catalog.isKnown(policy, file));
		if (old) serve[slot] = old.name;
		const carried = inside.find(
			(entry) => Catalog.slotOf(entry) === slot && Catalog.isKnown(policy, entry)
		);
		// Older words of the application serve too, when the phone has none and the newest are still to come.
		const isTarget = carried !== undefined && carried.file === target?.file;
		if (isTarget || (carried && !old)) take.push(carried);
		if (isTarget) continue;
		if (target) fetch.push(target);
		else if (catalog) lacks[slot] = offers.length ? 'needs_app' : 'not_published';
	}
	return { take, fetch, remove, serve, lacks };
}

/** Whether what came is the file of the catalog: « whole », or what is wrong with it. */
function judge(entry, bytes) {
	if (bytes.length < entry.bytes) return 'cut';
	if (bytes.length > entry.bytes) return 'too_long';
	return Catalog.digestOf(bytes) === entry.sha256 ? 'whole' : 'altered';
}

/**
 * How long until the next look at the catalog.
 * @param {object} policy language_files.json.
 * @param {{now: number, looked: number|null, tried: number|null, failures: number}} state In seconds:
 * the last look that succeeded, the last one tried, and how many failed since. « automatic » is the switch
 * of the user, and « held » whether the phone has a catalog.
 * @returns {number|null} Seconds; 0 when it is time, null for never.
 */
function waitBeforeLook({ look }, { now, looked, tried, failures, automatic, held }) {
	// Without a catalog no language has any words: it is needed as they are, switched off or not.
	if (!held) return 0;
	if (!automatic) return null;
	const from = failures > 0 ? tried : looked;
	// Never yet, or a clock set back since: a date to come would silence the keyboard for years.
	if (from === null || from > now) return 0;
	const wait =
		failures > 0
			? look.retry_seconds[Math.min(failures, look.retry_seconds.length) - 1]
			: look.every_seconds;
	return Math.max(0, from + wait - now);
}

/**
 * Whether a transfer may use the network there is.
 * @param {{asked: boolean, saving: boolean, metered: boolean, serves: boolean}} state Whether the user
 * asked for it by hand, whether the phone spares data, whether this network is paid by what goes
 * through it, and whether an earlier file serves meanwhile.
 * @returns {boolean} A first file comes at once, a newer one waits for a network that costs nothing.
 */
const mayTransfer = ({ asked, saving, metered, serves }) =>
	asked || (!saving && !(metered && serves));

/** The files of one phone, through what happens to them. */
class Keeper {
	constructor(policy, key, languages) {
		this.policy = policy;
		this.key = key;
		this.languages = languages;
		this.catalog = null;
		this.held = [];
		/** The entries of the files the application carries. */
		this.inside = [];
		/** Whether the application carries its files: it then asks the network for nothing. */
		this.isComplete = false;
		/** What is on its way: « catalog », or the entry of a file. */
		this.running = null;
		/** The files that did not come: the others go before them. */
		this.failed = new Set();
	}

	plan() {
		return plan(this.policy, this.catalog, this.held, this.languages, this.inside);
	}

	/** Deletes what no longer serves. */
	tidy() {
		const { remove } = this.plan();
		this.held = this.held.filter((name) => !remove.includes(name));
	}

	/**
	 * Opens an application, just installed or as before.
	 * @param {Buffer|null} text The catalog it carries, null for a light one.
	 * @param {string[]} names The files it carries: all of those of the catalog, or some languages.
	 * @returns {string} What its catalog is worth, or « light ».
	 */
	install(text, names) {
		this.running = null;
		this.inside = [];
		// Even one whose own catalog is refused: what is wrong with it is mended by the next application.
		this.isComplete = text !== null;
		if (text === null) return 'light';
		// Its own files are listed by its own catalog, even once a newer one is known.
		const { verdict, catalog } = Catalog.open(this.policy, text, this.key, 0);
		if (!catalog) return verdict;
		this.inside = catalog.files.filter(({ file }) => names.includes(file));
		const known = this.catalog?.sequence ?? 0;
		if (catalog.sequence > known) this.catalog = catalog;
		this.tidy();
		return catalog.sequence > known ? 'newer' : 'kept';
	}

	choose(languages) {
		this.languages = languages;
		this.tidy();
		return 'chosen';
	}

	/** The files that may be downloaded on this network, in order. */
	allowed(network) {
		if (this.isComplete) return [];
		const { fetch, serve } = this.plan();
		return fetch.filter((entry) =>
			mayTransfer({ ...network, serves: Object.hasOwn(serve, Catalog.slotOf(entry)) })
		);
	}

	/**
	 * Starts to look at the catalog, to copy the next file from the application (« carried ») or to download
	 * one (« file »): its name, « busy » or « nothing ».
	 * @param {string} what
	 * @param {{asked: boolean, saving: boolean, metered: boolean}} network The network there is, for a download.
	 */
	begin(what, network) {
		if (this.running) return 'busy';
		if (what === 'catalog') {
			if (this.isComplete) return 'nothing';
			this.running = 'catalog';
		} else {
			const next = what === 'carried' ? this.plan().take : this.allowed(network);
			// One file that never comes must not hold back the others: it waits until each was tried.
			if (next.every(({ file }) => this.failed.has(file))) this.failed.clear();
			this.running = next.find(({ file }) => !this.failed.has(file)) ?? null;
		}
		if (!this.running) return 'nothing';
		return this.running.file ?? this.running;
	}

	/**
	 * Ends what was running.
	 * @param {Buffer|string} came The bytes, or why none could be kept: « dropped », « full », « refused ».
	 * @returns {string} What became of it.
	 */
	end(came) {
		const { running } = this;
		this.running = null;
		const verdict = this.ended(running, came);
		if (running !== 'catalog' && !['whole', 'unwanted'].includes(verdict))
			this.failed.add(running.file);
		return verdict;
	}

	/** What became of what came. */
	ended(running, came) {
		if (typeof came === 'string') return came;
		if (running === 'catalog') {
			const { verdict, catalog } = Catalog.open(
				this.policy,
				came,
				this.key,
				this.catalog?.sequence ?? 0
			);
			if (catalog) this.catalog = catalog;
			this.tidy();
			return verdict;
		}
		const verdict = judge(running, came);
		if (verdict !== 'whole') return verdict;
		// The user may have changed their mind while it came.
		if (!wantedSlots(this.policy, this.languages).includes(Catalog.slotOf(running)))
			return 'unwanted';
		this.held.push(running.file);
		this.tidy();
		return verdict;
	}

	/** The phone stopped the keyboard: what was on its way is lost, what was whole stays. */
	restart() {
		this.running = null;
		return 'restarted';
	}
}

module.exports = { Keeper, judge, mayTransfer, plan, waitBeforeLook };
