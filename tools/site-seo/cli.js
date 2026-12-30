// tools/site-seo/cli.js

/**
 * ==============================================================================
 * MODULE: Site SEO Command Line
 * DESCRIPTION:
 * Entry point of the post-build SEO steps, for the site build and the deploy
 * workflow.
 *
 * USAGE:
 *   node {tools}/site-seo/cli.js generate <out> [--base=/dev] [--releases=file.json] [--csp]
 *   node {tools}/site-seo/cli.js gate <out> [--base=/dev]
 *   node {tools}/site-seo/cli.js budget <out> [--base=/dev]
 *   node {tools}/site-seo/cli.js indexnow --current=<sitemap.xml> --previous=<sitemap.xml>|none [--dry-run]
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import repoPaths from '../lib/repo-paths.cjs';
import { loadConfig } from './lib/config.js';
import { runBrowserBudget } from './lib/browser-budget.js';
import { runGate } from './lib/gate.js';
import { generate } from './lib/generate.js';
import { changedUrls, submitIndexNow } from './lib/indexnow.js';
import { readSite } from './lib/site-pages.js';

function parseArguments(argv) {
	const positional = [];
	const flags = {};
	for (const argument of argv) {
		const match = /^--([a-z-]+)(?:=(.*))?$/.exec(argument);
		if (match) flags[match[1]] = match[2] ?? true;
		else positional.push(argument);
	}
	return { positional, flags };
}

function baseOf(flags) {
	const base = flags.base ?? '';
	if (base !== '' && !/^\/[a-z0-9-]+$/.test(base))
		throw new Error(`--base must be "" or "/name", not "${base}"`);
	return base;
}

/** Runs the command: its exit code when it is not a success. */
async function main() {
	const [command, ...rest] = process.argv.slice(2);
	const { positional, flags } = parseArguments(rest);
	const config = loadConfig();
	if (command === 'generate') {
		const root = path.resolve(positional[0] ?? 'build');
		const releases =
			typeof flags.releases === 'string' ? JSON.parse(fs.readFileSync(flags.releases)) : null;
		await generate(config, root, {
			base: baseOf(flags),
			releases,
			csp: flags.csp === true,
			log: console.log
		});
		return;
	}
	if (command === 'gate') {
		const root = path.resolve(positional[0] ?? 'build');
		const site = readSite(config, root, { base: baseOf(flags) });
		const findings = runGate(config, site, root);
		for (const finding of findings)
			console.log(`  FAIL ${finding.page} [${finding.rule}] ${finding.message}`);
		const indexable = site.pages.filter((page) => page.indexable).length;
		console.log(
			findings.length
				? `site-seo gate: ${findings.length} finding(s) over ${site.pages.length} pages (${indexable} indexable).`
				: `site-seo gate: OK, ${site.pages.length} pages (${indexable} indexable).`
		);
		return findings.length ? 1 : 0;
	}
	if (command === 'budget') {
		const root = path.resolve(positional[0] ?? 'build');
		const base = baseOf(flags);
		const site = readSite(config, root, { base });
		const { findings, notes } = await runBrowserBudget(config, site, root, {
			base,
			log: console.log
		});
		for (const note of notes) console.log(`  TARGET ${note.page} [${note.rule}] ${note.message}`);
		for (const finding of findings)
			console.log(`  FAIL ${finding.page} [${finding.rule}] ${finding.message}`);
		console.log(
			findings.length
				? `site-seo budget: ${findings.length} finding(s); ${notes.length} target(s) missed.`
				: `site-seo budget: OK; ${notes.length} target(s) missed.`
		);
		return findings.length ? 1 : 0;
	}
	if (command === 'indexnow') {
		if (typeof flags.current !== 'string')
			throw new Error('indexnow needs --current=<sitemap.xml>');
		// The first production deploy has no previous sitemap and says so with
		// --previous=none; a named file that is missing is an error.
		if (typeof flags.previous !== 'string')
			throw new Error('indexnow needs --previous=<sitemap.xml> or --previous=none');
		const previous = flags.previous === 'none' ? null : fs.readFileSync(flags.previous, 'utf8');
		const urls = changedUrls(previous, fs.readFileSync(flags.current, 'utf8'));
		console.log(
			`site-seo IndexNow: ${urls.length} new or changed URL(s)${previous === null ? ' (no previous sitemap: all URLs)' : ''}.`
		);
		for (const url of urls) console.log(`  ${url}`);
		if (flags['dry-run'] === true || urls.length === 0) return;
		const status = await submitIndexNow(config, urls);
		console.log(`site-seo IndexNow: accepted (${status}).`);
		return;
	}
	console.error(
		`usage: node ${repoPaths.rel('tools', 'site-seo', 'cli.js')} generate|gate|budget|indexnow …`
	);
	return 2;
}

main().then(
	(code) => process.exit(code),
	(error) => {
		console.error(`site-seo: ${error.message}`);
		process.exit(1);
	}
);
