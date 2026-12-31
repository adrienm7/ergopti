// tools/lib/phone-trace-page.cjs

/**
 * ==============================================================================
 * MODULE: Page of the Logs of a Phone Keyboard
 * DESCRIPTION:
 * Makes one page of HTML from the parts of the report on a phone keyboard
 * (tools/diagnostics/phone-trace-report.cjs), to read in a browser.
 *
 * FEATURES & RATIONALE:
 * 1. The page holds what somebody typed: it asks nothing of the network, and
 *    says so to the browser.
 * 2. Its colors are those of the system, light or dark.
 * ==============================================================================
 */

'use strict';

const SIGNS = Object.freeze({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' });
const NUMBER = /^-?\d+(\.\d+)?$/;

const STYLE = `
:root { color-scheme: light dark; font: 1rem/1.5 system-ui, sans-serif; }
body { max-width: 70rem; margin: 0 auto; padding: 1.5rem; }
h1 { font-size: 1.5rem; }
h2 { font-size: 1.15rem; margin: 2.5rem 0 0.5rem; }
.wide { overflow-x: auto; }
table { border-collapse: collapse; font-variant-numeric: tabular-nums; }
th, td { padding: 0.3rem 0.9rem 0.3rem 0; text-align: start; border-bottom: thin solid GrayText; }
.number { text-align: end; }
p { overflow-wrap: anywhere; }
`;

const escaped = (text) => text.replaceAll(/[&<>"]/g, (sign) => SIGNS[sign]);

function tableOf({ title, columns, rows }) {
	if (rows.length === 0) return '<p>None</p>';
	const isNumber = columns.map((_, i) => rows.every((row) => NUMBER.test(row[i])));
	const cells = (row, tag, more = '') =>
		row
			.map(
				(one, i) => `<${tag}${more}${isNumber[i] ? ' class="number"' : ''}>${escaped(one)}</${tag}>`
			)
			.join('');
	return [
		`<div class="wide" tabindex="0" role="region" aria-label="${escaped(title)}">`,
		`<table><thead><tr>${cells(columns, 'th', ' scope="col"')}</tr></thead>`,
		`<tbody>${rows.map((row) => `<tr>${cells(row, 'td')}</tr>`).join('\n')}</tbody></table></div>`
	].join('\n');
}

/**
 * The page of a report.
 * @param {{title: string, lines?: string[], columns?: string[], rows?: string[][]}[]} parts The first one says which
 *     phone it is.
 * @returns {string} The whole page.
 */
function pageOf(parts) {
	const bodies = parts.map((part, i) => {
		const level = i === 0 ? 'h1' : 'h2';
		const body = part.lines
			? part.lines.map((line) => `<p>${escaped(line)}</p>`).join('\n')
			: tableOf(part);
		return `<${level}>${escaped(part.title)}</${level}>\n${body}`;
	});
	return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Logs of the keyboard</title>
<style>${STYLE}</style>
</head>
<body>
<main>
${bodies.join('\n')}
</main>
</body>
</html>
`;
}

module.exports = Object.freeze({ pageOf });
