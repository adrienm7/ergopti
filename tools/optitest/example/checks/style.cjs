// checks/style.cjs

'use strict';

const fs = require('node:fs');
const path = require('node:path');

// This check is red when the file holds the word "bad".
if (fs.readFileSync(path.join('shop', 'style.txt'), 'utf8').includes('bad')) {
	console.error('The style of the shop is bad.');
	process.exitCode = 1;
}
