// apps/site/src/web/static/js/variables.js

/**
 * ==============================================================================
 * MODULE: Template Try-out
 * DESCRIPTION:
 * Runs the app's own template engine on what the visitor writes, with the real
 * date and time and the engine's sample values for the rest: the page reads
 * neither the clipboard nor anything else of the visitor.
 *
 * FEATURES & RATIONALE:
 * 1. The engine, its registry and its previews are the files of the app's
 *    editor, loaded once the page is idle: they are classic scripts.
 * 2. A template that is not complete shows the engine's own refusal.
 * ==============================================================================
 */

const MS_PER_SECOND = 1000;
// The key names of a preview; the visitor's system changes nothing else of it.
const SYSTEM = 'windows';

const tryOut = document.querySelector('.template');
const field = tryOut.querySelector('textarea');
const output = tryOut.querySelector('output');
const { owner, failed } = tryOut.dataset;
const refusals = JSON.parse(tryOut.dataset.refusals);
/** The days and the months in the page's language, as the app names them in the user's. */
const names = JSON.parse(tryOut.dataset.names);
/** The engine's scripts, in the order the app's editor loads them. */
const files = JSON.parse(tryOut.dataset.scripts);

/** One of the app's scripts, run in the page. */
function load(file) {
	return new Promise((resolve, reject) => {
		const script = document.createElement('script');
		script.src = `${owner}/${file}`;
		// Dynamic scripts run as they come; these run in their order.
		script.async = false;
		script.onload = resolve;
		script.onerror = () => reject(new Error(`${script.src} did not load`));
		document.head.append(script);
	});
}

/** The app's previews, with the present time and new random values in its samples. */
function previews() {
	/* global HOTSTRING_TEMPLATE_REGISTRY, HOTSTRING_TEMPLATE, HOTSTRING_TEMPLATE_PICKER */
	const now = new Date();
	const preview = {
		...HOTSTRING_TEMPLATE_REGISTRY.preview,
		now: {
			year: now.getFullYear(),
			month: now.getMonth() + 1,
			day: now.getDate(),
			hour: now.getHours(),
			min: now.getMinutes(),
			sec: now.getSeconds()
		},
		timestamp: Math.floor(now.getTime() / MS_PER_SECOND),
		uuid: crypto.randomUUID?.() ?? HOTSTRING_TEMPLATE_REGISTRY.preview.uuid,
		random_offset: crypto.getRandomValues(new Uint32Array(1))[0]
	};
	const registry = { ...HOTSTRING_TEMPLATE_REGISTRY, preview, english_names: names };
	return HOTSTRING_TEMPLATE_PICKER.create(registry, HOTSTRING_TEMPLATE.create(registry));
}

/** Show what the app would type, or why it refuses. */
function show() {
	const picker = previews();
	const checked = picker.validate(field.value, SYSTEM);
	const shown = checked.ok ? picker.previewOf(field.value, SYSTEM) : checked;
	output.textContent = shown.ok
		? shown.text
		: picker.describeRefusal(shown, (key) => refusals[key]);
}

/** Load the app's files, then follow the field. */
async function start() {
	try {
		await Promise.all(files.map(load));
		show();
		field.addEventListener('input', show);
	} catch (error) {
		console.error('[variables] The engine did not start:', error);
		output.textContent = failed;
	}
}

if (window.requestIdleCallback) requestIdleCallback(start);
else addEventListener('load', start);
