# ui-pages: mutants proven equivalent (part a)

Sources under `apps/ergoptia/src/_shared/ui/`.

- minimum_system.js L28, `(\d+[.\d]*)` to `(\d[.\d]*)`: `[.\d]*` already takes further digits, so both match the same strings and capture the same text.
- minimum_system.js L29, `^\d+[.\d]*$` to `^\d[.\d]*$`: same language, by the same argument.
- minimum_system.js L60, `index <` to `index <=`: the extra turn reads two missing parts, 0 - 0 = 0, then the loop ends with the same `false`.
- minimum_system.js L62, `difference < 0` to `<= 0`: the line runs only when `difference !== 0`.
- repository_links.js L29, `value === ''` to `false`: `new URL('')` throws and the function returns `false` anyway.
- repository_links.js L29, `''` to `"Stryker was here!"`: neither string parses as a URL, so both return `false`.
- repository_links.js L36, first `catch` body to `{}`: `parsed` stays undefined, `parsed.pathname` throws inside the next `try`, which returns `false`.
- edit_history.js L261, `page.limit === undefined` to `false`: an undefined limit reaches `create`, which applies `HISTORY_LIMIT` itself.
- host_bridge.js L84, the whole `if`, or its `typeof` side, to `false`: calling a missing `getRandomValues` throws inside the `try`, which returns `null` with no state kept.
- transfer_progress.js L112, `samples.length > 2` to `>= 2`: with two samples `samples[1]` is the one just pushed, so its age is 0 (or NaN) and never reaches the window.
- transfer_progress.js L120, `rate !== null` to `true`: `formatBytes(null)` returns `null` before doing anything else.
- transfer_progress.js L121, the four mutants of `known && rate > 0`: where the original yields `null`, the mutant passes `formatDuration` a value that is NaN, infinite or not above 0 (unknown total: `-shown / rate`; rate 0 or null: division by zero, or 0/0; rate is never negative), and it returns `null`.
- a11y_prefs.js L72, `typeof value === 'string'` to `true`: `indexOf` compares strictly, so a non-string is never found in a list of strings.
- answer_charts.js L100, `i === last` to `true`: a name before the last is moved only when held inside the width; then, moved or not, it ends past `width + AXIS_GAP`, beyond where the last name starts, so it is left out either way.
- answer_charts.js L109, the mutants of `middle(i) + half(i) <= width + LETTER * 2` (`true`, `<`, `middle - half`, `LETTER / 2`): the last name is held within the width, and another name that passes `clear` ends before the last one starts, so the bound never decides for a finite drawing with a non-negative letter size.
- answer_drawing.js L25, `i <` to `i <=`: the extra turn compares NaN, which is false, and reaches the same `throw`.
- answer_page.js L84, `written = ''` to `"Stryker was here!"`: a state is five parts joined by NUL and can equal neither.
- answer_page.js L177, `split(/\s+/)` to `split(/\s/)`: the extra empty words are dropped by `filter(Boolean)`.
- card_charts.js L56, `''` to `"Stryker was here!"`: both fail the id pattern, and the message quotes `chart.id`, not the fallback.
