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
 * 2. A file that not every release carries says whether this one does: its button
 *    then downloads it, or says that it is not published and leads nowhere.
 * 3. When GitHub does not answer (offline, blocked, too many requests), each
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

/** A button whose file is in no release yet says so, and is no longer a link. */
function withdraw(button) {
	button.textContent = button.dataset.missing;
	button.removeAttribute('href');
}

/** Give each button the first of its files the release has. */
function fill(assets) {
	for (const button of document.querySelectorAll('[data-files]')) {
		const file = button.dataset.files
			.split(' ')
			.map((ending) => assets.find(({ name }) => name.endsWith(ending)))
			.find(Boolean);
		if (!file) {
			if (button.dataset.missing) withdraw(button);
			continue;
		}
		if (button.dataset.found) button.textContent = button.dataset.found;
		button.href = file.browser_download_url;
		const size = document.createElement('span');
		size.className = 'size';
		size.textContent = inWords(file.size);
		button.append(' ', size);
	}
}

try {
	const response = await fetch(release, { headers: { accept: 'application/vnd.github+json' } });
	if (response.ok) fill((await response.json()).assets);
} catch {
	// No answer: the links work as they are.
}
