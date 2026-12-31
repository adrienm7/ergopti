<!-- packages/features/touch-keyboard/docs/widgets.md -->

# The widgets of the home screen

Both phones show the same widgets from the same numbers. [`widgets.json`](../catalog/common/widgets.json) lists them,
[`widget_vectors.json`](../tests/common/unit/widget_vectors.json) holds what each one shows for what a phone has stored,
and the names and texts are the `phone_widgets.*` keys of the i18n package. Java and Swift answer the same cases; each
system draws the answer its own way.

## What is stored

The typing statistics keep, for each day of the last 365, the keys, the errors, the milliseconds, the characters the
keyboard wrote by itself and those they replaced. The widgets add:

- to each day, the characters saved by the hotstrings, by the completion and by the corrections. A day written by an
  earlier version has none of the three: its total counts, its split does not;
- the same eight numbers for each hour of the last `hoursDays` days;
- one running total for each key of each layout, for each language and, on Android, for each application. These are
  counted only from the moment a widget that shows them was added (`counts`), and erased with the last one. The keys have
  no date: a total of one day could be read as the letters of a short text. Beyond `keysMost` all the keys of a layout are
  halved, so that a new habit replaces an old one.

Turning the statistics off, or erasing them, does the same to all of these.

## States

- `off`: the statistics are turned off and the widget reads them. It says so and opens the setting.
- `empty`: nothing to show yet. It says so and never shows a zero in the place of a number that is not known.
- `ready`: the content below.
- A `private` widget hides its content while the phone is locked, on every system that can show it there.

## How each number is computed

Half rounds up. « before » is what a number is compared with; without it, or when it is 0, there is no change.

| Number           | Rule                                                                                                                       |
| ---------------- | -------------------------------------------------------------------------------------------------------------------------- |
| characters saved | written by the keyboard minus replaced, never under 0                                                                      |
| speed            | (keys + characters saved) / 5 per minute of typing, as on the page of the statistics                                       |
| words            | (keys − 2 × errors + written by the keyboard − replaced) / 5, never under 0: an error is a key and takes one away          |
| accuracy         | 100 − the share of the errors among the keys, in %                                                                         |
| time             | whole minutes                                                                                                              |
| time saved       | the time of typing × characters saved / keys, in whole minutes: what the user would have needed at the same pace           |
| change           | (now − before) / before, in %; for the accuracy, the difference in points                                                  |
| shares           | whole percents that add up to 100: the largest remainders take what the rounding leaves, the first of two equal ones first |

| Widget                             | Rule                                                                                                                                                                                                                                                        |
| ---------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `speed_day`                        | the hours of today with at least `hourLeastMs` of typing, from the first to the last; `best` is the fastest, the first of two equal ones; the change is against yesterday                                                                                   |
| `speed_trend`                      | one point per day, or per month over 365 days, with at least `dayLeastMs` of typing; the change is against the period of the same length just before, which 365 days do not have                                                                            |
| `goal`                             | `percent` is rounded down, so 100 is only shown once the goal is reached; `week` is the current week from its first day in the user's country, null for the days to come                                                                                    |
| `streak`                           | the days in a row with a key, or with the goal reached. A day that has just begun breaks nothing                                                                                                                                                            |
| `best_speed`, `records`            | among the days with at least `dayLeastMs` for the speed; the first of two equal days                                                                                                                                                                        |
| `accuracy`, `words`, `typing_time` | the last seven days                                                                                                                                                                                                                                         |
| `compare`                          | the last seven days and the seven before                                                                                                                                                                                                                    |
| `hours`                            | the time of each hour over `hoursDays` days, in thousandths of the busiest                                                                                                                                                                                  |
| `weekdays`                         | the mean of the words on each day of the week over `weekdaysDays` days, among the days with a key                                                                                                                                                           |
| `year`                             | `weeks` whole weeks, or the last `weeksShort` on a small size. 0 without a key, then 1 to 4 for each third of the goal: 4 is the goal reached                                                                                                               |
| `keys_heat`                        | each key in thousandths of the most used one, then the `topKeys` first in thousandths of all                                                                                                                                                                |
| `hands`                            | the fingers of the usual ten-finger typing (`fingerings.standard` of the analyzer), whatever finger touched the screen                                                                                                                                      |
| `languages`, `apps`                | the first ones, then the rest together                                                                                                                                                                                                                      |
| `tip`, `hotstring`, `find_key`     | the number of days since 1 January 1970, modulo the length of the list. A hotstring whose family is off and a key without a letter are left out of the list first                                                                                           |
| `exercise`                         | the words of `practice.json` that the keys of the layout write directly, `exerciseWords` of them from the number of days since 1 January 1970 times `exerciseWords`, modulo the length of that list; the widget shows the first, the exercise asks them all |

