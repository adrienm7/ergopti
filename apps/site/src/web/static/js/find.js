// apps/site/src/web/static/js/find.js

/**
 * ==============================================================================
 * MODULE: Entry Finder
 * DESCRIPTION:
 * Searches the lists of a page while the visitor types, in what is typed and
 * in what is written. The page's own tables are the data: nothing is loaded,
 * and they come back as they were once the field is empty.
 *
 * FEATURES & RATIONALE:
 * 1. The matches are copied to one short table instead of hiding rows of the
 *    lists: a letter costs the same with ten entries or a thousand.
 * 2. Case, accents and the kind of apostrophe do not matter, and an asterisk
 *    finds the ★ key, which few keyboards have.
 * 3. An entry whose abbreviation starts with the search comes first.
 * ==============================================================================
 */

const SHOWN = 20;

const finder = document.querySelector('.finder');
const field = finder.querySelector('input');
const status = finder.querySelector('[role=status]');
const results = finder.querySelector('table');
const lists = [...document.querySelectorAll('main details')];
const words = finder.dataset;
let index;

/** A text as it is compared. */
function plain(text) {
	return text
		.normalize('NFD')
		.replace(/\p{M}/gu, '')
		.replaceAll('’', "'")
		.replaceAll('*', '★')
		.toLowerCase();
}

/** Every row of the lists with its two compared texts, read once. */
function entries() {
	index ??= lists.flatMap((list) =>
		[...list.querySelectorAll('tbody tr')].map((row) => ({
			row,
			typed: plain(row.cells[0].textContent),
			written: plain(row.cells[1].textContent)
		}))
	);
	return index;
}

/** The entries that hold a search, the abbreviations it starts first. */
function matches(query) {
	const [first, rest] = [[], []];
	for (const entry of entries()) {
		if (entry.typed.startsWith(query)) first.push(entry);
		else if (entry.typed.includes(query) || entry.written.includes(query)) rest.push(entry);
	}
	return [...first, ...rest];
}

/** What the status says of a number of matches. */
function summary(count) {
	if (count === 0) return words.none;
	const text = count === 1 ? words.one : count > SHOWN ? words.first : words.other;
	return text.replace('#', count).replace('%', SHOWN);
}

function find() {
	const query = plain(field.value.trim());
	const found = query ? matches(query) : [];
	for (const list of lists) list.hidden = query !== '';
	results.hidden = found.length === 0;
	results.tBodies[0].replaceChildren(
		...found.slice(0, SHOWN).map(({ row }) => row.cloneNode(true))
	);
	status.textContent = query ? summary(found.length) : '';
}

// The rows are read when the visitor comes to the field, so the first letter does not wait.
field.addEventListener('focus', entries, { once: true });
field.addEventListener('input', find);
// A browser that restores the page restores the field too.
if (field.value) find();
