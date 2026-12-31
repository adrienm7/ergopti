import repoPaths from '../../lib/repo-paths.cjs';
import fs from 'fs';
import path from 'path';

import { hasSectionTitle, refusal, stripPersonalSection } from './personal-section.js';

const dirPath = repoPaths.expand('{ergoptia.windows}');
const files = fs.readdirSync(dirPath).filter((f) => f.endsWith('.ahk'));

// This code removes the personal configuration (section 2) from the AHK files
// that have one. Every file is judged before any is written: one doubtful
// section refuses the whole run.

const cleaned = [];
let refused = false;
for (const file of files) {
	const filePath = path.join(dirPath, file);
	const content = fs.readFileSync(filePath, 'utf8');
	if (!hasSectionTitle(content)) continue;
	const result = stripPersonalSection(content);
	if (result.problems.length) {
		console.error(refusal(filePath, result.problems));
		refused = true;
	} else cleaned.push({ file, filePath, content: result.content });
}
if (refused) process.exit(1);

for (const { file, filePath, content } of cleaned) {
	fs.writeFileSync(filePath, content, 'utf8');
	console.log(`✅ ${file} cleaned`);
}
