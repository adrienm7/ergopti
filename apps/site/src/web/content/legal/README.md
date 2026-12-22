# Legal pages

The words of `/legal/*` and `/fr/legal/*`, one Markdown file per page and per language, and `facts.json` for what they
name: the publisher, the host, the contacts. `lib/server/legal.server.js` fills the `{placeholders}` and stops the build on an unknown one or an empty fact.
In a link, a placeholder is written `site:issues`, so that a Markdown reader sees an address.

- While `reviewed` is false in `facts.json`, every page says that it is a draft and asks search engines to leave it out. Set it to true once the publisher has confirmed every sentence.
- Both languages say the same thing: change them together.
- The date a page shows is the date of the last commit that changed its file.
- To add an e-mail address, set `email` in `facts.json`: it joins the contact list of every page.
- Every fact is checked against the code or the provider's own documentation before it is written here.
