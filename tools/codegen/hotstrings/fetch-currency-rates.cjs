// tools/codegen/hotstrings/fetch-currency-rates.cjs

/**
 * ==============================================================================
 * MODULE: Currency Rates Fetch
 * DESCRIPTION:
 * Writes quick_answers/rates.json, the euro reference rates of the European
 * Central Bank that ship with the program, from its public daily file.
 *
 * FEATURES & RATIONALE:
 * 1. The bank lets anyone reuse its rates when it is named as the source and they
 *    are shown as they are (https://www.ecb.europa.eu, « Disclaimer & copyright »);
 *    an offer names it and the day.
 * 2. Run before a release, never by a gate: the checks need no network.
 *
 * USAGE:
 *     node tools/codegen/hotstrings/fetch-currency-rates.cjs
 *     node tools/codegen/hotstrings/fetch-currency-rates.cjs --file=<eurofxref-daily.xml>
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { cliOption } = require('../../lib/host/cli-option.cjs');

const DATA = repoPaths.abs(
	'packages',
	'features',
	'hotstrings',
	'catalog',
	'common',
	'quick_answers'
);
const URL = 'https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml';

/** The day and the rates of the bank's file; every currency of currencies.json must be there. */
function read(xml, currencies) {
	const day = /<Cube time='(\d{4}-\d{2}-\d{2})'>/.exec(xml)?.[1];
	if (!day) throw new Error('the file of the bank names no day');
	const rates = { EUR: 1 };
	for (const [, code, rate] of xml.matchAll(/<Cube currency='([A-Z]{3})' rate='([\d.]+)'\/>/g))
		rates[code] = Number(rate);
	for (const { id } of currencies) if (!(rates[id] > 0)) throw new Error(`no rate for ${id}`);
	return { day, rates };
}

async function main() {
	const file = cliOption('file');
	let xml = '';
	if (file) xml = fs.readFileSync(file, 'utf8');
	else {
		const response = await fetch(URL);
		if (!response.ok) throw new Error(`${URL} answered ${response.status}`);
		xml = await response.text();
	}
	const { units } = JSON.parse(fs.readFileSync(path.join(DATA, 'currencies.json'), 'utf8'));
	const { day, rates } = read(xml, units);
	const out = {
		schema_version: 1,
		_comment:
			'Source: European Central Bank, euro foreign exchange reference rates. Written by tools/codegen/hotstrings/fetch-currency-rates.cjs: one euro is worth so many of each.',
		source: 'ECB',
		day,
		rates
	};
	fs.writeFileSync(path.join(DATA, 'rates.json'), JSON.stringify(out, null, '\t') + '\n');
	console.log(`${Object.keys(rates).length} rates of ${day}`);
}

main().catch((error) => {
	console.error(error.message);
	process.exitCode = 1;
});
