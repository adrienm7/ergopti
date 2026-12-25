// _shared/ui/markdown.js

/**
 * ==============================================================================
 * MODULE: Safe Markdown Renderer
 * DESCRIPTION:
 * Renders the GitHub-flavoured Markdown subset used in release notes into DOM
 * nodes for the shared WebView pages. Release bodies are remote content, so the
 * renderer never hands a string to an HTML parser: every character of the
 * source reaches the page through createElement() and createTextNode() only.
 *
 * FEATURES & RATIONALE:
 * 1. Inert by construction: raw HTML in the source is shown as literal text, so
 *    a <script> or an onerror attribute can never become live markup. The one
 *    exception is structural and token-level: a line that is exactly <details>,
 *    <details open> or </details>, and a <summary>…</summary> line opening a
 *    fold, build the fold with createElement() (CI folds the changelog this
 *    way for github.com). Nothing is copied from the tag, so any attribute, and
 *    any other tag, keeps the line literal. An empty <a id="…"></a> line is
 *    dropped, as GitHub renders nothing for it.
 * 2. Caller-owned link policy: anchors carry no href, so the WebView cannot
 *    navigate. A link becomes clickable only when its absolute https: URL passes
 *    the caller's allow() predicate; the click is then handed to open(), which
 *    routes it through the host's native open_url bridge.
 * 3. Offline and dependency-free: CSP-compatible (script-src 'self'), no CDN.
 * 4. Supported subset: ATX headings, paragraphs with hard line breaks, nested
 *    bullet/ordered/task lists, blockquotes, fenced code, tables, thematic
 *    breaks, emphasis, strong, strikethrough, inline code, links and autolinks.
 *    Images render as their alt text (the pages' CSP forbids remote images).
 * ==============================================================================
 */

