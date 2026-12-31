<!-- apps/ergoptia/docs/research/desktop-widgets.md -->

# Widgets on the desktop of a computer

Studied on 31 December 2026, before the widgets were built. The question: how can
a widget stand on the desktop of Windows, macOS and Linux without a paid
certificate and without a store, with one drawing for the three systems?

## The answer

The app draws its own windows, at the level of the desktop. One engine, written
once in the small shared Lua, turns the stored statistics into a list of shapes;
each system only paints shapes. The widget galleries of the systems themselves
are left aside: each asks for a signature the app does not have.

## What each system offers

### macOS: WidgetKit

A WidgetKit widget is an extension inside a signed application.

- The extension must be sandboxed, or the system never registers it
  ([Claude-God #59](https://github.com/Lcharvol/Claude-God/pull/59)).
- With an ad hoc signature it can be registered, but there is no team, so no App
  Group: the widget reads a file through a sandbox exception (same source).
- An ad hoc signature changes at each build, and one project reports that the
  widget would leave the gallery after an update
  ([imperator-widget-clock](https://github.com/goranimperator/imperator-widget-clock)).
- These are developers' reports. No Apple page promises that an ad hoc extension
  works, and none of the pages read shows one drawn on a Mac without a
  developer's certificate.

So: possible to try on a real Mac one day, not something to build on. It would
also be a second drawing, in SwiftUI, and the system decides when it refreshes.

### Windows: the Widgets board

- The provider is registered by an MSIX manifest
  ([Microsoft](https://learn.microsoft.com/en-us/windows/apps/develop/widgets/implement-widget-provider-win32)),
  and the board exists on Windows 11 only.
- A program outside the store can get an identity, but its package must be signed
  with a certificate the computer trusts
  ([Microsoft](https://learn.microsoft.com/en-us/windows/apps/desktop/modernize/grant-identity-to-nonpackaged-apps)):
  a paid one, or one the user adds to the trusted people. Asking a user to trust
  a certificate is not acceptable.
- The drawing is a JSON card of the board: no gauge, no heat map, no curve of ours.

### Linux

- Plasma takes QML plasmoids and GNOME takes JavaScript extensions tied to each
  version of the shell: two more drawings, and nothing for the other desktops.
- A window of the desktop type works on X11 with any window manager that follows
  the standard hints.
- Under Wayland a program does not choose where its window stands. The layer-shell
  protocol gives that right on KDE and the wlroots compositors; GNOME does not
  offer it to programs ([Mutter #973](https://gitlab.gnome.org/GNOME/mutter/-/issues/973)).
  There the widgets go through XWayland, as the speed widget does today.

## One drawing for all: the ways compared

| Way                                      | Drawings to write         | Processes            | Memory per widget   | Survives a crash of it  |
| ---------------------------------------- | ------------------------- | -------------------- | ------------------- | ----------------------- |
| Web view per widget                      | 1 (HTML)                  | several per web view | see « Measures »    | yes, another process    |
| One web view for all, as large as screen | 1 (HTML)                  | several              | the same, shared    | yes                     |
| Shapes painted by the app                | 1 (Lua) and 3 painters    | none                 | the bitmap          | the painting is guarded |
| Native galleries                         | 3 or 4, in four languages | those of the system  | those of the system | yes                     |

- A web view starts a browser: Microsoft writes that each one creates its own set
  of processes
  ([performance of WebView2](https://learn.microsoft.com/en-us/microsoft-edge/webview2/concepts/performance)).
  That is too much for a number that changes once a minute.
- One transparent web view over the screen would swallow the clicks meant for the
  desktop, or none at all.
- Shapes cost nothing between two drawings: a window keeps its picture. No timer
  runs while no widget is shown.

The app already has all three painters: GDI+ for the Windows speed widget,
hs.canvas on macOS, Cairo on Linux. The small shared Lua is already compiled to
AutoHotkey (tools/lib/shared-lua), so Windows runs the same engine as the others.

## Measures

Taken on 31 December 2026 on Linux (Debian container, virtual display, GTK 3 and
WebKitGTK 4.1). Memory is the proportional share (PSS) of the whole process tree;
each widget is a window of 320 × 160.

| What stands on the desktop | More memory | Processes in all |
| -------------------------- | ----------- | ---------------- |
| 1 drawn window             | 0.1 MB      | 1                |
| 6 drawn windows            | 0.2 MB      | 1                |
| 1 web view                 | 225.6 MB    | 3                |
| 6 web views                | 658.7 MB    | 8                |

The picture the display server keeps for a drawn window is not in the first two
lines: about 0.2 MB each at this size. The sandbox of WebKit was off for the
measure. Windows and macOS are to be measured on a real computer; Microsoft
describes the same family of processes for WebView2.

What one refresh costs, measured on the same machine with the widgets as built, a
year of statistics and every kind of drawing. The Windows line is the real driver
code under Wine, which is not a real Windows.

| Work                                  | Linux               | Windows, under Wine |
| ------------------------------------- | ------------------- | ------------------- |
| Computing ten widgets                 | 1.3 ms              | about 10 ms         |
| Painting ten widgets                  | 8 ms                | about 25 ms         |
| The live speed alone, twice a second  | 0.3 ms              | 1.5 ms              |
| A turn after which nothing changed    | no drawing computed | no drawing computed |
| Memory of ten widgets, fonts included | 10 MB               | not measured        |

A refresh happens at most once a minute on macOS and Linux and once every five
minutes on Windows, and only when something was typed since. The statistics are read
by another process on Windows and Linux, and one query at a time on macOS. Without a
widget there is no turn at all.

## How the windows behave

| Need                      | Windows                                          | macOS                              | Linux                                 |
| ------------------------- | ------------------------------------------------ | ---------------------------------- | ------------------------------------- |
| Under the other windows   | bottom of the z-order, never activated           | level just above the desktop icons | « below » hint, X11 and XWayland      |
| Above the other windows   | topmost                                          | floating level                     | « above » hint                        |
| After « Show desktop »    | raised above the desktop, put back after         | stationary behavior                | desktop hints; depends on the desktop |
| Never takes the keyboard  | no-activate style                                | a canvas takes no key              | accept-focus off                      |
| Hidden on a shared screen | excluded from capture, Windows 10 2004 and later | no promise, see below              | no promise, see below                 |

- Rainmeter keeps its skins on the desktop by watching where the desktop's own
  window stands and raising its windows while the desktop is shown
  ([System.cpp](https://raw.githubusercontent.com/rainmeter/rainmeter/master/Library/System.cpp)).
  It does so with a timer of 250 ms and an event of the foreground window; the app
  uses the event alone, since it already listens to it.
- A canvas gets clicks only from one level above the desktop icons
  ([hs.canvas](https://hammerspoon.org/docs/hs.canvas.html)): the widgets stand there.
- Capture. Windows lets a program leave its window out of the pictures
  ([SetWindowDisplayAffinity](https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-setwindowdisplayaffinity)),
  and says itself that it is no security. macOS stopped honoring its own flag from
  macOS 15 ([Apple forums](https://developer.apple.com/forums/thread/792152)), and
  hs.canvas does not offer it. X11 has nothing of the kind. So a widget is hidden
  as a whole when the app can tell that something is shared, recorded or
  presented, the setting says « when it can be told », and no widget shows a typed
  word unless the user asks for it.

## Readable on any wallpaper

A widget has its own ground, taken from the theme. The transparency a user can
choose stops where the text would fall under 7:1 over the worst wallpaper, white
or black: the limit is computed from the tokens, not typed.

## Risks

- « Show desktop » on Windows and the level on each Linux desktop need a real
  computer: a virtual display cannot prove them.
- The three painters measure text differently. The engine gives each text a box
  and a longest width, and the painter shrinks the text that is too wide.
