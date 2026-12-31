// tools/dev/ahk/personal-section.js

/**
 * ==============================================================================
 * MODULE: Personal Section Of The Private AHK File
 * DESCRIPTION:
 * The one place that decides what of section « 2/ PERSONAL SHORTCUTS » may be
 * published: its banner, the comments above its first #InputLevel line and that
 * line. It fails closed: whenever the section cannot be delimited for certain,
 * it names the problems instead of returning a text, and its callers write
 * nothing. A problem names line numbers only, never the lines themselves.
 * ==============================================================================
 */

const PERSONAL = '2/ PERSONAL SHORTCUTS';
const LAYOUT = '3/ LAYOUT MODIFICATION';

// A banner: two bar lines or more, the title rule, two bar lines or more.
const banner = (title) =>
	new RegExp(`(?:^; ={5,}\\s*\\n){2,}; ={3,} ${title} ={3,}\\s*\\n(?:^; ={5,}\\s*\\n){2,}`, 'gm');

// Any comment that looks like the title rule, however badly it is written: one
// that is not inside a whole banner means the section cannot be trusted.
const titleRule = (title) =>
	new RegExp(`^[ \\t]*;(?=.*={2}).*${title.replaceAll(' ', '[ \\t]+')}`, 'i');

// A lone carriage return ends a line for AutoHotkey too.
const linesOf = (text) => text.split(/(?<=\n|\r(?!\n))/);

/**
 * Finds the one banner carrying a title.
 * @param {string} content The whole file.
 * @param {string} title The section title.
 * @returns {{titles: number[], block: RegExpMatchArray|undefined, problem: string|null}}
 *   `block` counts only without a problem.
 */
function findBanner(content, title) {
	const rule = titleRule(title);
	const titles = linesOf(content).flatMap((line, index) => (rule.test(line) ? [index + 1] : []));
	const blocks = [...content.matchAll(banner(title))];
	let problem = null;
	if (titles.length === 0) problem = `the « ${title} » banner is missing`;
	else if (titles.length > 1)
		problem = `the « ${title} » title appears ${titles.length} times (lines ${titles.join(', ')})`;
	else if (blocks.length !== 1) problem = `the « ${title} » banner is damaged (line ${titles[0]})`;
	return { titles, block: blocks[0], problem };
}

/**
 * The part of the section body that stays public.
 * @param {string} body What stands between the two banners.
 * @param {number} firstLine The line number of its first line.
 * @returns {{kept: string, problems: string[], reread: number[]}}
 */
function publicPart(body, firstLine) {
	const lines = linesOf(body);
	const directive = lines.findIndex((line) => /^#InputLevel\b/.test(line));
	// Without a directive nothing of the body is published.
	if (directive === -1) return { kept: '', problems: [], reread: [] };
	const problems = lines
		.slice(0, directive)
		.flatMap((line, index) =>
			/^\s*(;|$)/.test(line)
				? []
				: [`line ${firstLine + index} is code above the first #InputLevel of the personal section`]
		);
	// These comments are published: the person is told where they are.
	const reread = lines
		.slice(0, directive)
		.flatMap((line, index) => (/^\s*;/.test(line) ? [firstLine + index] : []));
	let end = directive + 1;
	while (end < lines.length && lines[end].trim() === '') end += 1;
	return { kept: lines.slice(0, end).join(''), problems, reread };
}

/**
 * Tells whether a file claims to have either section.
 * @param {string} content The whole file.
 * @returns {boolean} True as soon as one line looks like one of the two titles.
 */
function hasSectionTitle(content) {
	const rules = [titleRule(PERSONAL), titleRule(LAYOUT)];
	return linesOf(content).some((line) => rules.some((rule) => rule.test(line)));
}

/**
 * Removes the personal section, or says why it cannot.
 * @param {string} content The whole file.
 * @returns {{content: string|null, problems: string[], reread: number[]}}
 *   `content` is null as soon as there is one problem; `reread` numbers the
 *   comment lines of the section that stay public.
 */
function stripPersonalSection(content) {
	const two = findBanner(content, PERSONAL);
	const three = findBanner(content, LAYOUT);
	const problems = [two.problem, three.problem].filter(Boolean);
	if (problems.length) return { content: null, problems };
	if (three.titles[0] < two.titles[0])
		return { content: null, problems: [`« ${LAYOUT} » comes before « ${PERSONAL} »`] };

	// With nothing between the two sections, the first banner takes in the
	// second one's upper bars: stop it where the second starts.
	const start = three.block.index;
	const headerEnd = Math.min(two.block.index + two.block[0].length, start);
	const firstLine = linesOf(content.slice(0, headerEnd)).filter(Boolean).length + 1;
	const part = publicPart(content.slice(headerEnd, start), firstLine);
	if (part.problems.length) return { content: null, problems: part.problems };
	return {
		content: content.slice(0, headerEnd) + part.kept + content.slice(start),
		problems: [],
		reread: part.reread
	};
}

/**
 * The message of a refusal: what is wrong and what to do.
 * @param {string} file The file that cannot be published.
 * @param {string[]} problems What stripPersonalSection found.
 * @returns {string} The text to print.
 */
function refusal(file, problems) {
	return [
		`❌ The personal section of ${file} cannot be delimited for certain, so it could be published. Nothing was written.`,
		...problems.map((problem) => `   - ${problem}`),
		`   Put in the file, once each and in this order: the « ${PERSONAL} » banner, then`,
		`   « #InputLevel » and your personal code, then the « ${LAYOUT} » banner.`,
		'   A banner is two lines « ; ===== » or more, the line « ; === <title> === », and two',
		'   such lines again. Only comments may stand above the first « #InputLevel » line.'
	].join('\n');
}

export { hasSectionTitle, refusal, stripPersonalSection };
