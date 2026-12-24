# ui-pages: mutants proven equivalent (part e)

File and current line, mutant (column and replacement), proof.

- apps/ergoptia/src/\_shared/ui/redact.js:77 col 27, both anchor removals of `URL_AUTHORITY_STOP`: its only subject is the one character `charIs` reads, so one anchor suffices
- apps/ergoptia/src/\_shared/ui/redact.js:89 col 19, both anchor removals of `LINE_BREAK`: its only subject is the one character `charIs` reads, so one anchor suffices
- apps/ergoptia/src/\_shared/ui/redact.js:232 col 27 EqualityOperator `i <= source.length`: the extra turn reads '', which is not '@', and `stop` is unchanged
- apps/ergoptia/src/\_shared/ui/redact.js:413 col 10 EqualityOperator `i <= source.length`: the extra turn reads '', neither the quote nor a backslash, so the end moves one past the text, where `substring()` clamps and the scan ends either way
- apps/ergoptia/src/\_shared/ui/redact.js:414 col 47 ConditionalExpression `true`: it differs only for a backslash that ends the text, and then the end moves one past the text, where `substring()` clamps and the scan ends either way
- apps/ergoptia/src/\_shared/ui/redact.js:414 col 47 EqualityOperator `i + 1 <= source.length`: same proof as `true`, since `i < source.length` holds inside the loop
- apps/ergoptia/src/\_shared/ui/redact.js:414 col 47 ArithmeticOperator `i - 1`: same proof as `true`, since `i - 1 < source.length` always holds inside the loop
- apps/ergoptia/src/\_shared/ui/markdown.js:695 col 8 ConditionalExpression `true`: every caller passes a plain object literal, which has no inherited enumerable property for `for-in` to reach
