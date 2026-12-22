// apps/site/src/web/lib/server/catalogue.server.js

/**
 * ==============================================================================
 * MODULE: Comparison Catalogue Reader
 * DESCRIPTION:
 * Turns the sourced facts of content/data/catalog into what the comparison
 * pages show: values, the version read and its date, every source, and the
 * positioning note of each entry. A null fact stays null: the page says that
 * no answer was found.
 * ==============================================================================
 */

import positioning from '../../content/data/catalog/positioning.json';
import { fillNames, translator } from '../i18n/index.js';

const { t } = translator();

/** Every source an entry's facts name, once each, in reading order. */
function sourcesOf(entry) {
	const found = new Set();
	const walk = (node) => {
		if (node === null || typeof node !== 'object') return;
		if (node.source_url) found.add(node.source_url);
		for (const child of Object.values(node)) walk(child);
	};
	walk(entry);
	return [...found];
}

/** The positioning note of an entry, product names filled; null when there is none. */
function noteOf(dataset, id) {
	const note = positioning.notes.find((n) => n.dataset === dataset && n.id === id);
	if (!note) return null;
	return {
		summary: fillNames(note.summary),
		better: note.they_do_better.map(fillNames),
		differ: note.we_differ.map(fillNames)
	};
}

/**
 * The entries of a catalogue file.
 * @param {string} dataset The dataset's name in positioning.json.
 * @param {object[]} entries Its entries.
 * @param {string} retrieved The day the file's pages were read.
 * @returns {object[]} What Catalogue.svelte shows, in alphabetical order.
 */
export function catalogueEntries(dataset, entries, retrieved) {
	return entries
		.map((entry) => ({
			id: entry.id,
			name: entry.name,
			systems: ((entry.os ?? entry.platform)?.value ?? []).map((os) => t(`compare.os.${os}`)),
			features: Object.fromEntries(
				Object.entries(entry.features ?? {}).map(([id, fact]) => [id, fact.value])
			),
			version: entry.latest_version?.value ?? null,
			released: entry.latest_version?.date ?? null,
			price: entry.price?.value ?? null,
			read: retrieved,
			note: noteOf(dataset, entry.id),
			sources: sourcesOf(entry)
		}))
		.sort((a, b) => a.name.localeCompare(b.name, 'en'));
}
