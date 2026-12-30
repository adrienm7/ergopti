// apps/site/src/web/static/js/site.js

/**
 * ==============================================================================
 * MODULE: Site Preferences
 * DESCRIPTION:
 * The one script every new page has: it keeps the theme chosen in the footer,
 * runs the reading settings and the search of the header, and sends the anchors of the former
 * one-page site to the page that holds them. The pages are complete without it.
 *
 * FEATURES & RATIONALE:
 * 1. The kept look is already on the page (lib/js/earlyPreferences.js, inline
 *    in the head); this file only shows it in the controls and changes it.
 * 2. The reading settings have one owner, a11y_prefs.js, which the tools and
 *    the app's windows use too. It is loaded when the visitor has settings or
 *    opens them.
 * 3. The search opens over the page, and its own script loads at that moment.
 *    Its button stays a link to the search page, for a browser without a script.
 * 4. A browser that refuses storage still gets the look on this page, and the
 *    settings say so.
 * ==============================================================================
 */

const root = document.documentElement;
const themes = document.querySelector('.themes');
const dialog = document.querySelector('.settings');
const form = dialog.querySelector('form');
const status = dialog.querySelector('[role=status]');
const { theme: THEME_KEY } = themes.dataset;
const {
	owner: OWNER,
	prefix: PREFIX,
	storage: READING_KEY,
	refused,
	missing,
	former
} = dialog.dataset;

// ========================
// ========================
// ======= 1/ Theme =======
// ========================
// ========================

/** The kept theme, or none where storage is refused. */
function keptTheme() {
	try {
		return localStorage.getItem(THEME_KEY);
	} catch {
		return null;
	}
}

/** Put a theme on the page and in the footer's choice. */
function showTheme(theme) {
	const choice = themes.querySelector(`[value="${theme}"]`) ?? themes.querySelector('input');
	choice.checked = true;
	if (choice === themes.querySelector('input')) delete root.dataset.theme;
	else root.dataset.theme = theme;
}

themes.addEventListener('change', ({ target }) => {
	showTheme(target.value);
	try {
		localStorage.setItem(THEME_KEY, target.value);
	} catch {
		// Refused storage: the choice holds for this page, as without a script.
	}
});

// ===================================
// ===================================
// ======= 2/ Reading settings =======
// ===================================
// ===================================

let owner;

/** a11y_prefs.js, loaded once; loading it applies the kept settings. */
function preferences() {
	owner ??= new Promise((resolve, reject) => {
		const script = document.createElement('script');
		script.src = OWNER;
		script.onload = () => resolve(window.ErgoptiA11yPrefs);
		script.onerror = () => {
			// The next use asks for the script again.
			script.remove();
			owner = undefined;
			reject(new Error(`The reading settings did not load: ${OWNER}`));
		};
		document.head.append(script);
	});
	return owner;
}

/** Say that the reading settings did not load. */
function fail(error) {
	console.error(error);
	status.textContent = missing;
}

/** Show the settings in the form: a box is ticked by its own value, a list starts at its first. */
function fill(settings) {
	for (const field of form.elements) {
		if (!field.name) continue;
		if (field.type === 'checkbox') field.checked = settings[field.name] === field.value;
		else field.value = settings[field.name] ?? field.options[0].value;
	}
}

/** Apply and keep settings, and say when the browser refuses to keep them. */
async function keep(settings) {
	try {
		const prefs = await preferences();
		status.textContent = prefs.save(settings) ? '' : refused;
	} catch (error) {
		fail(error);
	}
}

document.querySelector('.settings-button').addEventListener('click', async () => {
	status.textContent = '';
	// Open at once: the first time, the settings come a request later.
	dialog.showModal();
	try {
		fill((await preferences()).read());
	} catch (error) {
		fail(error);
	}
});
form.addEventListener('change', () => keep(Object.fromEntries(new FormData(form))));
form.addEventListener('reset', () => keep({}));

// =================================
// =================================
// ======= 3/ Language list =======
// =================================
// =================================

const languages = document.querySelector('.language');

