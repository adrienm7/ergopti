// tools/codegen/repository/codegen-commit-scopes.cjs

/**
 * ==============================================================================
 * MODULE: Commit Scope Projections Generator
 * DESCRIPTION:
 * Projects the closed commit scope list (the commit-scopes library) into
 * the files editors and commitlint read, so they offer the same scopes the
 * commit-msg hook accepts:
 * 1. .commitlintrc.json: scope-enum and the kebab-case rule;
 * 2. .vscode/settings.json: conventionalCommits.scopes, the dropdown of the
 *    Conventional Commits extension (the rest of the file is kept);
 * 3. .zed/snippets/git-commit.json: a snippet whose scope placeholder is a
 *    choice list. Zed reads snippets from its user folder only, so CONTRIBUTING
 *    tells Zed users to link this file there.
 *
 * FEATURES & RATIONALE:
 * Each projection is compared by content, not bytes, by the gate
 * (test-commit-scopes.cjs), so the formatter may lay the JSON out.
 *
 * USAGE:  npm run gen:commit-scopes
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { deriveScopes } = require('../../lib/modules/commit-scopes.cjs');

/** The projections, repository-relative. */
const OUTPUTS = Object.freeze({
	commitlint: '.commitlintrc.json',
	vscode: '.vscode/settings.json',
	zed: '.zed/snippets/git-commit.json'
});

/** The commit types of the repository (commit-and-push skill). */
const TYPES = Object.freeze(['feat', 'fix', 'perf', 'refactor', 'style', 'docs', 'test', 'chore']);

/**
 * Renders every projection as parsed JSON.
 * @param {{scopes: string[], maxScopes: number}} list The scope list.
 * @param {object} vscodeSettings The current VS Code settings.
 * @returns {Record<keyof typeof OUTPUTS, object>} The projections.
 */
function render(list, vscodeSettings) {
	return {
		commitlint: {
			rules: {
				'type-enum': [2, 'always', [...TYPES]],
				'scope-enum': [2, 'always', list.scopes],
				'scope-case': [2, 'always', 'kebab-case']
			}
		},
		vscode: { ...vscodeSettings, 'conventionalCommits.scopes': list.scopes },
		zed: {
			'Conventional Commit subject': {
				prefix: 'cc',
				body: `\${1|${TYPES.join(',')}|}(\${2|${list.scopes.join(',')}|}): \${3:subject}`,
				description: `A commit subject with a scope of the closed list (up to ${list.maxScopes}, comma-separated, alphabetical).`
			}
		}
	};
}

/**
 * Reads a JSON file of the checkout.
 * @param {string} rel Repository-relative path.
 * @returns {object | null} Its content, or null when absent.
 */
function readJson(rel) {
	const file = path.join(repoPaths.REPO_ROOT, rel);
	return fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : null;
}

/**
 * Renders the projections from the current checkout.
 * @returns {ReturnType<typeof render>} The projections.
 */
function renderCurrent() {
	return render(deriveScopes(), readJson(OUTPUTS.vscode) || {});
}

/**
 * Writes the projections whose content changed.
 * @returns {void}
 */
function main() {
	const rendered = renderCurrent();
	for (const [key, rel] of Object.entries(OUTPUTS)) {
		if (JSON.stringify(readJson(rel)) === JSON.stringify(rendered[key])) continue;
		const file = path.join(repoPaths.REPO_ROOT, rel);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, `${JSON.stringify(rendered[key], null, '\t')}\n`, 'utf8');
		console.log(`wrote ${rel}`);
	}
}

if (require.main === module) main();

module.exports = { OUTPUTS, TYPES, render, renderCurrent, readJson };