## Drawing

Both phones draw by the same measures, in dp on Android and in points on iOS (`look`): the corner, the gap between two
tiles, the margin of the widgets that are only touched, the height of the title that opens the page, the sizes and
weights of the texts, the share of the accent under a line (`fade`), and how far each row of keys starts, in keys.

`designs` gives the room each size needs. A widget takes the design that says the most among those drawn at `fuller` or
more of the largest scale any would get: a launcher may give two cells the width of three.

`fingers` lists the fingers from left to right, `saved` the place of each saving in a stored day, and `example` the
made-up typing of the pictures shown before anything is typed. Those numbers never reach the home screen.

## Colors

A widget wears the theme of the keyboard, or follows the light and dark of the phone. Everything comes from the
background, the key, the text and the accent of the theme (`tones`): the top of a plain background is `top` of the way to
the key (`topLight` on a light one). A tile and a track are `tile` and `track` of the way to the text, from the top of a
dark background and from the bottom of a light one: whichever is nearer to the text, so that they show everywhere.

Each text color moves toward white on a dark background, toward black on a light one, until it reaches 7 to 1 on the
background and on a tile; the marks of a chart reach 4.5 to 1. A widget may let the wallpaper through: its background is
then measured over a white wallpaper and over a black one, and `opacity` stops where plain white or black would no longer
reach 7 to 1. `transparency` is the share of that range the user takes, which is why no choice makes a text hard to read.
The tiles stay opaque.

A color never says anything alone: today, the best hour or a fall also has a label, a sign or a shape.

## A widget its user composes

[`composed_widget.json`](../catalog/common/composed_widget.json) says what one may hold: figures, a text, an image,
buttons, and a clock on the systems that draw one. The description is the same on a phone and on a computer, so that a set
of them may be shared, and
[`composed_widget_vectors.json`](../tests/common/unit/composed_widget_vectors.json) holds what each system answers.

- **Reading.** A description of another `schema`, or with a field nobody knows, is refused whole and the field is named: it
  may come from someone else, and half a widget would look like a mistake of its author.
- **Order.** `parts` come in reading order and carry no place. Each system lays them out for its own screen, so nothing has
  to be moved when a size changes. A system may gather the parts of one kind where the first of them comes, as the phones
  do.
- **Room.** `rooms` gives the most of each kind a size shows, and the most of all together (`parts`). The image is not
  counted: it lies behind the others. The first ones are drawn; the others are kept, and the editor tells which.
- **Other systems.** A part or an action this system does not have is kept too, and written back as it was.
- **Privacy.** A `private` part disappears while the screen is locked and keeps its place, so that the others do not move.
  It never enters a picture shown before the widget is added, nor a backup without being asked.
- **Reading over an image.** The image is drawn as it is, and each text on an opaque tile of the theme above it. The
  contrast is then the one of every other widget, whatever the picture.
- **Image.** The description names a file kept beside it, no larger than `image.side` on its longest side. `image.pattern`
  leaves no way out of its folder, and `image.quality` is the one it is kept with.
- **Look.** `look` holds the least height of each row and the sizes from which a figure has its whole name and a button its
  icon, so that the phones lay one out alike.
