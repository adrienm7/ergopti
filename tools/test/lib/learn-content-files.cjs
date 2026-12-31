// tools/test/lib/learn-content-files.cjs

/**
 * ==============================================================================
 * MODULE: Learn Content Files
 * DESCRIPTION:
 * Reads the site's Learn folder for its gate (test-site-learn-content.cjs): the
 * Markdown files, and the names they may refer to.
 *
 * FEATURES & RATIONALE:
 * 1. A name is known from the registry or the folder that owns it, never listed
 *    here, so a page, a figure or a layout added there is accepted at once.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const repoPaths = require('../../lib/repo-paths.cjs');
const { measuredLayouts } = require('../../codegen/site/codegen-site-layout-metrics.cjs');
const { KINDS } = require('./learn-content-check.cjs');

const ROOT = path.join(repoPaths.REPO_ROOT, repoPaths.rel('site.learn'));

/** The articles nobody has tried yet, which the site does not read. */
const DRAFTS = 'drafts';
/** The name and the description of a language's glossary. */
const GLOSSARY_SET = 'glossary-set.json';

/** Reads one JSON registry of the content folder. */
function readJson(name) {
	return JSON.parse(fs.readFileSync(path.join(ROOT, name), 'utf8'));
}

/** Every content file of the folder, grouped for the checks. */
function collect() {
	const files = [];
	for (const locale of fs.readdirSync(ROOT, { withFileTypes: true })) {
		if (!locale.isDirectory()) continue;
		if (locale.name !== DRAFTS)
			assert.deepEqual(
				fs.readdirSync(path.join(ROOT, locale.name)).sort(),
				[...Object.keys(KINDS), GLOSSARY_SET].sort(),
				`${locale.name}: one folder per kind of page and no second collection of articles`
			);
		for (const kind of Object.keys(KINDS)) {
			const folder = path.join(ROOT, locale.name, kind);
			if (!fs.existsSync(folder)) continue;
			for (const name of fs.readdirSync(folder).sort()) {
				const full = path.join(folder, name);
				assert.ok(name.endsWith('.md'), `${full} is not a Markdown file`);
				files.push({
					kind,
					locale: locale.name,
					name,
					text: fs.readFileSync(full, 'utf8').replace(/\r\n/g, '\n')
				});
			}
		}
	}
	return files;
}

/**
 * Reads a repository file by its repository-relative path.
 * @param {string} rel The path.
 * @returns {string|null} Its text, or null when it is not a file of the repository.
 */
function readRepoFile(rel) {
	const full = path.resolve(repoPaths.REPO_ROOT, rel);
	if (
		!full.startsWith(repoPaths.REPO_ROOT + path.sep) ||
		!fs.existsSync(full) ||
		!fs.statSync(full).isFile()
	)
		return null;
	return fs.readFileSync(full, 'utf8');
}

/** The planned slugs of planned.json as sets, per content folder. */
function plannedSets(planned) {
	return Object.fromEntries(Object.keys(KINDS).map((kind) => [kind, new Set(planned[kind] ?? [])]));
}

/** The registries and slugs one locale's files are checked against. */
function knownFor(files, locale, today) {
	const slugs = Object.fromEntries(Object.keys(KINDS).map((kind) => [kind, new Set()]));
	for (const file of files)
		if (file.locale === locale) slugs[file.kind].add(file.name.replace(/\.md$/, ''));
	const pages = new Set(Object.keys(readJson('pages.json')).filter((key) => !key.startsWith('$')));
	const demos = new Set(Object.keys(readJson('demos.json')).filter((key) => !key.startsWith('$')));
	const shownFiles = new Set(
		Object.entries(readJson('files.json'))
			// A file that is gone is no file an article may show.
			.filter(
				([key, file]) => !key.startsWith('$') && readRepoFile(repoPaths.expand(file)) !== null
			)
			.map(([key]) => key)
	);
	const figures = new Map(
		Object.entries(readJson('figures.json'))
			.filter(([key]) => !key.startsWith('$'))
			.map(([key, { options }]) => [key, options])
	);
	const dataKeys = new Set(Object.keys(readJson('data-keys.json').keys));
	const planned = readJson('planned.json');
	const selection = JSON.parse(
		fs.readFileSync(
			repoPaths.abs('site', 'content/data/catalog/layout_metrics_selection.json'),
			'utf8'
		)
	);
	const measured = {
		measured: new Set(measuredLayouts(selection)),
		languages: new Set(selection.corpora.map((id) => id.split('_')[0]))
	};
	const written = { slugs, planned: plannedSets(planned) };
	return {
		...written,
		...measured,
		pages,
		demos,
		shownFiles,
		figures,
		dataKeys,
		today,
		readRepoFile
	};
}

module.exports = Object.freeze({ ROOT, collect, knownFor, plannedSets, readJson });
