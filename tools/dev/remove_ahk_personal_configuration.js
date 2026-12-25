import fs from 'fs';
import path from 'path';

const dirPath = 'apps/ergoptia/src/windows';
const files = fs.readdirSync(dirPath).filter((f) => f.endsWith('.ahk'));

// This code removes the personal configuration (section 2) from AHK files
// It activates when a new commit is made and modifies the AHK files just before creating the actual commit.

files.forEach((file) => {
	const filePath = path.join(dirPath, file);
	let content = fs.readFileSync(filePath, 'utf8');

	// 1. Match the "2/ PERSONAL SHORTCUT" block delimiters
	const start2Match = content.match(
		/(?:^; ={5,}\s*\n){2,}; ={3,} 2\/ PERSONAL SHORTCUTS ={3,}\s*\n(?:^; ={5,}\s*\n){2,}/m
	);
	if (!start2Match) return;
	const start2Index = start2Match.index;
	const start2End = start2Index + start2Match[0].length;

	// 2. Match the "3/ LAYOUT MODIFICATION" block delimiters
	const start3Match = content.match(
		/(?:^; ={5,}\s*\n){2,}; ={3,} 3\/ LAYOUT MODIFICATION ={3,}\s*\n(?:^; ={5,}\s*\n){2,}/m
	);
	if (!start3Match) return;
	const start3Index = start3Match.index;

	// 3. With nothing between the two sections, the 2/ block takes in the 3/
	// banner's first lines: stop it where 3/ starts, so no line is written twice.
	const headerEnd = Math.min(start2End, start3Index);

	// 4. Capture everything in section 2 up to and including #InputLevel and any
	// empty lines after it
	const after2Match = content
		.slice(headerEnd, start3Index)
		.match(/^([\s\S]*?\n#InputLevel[^\n]*\n(?:\s*\n)*)/m);
	const extra2 = after2Match ? after2Match[0] : '';

	// 5. Up to the 2/ block + preserved comments/#InputLevel + 3/ block onwards
	const newContent = content.slice(0, headerEnd) + extra2 + content.slice(start3Index);

	fs.writeFileSync(filePath, newContent, 'utf8');
	console.log(`✅ ${file} cleaned`);
});
