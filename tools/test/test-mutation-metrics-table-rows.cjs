// tools/test/test-mutation-metrics-table-rows.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Table Rows, a Batch at a Time
 * DESCRIPTION:
 * A tab holding thousands of sequences draws its first rows, then the next ones
 * on « Show more » or when the reader comes near the button. No row is removed,
 * and fresh counts of the same view keep the rows the reader had reached.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadTablePage, entry } = require('./support/metrics-table-mutation-page.cjs');

const BATCH = 200;

/** A words projection of `size` words, the first ones the most frequent. */
const words = (size) =>
	Object.fromEntries(Array.from({ length: size }, (_, i) => [`w${i}`, entry(size - i)]));

/** The observers the page creates, with what each one watches. */
function watchObservers(context) {
	const observers = [];
	context.IntersectionObserver = class {
		constructor(callback, options) {
			Object.assign(this, { callback, options, watched: [], live: true });
			observers.push(this);
		}
		observe(node) {
			this.watched.push(node);
		}
		disconnect() {
			this.live = false;
		}
		see(...isIntersecting) {
			this.callback(isIntersecting.map((value) => ({ isIntersecting: value })));
		}
	};
	return observers;
}

const page = loadTablePage();
const { run, node, body } = page;
const observers = watchObservers(page.context);
const button = node('metrics_table_more');
let main = null;
button.closest = (selector) => (selector === 'main' ? main : null);

const table = node('metrics_table');
table.tHead = { rows: [{}, {}] };

run('draw_more_rows()');
assert.equal(body.appended, 0, 'before the first drawing there is no row to add');
// A language landing before the data redraws the button too.
run('show_more_rows_button()');
assert.equal(button.hidden, true, 'and no button offers any');

page.setData({ w: words(450) });
page.show('w');

const drawn = () => page.rows().length;
const label = (left) => run(`_t('layout_analysis.worst.more')`).replace('{count}', left);
const live = () => observers.filter((observer) => observer.live);

assert.equal(drawn(), BATCH, 'the first batch only');
assert.equal(button.hidden, false);
assert.equal(button.textContent, label('250'), 'the button says how many are left');
assert.equal(page.elements.get('metrics_table')['aria-rowcount'], '452', 'all rows are counted');
assert.equal(page.rows()[0].index, 3, 'the first row follows the two header rows');
assert.equal(page.rows()[0].number, 1);
assert.equal(live().length, 1);
assert.deepEqual(live()[0].watched, [button], 'the button is watched');
assert.equal(live()[0].options.root, null, 'the window scrolls when the page has no main column');
assert.equal(live()[0].options.rootMargin, '0px 0px 100% 0px', 'the next rows come a screen ahead');

// « Show more » adds the next batch after the rows read, and removes none.
const before = body.innerHTML;
run('draw_more_rows()');
assert.equal(drawn(), 2 * BATCH);
assert.ok(body.innerHTML.startsWith(before), 'the rows already read stay');
assert.equal(body.appended, 1);
assert.deepEqual(
	[page.rows()[BATCH].key, page.rows()[BATCH].number, page.rows()[BATCH].index],
	['w200', 201, 203]
);
assert.equal(button.textContent, label('50'));
assert.equal(live().length, 1, 'the earlier observer is dropped');

// Coming near the button draws the next rows; leaving it draws nothing.
live()[0].see(false);
live()[0].see(false, false);
assert.equal(drawn(), 2 * BATCH);
live()[0].see(false, true);
assert.equal(drawn(), 450);
assert.equal(button.hidden, true, 'nothing left to draw');
assert.equal(button.textContent, label('0'));
assert.equal(live().length, 0, 'nothing is watched any more');
run('draw_more_rows()');
assert.equal(body.appended, 2);
assert.equal(drawn(), 450);

// Fresh counts of the same view keep the rows reached; another view starts over.
page.setData({ w: words(900) });
page.show('w');
assert.equal(drawn(), 450, 'as many rows as the reader had');
page.setData({ w: words(300) });
page.show('w');
assert.equal(drawn(), 300);
assert.equal(button.hidden, true);
page.setData({ w: words(900) });
page.show('w');
assert.equal(drawn(), 300);
run('draw_more_rows()');
assert.equal(drawn(), 500);
page.sortBy('count');
assert.equal(drawn(), BATCH, 'a new sort starts at the first batch');
run('draw_more_rows()');
page.sortBy('freq');
assert.equal(drawn(), BATCH, 'so does another column');
run('draw_more_rows()');
page.search('w');
assert.equal(drawn(), BATCH, 'and a new search');
run('draw_more_rows()');
node('btn_case_sensitive').classList.remove('active');
page.search('w');
assert.equal(drawn(), BATCH, 'and the case toggle');
run('draw_more_rows()');
run("switch_tab('c'); switch_tab('w')");
page.paint();
assert.equal(drawn(), BATCH, 'and another tab');

// The page's main column is what scrolls the rows while it overflows.
main = { scrollHeight: 900, clientHeight: 400 };
run('show_more_rows_button()');
assert.equal(live()[0].options.root, main);
main = { scrollHeight: 400, clientHeight: 400 };
run('show_more_rows_button()');
assert.equal(live()[0].options.root, null);

// Without an observer the button still counts, and a page without it draws rows.
delete page.context.IntersectionObserver;
run('draw_more_rows()');
assert.equal(drawn(), 2 * BATCH);
assert.equal(button.textContent, label('500'));
assert.equal(live().length, 0);
page.elements.delete('metrics_table_more');
run('draw_more_rows()');
assert.equal(drawn(), 3 * BATCH);

console.log('test-mutation-metrics-table-rows: PASS');
