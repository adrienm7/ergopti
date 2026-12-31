// tools/codegen/repository/codegen-repo-paths.cjs

/**
 * ==============================================================================
 * MODULE: Repository Paths and Product Names Codegen
 * DESCRIPTION:
 * Projects manifest/paths.json (every root and anchor, resolved) and
 * manifest/products.json (every current product name) into the languages that
 * cannot read JSON where they need the value: Python, Lua, AutoHotkey and
 * POSIX shell, plus the reference table of {docs.tooling}/repo-paths.md. Node
 * reads the manifests directly through `#paths` and `#products`.
 *
 * WHY THIS EXISTS:
 * Restructure plan phase 1 and rename plan phase 0a: a folder move or a product
 * rename edits one manifest and regenerates, instead of editing thousands of
 * literals. Every output is committed and held fresh by the no-drift gate.
 *
 * USAGE:  node <this file>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const paths = require('../../lib/repo-paths.cjs');
const products = require('../../lib/product/products.cjs');

const BANNER_SOURCE = `${paths.MANIFEST_REL} and ${products.MANIFEST_REL}`;
const REFRESH = `run \`node ${path.relative(paths.REPO_ROOT, __filename).replaceAll('\\', '/')}\` to refresh.`;

// The Lua output sits in the shared tree; its header names it from the
// driver-tree root above that folder (convention 3).
const LUA_SHARED = paths.rel('ergoptia.shared');
const LUA_IN_SHARED = ['core', 'text', '_generated', 'repo_paths.lua'];

/** Output ids to repository-relative paths, derived from the manifest itself. */
const OUTPUTS = {
	python: paths.rel('tools.lib', '_generated', 'repo_paths.py'),
	shell: paths.rel('tools.lib', '_generated', 'paths.env'),
	lua: path.posix.join(LUA_SHARED, ...LUA_IN_SHARED),
	// Beside the manifest, for a script that knows only the root of a checkout:
	// it cannot require the shared module, or name the tools, before it has these paths.
	lua_root: path.posix.join(path.posix.dirname(paths.MANIFEST_REL), '_generated', 'paths.lua'),
	shell_root: path.posix.join(path.posix.dirname(paths.MANIFEST_REL), '_generated', 'paths.env'),
	ahk: paths.rel('ergoptia.windows', '_generated', 'repo_paths.ahk'),
	// What the installed Linux driver's own shell scripts name: it ships no paths.env.
	shell_linux: paths.rel('ergoptia.linux', '_generated', 'repo_folders.sh'),
	docs: paths.rel('docs.tooling', 'repo-paths.md')
};

const DOCS_BEGIN = '<!-- BEGIN GENERATED: repo-paths table -->';
const DOCS_END = '<!-- END GENERATED: repo-paths table -->';

/** Every current product field, flattened as "product.field". */
function productFields() {
	const out = { reverse_dns: products.manifest.reverse_dns.current };
	for (const [id, product] of Object.entries(products.manifest.products))
		for (const [field, value] of Object.entries(product.current)) out[`${id}.${field}`] = value;
	return out;
}

/** The environment-variable name of an id: "ergoptia.windows" -> "ERGOPTIA_WINDOWS". */
function envName(id) {
	return id.toUpperCase().replace(/[^A-Z0-9]/g, '_');
}

