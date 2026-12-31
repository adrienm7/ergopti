// tools/test/mutation/tools/maintainer-moves/lib/package-world.js

/**
 * ==============================================================================
 * MODULE: Throwaway Repository Of A Package Move
 * DESCRIPTION:
 * A small application with one feature, a prepared move of it into a package,
 * and fakes of the generators and ratchets move-to-package.cjs ends with.
 * ==============================================================================
 */

import repoPaths from '../../../../../lib/repo-paths.cjs';
import { json, manifestOf, repository } from './repo.js';

const APP = repoPaths.rel(repoPaths.APP_ID);
const SHARED = repoPaths.rel('ergoptia.shared');
const ENGINE = repoPaths.rel('ergoptia.windows', 'feature/engine');
const PREPARED = repoPaths.rel('tools.maintainer', 'package-moves/feat');
const PACKAGES = repoPaths.rel('packages');
const PKG = `${PACKAGES}/feature`;
/** The code folder inside a package, which move.json writes {src}. */
const CODE = 'src';
const LINT = repoPaths.rel('tools.lint');
const DOCS = repoPaths.rel('docs');
const TOOLS = repoPaths.rel('tools');
const BUILD = repoPaths.rel('tools.build');
const TESTS = repoPaths.rel('tools.test');
const GUIDE = `${DOCS}/guide.md`;
const QUIET = `${DOCS}/quiet.md`;
const PLANNED = `${repoPaths.rel('docs.plans')}/p.md`;
const COVERAGE = `${repoPaths.rel('docs.tooling')}/f-field-report-coverage.md`;
const READER = `${TESTS}/reader.cjs`;
const COMPETITORS = repoPaths.rel('tools.lib', 'site/competitors/competitors.cjs');
const FORM = repoPaths.rel('github', 'ISSUE_TEMPLATE/contributor_task.yml');

/** The paths manifest of the world. */
function manifest(extra = {}) {
	const made = manifestOf({
		roots: { [repoPaths.APP_ID]: APP, updater: 'updater' },
		rest: { history: ['history/**'], ...extra }
	});
	made.anchors = { 'ergoptia.shared': '{ergoptia}/src/common' };
	return made;
}

/** The prepared move, with fields replaced or removed (`undefined`). */
function move(fields = {}) {
	return {
		id: 'feature',
		dir: PKG,
		module: {
			description: 'A feature.',
			entry: '{src}/windows/engine/x.ahk',
			test: 'none',
			platforms: ['windows'],
			where: 'menu'
		},
		changelog: 'Moved into its package.',
		internal: "No one's choice.",
		moves: [
			{ from: '{ergoptia.shared}/feature/data', to: 'catalog/common' },
			{ from: '{ergoptia}/src/windows/feature/engine', to: '{src}/windows/engine' },
			{ from: '{ergoptia.shared}/feature/gen', to: '_generated', generated: true }
		],
		edits: [
			{
				file: '{tools.test}/reader.cjs',
				replace: [['@{ergoptia.shared}/feature/data/a.json', `${PKG}/catalog/common/a.json`]]
			}
		],
		...fields
	};
}

const README = '# feature\n\nWhat it is.\n\n## Purpose\n\nWhy.\n';
const FRENCH =
	'# feature\n\n<!-- translates: 0 -->\n\nLe rôle.\n\n## Rôle\n\n<!-- translates: 0 -->\n\nPourquoi.\n';

