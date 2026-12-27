// apps/ergoptia/src/android/tools/store-texts.cjs

/**
 * ==============================================================================
 * MODULE: Android Store Texts
 * DESCRIPTION:
 * Reads the texts of the store page (store/<language>/) with the name of the app,
 * which comes from the manifest, and writes them in out/store, ready to paste.
 *
 * USAGE:  node {tools.build}/android.cjs store
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const { manifest } = require('#products');

const STORE = repoPaths.abs('ergoptia.android', 'store');
const OUT = repoPaths.abs('ergoptia.android', 'out', 'store');

/**
 * Every text of the store page.
 * @returns {{language: string, file: string, text: string}[]}
 */
function texts() {
	return fs.readdirSync(STORE).flatMap((language) =>
		fs.readdirSync(path.join(STORE, language)).map((file) => {
			const text = fs
				.readFileSync(path.join(STORE, language, file), 'utf8')
				.trim()
				.replaceAll('{app}', manifest.products.app.current.display);
			const unknown = /\{\w+\}/.exec(text);
			if (unknown) throw new Error(`${language}/${file}: unknown ${unknown[0]}`);
			return { language, file, text };
		})
	);
}

if (require.main === module) {
	fs.rmSync(OUT, { recursive: true, force: true });
	for (const { language, file, text } of texts()) {
		fs.mkdirSync(path.join(OUT, language), { recursive: true });
		fs.writeFileSync(path.join(OUT, language, file), `${text}\n`);
	}
	console.log(`Texts of the store page: ${path.relative(repoPaths.REPO_ROOT, OUT)}`);
}

module.exports = Object.freeze({ texts });
