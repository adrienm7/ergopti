# Legal pages

The words of `/legal/*` and `/fr/legal/*`, one Markdown file per page and per language, and `facts.json` for what they
name: the publisher, the host, the contacts. `lib/server/legal.server.js` fills the `{placeholders}` and stops the build on an unknown one or an empty fact.
In a link, a placeholder is written `site:issues`, so that a Markdown reader sees an address.

- While `reviewed` is false in `facts.json`, no build contains the pages and nothing links to them. Set it to true once the publisher has approved every sentence.
- Both languages say the same thing: change them together.
- The date a page shows is the date of the last commit that changed its file.
- To add an e-mail address, set `email` in `facts.json`: it joins the contact list of every page.
- Every fact is checked against the code or the provider's own documentation before it is written here.
- What the site keeps in the browser is listed once, in `storage.json`: the key, then its line in each language. A test refuses a key without its line, and a line without its key.
