// apps/site/src/web/static/js/find.js

/**
 * ==============================================================================
 * MODULE: Entry Finder
 * DESCRIPTION:
 * Searches the lists of a page while the visitor types, in what is typed and
 * in what is written. On the page of a list, its own tables are the data, and they
 * come back as they were once the field is empty; elsewhere the page names the
 * file of every entry, fetched when the visitor comes to the field.
 *
 * FEATURES & RATIONALE:
 * 1. The matches go to one short table instead of hiding rows of the
 *    lists: a letter costs the same with ten entries or a thousand.
 * 2. Case, accents and the kind of apostrophe do not matter, and an asterisk
 *    finds the ★ key, which few keyboards have.
 * 3. An entry whose abbreviation starts with the search comes first.
 * 4. A row of the page may lead somewhere: its link comes with it to the results. It may
 *    also hold words to be found by that it does not show (data-find).
 * ==============================================================================
 */

const SHOWN = 20;

const finder = document.querySelector('.finder');
const field = finder.querySelector('input');
const status = finder.querySelector('[role=status]');
const results = finder.querySelector('table');
const words = finder.dataset;
const lists = words.source ? [] : [...document.querySelectorAll('main details')];
let index;
// Each search takes the next number; an answer to an older one is dropped.
let latest = 0;

/** A text as it is compared. */
function plain(text) {
	return text
		.normalize('NFD')
		.replace(/\p{M}/gu, '')
		.replaceAll('’', "'")
		.replaceAll('*', '★')
		.toLowerCase();
}

/** The entries as [typed, written]: the file the page names, or its own tables. */
async function cells() {
	if (!words.source) {
		const rows = lists.flatMap((list) => [...list.querySelectorAll('tbody tr')]);
		return rows.map((row) =>
			Object.assign(
				[...row.cells].map((cell) => cell.textContent),
				{ href: row.cells[0].firstElementChild?.href, more: row.dataset?.find ?? '' }
			)
		);
	}
	const answer = await fetch(words.source);
	if (!answer.ok) throw new Error(`${answer.url}: ${answer.status}`);
	return answer.json();
}

/** Every entry with its two compared texts, read once. */
function entries() {
	index ??= cells()
		.then((rows) =>
			rows.map((row) => ({
				row,
				typed: plain(row[0]),
				written: plain(`${row[1]} ${row.more ?? ''}`)
			}))
		)
		.catch((error) => {
			// The next letter asks for the file again.
			index = undefined;
			throw error;
		});
	return index;
}

/** The entries that hold a search, the abbreviations it starts first. */
function matches(all, query) {
	const [first, rest] = [[], []];
	for (const entry of all) {
		if (entry.typed.startsWith(query)) first.push(entry);
		else if (entry.typed.includes(query) || entry.written.includes(query)) rest.push(entry);
	}
	return [...first, ...rest];
}

/** A row of the results. */
function drawn({ row: entry }) {
	const [typed, written] = entry;
	const row = document.createElement('tr');
	const first = row.insertCell();
	if (entry.href) {
		const link = first.appendChild(document.createElement('a'));
		link.href = entry.href;
		link.textContent = typed;
	} else if (words.plain) first.textContent = typed;
	else first.appendChild(document.createElement('code')).textContent = typed;
	row.insertCell().textContent = written;
	return row;
}

/** What the status says of a number of matches. */
function summary(count) {
	if (count === 0) return words.none;
	const text = count === 1 ? words.one : count > SHOWN ? words.first : words.other;
	return text.replace('#', count).replace('%', SHOWN);
}

async function find() {
	const search = ++latest;
	const query = plain(field.value.trim());
	try {
		const found = query ? matches(await entries(), query) : [];
		// The visitor typed on meanwhile: the next search shows its own.
		if (search !== latest) return;
		for (const list of lists) list.hidden = query !== '';
		results.hidden = found.length === 0;
		results.tBodies[0].replaceChildren(...found.slice(0, SHOWN).map(drawn));
		status.textContent = query ? summary(found.length) : '';
	} catch (error) {
		console.error('[find] The list did not come:', error);
		// A newer search has its own answer on the page.
		if (search === latest) status.textContent = words.failed;
	}
}

// The entries are read when the visitor comes to the field, so the first letter does not wait.
// A failure here is not said: the first letter asks again, and says its own.
field.addEventListener('focus', () => entries().catch(() => {}), { once: true });
field.addEventListener('input', find);
finder.querySelector('ul').addEventListener('click', ({ target }) => {
	if (!target.matches('button')) return;
	field.value = target.textContent;
	find();
});
// A browser that restores the page restores the field too.
if (field.value) find();