/** The tracked files of the world. */
function files({ moved = move(), more = {} } = {}) {
	return {
		'.prettierrc': '{ "useTabs": true, "singleQuote": true }\n',
		'.gitignore': 'node_modules/\n*.tmp\n',
		'.prettierignore': '# Package mounts: copies\n**/common/old/\n',
		[FORM]:
			'body:\n  - attributes:\n      label: Module\n      options:\n        - corpus\n        - zeta\n',
		'manifest/products.json': json({
			schema: 1,
			reverse_dns: { current: 'fr.x', target: 'fr.x', former: [] },
			products: { app: { current: { display: 'X', slug: 'x' }, target: {}, former: [] } },
			literal_holders: { include: [`${ENGINE}/x.ahk`, 'kept.md'], exclude: [] }
		}),
		'manifest/formats.json': json({ schema: 1, formats: [] }),
		'manifest/format-shapes.json': '{}\n',
		[`${SHARED}/core/text/data/identifiers.json`]: json({
			app: { name: 'x' },
			bundle_ids: {},
			service_labels: {},
			hosts: { github: 'git.test' }
		}),
		'updater/data/defaults.json': json({ github: { owner: 'o', repo: 'r' } }),
		'package.json': json({
			name: 'world',
			version: '0.0.0',
			private: true,
			workspaces: [`${PACKAGES}/*`],
			scripts: { 'sync:agent-skills': `node ${TOOLS}/agents/sync.cjs` }
		}),
		[`${SHARED}/feature/data/a.json`]: '{ "schema_version": 2 }\n',
		[`${SHARED}/feature/data/NOTES.md`]:
			'See [other](../../other.md) and [a](a.json) in `common/feature/data/NOTES.md`.\n',
		[`${SHARED}/other.md`]: 'Other.\n',
		[`${SHARED}/feature/gen/list_data.lua`]: 'return {}\n',
		[`${ENGINE}/x.ahk`]: '; engine\n',
		[GUIDE]: `Read ${ENGINE}/x.ahk now.\n`,
		[QUIET]: '*  untouched  *\n',
		[PLANNED]: `${ENGINE}/x.ahk\n`,
		[COVERAGE]: `${ENGINE}/x.ahk\n`,
		'history/h.md': `${ENGINE}/x.ahk\n`,
		'CHANGELOG.md': `${ENGINE}/x.ahk\n`,
		'.claude/skills/s.md': `${ENGINE}/x.ahk\n`,
		'kept.txt': `${ENGINE}/x.ahk\n`,
		'kept.md': 'Nothing to say.\n',
		[READER]: `read('${SHARED}/feature/data/a.json');\n`,
		[`${LINT}/baselines/name-baseline.json`]: json({ files: { [`${ENGINE}/x.ahk`]: 1 } }),
		[`${LINT}/baselines/note-baseline.json`]: json({ files: { 'kept.md': 1 } }),
		[`${LINT}/baselines/hex-literal-baseline.json`]: json({ files: { [`${ENGINE}/x.ahk`]: 1 } }),
		[COMPETITORS]: 'const INTERNAL_MODULES = Object.freeze({\n\tcorpus: 1\n});\n',
		[`${PREPARED}/move.json`]: json(moved),
		[`${PREPARED}/README.md`]: README,
		[`${PREPARED}/README.fr.md`]: FRENCH,
		[`${PREPARED}/competitors.json`]: '{}\n',
		[`${PREPARED}/competitors.fr.json`]: '{}\n',
		...more
	};
}

/** A script appending its name and arguments to `calls.tmp`, which Git ignores. */
const logs = (name, more = '') =>
	`require('fs').appendFileSync('calls.tmp',${JSON.stringify(name)}+' '+process.argv.slice(2).join(' ')+'\\n');${more}`;

/** The fake generators, ratchets and gates, each able to fail or do more. */
const fakes = (more = {}) => ({
	[repoPaths.rel('tools.codegen', 'repository/codegen-competitors-readme.cjs')]: logs(
		'codegen',
		more.codegen
	),
	[`${BUILD}/generators/gen-all.cjs`]: logs(
		'gen',
		"require('fs').writeFileSync('gen-out.txt','g');" + (more.gen ?? '')
	),
	[`${BUILD}/generators/generators.cjs`]: `exports.allOutputs=()=>${JSON.stringify(more.outputs ?? ['gen-out.txt'])};`,
	[`${TOOLS}/agents/sync.cjs`]: logs(
		'sync',
		"require('fs').mkdirSync('.claude/skills',{recursive:true});"
	),
	[`${TESTS}/test-repo-path-literals.cjs`]: logs('paths', more.paths),
	[`${TESTS}/test-product-name-literals.cjs`]: logs('names'),
	[`${TESTS}/test-format-versions.cjs`]: logs('formats')
});

/** The mount builder and the module it writes the mounts' roots with. */
const MOUNT_BUILDER = ['mounts/build-module-mounts.cjs', 'mounts/build-module-roots.cjs'];

/**
 * The repository of one test, with the real mount builder.
 * @param {import('node:test').TestContext} t
 * @param {{moved?: object, more?: object, fake?: object, extra?: object, drop?: string[]}} [options]
 *   `drop` removes files of the world; `extra` adds manifest fields.
 */
function world(t, { moved, more, fake, extra, drop = [] } = {}) {
	const tracked = files({ moved, more });
	for (const file of drop) delete tracked[file];
	const repo = repository(t, {
		files: tracked,
		manifest: manifest(extra),
		untracked: fakes(fake)
	});
	for (const script of MOUNT_BUILDER) repo.copy(`${BUILD}/${script}`);
	return repo;
}

export {
	APP,
	CODE,
	COMPETITORS,
	COVERAGE,
	ENGINE,
	FORM,
	GUIDE,
	LINT,
	PKG,
	PLANNED,
	PREPARED,
	QUIET,
	READER,
	SHARED,
	move,
	world
};
