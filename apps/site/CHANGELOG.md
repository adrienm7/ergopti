<!-- apps/site/CHANGELOG.md -->

# @ergopti/site

## Unreleased

- Moved from `src/site` into the app template: the SvelteKit sources and the
  public assets now live in `src/web/`, with the same published URLs.
- The keyboard drawings have the look of the first site again (keyviz's classic
  look, its key sizes, frame and ISO bottom row with Option), their SVG and PNG
  downloads in a bar above the frame (`downloads`, shown unless a page sets it
  false). One palette: the faces of the lighter hues are darkened as little as
  holds their white type at 7:1.