// The browser opens the list, but closes it only from its own button.
document.addEventListener('pointerdown', ({ target }) => {
	if (!languages.contains(target)) languages.open = false;
});
languages.addEventListener('focusout', ({ relatedTarget }) => {
	if (relatedTarget && !languages.contains(relatedTarget)) languages.open = false;
});
languages.addEventListener('keydown', ({ key }) => {
	if (key !== 'Escape' || !languages.open) return;
	languages.open = false;
	languages.querySelector('summary').focus();
});

// =========================
// =========================
// ======= 4/ Search =======
// =========================
// =========================

const searchLink = document.querySelector('.search-button');
// The search page has none: it is the search.
const searchDialog = document.querySelector('.search-dialog');

/** Open the search over the page; its script comes the first time. */
async function openSearch() {
	if (searchDialog.open) return;
	searchDialog.showModal();
	searchDialog.querySelector('input').focus();
	try {
		await import('./search.js');
	} catch (error) {
		console.error('[search] Its script did not load:', error);
		searchDialog.querySelector('[role=status]').textContent =
			searchDialog.querySelector('search').dataset.failed;
	}
}

if (searchDialog) {
	searchLink.setAttribute('aria-haspopup', 'dialog');
	searchLink.setAttribute('aria-keyshortcuts', 'Control+K Meta+K');
	searchLink.addEventListener('click', (event) => {
		// With a key held, a link opens elsewhere: that is the visitor's choice.
		if (event.ctrlKey || event.metaKey || event.shiftKey) return;
		event.preventDefault();
		openSearch();
	});
	searchDialog.querySelector('.search-close').addEventListener('click', () => searchDialog.close());
	searchDialog.addEventListener('keydown', (event) => {
		// In a search field, some browsers empty the field first and close at the next press.
		if (event.key !== 'Escape') return;
		event.preventDefault();
		searchDialog.close();
	});
	document.addEventListener('keydown', (event) => {
		const { ctrlKey, metaKey, altKey, shiftKey, key } = event;
		if (ctrlKey === metaKey || altKey || shiftKey || key.toLowerCase() !== 'k') return;
		// Another dialog is open, or a tool of the page has taken the key.
		if (event.defaultPrevented || dialog.open) return;
		event.preventDefault();
		openSearch();
	});
}

// ==============================
// ==============================
// ======= 5/ Page opened =======
// ==============================
// ==============================

/** Read the kept look again: another page or tab may have changed it. */
function restore() {
	showTheme(keptTheme());
	if (root.getAttributeNames().some((name) => name.startsWith(PREFIX))) preferences().catch(fail);
}

/** The anchor of the address, or none when it is written in a way no anchor is (/#%). */
function visitedAnchor() {
	try {
		return decodeURIComponent(location.hash.slice(1));
	} catch (error) {
		if (error instanceof URIError) return '';
		throw error;
	}
}

// The former home page held the whole site: its anchors now live on another page.
const anchor = visitedAnchor();
const leaving = Boolean(former && anchor && !document.getElementById(anchor));
if (leaving) location.replace(former + location.hash);
// A page on its way out asks for nothing more: its requests would be cut, and reported as errors.
else restore();

// Entrances are a welcome, not content: they come once the page is idle, if at all.
const stillness = matchMedia('(prefers-reduced-motion: reduce)');
if (!leaving && !stillness.matches && !root.dataset.a11yMotion)
	(window.requestIdleCallback ?? setTimeout)(() => import('./motion.js'));

addEventListener('storage', ({ key }) => {
	// A tool in the page keeps things of its own; no key says that all of them went.
	if (key === THEME_KEY || key === null) showTheme(keptTheme());
	if (key === READING_KEY || key === null) preferences().catch(fail);
});
// The browser's Back button brings a page back as it was left.
addEventListener('pageshow', async ({ persisted }) => {
	if (!persisted) return;
	showTheme(keptTheme());
	try {
		const prefs = await preferences();
		prefs.apply(prefs.read());
	} catch (error) {
		fail(error);
	}
});
