// checks/prices.cjs

'use strict';

const fs = require('node:fs');
const path = require('node:path');

// This check is red when the file holds the word "bad".
if (fs.readFileSync(path.join('shop', 'prices.txt'), 'utf8').includes('bad')) {
	console.error('The prices of the shop are bad.');
	process.exitCode = 1;
}