function quote(value) {
	if (/["\\\n]/.test(value)) throw new Error(`Unquotable manifest value: ${value}`);
	return `"${value}"`;
}

/** What the Python reader offers to a data file whose paths are written by id. */
const PYTHON_EXPANSIONS = `def expand(text: str) -> str:
    """Returns a path written from an id, as data files hold it, as a real one.

    Args:
            text: e.g. "{ergoptia.windows}/tests"; a text with no id stays.

    Returns:
            Repository-relative path.
    """
    return re.sub(r"^\\{([a-z][\\w.]*)\\}(?=/|$)", lambda found: IDS[found[1]], text)


def expand_data(value: object) -> object:
    """Expands the ids of a data document, in every text and every key.

    An unknown id is refused; a pattern such as a{2} or a {word} alone in a
    sentence is no path.

    Args:
            value: A parsed JSON document.

    Returns:
            The same document with its paths.
    """
    if isinstance(value, str):
        return DATA_PATH.sub(lambda found: IDS[found[0][1:-1]], value)
    if isinstance(value, list):
        return [expand_data(each) for each in value]
    if isinstance(value, dict):
        return {expand_data(key): expand_data(each) for key, each in value.items()}
    return value
`;

function renderPython(ids, names) {
	const rows = (table) =>
		Object.entries(table)
			.map(([k, v]) => `    ${quote(k)}: ${quote(v)},`)
			.join('\n');
	return `# ${OUTPUTS.python}
# AUTO-GENERATED from ${BANNER_SOURCE}.
# DO NOT EDIT BY HAND — ${REFRESH}
"""Repository paths and product names for the Python tools.

IDS maps every root and anchor id to its repository-relative POSIX path;
PRODUCTS maps "product.field" to the current product name. repo_root() walks
up from a start folder to the one holding the paths manifest.
"""

from __future__ import annotations

import re
from pathlib import Path

MANIFEST_REL = ${quote(paths.MANIFEST_REL)}

IDS = {
${rows(ids)}
}

PRODUCTS = {
${rows(names)}
}


def repo_root(start: Path | None = None) -> Path:
    """Returns the first folder at or above start holding the paths manifest.

    Args:
            start: Folder to start from; defaults to this file's folder.

    Returns:
            Absolute repository root.
    """
    folder = (start or Path(__file__)).resolve()
    for candidate in (folder, *folder.parents):
        if (candidate / MANIFEST_REL).is_file():
            return candidate
    raise FileNotFoundError(f"No {MANIFEST_REL} above {folder}")


# An id a text starts with, or one that a folder follows further on.
DATA_PATH = re.compile(r"^\\{[a-z][\\w.]*\\}(?=/|$)|\\{[a-z][\\w.]*\\}(?=/)")


def rel(path_id: str, *parts: str) -> str:
    """Returns the repository-relative POSIX path of a root or anchor.

    Args:
            path_id: Root or anchor id, e.g. "ergoptia.windows".
            *parts: Segments below it.

    Returns:
            Repository-relative path.
    """
    return "/".join((IDS[path_id], *parts))


${PYTHON_EXPANSIONS}`;
}

function renderShell(ids, names, rel = OUTPUTS.shell) {
	const lines = [
		`# ${rel}`,
		`# AUTO-GENERATED from ${BANNER_SOURCE}.`,
		`# DO NOT EDIT BY HAND — ${REFRESH}`,
		'',
		'# Source after a marker walk (repo_root.sh): every root and anchor',
		'# as P_<ID>, repository-relative, and every current product name as',
		'# PRODUCT_<PRODUCT>_<FIELD>.',
		''
	];
	for (const [id, value] of Object.entries(ids)) lines.push(`P_${envName(id)}=${quote(value)}`);
	lines.push('');
	for (const [id, value] of Object.entries(names))
		lines.push(`PRODUCT_${envName(id)}=${quote(value)}`);
	return `${lines.join('\n')}\n`;
}

function renderLinuxFolders(ids) {
	return `# linux/_generated/repo_folders.sh
# AUTO-GENERATED from ${paths.MANIFEST_REL}.
# DO NOT EDIT BY HAND — ${REFRESH}
# shellcheck shell=bash

# The layout registry's folder, below a checkout's root and below the root of
# an installed driver alike (install/layout_registry.sh).
LAYOUT_REGISTRY_FOLDER=${quote(ids['layouts.registry'])}
`;
}

/**
 * The macOS driver's folder in the builds whose updater still replaces themselves:
 * the first folder its root ever had. An installed version looks there for the
 * boot reporter of the build it installs.
 */
function publishedMacosFolder() {
	const { anchors, former } = paths.manifest;
	const [, root, below] = /^\{(\w+)\}.*(\/[^/]+)$/.exec(anchors['ergoptia.macos']);
	return former[root][0] + below;
}

function renderLua(header, ids, names) {
	const rows = (table) =>
		Object.entries(table)
			.map(([k, v]) => `\t\t[${quote(k)}] = ${quote(v)},`)
			.join('\n');
	return `--- ${header}
--- AUTO-GENERATED from ${BANNER_SOURCE}.
--- DO NOT EDIT BY HAND — ${REFRESH}

--- ==============================================================================
--- DATA: Repository Paths and Product Names
--- DESCRIPTION:
--- Every root and anchor id of the paths manifest, repository-relative, and
--- every current product name. Source runs and test runners build repository
--- paths from here instead of counting ../../ hops.
--- ==============================================================================

return {
	manifest_rel = ${quote(paths.MANIFEST_REL)},
	ids = {
${rows(ids)}
	},
	products = {
${rows(names)}
	},
	published_macos = ${quote(publishedMacosFolder())},
}
`;
}

function renderAhk(ids, names) {
	const rows = (table) =>
		Object.entries(table)
			.map(([k, v]) => `\t\t${quote(k)}, ${quote(v)}`)
			.join(',\n');
	return `﻿; _generated/repo_paths.ahk
; AUTO-GENERATED from ${BANNER_SOURCE}.
; DO NOT EDIT BY HAND — ${REFRESH}
#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Repository Paths and Product Names
; DESCRIPTION:
; Every root and anchor id of the paths manifest, repository-relative, and
; every current product name. RepoRoot() walks up from a folder to the one
; holding the manifest, so no caller counts ..\\ hops.
; ==============================================================================

class RepoPaths {
	static MANIFEST_REL := ${quote(paths.MANIFEST_REL)}

	static Ids := Map(
${rows(ids)}
	)

	static Products := Map(
${rows(names)}
	)

	; Returns the absolute folder of a root or anchor id below the repository root.
	static Abs(Id, Start := A_LineFile) {
		return RepoPaths.RepoRoot(Start) "\\" StrReplace(RepoPaths.Ids[Id], "/", "\\")
	}

	; Returns the first folder at or above Start holding the paths manifest.
	static RepoRoot(Start := A_LineFile) {
		Dir := Start
		if !InStr(FileExist(Dir), "D")
			SplitPath(Dir, , &Dir)
		loop {
			if FileExist(Dir "\\" StrReplace(RepoPaths.MANIFEST_REL, "/", "\\"))
				return Dir
			SplitPath(Dir, , &Parent)
			if (Parent = Dir || Parent = "")
				throw Error("No " RepoPaths.MANIFEST_REL " above " Start)
			Dir := Parent
		}
	}
}
`;
}

function renderDocsTable(ids) {
	const cells = [['Id', 'Path today', 'Defined as']];
	for (const [id, value] of Object.entries(ids)) {
		const raw = Object.hasOwn(paths.manifest.roots, id) ? null : paths.manifest.anchors[id];
		cells.push([`\`${id}\``, `\`${value}\``, raw ? `\`${raw}\`` : 'root']);
	}
	// Padded as Prettier pads a Markdown table, so the format gate keeps it as is.
	const widths = [0, 1, 2].map((c) => Math.max(...cells.map((row) => row[c].length)));
	const line = (row) => `| ${row.map((cell, c) => cell.padEnd(widths[c])).join(' | ')} |`;
	const rule = `| ${widths.map((w) => '-'.repeat(w)).join(' | ')} |`;
	return [DOCS_BEGIN, '', line(cells[0]), rule, ...cells.slice(1).map(line), '', DOCS_END].join(
		'\n'
	);
}

function writeIfChanged(rel, text) {
	const file = path.join(paths.REPO_ROOT, rel);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	if (fs.existsSync(file) && fs.readFileSync(file, 'utf8') === text) return;
	fs.writeFileSync(file, text, 'utf8');
	console.log(`wrote ${rel}`);
}

function main() {
	const ids = paths.ids;
	const names = productFields();
	writeIfChanged(OUTPUTS.python, renderPython(ids, names));
	writeIfChanged(OUTPUTS.shell, renderShell(ids, names));
	writeIfChanged(OUTPUTS.shell_linux, renderLinuxFolders(ids));
	writeIfChanged(OUTPUTS.shell_root, renderShell(ids, names, OUTPUTS.shell_root));
	const inShared = path.posix.join(path.posix.basename(LUA_SHARED), ...LUA_IN_SHARED);
	writeIfChanged(OUTPUTS.lua, renderLua(inShared, ids, names));
	writeIfChanged(OUTPUTS.lua_root, renderLua(OUTPUTS.lua_root, ids, names));
	writeIfChanged(OUTPUTS.ahk, renderAhk(ids, names));

	const docsFile = path.join(paths.REPO_ROOT, OUTPUTS.docs);
	const docs = fs.readFileSync(docsFile, 'utf8');
	const begin = docs.indexOf(DOCS_BEGIN);
	const end = docs.indexOf(DOCS_END);
	if (begin < 0 || end < begin)
		throw new Error(`${OUTPUTS.docs} lacks the generated table markers.`);
	writeIfChanged(
		OUTPUTS.docs,
		docs.slice(0, begin) + renderDocsTable(ids) + docs.slice(end + DOCS_END.length)
	);
}

if (require.main === module) main();

module.exports = { OUTPUTS };