(function (global) {
	'use strict';

	// The info string of a backtick fence holds no backtick: ```a``` is inline code.
	var FENCE = /^ {0,3}(`{3,}(?!.*`)|~{3,})/;
	var HEADING = /^ {0,3}(#{1,6})(?:[ \t]+(.*?))?(?:[ \t]+#+)?[ \t]*$/;
	var THEMATIC_BREAK = /^ {0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$/;
	var BLOCKQUOTE = /^ {0,3}> ?(.*)$/;
	var LIST_ITEM = /^( *)([-*+]|\d{1,9}[.)])([ \t]+(.*))?$/;
	var TABLE_SEPARATOR = /^ *\|? *:?-+:? *(\| *:?-+:? *)*\|? *$/;
	var BARE_URL = /^https?:\/\/[^\s<>]+/;
	var ESCAPABLE = '\\`*_{}[]()#+-.!|~<>"\'';
	// Structural fold lines. Exact spellings only: a tag with any attribute is not
	// matched and therefore stays literal text.
	var DETAILS_OPEN = /^ {0,3}<details( open)?>[ \t]*$/;
	var DETAILS_CLOSE = /^ {0,3}<\/details>[ \t]*$/;
	var SUMMARY = /^ {0,3}<summary>(.*)<\/summary>[ \t]*$/;
	var SUMMARY_STRONG = /<(b|strong)>(.*?)<\/\1>/g;
	var EMPTY_ANCHOR = /^ {0,3}<a (?:id|name)="[A-Za-z0-9_-]*"><\/a>[ \t]*$/;

	// =========================================
	// =========================================
	// ======= 1/ Link Policy ==================
	// =========================================
	// =========================================

	/**
	 * Returns the URL when it is an absolute https: URL the caller allows.
	 * @param {string} raw - Link destination from the source.
	 * @param {Object} options - Renderer options.
	 * @return {string|null}
	 */
	function _allowedUrl(raw, options) {
		if (typeof raw !== 'string' || raw === '') return null;
		var parsed;
		try {
			parsed = new URL(raw);
		} catch (error) {
			return null;
		}
		if (parsed.protocol !== 'https:') return null;
		if (typeof options.allow !== 'function' || !options.allow(raw)) return null;
		return raw;
	}

	/**
	 * Appends a link: an actionable anchor for an allowed URL, plain text otherwise.
	 * @param {Node} parent
	 * @param {string} label - Link label source (inline Markdown).
	 * @param {string} url - Link destination.
	 * @param {Object} options
	 */
	function _appendLink(parent, label, url, options) {
		var allowed = _allowedUrl(url, options);
		if (!allowed || typeof options.open !== 'function') {
			// A refused link is its label, read as the text around it.
			_parseInline(label, parent, options, true);
			return;
		}
		var anchor = document.createElement('a');
		anchor.setAttribute('data-url', allowed);
		anchor.setAttribute('title', allowed);
		anchor.setAttribute('role', 'link');
		anchor.setAttribute('tabindex', '0');
		anchor.addEventListener('click', function (event) {
			if (event && typeof event.preventDefault === 'function') event.preventDefault();
			options.open(allowed);
		});
		anchor.addEventListener('keydown', function (event) {
			if (!event || event.key !== 'Enter') return;
			if (typeof event.preventDefault === 'function') event.preventDefault();
			options.open(allowed);
		});
		_parseInline(label, anchor, options, true);
		parent.appendChild(anchor);
	}

	// =========================================
	// =========================================
	// ======= 2/ Inline Parsing ===============
	// =========================================
	// =========================================

	function _isWordChar(ch) {
		return !!ch && /[0-9A-Za-z\u00C0-\uFFFF]/.test(ch);
	}

	/**
	 * Finds the closing delimiter of an emphasis run, or -1.
	 * @param {string} text
	 * @param {string} delim - Delimiter string ("**", "*", "__", "_", "~~").
	 * @param {number} from - Index just after the opener.
	 * @return {number}
	 */
	function _findCloser(text, delim, from) {
		var inner = text.charAt(from);
		if (inner === '' || /\s/.test(inner)) return -1;
		var idx = from;
		while ((idx = text.indexOf(delim, idx + 1)) !== -1) {
			if (/\s/.test(text.charAt(idx - 1))) continue;
			// A single-char delimiter must not be half of a doubled one.
			if (delim.length === 1 && text.charAt(idx + 1) === delim) {
				idx += 1;
				continue;
			}
			// Underscores only close at a word boundary (spares snake_case).
			if (delim.charAt(0) === '_' && _isWordChar(text.charAt(idx + delim.length))) continue;
			return idx;
		}
		return -1;
	}

	/**
	 * Parses a link destination "(url "title")" starting at an opening parenthesis.
	 * @return {{url: string, end: number}|null} end is the index after ")".
	 */
	function _parseDestination(text, open) {
		if (text.charAt(open) !== '(') return null;
		var depth = 0;
		for (var i = open; i < text.length; i++) {
			var ch = text.charAt(i);
			if (ch === '\\') {
				i++;
				continue;
			}
			if (ch === '(') depth++;
			else if (ch === ')') {
				depth--;
				if (depth === 0) {
					var inside = text.slice(open + 1, i).trim();
					var url = inside.split(/\s+/)[0] || '';
					if (url.charAt(0) === '<' && url.charAt(url.length - 1) === '>') url = url.slice(1, -1);
					return { url: url, end: i + 1 };
				}
			}
		}
		return null;
	}

	/** Finds the "]" that closes a bracket opened at index open, or -1. */
	function _findBracketClose(text, open) {
		var depth = 0;
		for (var i = open; i < text.length; i++) {
			var ch = text.charAt(i);
			if (ch === '\\') {
				i++;
				continue;
			}
			if (ch === '[') depth++;
			else if (ch === ']') {
				depth--;
				if (depth === 0) return i;
			}
		}
		return -1;
	}

	/**
	 * Appends inline Markdown as DOM nodes.
	 * @param {string} text - Inline source.
	 * @param {Node} parent - Receiving element.
	 * @param {Object} options - Renderer options.
	 * @param {boolean} inLink - True inside a link label (no nested links).
	 */
	function _parseInline(text, parent, options, inLink) {
		var buffer = '';
		function flush() {
			if (buffer !== '') {
				parent.appendChild(document.createTextNode(buffer));
				buffer = '';
			}
		}
		function wrap(tag, inner) {
			flush();
			var el = document.createElement(tag);
			_parseInline(inner, el, options, inLink);
			parent.appendChild(el);
		}

		var i = 0;
		while (i < text.length) {
			var ch = text.charAt(i);
			var rest = text.slice(i);

			if (ch === '\\' && i + 1 < text.length && ESCAPABLE.indexOf(text.charAt(i + 1)) !== -1) {
				buffer += text.charAt(i + 1);
				i += 2;
				continue;
			}

			if (ch === '`') {
				var run = /^`+/.exec(rest)[0];
				var close = text.indexOf(run, i + run.length);
				while (close !== -1 && text.charAt(close + run.length) === '`') {
					close = text.indexOf(run, close + run.length + 1);
				}
				if (close !== -1) {
					flush();
					var code = document.createElement('code');
					var content = text.slice(i + run.length, close);
					if (/^ .* $/.test(content) && content.trim() !== '') content = content.slice(1, -1);
					code.appendChild(document.createTextNode(content));
					parent.appendChild(code);
					i = close + run.length;
					continue;
				}
				buffer += run;
				i += run.length;
				continue;
			}

			if (ch === '!' && text.charAt(i + 1) === '[') {
				var imgClose = _findBracketClose(text, i + 1);
				var imgDest = imgClose !== -1 ? _parseDestination(text, imgClose + 1) : null;
				if (imgDest) {
					// Remote images are blocked by CSP; show the alt text instead,
					// after the text read before it.
					flush();
					_parseInline(text.slice(i + 2, imgClose), parent, options, inLink);
					i = imgDest.end;
					continue;
				}
			}

			if (ch === '[' && !inLink) {
				var labelClose = _findBracketClose(text, i);
				var dest = labelClose !== -1 ? _parseDestination(text, labelClose + 1) : null;
				if (dest) {
					flush();
					_appendLink(parent, text.slice(i + 1, labelClose), dest.url, options);
					i = dest.end;
					continue;
				}
			}

			if (ch === '<' && !inLink) {
				var auto = /^<(https?:\/\/[^\s<>]+)>/.exec(rest);
				if (auto) {
					flush();
					_appendLink(parent, auto[1], auto[1], options);
					i += auto[0].length;
					continue;
				}
			}

			if ((ch === 'h' || ch === 'H') && !inLink && !_isWordChar(text.charAt(i - 1))) {
				var bare = BARE_URL.exec(rest);
				if (bare) {
					var url = bare[0].replace(/[.,;:!?'")\]]+$/, '');
					flush();
					_appendLink(parent, url.replace(/[\\`*_[\]]/g, '\\$&'), url, options);
					i += url.length;
					continue;
				}
			}

			var delims = ['**', '__', '~~', '*', '_'];
			var matched = false;
			for (var d = 0; d < delims.length; d++) {
				var delim = delims[d];
				if (rest.indexOf(delim) !== 0) continue;
				if (delim.charAt(0) === '_' && _isWordChar(text.charAt(i - 1))) break;
				var closer = _findCloser(text, delim, i + delim.length);
				if (closer === -1) continue;
				var tag = delim === '~~' ? 'del' : delim.length === 2 ? 'strong' : 'em';
				wrap(tag, text.slice(i + delim.length, closer));
				i = closer + delim.length;
				matched = true;
				break;
			}
			if (matched) continue;

			buffer += ch;
			i++;
		}
		flush();
	}

	// =========================================
	// =========================================
	// ======= 3/ Block Parsing ================
	// =========================================
	// =========================================

	function _isBlank(line) {
		return /^\s*$/.test(line);
	}

	function _indentOf(line) {
		return /^ */.exec(line)[0].length;
	}

	/** Splits a table row into trimmed cell sources. */
	function _tableCells(line) {
		var trimmed = line.trim().replace(/^\|/, '').replace(/\|$/, '');
		var cells = [];
		var current = '';
		for (var i = 0; i < trimmed.length; i++) {
			var ch = trimmed.charAt(i);
			if (ch === '\\' && trimmed.charAt(i + 1) === '|') {
				current += '|';
				i++;
			} else if (ch === '|') {
				cells.push(current.trim());
				current = '';
			} else {
				current += ch;
			}
		}
		cells.push(current.trim());
		return cells;
	}

	/** True when a line starts a block other than a paragraph continuation. */
	function _startsBlock(line) {
		return (
			FENCE.test(line) ||
			HEADING.test(line) ||
			THEMATIC_BREAK.test(line) ||
			BLOCKQUOTE.test(line) ||
			LIST_ITEM.test(line) ||
			DETAILS_OPEN.test(line) ||
			DETAILS_CLOSE.test(line) ||
			EMPTY_ANCHOR.test(line)
		);
	}

	/**
	 * True when a line closes a fenced block: the fence character alone, at least
	 * as many times as in the opening run. A line with an info string is content.
	 * @param {string} line
	 * @param {string} marker - Opening fence run.
	 * @return {boolean}
	 */
	function _closesFence(line, marker) {
		var run = line.trim();
		return run.indexOf(marker) === 0 && run === marker.charAt(0).repeat(run.length);
	}

	/**
	 * Returns the index of the fenced block's last line (its closing fence, or
	 * the last line when the fence never closes), mirroring _renderBlocks.
	 * @param {string[]} lines
	 * @param {number} start - Index of the opening fence line.
	 * @param {string} marker - Opening fence run.
	 * @return {number}
	 */
	function _fenceEnd(lines, start, marker) {
		var i = start + 1;
		while (i < lines.length && !_closesFence(lines[i], marker)) i++;
		return Math.min(i, lines.length - 1);
	}

	/**
	 * Finds the </details> closing the fold opened just before lines[start],
	 * skipping fenced code and nested folds.
	 * @param {string[]} lines
	 * @param {number} start - First line inside the fold.
	 * @return {number} Index of the closing line, or lines.length when unclosed.
	 */
	function _foldEnd(lines, start) {
		var depth = 1;
		for (var i = start; i < lines.length; i++) {
			var fence = FENCE.exec(lines[i]);
			if (fence) {
				i = _fenceEnd(lines, i, fence[1]);
				continue;
			}
			if (DETAILS_OPEN.test(lines[i])) depth++;
			else if (DETAILS_CLOSE.test(lines[i]) && --depth === 0) return i;
		}
		return lines.length;
	}

	/**
	 * Appends a fold summary: inline Markdown where <b>/<strong> pairs become
	 * strong elements and every other tag stays literal text.
	 * @param {string} text - Source between <summary> and </summary>.
	 * @param {Node} parent - The summary element.
	 * @param {Object} options
	 */
	function _appendSummary(text, parent, options) {
		var last = 0;
		var match;
		SUMMARY_STRONG.lastIndex = 0;
		while ((match = SUMMARY_STRONG.exec(text)) !== null) {
			if (match.index > last) _parseInline(text.slice(last, match.index), parent, options, false);
			var strong = document.createElement('strong');
			_parseInline(match[2], strong, options, false);
			parent.appendChild(strong);
			last = SUMMARY_STRONG.lastIndex;
		}
		if (last < text.length) _parseInline(text.slice(last), parent, options, false);
	}

	/**
	 * Renders the fold whose <details> line is lines[start].
	 * @return {number} Index of the first line after the fold.
	 */
	function _renderFold(lines, start, parent, options) {
		var details = document.createElement('details');
		if (DETAILS_OPEN.exec(lines[start])[1]) details.setAttribute('open', '');
		var end = _foldEnd(lines, start + 1);
		var inner = lines.slice(start + 1, end);
		var first = 0;
		while (first < inner.length && _isBlank(inner[first])) first++;
		var summary = first < inner.length ? SUMMARY.exec(inner[first]) : null;
		if (summary) {
			var summaryEl = document.createElement('summary');
			_appendSummary(summary[1], summaryEl, options);
			details.appendChild(summaryEl);
			inner = inner.slice(first + 1);
		}
		_renderBlocks(inner, details, options, false);
		parent.appendChild(details);
		return end + 1;
	}

	/**
	 * Renders block-level Markdown lines into a parent element.
	 * @param {string[]} lines
	 * @param {Node} parent
	 * @param {Object} options
	 * @param {boolean} tight - Inside a tight list item: paragraphs are unwrapped.
	 */
	function _renderBlocks(lines, parent, options, tight) {
		var i = 0;
		while (i < lines.length) {
			var line = lines[i];

			if (_isBlank(line)) {
				i++;
				continue;
			}

			var fence = FENCE.exec(line);
			if (fence) {
				var marker = fence[1];
				var codeLines = [];
				i++;
				while (i < lines.length && !_closesFence(lines[i], marker)) {
					codeLines.push(lines[i]);
					i++;
				}
				i++;
				var pre = document.createElement('pre');
				var code = document.createElement('code');
				code.appendChild(document.createTextNode(codeLines.join('\n')));
				pre.appendChild(code);
				parent.appendChild(pre);
				continue;
			}

			var heading = HEADING.exec(line);
			if (heading) {
				// The tag is the level a screen reader reads (options.headingTag, from
				// topLevel); the class keeps the Markdown level, which the look follows.
				var level = heading[1].length;
				var h = document.createElement(
					'h' + (options.headingTag ? options.headingTag(level) : level)
				);
				h.className = 'md-h' + level;
				_parseInline(heading[2] || '', h, options, false);
				parent.appendChild(h);
				i++;
				continue;
			}

			if (THEMATIC_BREAK.test(line)) {
				parent.appendChild(document.createElement('hr'));
				i++;
				continue;
			}

			if (DETAILS_OPEN.test(line)) {
				i = _renderFold(lines, i, parent, options);
				continue;
			}

			// A stray fold end and an empty anchor render nothing, as on GitHub.
			if (DETAILS_CLOSE.test(line) || EMPTY_ANCHOR.test(line)) {
				i++;
				continue;
			}

			if (BLOCKQUOTE.test(line)) {
				var quoted = [];
				while (i < lines.length && BLOCKQUOTE.test(lines[i])) {
					quoted.push(BLOCKQUOTE.exec(lines[i])[1]);
					i++;
				}
				var quote = document.createElement('blockquote');
				_renderBlocks(quoted, quote, options, false);
				parent.appendChild(quote);
				continue;
			}

			if (LIST_ITEM.test(line)) {
				i = _renderList(lines, i, parent, options);
				continue;
			}

			if (
				line.indexOf('|') !== -1 &&
				i + 1 < lines.length &&
				TABLE_SEPARATOR.test(lines[i + 1]) &&
				lines[i + 1].indexOf('-') !== -1
			) {
				var table = document.createElement('table');
				var headRow = document.createElement('tr');
				_tableCells(line).forEach(function (cell) {
					var th = document.createElement('th');
					_parseInline(cell, th, options, false);
					headRow.appendChild(th);
				});
				var thead = document.createElement('thead');
				thead.appendChild(headRow);
				table.appendChild(thead);
				var tbody = document.createElement('tbody');
				i += 2;
				while (i < lines.length && !_isBlank(lines[i]) && lines[i].indexOf('|') !== -1) {
					var row = document.createElement('tr');
					_tableCells(lines[i]).forEach(function (cell) {
						var td = document.createElement('td');
						_parseInline(cell, td, options, false);
						row.appendChild(td);
					});
					tbody.appendChild(row);
					i++;
				}
				table.appendChild(tbody);
				parent.appendChild(table);
				continue;
			}

			// Paragraph: consecutive lines, each newline rendered as a hard break
			// the way GitHub renders release notes.
			var paragraph = [line.trim()];
			i++;
			while (i < lines.length && !_isBlank(lines[i]) && !_startsBlock(lines[i])) {
				paragraph.push(lines[i].trim());
				i++;
			}
			var target = parent;
			if (!tight) {
				target = document.createElement('p');
				parent.appendChild(target);
			}
			paragraph.forEach(function (source, index) {
				if (index > 0) target.appendChild(document.createElement('br'));
				_parseInline(source, target, options, false);
			});
		}
	}

	/**
	 * Renders one list (and its nested content) starting at lines[start].
	 * @return {number} Index of the first line after the list.
	 */
	function _renderList(lines, start, parent, options) {
		var first = LIST_ITEM.exec(lines[start]);
		var baseIndent = first[1].length;
		var ordered = /\d/.test(first[2]);
		var list = document.createElement(ordered ? 'ol' : 'ul');
		if (ordered) {
			var startNumber = parseInt(first[2], 10);
			if (startNumber !== 1) list.setAttribute('start', String(startNumber));
		}
		var items = [];
		var loose = false;
		var i = start;

		while (i < lines.length) {
			var match = LIST_ITEM.exec(lines[i]);
			if (match && match[1].length === baseIndent && /\d/.test(match[2]) === ordered) {
				var contentIndent =
					baseIndent + match[2].length + (match[3] ? match[3].length - (match[4] || '').length : 1);
				var item = { lines: [match[4] || ''], contentIndent: contentIndent };
				items.push(item);
				i++;
				continue;
			}
			var current = items[items.length - 1];
			if (_isBlank(lines[i])) {
				// A blank line continues the item only when indented content follows.
				var next = i + 1 < lines.length ? lines[i + 1] : '';
				var nextMatch = LIST_ITEM.exec(next);
				var continues = !_isBlank(next) && _indentOf(next) > baseIndent;
				var sibling =
					nextMatch && nextMatch[1].length === baseIndent && /\d/.test(nextMatch[2]) === ordered;
				if (!continues && !sibling) break;
				loose = true;
				current.lines.push('');
				i++;
				continue;
			}
			if (_indentOf(lines[i]) > baseIndent) {
				current.lines.push(lines[i].slice(Math.min(_indentOf(lines[i]), current.contentIndent)));
				i++;
				continue;
			}
			// Lazy continuation of the item's paragraph.
			if (!_startsBlock(lines[i])) {
				current.lines.push(lines[i].trim());
				i++;
				continue;
			}
			break;
		}

		items.forEach(function (item) {
			var li = document.createElement('li');
			var task = /^\[([ xX])\][ \t]+/.exec(item.lines[0]);
			if (task) {
				li.className = 'task-list-item';
				li.appendChild(document.createTextNode(task[1] === ' ' ? '\u2610 ' : '\u2611 '));
				item.lines[0] = item.lines[0].slice(task[0].length);
			}
			_renderBlocks(item.lines, li, options, !loose);
			list.appendChild(li);
		});
		parent.appendChild(list);
		return i;
	}

	// =========================================
	// =========================================
	// ======= 4/ Public API ===================
	// =========================================
	// =========================================

	/**
	 * Replaces a container's children with the rendered Markdown.
	 * @param {Element} container - Receiving element.
	 * @param {string} source - Untrusted Markdown source.
	 * @param {{allow: function(string): boolean, open: function(string)}} options
	 *   allow() decides which https: URLs become clickable; open() receives the
	 *   URL of a clicked link. Without them every link renders as plain text.
	 *   topLevel (1 to 6), when given, is the level the shallowest heading is
	 *   built at, the others following without a gap: a release body's « ### »
	 *   becomes an h2 under the window's h1. The tag is the level read
	 *   (HTML_CodeSniffer's G141 and the screen readers read the tag, not an
	 *   aria-level); the class md-h1 to md-h6 keeps the Markdown level, which
	 *   the pages' styles follow, so each heading keeps its look.
	 */
	function renderMarkdownInto(container, source, options) {
		if (!container) throw new Error('renderMarkdownInto requires a container element');
		var settings = options || {};
		if (settings.topLevel !== undefined) _checkTopLevel(settings.topLevel);
		var text = typeof source === 'string' ? source : '';
		// HTML comments are invisible on GitHub; everything else stays literal.
		text = _withoutComments(text.replace(/\r\n?/g, '\n')).replace(/\t/g, '    ');
		var lines = text.split('\n');
		container.replaceChildren();
		_renderBlocks(lines, container, settings, false);
		if (settings.topLevel === undefined) return;
		// The first pass finds the levels the body uses; the second builds each
		// heading at the level it is read at.
		var headingTag = _headingTags(container, settings.topLevel);
		if (!headingTag) return;
		var leveled = {};
		for (var name in settings) {
			if (Object.prototype.hasOwnProperty.call(settings, name)) leveled[name] = settings[name];
		}
		leveled.headingTag = headingTag;
		container.replaceChildren();
		_renderBlocks(lines, container, leveled, false);
	}

	/**
	 * Removes each closed HTML comment in one left-to-right scan, which resumes
	 * after the comment it removed: the text left around a comment is never
	 * read again, so removing one cannot join its neighbours into a new comment
	 * that would be hidden too. An unclosed "<!--" stays literal text, like the
	 * rest of the body, which only ever reaches the page through text nodes.
	 * @param {string} text - Markdown source with "\n" line ends.
	 * @returns {string} The source without its comments.
	 */
	function _withoutComments(text) {
		var parts = [];
		var position = 0;
		for (;;) {
			var start = text.indexOf('<!--', position);
			if (start === -1) break;
			var end = text.indexOf('-->', start + 4);
			if (end === -1) break;
			parts.push(text.slice(position, start));
			position = end + 3;
		}
		parts.push(text.slice(position));
		return parts.join('');
	}

	/** Refuses a topLevel that is not a heading level. */
	function _checkTopLevel(topLevel) {
		if (!(topLevel >= 1 && topLevel <= 6 && topLevel % 1 === 0))
			throw new Error('renderMarkdownInto topLevel must be an integer from 1 to 6');
	}

	/**
	 * Maps each Markdown level the container's headings use to the level it is
	 * read at: from topLevel down, keeping their gaps closed.
	 * @param {Element} container - The body rendered at its Markdown levels.
	 * @param {number} topLevel - The level of the shallowest heading.
	 * @returns {?function(number): number} Null when the body has no heading.
	 */
	function _headingTags(container, topLevel) {
		var levels = [];
		(function collect(node) {
			// children: the elements (a test double may list its text nodes there too).
			var kids = node.children || node.childNodes;
			for (var c = 0; c < kids.length; c++) {
				var child = kids[c];
				if (child.nodeType !== 1) continue;
				if (/^h[1-6]$/i.test(child.tagName)) levels.push(Number(child.tagName.slice(1)));
				else collect(child);
			}
		})(container);
		if (!levels.length) return null;
		// Each distinct level, shallowest first, takes the next level from topLevel.
		var distinct = levels
			.filter(function (level, index) {
				return levels.indexOf(level) === index;
			})
			.sort();
		return function (level) {
			return Math.min(6, topLevel + distinct.indexOf(level));
		};
	}

	global.renderMarkdownInto = renderMarkdownInto;
})(window);
