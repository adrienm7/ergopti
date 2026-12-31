// tools/test/test-remote-mirrors.cjs

/**
 * ==============================================================================
 * MODULE: Remote Contract Mirrors Test
 * DESCRIPTION:
 * Installed apps and pasted commands read repository folders over
 * raw.githubusercontent.com. This gate proves those reads keep working
 * through any folder move:
 * 1. every frozen path of manifest/paths.json `remote_contracts` holds the
 *    tracked files clients fetch (the folder itself or its generated mirror),
 *    byte-identical to the moved source;
 * 2. the registry folder installed apps read (layouts defaults
 *    `registry.folder_id`) and the corpus text folder are frozen paths;
 * 3. the Linux layout command the site tells users to paste fetches an
 *    install.sh that exists, and the two folders that script clones (named by
 *    the generated paths manifest it fetches first) are frozen paths holding
 *    the layouts and the installers it runs;
 * 4. the mirror generator pairs a moved contract with its
 *    frozen path and an unmoved one with nothing;
 * 5. moving every contract at once would still serve every file clients
 *    fetch today, at today's path;
 * 6. every path a contract folder used to have (its `former` entries) is
 *    frozen: a release shipped clients that read it there, so a move that
 *    records the old path without freezing it breaks them. The one exception
 *    is a path the contract lists as `dropped`: the maintainer chose to stop
 *    serving it (the registry mirrors, 2026-12-20).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { shared } = require('../lib/paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { mirrorPairs, mirrorFiles } = require('../build/mounts/build-remote-mirrors.cjs');

const ROOT = repoPaths.REPO_ROOT;
const tracked = gitPaths(ROOT, ['ls-files', '-z']);
const trackedSet = new Set(tracked);
const contracts = repoPaths.manifest.remote_contracts;
const frozenPaths = Object.values(contracts).flatMap((c) => c.frozen);
const holds = (folder) => tracked.some((f) => f.startsWith(`${folder}/`));

// 1. Every frozen path is served, and every mirror file matches its source.
for (const frozen of frozenPaths)
	assert.ok(holds(frozen), `${frozen} (a remote contract) holds no tracked file`);
for (const { source, mirror } of mirrorFiles(tracked)) {
	assert.ok(trackedSet.has(mirror), `${mirror} mirrors ${source} but is not tracked`);
	assert.ok(
		fs.readFileSync(path.join(ROOT, mirror)).equals(fs.readFileSync(path.join(ROOT, source))),
		`${mirror} differs from ${source}: run npm run gen`
	);
}

// 2. The folders installed apps download from are remote contracts: a frozen
// path, or the current path of a contract that moved (older apps then read
// its mirror at the frozen path).
const contractPaths = [...frozenPaths, ...Object.keys(contracts).map((id) => repoPaths.rel(id))];
const layoutDefaults = JSON.parse(
	fs.readFileSync(shared('layouts', 'data', 'defaults.json'), 'utf8')
);
const registryFolder = repoPaths.rel(layoutDefaults.registry.folder_id);
assert.ok(
	contractPaths.includes(registryFolder),
	`the registry folder ${registryFolder} is not a remote contract`
);
assert.ok(
	trackedSet.has(`${registryFolder}/index.json`),
	`${registryFolder}/index.json is not served`
);
// The hosts download a corpus text from the parent of the corpus folder at its
// public URL (analysis_data.js pins it as corpus/<file>; studio_corpus_text.lua,
// editor_window.ahk), so the corpus is served at corpus/ and named corpus.
const corpusEntry = repoPaths.manifest.public.find((entry) => entry.from === 'corpus');
assert.ok(corpusEntry, 'the public map serves no corpus entry');
assert.equal(corpusEntry.url, 'corpus', 'the site serves the corpus elsewhere than corpus/');
assert.ok(
	repoPaths.rel('corpus').endsWith('/corpus'),
	`the corpus folder ${repoPaths.rel('corpus')} is not named corpus`
);
assert.equal(
	layoutDefaults.studio.corpus_text_folder,
	undefined,
	'the corpus text folder comes from the paths manifest, not the layout defaults'
);

// 3. The pasted Linux layout command and the folder its script clones.
const page = fs.readFileSync(repoPaths.abs('site.lib', 'server', 'downloads.server.js'), 'utf8');
// The command spells the installer's folder through a manifest id.
const pasted =
	/raw\.githubusercontent\.com\/[^/]+\/[^/]+\/\$\{BRANCH\}\/\$\{repoPaths\.rel\('([\w.]+)'\)\}\/([^"'`\s]+)/.exec(
		page
	);
assert.ok(pasted, 'the download page names no raw install.sh URL');
const installer = `${repoPaths.rel(pasted[1])}/${pasted[2]}`;
assert.ok(
	trackedSet.has(installer),
	`the pasted command fetches ${installer}, which is not tracked`
);
assert.ok(
	frozenPaths.some((f) => installer.startsWith(`${f}/`)),
	`${installer} is pasted by users but sits in no remote contract`
);
// The script fetches the generated paths manifest first, then the two folders
// it names: both are frozen, and the installers it runs are served.
const script = fs.readFileSync(path.join(ROOT, installer), 'utf8');
// It asks for the file by its name, so every served copy must say the same.
const pathsEnv = /^PATHS_ENV_NAME="([^"/]+)"/m.exec(script);
assert.ok(pathsEnv, 'install.sh names the paths manifest it fetches');
const served = [...trackedSet].filter((file) => file.endsWith(`/_generated/${pathsEnv[1]}`));
assert.ok(served.length > 0, `install.sh fetches ${pathsEnv[1]}, which is not tracked`);
const settingsOf = (file) => fs.readFileSync(path.join(ROOT, file), 'utf8').replace(/^#.*\n/gm, '');
const pathsEnvText = settingsOf(served[0]);
for (const copy of served)
	assert.equal(settingsOf(copy), pathsEnvText, `${copy} and ${served[0]} name different folders`);
const pathOf = (name) => {
	assert.ok(script.includes(`\${${name}:?}`), `install.sh does not read ${name}`);
	const match = new RegExp(`^${name}="([^"]+)"$`, 'm').exec(pathsEnvText);
	assert.ok(match, `${pathsEnv[1]} names no ${name}`);
	return match[1];
};
const layoutsFolder = pathOf('P_ERGOPTI_LINUX');
const installerFolder = pathOf('P_ERGOPTI_LINUX_XKB_INSTALLATION');
for (const folder of [layoutsFolder, installerFolder])
	assert.ok(
		frozenPaths.includes(folder),
		`install.sh fetches ${folder}, which is not a remote contract`
	);
assert.ok(
	installer.startsWith(`${installerFolder}/`),
	`the pasted ${installer} is not the installer it runs`
);
for (const name of [...script.matchAll(/^SCRIPT_NAME_\w+="([^"]+)"/gm)].map((m) => m[1]))
	assert.ok(
		trackedSet.has(`${installerFolder}/${name}`),
		`install.sh runs ${installerFolder}/${name}, which is not served`
	);

// 4. Pairing: a moved contract mirrors to its frozen path, an unmoved one does not.
const fake = {
	schema: 1,
	roots: { shared: 'aa/shared', layouts: 'bb/layouts' },
	anchors: { reg: '{shared}/registry', old: '{layouts}/registry' },
	remote_contracts: {
		reg: { frozen: ['bb/layouts/registry'], until: 'D8' },
		old: { frozen: ['bb/layouts/registry'], until: 'D8' }
	}
};
assert.deepEqual(mirrorPairs(fake), [
	{ id: 'reg', source: 'aa/shared/registry', frozen: 'bb/layouts/registry' }
]);

// 6. Every former path of a contract is frozen. The dev prereleases read the
// registry at a path the manifest once missed: a move must never drop one.
/**
 * Lists the former paths of each remote contract that are not frozen.
 * @param {object} manifest A paths manifest.
 * @returns {string[]} One « id: path » line per unfrozen former path.
 */
function unfrozenFormerPaths(manifest) {
	const out = [];
	for (const [id, contract] of Object.entries(manifest.remote_contracts || {}))
		for (const old of [].concat((manifest.former || {})[id] || []))
			if (!contract.frozen.includes(old) && !(contract.dropped || []).includes(old))
				out.push(`${id}: ${old}`);
	return out;
}
assert.deepEqual(
	unfrozenFormerPaths(repoPaths.manifest),
	[],
	'a former path of a remote contract is not frozen: add it to its frozen list'
);
assert.deepEqual(
	unfrozenFormerPaths({
		remote_contracts: { reg: { frozen: ['old/a'], until: 'D8' } },
		former: { reg: ['old/a', 'old/b'] }
	}),
	['reg: old/b']
);
// A dropped former path is the maintainer's choice, not a lost contract.
assert.deepEqual(
	unfrozenFormerPaths({
		remote_contracts: { reg: { frozen: ['old/a'], dropped: ['old/b'], until: 'D8' } },
		former: { reg: ['old/a', 'old/b'] }
	}),
	[]
);

console.log(
	`remote mirrors: ok (${frozenPaths.length} frozen paths, ${mirrorFiles(tracked).length} mirror files)`
);
