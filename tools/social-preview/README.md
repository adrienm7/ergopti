<!-- tools/social-preview/README.md -->

# The social preview picture

The picture shown when a link to the repository or to the website is shared,
and at the top of the main `README.md`.

## The rule: one place

This folder is the only place where the picture lives. Everything that shows it
uses the one file, `picture/social-preview.png` (1280 x 640):

- the main `README.md` and any other document link to it by its path;
- the website serves it as `/img/social-preview.png`: the build copies it
  (`public` in `manifest/paths.json`), and its copy is not in Git;
- the video app reads it from here too.

Never edit the picture by hand, never copy it elsewhere in the repository and
never draw a second one for another use. `npm run test:social-preview` refuses a
picture older than its source, a second copy, and a link to another file.

## Change it

1. Edit `content.cjs`: the title, the cards, their features and the colors. The
   look is in `preview.css`. The product names, the logo and the letters of the
   keyboards come from their own sources: change them there.
2. Run `npm run render:social-preview`. It draws the picture, refuses one whose
   words do not fit or that is too heavy, and writes its alternative text in the
   main `README.md` and in the website's share tags. Commit all of it.
3. Once merged, upload the picture to GitHub by hand: GitHub has no API for it.
   The command prints the file and the settings page when the picture changed.

The icons are Lucide's, under `LICENSE-lucide.txt`.
