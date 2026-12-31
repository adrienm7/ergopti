// tools/build/release/compact-lua-payload.cjs

/**
 * ==============================================================================
 * MODULE: Lua Payload Compactor
 * DESCRIPTION:
 * Removes comments and indentation from the Lua sources of a staged package
 * tree. The macOS and Linux packages ship 16.7 MB of driver Lua, 6.3 MB of which
 * is comments; the Windows compiler already drops them from the exe.
 *
 * FEATURES & RATIONALE:
 * 1. Every line keeps its number: a comment leaves its line breaks behind, so an
 *    error, a stack trace and a field report name the line of the repository
 *    source. test-compact-lua-payload.cjs compares the compiled
 *    chunks, debug lines included, of every shipped module.
 * 2. Only the staged copy changes: the repository keeps its comments, and a tree
 *    inside a Git index is refused.
 * 3. Vendored code is left alone, and a comment that states a copyright or a
 *    licence stays, so the notices ship with the code they cover.
 * 4. Fail fast: an unterminated string or comment stops the build.
 *
 * USAGE:  node compact-lua-payload.cjs <staged-root>
 *         node compact-lua-payload.cjs --print <source.lua>
 *         (what one source becomes in a package, for a reader that compares them)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

// One Lua token that can hold comment or string characters, or one run of anything
// else. The order matters: a block comment before a line comment, a string whole.
const TOKEN =
	/--\[(=*)\[[\s\S]*?\]\1\]|--(?!\[=*\[)[^\n]*|"(?:\\[\s\S]|[^"\\\n])*"|'(?:\\[\s\S]|[^'\\\n])*'|\[(=*)\[[\s\S]*?\]\2\]|\n[ \t]*|[ \t]+|[^\s"'[-]+|\r|[-[]/y;
// A block opener alone has no closing bracket: TOKEN would read it as code.
const UNTERMINATED = /--\[=*\[|\[=*\[/y;
const NOTICE = /copyright|licen[cs]e|spdx/i;
const VENDOR_FOLDER = 'vendor';

/**
 * Removes the comments and the indentation of a Lua source.
 * @param {string} source Lua text.
 * @return {string} The same program, each statement on its original line.
 */
function compactLua(source) {
	const parts = [];
	let position = 0;
	// Blanks are written only once something follows them on the line.
	let blank = false;
	const write = (text) => {
		if (blank) parts.push(' ');
		blank = false;
		parts.push(text);
	};
	// The interpreter line of a script is no Lua token.
	if (source.startsWith('#')) {
		const end = source.indexOf('\n');
		position = end < 0 ? source.length : end;
		write(source.slice(0, position));
	}
	while (position < source.length) {
		TOKEN.lastIndex = position;
		const match = TOKEN.exec(source);
		UNTERMINATED.lastIndex = position;
		if (!match || (match[0].length < 2 && UNTERMINATED.test(source))) {
			const line = source.slice(0, position).split('\n').length;
			throw new Error(`unterminated Lua string or comment at line ${line}`);
		}
		const text = match[0];
		position += text.length;
		if (text.startsWith('--') && !NOTICE.test(text)) {
			const breaks = text.replace(/[^\n]/g, '');
			if (breaks) {
				blank = false;
				parts.push(breaks);
			} else blank = parts.length > 0 && !parts[parts.length - 1].endsWith('\n');
		} else if (text.startsWith('\n')) {
			blank = false;
			parts.push('\n');
		} else if (text.trim() === '') {
			blank = parts.length > 0 && !parts[parts.length - 1].endsWith('\n');
		} else write(text);
	}
	return parts.join('');
}

/**
 * Compacts every Lua source below a staged root, vendored folders aside.
 * @param {string} root Staged package tree.
 * @return {{files: number, before: number, after: number}} Count and bytes.
 */
function compactTree(root) {
	const total = { files: 0, before: 0, after: 0 };
	const visit = (directory) => {
		for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
			const file = path.join(directory, entry.name);
			if (entry.isDirectory()) {
				if (entry.name !== VENDOR_FOLDER) visit(file);
				continue;
			}
			if (!entry.isFile() || !entry.name.endsWith('.lua')) continue;
			const source = fs.readFileSync(file, 'utf8');
			let compacted;
			try {
				compacted = compactLua(source);
			} catch (error) {
				throw new Error(`${file}: ${error.message}`);
			}
			total.files += 1;
			total.before += Buffer.byteLength(source);
			total.after += Buffer.byteLength(compacted);
			const stat = fs.statSync(file);
			fs.writeFileSync(file, compacted);
			fs.utimesSync(file, stat.atime, stat.mtime);
		}
	};
	visit(root);
	if (total.files === 0) throw new Error(`No Lua source below ${root}`);
	return total;
}

/**
 * Refuses a tree whose files Git tracks: compacting it would edit the sources.
 * @param {string} root Candidate staged root.
 */
function refuseTrackedTree(root) {
	const { spawnSync } = require('node:child_process');
	const listed = spawnSync('git', ['-C', root, 'ls-files', '--', '.'], {
		maxBuffer: 64 * 1024 * 1024,
		encoding: 'utf8'
	});
	if (listed.status === 0 && listed.stdout !== '')
		throw new Error(`Refusing to compact tracked sources: ${root}`);
}

if (require.main === module) {
	const [first, source, ...rest] = process.argv.slice(2);
	const print = first === '--print';
	if (!first || rest.length > 0 || print !== (source !== undefined)) {
		console.error('Usage: compact-lua-payload.cjs <staged-root> | --print <source.lua>');
		process.exit(2);
	}
	if (print) process.stdout.write(compactLua(fs.readFileSync(source, 'utf8')));
	else {
		refuseTrackedTree(first);
		const { files, before, after } = compactTree(first);
		console.log(`[compact-lua-payload] ${files} files, ${before} -> ${after} bytes`);
	}
}

module.exports = { compactLua, compactTree, refuseTrackedTree };
