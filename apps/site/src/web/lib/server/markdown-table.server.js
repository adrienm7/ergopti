// apps/site/src/web/lib/server/markdown-table.server.js

/**
 * ==============================================================================
 * MODULE: Markdown Tables
 * DESCRIPTION:
 * How a page written in Markdown shows a table: it scrolls when it lacks room,
 * the first cell names its row and a column of figures stands on the right.
 * ==============================================================================
 */

/** A cell that is a number, with its unit, or the dash of a missing one. */
const AMOUNT = /^(?:[-+−~≈]?\d[\d\s.,]*(?:%|[a-z]{1,3})?|[–—-])$/i;

/**
 * The table renderer of one page.
 * @param {(count: number) => string} label The name of the page's nth table, for a screen reader.
 * @returns {(this: object, token: object) => string} A « table » renderer for marked.
 */
export function tableRenderer(label) {
	let tables = 0;
	return function table(token) {
		const amounts = token.header.map(
			(_, i) => i > 0 && token.rows.every((row) => AMOUNT.test(row[i].text))
		);
		const cells = (row, tag, scope) =>
			row
				.map((cell, i) => {
					const side = amounts[i] ? ' class="amount"' : '';
					const name = tag === 'td' && i === 0 ? 'th scope="row"' : `${tag}${side}${scope}`;
					return `<${name}>${this.parser.parseInline(cell.tokens)}</${name.split(' ')[0]}>`;
				})
				.join('');
		const body = token.rows.map((row) => `<tr>${cells(row, 'td', '')}</tr>`).join('');
		return `<div class="scroll" role="region" tabindex="0" aria-label="${label(++tables)}"><table><thead><tr>${cells(token.header, 'th', ' scope="col"')}</tr></thead><tbody>${body}</tbody></table></div>\n`;
	};
}
