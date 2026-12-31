// tests/helpers/shop.cjs

/** The shop of the example, which has three checks, its record made, and the commands of the tool in it. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { main } = require('../../src/cli.cjs');
const { FILE } = require('../../src/config.cjs');
const { privateRepository } = require('./private_repository.cjs');

const EXAMPLE = path.join(__dirname, '..', '..', 'example');

/**
 * Opens a shop.
 * @param {{after: Function}} t The test.
 * @param {Record<string, string>} [files] Files that replace or join its own.
 */
function shop(t, files = {}) {
	const repo = privateRepository(t);
	fs.cpSync(EXAMPLE, repo.root, { recursive: true });
	repo.commit({ '.gitignore': 'node_modules\nout\n', ...files });
	const type = async (...words) => {
		// Each command is a process of its own, which reads the file again.
		delete require.cache[path.join(repo.root, FILE)];
		const said = [];
		const warned = [];
		const code = await main(words, {
			root: repo.root,
			say: (line) => said.push(line),
			warn: (line) => warned.push(line)
		});
		const text = said.join('\n');
		return {
			code,
			said,
			text,
			warned,
			ran: [...text.matchAll(/^ {2}(PASS|FAIL) \S+ — (\w+)$/gm)].map(
				([, end, id]) => `${id} ${end}`
			)
		};
	};
	/** Records the checks, commits, and makes that commit the base. */
	const open = async () => {
		const { code } = await type('record');
		const base = repo.commit({}, 'record');
		repo.git('update-ref', 'refs/remotes/origin/dev', base);
		return code;
	};
	return { ...repo, type, open };
}

module.exports = { shop };
