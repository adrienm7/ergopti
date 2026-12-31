# Published Linux updaters

What an installed Linux version checks before it installs a new tarball,
copied byte for byte from its tag: the functions `split_lines`,
`archive_listings_canonical`, `staged_shared_root` and `validate_candidate` of
its `installer.lua`.

- `v1.0.10.lua.frozen`: v1.0.10 to v1.1.5 (the same bytes in both tags);
- `v1.2.0.lua.frozen`: v1.2.0 and the v1.2.1 dev builds.

They are a record of shipped code and are never edited. The `.frozen`
extension keeps them out of the source lints.
`tools/test/test-linux-published-updaters.cjs` pins their SHA-256 and runs them.
v1.0.9 and older are held by `tools/test/test-linux-legacy-update-probes.cjs`.

Delete a file once no update from its versions is supported any more.
