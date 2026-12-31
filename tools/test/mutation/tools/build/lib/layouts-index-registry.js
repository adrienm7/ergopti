// tools/test/mutation/tools/build/lib/layouts-index-registry.js

/**
 * ==============================================================================
 * MODULE: Layout Registry Index Fixtures
 * DESCRIPTION:
 * The temporary registry folders the index tests build: the valid records of a
 * layout, the loaded tool over them and the refusal check.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { stringify } from 'smol-toml';
import paths from '../../../../../lib/paths.cjs';
import repoPaths from '../../../../../lib/repo-paths.cjs';
import { loadBuildTool, tableFs } from './load-build-tool.cjs';

const MAX_BYTES = 1000;
// A name with a backslash: the command prints it as a path with slashes.
const INDEX_FILE = 'in\\dex.json';
const KEYLAYOUT =
	'<keyboard name="Demo layout"><layouts><modifierMap id="m"><keyMapSet id="s"><keyMap index="0">';

const sha256 = (content) => createHash('sha256').update(content).digest('hex');

/** The text of a valid meta.toml, with some keys replaced or (undefined) removed. */
function meta(changes = {}) {
	const table = {
		name: 'Demo',
		family: 'demo',
		version: '1.2.3',
		author: 'Someone',
		licence: 'MIT',
		homepage: 'https://example.org/',
		languages: ['fr', 'en'],
		variants: [],
		source_url: 'https://example.org/demo',
		platforms: ['windows', 'linux'],
		keycode_convention: 'iso',
		...changes
	};
	for (const key of Object.keys(table)) if (table[key] === undefined) delete table[key];
	return stringify(table);
}

/** The text of a valid manifest.toml, with some keys of [extension] replaced or removed. */
function manifest(id, changes = {}) {
	const extension = { id, name: 'Pack', version: '2.0.0', ...changes };
	for (const key of Object.keys(extension)) if (extension[key] === undefined) delete extension[key];
	return stringify({ extension });
}

/** The three files of a valid layout, with some replaced or (undefined) removed. */
function layout(id, files = {}) {
	return {
		'meta.toml': meta(),
		'manifest.toml': manifest(id),
		[`${id}.keylayout`]: KEYLAYOUT,
		...files
	};
}

/**
 * A temporary registry, removed after the test.
 * @param {object} t The test's context.
 * @param {Object<string, Object<string, string>>} layouts Id → file → content.
 * @returns {{root: string, load: function(string[]=): object, table: object}} The folder
 *   and the tool loaded on it, with the file system it gets.
 */
function registry(t, layouts) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'layouts-index-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const [id, files] of Object.entries(layouts)) {
		fs.mkdirSync(path.join(root, id));
		for (const [file, content] of Object.entries(files)) {
			if (content === undefined) continue;
			fs.mkdirSync(path.dirname(path.join(root, id, file)), { recursive: true });
			fs.writeFileSync(path.join(root, id, file), content);
		}
	}
	const defaults = {
		registry: {
			folder_id: 'fixture.registry',
			index_file: INDEX_FILE,
			max_file_bytes: MAX_BYTES
		},
		composer: { id: 'composed' }
	};
	const reference = repoPaths.abs(
		'editor',
		'src',
		'common',
		'layout_composer',
		'reference_layouts.js'
	);
	const table = tableFs(
		{
			[paths.shared('layouts', 'data', 'defaults.json')]: JSON.stringify(defaults),
			// The file's name is part of what it declares: an error in it must name it.
			[reference]:
				'const LAYOUT_COMPOSER_REFERENCE = { reference_a: 1, ' +
				`[new Error().stack.includes(${JSON.stringify(reference)}) ? 'named' : 'unnamed']: 1 };`
		},
		root
	);
	// The manifest of a repository whose registry is this folder.
	const manifestPaths = {
		...repoPaths,
		abs: (id, ...parts) =>
			id === 'fixture.registry' ? path.join(root, ...parts) : repoPaths.abs(id, ...parts)
	};
	const modules = { '../../lib/repo-paths.cjs': manifestPaths };
	return {
		root,
		table,
		load: (argv) =>
			loadBuildTool('generators/build-layouts-index.cjs', { fs: table, modules, argv })
	};
}

/** Asserts the whole list of problems a registry has, « ROOT » standing for its folder. */
function refuses(t, layouts, problems, prepare = () => {}) {
	const { root, load } = registry(t, layouts);
	prepare(root);
	assert.throws(
		() => load().exports.buildIndex(root),
		(error) => {
			const message = error.message.replaceAll(root, 'ROOT');
			assert.equal(message, `Invalid layout registry:\n  ${problems.join('\n  ')}`);
			return true;
		}
	);
}

export { MAX_BYTES, INDEX_FILE, KEYLAYOUT, sha256, meta, manifest, layout, registry, refuses };
