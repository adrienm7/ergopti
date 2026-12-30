// apps/site/src/web/static/js/downloads.js

/**
 * ==============================================================================
 * MODULE: Download Sizes
 * DESCRIPTION:
 * Adds to each download button the size of its file, read from the latest
 * release on GitHub, so a size is never typed and never out of date.
 *
 * FEATURES & RATIONALE:
 * 1. A button lists how the names of the files it accepts end, the preferred
 *    first: the macOS app has had two names, and its link then opens the file.
 * 2. A file the stable release does not carry is looked for in the newest releases,
 *    prereleases included, where the page names them: the development site
 *    does, the site itself offers stable files alone. When none has it, its
 *    button says so and leads nowhere.
 * 3. A second choice, « pending », stays unseen until its file is found.
 * 4. When GitHub does not answer (offline, blocked, too many requests), each
 *    button keeps the working link the page came with, without a size.
 * ==============================================================================
 */

const BYTES_PER_MB = 1e6;
const BYTES_PER_KB = 1e3;

const list = document.querySelector('[data-release]');
const { release, locale } = list.dataset;

/** A size in the unit that reads best, in the page's language. */
function inWords(bytes) {
	const small = bytes < BYTES_PER_MB;
	return new Intl.NumberFormat(locale, {
		maximumFractionDigits: small ? 0 : 1,
		style: 'unit',
		unit: small ? 'kilobyte' : 'megabyte'
	}).format(bytes / (small ? BYTES_PER_KB : BYTES_PER_MB));
}

/** What GitHub answers at an address, or nothing when it refuses. */
async function ask(address) {
	const response = await fetch(address, { headers: { accept: 'application/vnd.github+json' } });
	return response.ok ? response.json() : null;
}

/** The first of its files a button finds in a release. */
function fileOf(button, assets) {
	return button.dataset.files
		.split(' ')
		.map((ending) => assets.find(({ name }) => name.endsWith(ending)))
		.find(Boolean);
}

/** A button whose file is in no release yet says so, and is no longer a link. */
function withdraw(button) {
	button.textContent = button.dataset.missing;
	button.removeAttribute('href');
}

/** Lead a button to its file, with its size. */
function give(button, file) {
	if (button.dataset.found) button.textContent = button.dataset.found;
	delete button.dataset.pending;
	button.href = file.browser_download_url;
	const size = document.createElement('span');
	size.className = 'size';
	size.textContent = inWords(file.size);
	button.append(' ', size);
}

/** Look for the files the stable release lacks, from the newest release back. */
async function search(buttons) {
	const releases = await ask(buttons[0].dataset.releases);
	if (!releases) return;
	for (const button of buttons) {
		const file = releases.map(({ assets }) => fileOf(button, assets)).find(Boolean);
		if (file) give(button, file);
		else if (button.dataset.missing) withdraw(button);
	}
}

/** Give each button the first of its files the release has, before any search for the others. */
async function fill(assets) {
	const lacking = [];
	for (const button of document.querySelectorAll('[data-files]')) {
		const file = fileOf(button, assets);
		if (file) give(button, file);
		else if (button.dataset.releases) lacking.push(button);
		else if (button.dataset.missing) withdraw(button);
	}
	if (lacking.length > 0) await search(lacking);
}

try {
	const stable = await ask(release);
	if (stable) await fill(stable.assets);
} catch {
	// No answer: the links work as they are.
}
