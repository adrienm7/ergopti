// common/ui/hotstring_editor/personal_file/host.js

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Host of the Page on a Phone
 * DESCRIPTION:
 * Answers the page as the program of a computer does, for a phone that only
 * reads and writes the file: `open` gives the page its hotstrings, `receive`
 * takes what it asks, and the rest goes to the phone as it is.
 *
 * FEATURES & RATIONALE:
 * 1. The phone writes only over the file this host read (`base`). When the
 *    keyboard added a hotstring meanwhile, it answers with the file as it is,
 *    and the save starts again with that addition.
 * 2. The page saves everything it shows. An addition it does not show yet would
 *    be deleted by its next save: the page gets it as soon as nothing waits.
 * 3. One save at a time, and only the newest of those that wait: each holds all.
 * ==============================================================================
 */

/* global PERSONAL_FILE */
// The page of the phones makes it, between its bridge and the phone.
// eslint-disable-next-line no-unused-vars
const PERSONAL_HOST = (() => {
	'use strict';

	/** The rows as the page wants them, each with the name it keeps while it is edited. */
	function rowsOf(model) {
		const origins = new Map();
		const sections = model.sections_order.map((name) => ({
			name,
			description: model.sections[name].description,
			entries: model.sections[name].entries.map((entry) => {
				const id = `row:${origins.size + 1}`;
				origins.set(id, { section: name, trigger: entry.trigger });
				return { ...entry, origin_id: id };
			})
		}));
		return { sections, origins };
	}

	/** What the page saves, each entry with where the file had it. */
	function modelOf(saved, origins) {
		const sections = {};
		for (const name of saved.sections_order)
			sections[name] = {
				...saved.sections[name],
				entries: saved.sections[name].entries.map(({ origin_id: id, ...entry }) =>
					origins.has(id) ? { ...entry, _origin: origins.get(id) } : entry
				)
			};
		return { ...saved, sections };
	}

	/** Where each row the page keeps stands once the file is written. */
	function placesOf(saved) {
		const places = new Map();
		for (const name of saved.sections_order)
			for (const { origin_id: id, trigger } of saved.sections[name].entries)
				if (id) places.set(id, { section: name, trigger });
		return places;
	}

	/** The host of one page. */
	class Host {
		/**
		 * @param {object} page - The page: `show(data)` and `refresh(data)` give it all it shows, `refuse()` says that
		 *   nothing was saved.
		 * @param {function(string, object): void} phone - Asks the phone. For 'save' ({base, text}) it answers `answer`.
		 */
		constructor(page, phone) {
			this.page = page;
			this.phone = phone;
			/** What the phone said when the page opened, besides the file. */
			this.settings = null;
			this.spellings = {};
			/** The file as the phone has it, and as the page shows it: they differ by what the keyboard added. */
			this.disk = null;
			this.shown = null;
			this.origins = new Map();
			/** The save the phone has not answered yet, and the newest of those that came since. */
			this.current = null;
			this.waiting = null;
		}

		data() {
			const { sections, origins } = rowsOf(PERSONAL_FILE.read(this.shown));
			this.origins = origins;
			return { ...this.settings, row_identity: true, sections };
		}

		/** Gives the page the file as it is, which its next save starts from. */
		refresh() {
			this.shown = this.disk;
			this.page.refresh(this.data());
		}

		/**
		 * The page opened.
		 * @param {object} opening - `text` is the file, or null when there is none; `spellings` the names of the keys, as
		 *   PERSONAL_FILE.write wants them; the rest goes to the page.
		 * @returns {boolean} False when the file is no TOML: it cannot be edited.
		 */
		open({ text, spellings, ...settings }) {
			if (!PERSONAL_FILE.read(text)) return false;
			Object.assign(this, { settings, spellings, disk: text, shown: text });
			Object.assign(this, { current: null, waiting: null });
			this.page.show(this.data());
			return true;
		}

		/** Nothing of this save can be kept: the page shows what the file says, if it says something. */
		refuse() {
			Object.assign(this, { current: null, waiting: null });
			this.page.refuse();
			if (PERSONAL_FILE.read(this.disk)) this.refresh();
		}

		/** The newest save the page asked for. */
		newest(sent) {
			const next = this.waiting ?? sent;
			this.waiting = null;
			return next;
		}

		save(saved) {
			const { disk, shown, spellings } = this;
			const mine = modelOf(saved, this.origins);
			const model = shown === disk ? mine : PERSONAL_FILE.joined(shown, disk, mine);
			if (!model) return this.refuse();
			const { text } = PERSONAL_FILE.write(disk, model, spellings);
			// What the page knows of it, should it save again before it is told of the additions.
			const own = model === mine ? text : PERSONAL_FILE.write(disk, mine, spellings).text;
			if (text === undefined || own === undefined) return this.refuse();
			this.current = { saved, text, own };
			return this.phone('save', { base: disk, text });
		}

		/**
		 * The phone answered a save.
		 * @param {{saved: boolean, now: (string|null|undefined)}} result - `now` is the file when it was no longer `base`.
		 */
		answer({ saved, now }) {
			if (!saved && now === undefined) return this.refuse();
			const { saved: sent, text, own } = this.current;
			if (!saved) {
				this.disk = now;
				return this.save(this.newest(sent));
			}
			Object.assign(this, { disk: text, shown: own, origins: placesOf(sent), current: null });
			if (this.waiting) return this.save(this.newest());
			return own === text ? undefined : this.refresh();
		}

		receive(action, sent) {
			if (action !== 'save') return this.phone(action, sent);
			if (this.current) this.waiting = sent;
			else this.save(sent);
			return undefined;
		}
	}

	return { make: (page, phone) => new Host(page, phone) };
})();
