// tools/codegen/repository/codegen-workflow-path-filters.cjs

/**
 * ==============================================================================
 * MODULE: Workflow Path Filters Codegen
 * DESCRIPTION:
 * Expands tools/ci/scope/workflow-path-filters.json, whose entries are templates
 * over manifest/paths.json ids, into the marked `paths:` blocks of the
 * workflows. Each block sits between
 *   # BEGIN GENERATED path filter: <name>
 *   # END GENERATED path filter: <name>
 * and may appear more than once (push and pull_request share one list).
 *
 * WHY THIS EXISTS:
 * `on.*.paths` cannot read `env`, so the paths environment step
 * (tools/ci/runner/paths-env.cjs) cannot reach it; a folder move regenerates these
 * blocks instead of editing YAML by hand.
 *
 * USAGE:  node tools/codegen/repository/codegen-workflow-path-filters.cjs
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const paths = require('../../lib/repo-paths.cjs');

const SPEC_REL = paths.rel('tools.ci', 'scope/workflow-path-filters.json');

/** The workflow files this generator rewrites, repository-relative. */
function outputs(spec = readSpec()) {
	return Object.keys(spec)
		.filter((k) => !k.startsWith('_'))
		.map((file) => paths.rel('github.workflows', file));
}

function readSpec() {
	return JSON.parse(fs.readFileSync(path.join(paths.REPO_ROOT, SPEC_REL), 'utf8'));
}

/**
 * Rewrites every marked block of one workflow text.
 * @param {string} text Workflow YAML.
 * @param {Record<string,string[]>} filters Filter name to templates.
 * @param {string} file For error messages.
 * @returns {string} The rewritten text.
 */
function rewrite(text, filters, file) {
	const lines = text.split('\n');
	const out = [];
	const seen = new Set();
	for (let i = 0; i < lines.length; i++) {
		const begin = /^(\s*)# BEGIN GENERATED path filter: (\S+)\s*$/.exec(lines[i]);
		out.push(lines[i]);
		if (!begin) continue;
		const [, indent, name] = begin;
		if (!Object.hasOwn(filters, name)) throw new Error(`${file}: unknown path filter "${name}".`);
		const endIndex = lines.findIndex(
			(l, j) => j > i && l.trim() === `# END GENERATED path filter: ${name}`
		);
		if (endIndex < 0) throw new Error(`${file}: path filter "${name}" has no END marker.`);
		for (const template of filters[name]) out.push(`${indent}- '${paths.expand(template)}'`);
		out.push(lines[endIndex]);
		seen.add(name);
		i = endIndex;
	}
	for (const name of Object.keys(filters))
		if (!seen.has(name)) throw new Error(`${file}: path filter "${name}" has no marked block.`);
	return out.join('\n');
}

function main() {
	const spec = readSpec();
	for (const [file, filters] of Object.entries(spec)) {
		if (file.startsWith('_')) continue;
		const abs = path.join(paths.REPO_ROOT, paths.rel('github.workflows', file));
		const before = fs.readFileSync(abs, 'utf8');
		const after = rewrite(before, filters, file);
		if (after !== before) {
			fs.writeFileSync(abs, after, 'utf8');
			console.log(`wrote ${paths.rel('github.workflows', file)}`);
		}
	}
}

if (require.main === module) main();

module.exports = { outputs, rewrite };
