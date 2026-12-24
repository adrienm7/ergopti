// apps/site/src/web/lib/server/learn-sequences.server.js

/**
 * ==============================================================================
 * MODULE: Learn Sequences
 * DESCRIPTION:
 * The demos that show something happening rather than a layout: keys pressed in
 * order and what they write, a key held for a time, a layer under the letters,
 * the names one key has on each system, one key in three file formats, and how
 * a speed is worked out.
 *
 * FEATURES & RATIONALE:
 * 1. Expansions come from the shipped catalogue, delays from the app's own
 *    default and key codes from the table the drivers read.
 * 2. A timeline is a list of lines of text with a bar beside each: without
 *    its style, or read aloud, it still says when each key goes down and up.
 * ==============================================================================
 */

import products from '#manifest/products.json' with { type: 'json' };
import { hotstring, requiredValue } from './data.server.js';
import { readJson, repoPaths } from './driver-files.server.js';
import {
	ARROW,
	drawKeyboard,
	escape,
	figure,
	keycap,
	layoutOf,
	table,
	tinted
} from './learn-keyboards.server.js';

/** The delay after which a pressed key counts as held, in milliseconds. */
const HOLD_DELAY = requiredValue(
	`tap_hold.${products.products.app.current.slug}.default_activation_ms`
);
/** How far a timeline goes past its last event, so that the mark of the delay stands clear. */
const TIMELINE_MARGIN = 1.15;
/** The characters a typing test counts as one word. */
const WORD_LENGTH = 5;
const SECONDS_PER_MINUTE = 60;
/** How much of the accent the keys of a layer take. */
const LAYER_TINT = 40;

const keysHtml = (keys) =>
	`<kbd class="keys">${keys.map((key) => `<kbd>${escape(key)}</kbd>`).join('')}</kbd>`;

/** Keys to press, one row per example, with what they write. */
function steps({ rows = [], hotstrings = [] }, { t }) {
	const shipped = hotstrings.map((trigger) => {
		const { keys, output } = hotstring(trigger);
		return { keys, writes: output };
	});
	const body = [...rows, ...shipped]
		.map(({ keys, writes }) => `<tr><td>${keysHtml(keys)}</td><td>${escape(writes)}</td></tr>`)
		.join('');
	const titles = ['press', 'writes'].map((name) => escape(t(`learn.demos.steps.${name}`)));
	const heads = titles.map((title) => `<th scope="col">${title}</th>`).join('');
	const table = `<table class="steps"><thead><tr>${heads}</tr></thead><tbody>${body}</tbody></table>`;
	return `<div class="scroll" role="group" tabindex="0" aria-label="${titles.join(', ')}">${table}</div>\n`;
}

/** Keys going down and up beside the delay that tells a tap from a hold. */
function timeline({ cases }, { t }) {
	return cases
		.map(({ presses, result }) => {
			const end = Math.max(HOLD_DELAY, ...presses.map(({ up }) => up)) * TIMELINE_MARGIN;
			const share = (time) => `${((time / end) * 100).toFixed(1)}%`;
			const lines = presses.map(({ key, down, up }) => {
				const words = t('learn.demos.timeline.press', { key, down, up });
				return `<li><span>${escape(words)}</span><span class="bar" aria-hidden="true" style="--from:${share(down)};--to:${share(up)};--limit:${share(HOLD_DELAY)}"></span></li>`;
			});
			return `<figure class="timeline"><ol>${lines.join('')}</ol><figcaption>${escape(t('learn.demos.timeline.caption', { delay: HOLD_DELAY, result }))}</figcaption></figure>\n`;
		})
		.join('');
}

/**
 * A layer over a layout: the keys that change show what they do. The list of them is
 * the drawing's name, for a reader who does not see it.
 */
function overlay({ layout, legends, keep = false, caption }, { id }) {
	const legend = (code) => legends[code] ?? (keep ? keycap(layout, code) : undefined);
	const keys = Object.fromEntries(
		Object.keys(legends).map((code) => [code, { style: tinted(LAYER_TINT) }])
	);
	const list = Object.entries(legends)
		.map(([code, text]) => `${keycap(layout, code)}${ARROW}${text}`)
		.join(', ');
	return figure(
		drawKeyboard({ id, layout, keys, legend }),
		`${layoutOf(layout).name}: ${list}`,
		caption
	);
}

/** What one physical key is called on each system. */
function codes({ code, layouts }, { t }) {
	const { keys } = readJson(
		repoPaths.abs('ergoptia.shared', 'layouts', 'data', 'mac_keycodes.json')
	);
	const key = keys.find((entry) => entry.code === code);
	if (!key) throw new Error(`learn: no key code for ${code}`);
	return table(
		t('learn.demos.codes.caption', { key: keycap(layouts[0], code) }),
		[t('learn.demos.codes.where'), t('learn.demos.codes.name')],
		[
			[t('learn.demos.codes.windows'), key.ahk],
			[t('learn.demos.codes.macos'), String(key.mac)],
			[t('learn.demos.codes.linux'), key.xkb],
			...layouts.map((layout) => [
				t('learn.demos.codes.typed', { layout: layoutOf(layout).name }),
				keycap(layout, code)
			])
		]
	);
}

/** The same key in several layout files. */
function files({ sources, only }, { t }) {
	return sources
		.filter(({ format }) => !only || only === format)
		.map(
			({ format, text }) =>
				`<figure><figcaption>${escape(t(`learn.demos.files.${format}`))}</figcaption><pre><code>${escape(text)}</code></pre></figure>\n`
		)
		.join('');
}

/** A typing speed worked out step by step. */
function speed({ characters, seconds }, { t, number }) {
	// The clock starts on the first character, so that one takes no time.
	const timed = characters - 1;
	const decimals = { maximumFractionDigits: 1, minimumFractionDigits: 1 };
	const perSecond = timed / seconds;
	return table(
		t('learn.demos.speed.caption', { characters, seconds }),
		[t('learn.demos.speed.step'), t('learn.demos.speed.value')],
		[
			[t('learn.demos.speed.timed'), number(timed)],
			[t('learn.demos.speed.per_second'), number(perSecond, decimals)],
			[
				t('learn.demos.speed.words', { length: WORD_LENGTH }),
				number((perSecond * SECONDS_PER_MINUTE) / WORD_LENGTH, decimals)
			]
		]
	);
}

/** Each kind of drawing, by the name demo-drawings.json gives it. */
export const SEQUENCES = Object.freeze({ steps, timeline, overlay, codes, files, speed });
