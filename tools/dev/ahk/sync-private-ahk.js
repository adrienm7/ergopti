import repoPaths from '../../lib/repo-paths.cjs';
import fs from 'fs';
import path from 'path';
import { createRequire } from 'module';

import { refusal, stripPersonalSection } from './personal-section.js';

const { app } = createRequire(import.meta.url)('../../lib/product/identifiers.cjs');

// Sync the private AHK file to the public repo location.
// Reads the path from "{ergoptia.windows}/.local_ahk_path" (gitignored).
// If the file does not exist, this script is a no-op.
// The personal section (2/ PERSONAL SHORTCUTS) is stripped before anything is
// written, and nothing is written when it cannot be delimited for certain.

const overrideFile = path.join(repoPaths.expand('{ergoptia.windows}'), '.local_ahk_path');

if (!fs.existsSync(overrideFile)) {
	console.log('ℹ️  No .local_ahk_path found — skipping private AHK sync.');
	process.exit(0);
}

const privatePath = fs.readFileSync(overrideFile, 'utf8').trim();

if (!privatePath) {
	console.error('❌ .local_ahk_path is empty.');
	process.exit(1);
}

if (!fs.existsSync(privatePath)) {
	console.error(`❌ Private AHK file not found: ${privatePath}`);
	process.exit(1);
}

const publicPath = path.join(repoPaths.expand('{ergoptia.windows}'), app.ahk);

// Normalize text before inspecting its first line so the private BOM cannot
// move behind the generated date, and Windows saves cannot introduce CRLF.
function normalizeAhkText(content) {
	return content.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
}

// One format owner for every public write, including unchanged-body repairs.
function canonicalAhkContent(content) {
	return '\uFEFF' + normalizeAhkText(content);
}

// The date line and the outer blank lines are not a change of the source.
function forComparison(content) {
	return content.replace(/^; (Created|Last modified) on .*(\r?\n)/, '').trim();
}

const privateResult = stripPersonalSection(normalizeAhkText(fs.readFileSync(privatePath, 'utf8')));
if (privateResult.problems.length) {
	console.error(refusal(privatePath, privateResult.problems));
	process.exit(1);
}
const privateContent = privateResult.content;
const privateForCompare = forComparison(privateContent);

let publicForCompare = '';
let publicContent = '';
const publicExists = fs.existsSync(publicPath);
if (publicExists) {
	publicContent = fs.readFileSync(publicPath, 'utf8');
	// The public file is compared as it stands: a section left unstripped in
	// it must count as a change, so that the stripped text replaces it.
	publicForCompare = forComparison(normalizeAhkText(publicContent));
}

if (publicExists && privateForCompare === publicForCompare) {
	const canonicalPublic = canonicalAhkContent(publicContent);
	if (publicContent !== canonicalPublic) {
		fs.writeFileSync(publicPath, canonicalPublic, 'utf8');
		console.log('Normalized public AHK encoding without changing its date or source.');
	}
	console.log('ℹ️  No changes outside personal section — skipping sync and date update.');
	process.exit(0);
}

// Format date line
const now = new Date();
const pad = (n) => String(n).padStart(2, '0');
const offsetMin = -now.getTimezoneOffset();
const sign = offsetMin >= 0 ? '+' : '-';
const offsetH = Math.floor(Math.abs(offsetMin) / 60);
const offsetM = Math.abs(offsetMin) % 60;
const datePart = `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
const timePart = `${pad(now.getHours())}:${pad(now.getMinutes())}`;
const dateLine = `; Last modified on ${datePart} at ${timePart} (UTC${sign}${pad(offsetH)}:${pad(offsetM)})`;

if (privateResult.reread.length) {
	// Numbers only: the console may be copied into a public place.
	console.log(
		`⚠️  Published comments of the personal section, read them: lines ${privateResult.reread.join(', ')} of the private file.`
	);
}

// Replace or insert date line
const lines = privateContent.split('\n');
const firstLine = lines[0] ? lines[0].replace(/^\uFEFF/, '') : '';
const hasDateLine = !!firstLine.match(/^; (Created|Last modified) on /);
const rest = hasDateLine ? lines.slice(1).join('\n') : privateContent;
const updated = dateLine + '\n' + rest;

fs.writeFileSync(publicPath, canonicalAhkContent(updated), 'utf8');
console.log(`✅ Synced private AHK → ${publicPath} (date line added)`);
