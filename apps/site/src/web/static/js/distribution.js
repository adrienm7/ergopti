// apps/site/src/web/static/js/distribution.js

/**
 * ==============================================================================
 * MODULE: Linux Distribution
 * DESCRIPTION:
 * The one question of the Linux page. The distribution chosen leaves its way to
 * install the app alone on the page, is said to a screen reader, and is kept in
 * this browser for the next visit. The head's script has already shown the way
 * of a kept or named distribution; this one only sets the list to it.
 * ==============================================================================
 */

const KEY = 'ergopti-distribution';
const ARM = /^arm/;

const root = document.documentElement;
const list = document.querySelector('.distribution select');
const status = document.querySelector('.distribution + [role=status]');

list.value = root.dataset.distribution ?? '';

list.addEventListener('change', () => {
	root.dataset.distribution = list.value;
	status.textContent = list.value
		? status.dataset.shown.replace('%', list.selectedOptions[0].textContent)
		: '';
	try {
		if (list.value) localStorage.setItem(KEY, list.value);
		else localStorage.removeItem(KEY);
	} catch {
		// Storage refused: the choice holds on this page.
	}
});

// Chromium hides the processor of a Linux computer from its name, and tells it when asked.
const hints = await navigator.userAgentData?.getHighEntropyValues?.(['architecture']);
if (root.dataset.system === 'linux' && ARM.test(hints?.architecture ?? ''))
	root.dataset.system = 'arm';
