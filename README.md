# Notification Center

An [Omarchy](https://omarchy.org) bar widget that keeps the notifications you were sent. A bell on the right of the bar, a dot on it when something has come in, and a panel of everything you were told, still there tomorrow.

Omarchy shows a notification once. This answers the question that comes ten minutes later, in the middle of something else: *what did that say?*

<img src="screenshots/what-did-that-say.webp" alt="A pointer comes down over the notification center and reads a few cards; a stack of Slack messages comes apart under it" width="820">

> [!NOTE]
> ### New in 2.0
>
> - **A panel down the side of the screen**, as tall as a window, sliding in from the right. The cards look like the notifications they were.
> - **Frosted glass**, with the corners of your theme.
> - **Stacks.** Notifications from one app in a row lie on top of each other, and come apart under the pointer or the arrow keys.
> - **Everything from the keyboard**: arrows, Enter, Delete, Escape and Ctrl+F.
> - **Pictures are kept.** Avatars and album art sit small beside the icon of the app that sent them.
> - **Push against the edge of the screen** to have it slide out, if you want that.
> - **Dismissing shows.** A card slides off the way the panel came in.
> - **Do Not Disturb takes two clicks**, and the bell says what the notification service says.

## Install

```bash
omarchy plugin add https://github.com/jankeesvw/omarchy-notification-center.git --enable
```

Written for and tested on Omarchy 4.6; the plugin does not load on 4.0. It needs `jq` and `inotifywait`, both of which Omarchy already has.

To open it from the keyboard, add a binding to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + Delete", "Notification center", "omarchy-shell shell toggle jankeesvw.notification-center")
```

## Using it

<img src="preview.png" alt="The notification center on the right of an Omarchy desktop: a frosted glass panel of cards, with a stack of four Slack messages opened by the arrow keys" width="820">

| | |
| --- | --- |
| Up, Down | Move the selection. A stack opens as you come to it and closes behind you. |
| Enter, click | Open what the notification was about. On a closed stack, a click opens the stack. |
| Delete, right-click, × | Remove it. On a closed stack the pointer removes the whole stack. |
| Ctrl+F, `/`, the magnifier | Search everything kept. |
| Escape | Leave the search, then close the panel. |
| Clear | Empty the panel. |
| The bell in the panel | Do Not Disturb: the bell brings out the button, the button does it. Right-clicking the bell in the bar opens the panel with that button out. |

### Stacks

Notifications that arrive one after another from the same app lie on top of each other, newest up. Under the pointer the next two come out as strips, a title and a line of text each, and a click on one is a click on that notification. The arrow keys bring out all of them.

| Closed | Under the pointer |
| --- | --- |
| <img src="screenshots/stack-closed.png" alt="Two closed stacks, from Slack and from Spotify" width="400"> | <img src="screenshots/stack-hover.png" alt="The Slack stack under the pointer, with two more messages readable below the first" width="400"> |

Only an unbroken run on one day is stacked, so the list keeps the order things arrived in, each with its own time. A critical notification is never covered, and searching shows everything apart.

### What a click does

It opens the picture the notification was about, or the web page it would have opened, or focuses the app that sent it. A Slack card opens the conversation, thread and all: Slack logs the ids of every notification it raises, and the one logged the moment this one arrived is the one it came from. Slack keeps that log for a couple of weeks; past that, or with the snap or Flatpak, the card focuses Slack.

It never runs the command the notification arrived with. That command is chosen by whoever sent the notification, so a stored one would be an attacker's command waiting for a click. Only an absolute path to an image, or an http(s) address, is kept, and it is opened by argument rather than through a shell.

### Clear

Clear draws a line under everything you have seen. The panel empties, and what was in it ages out through the ordinary retention limits instead of being deleted on the spot. Nothing is destroyed by that click, so nothing has to be confirmed.

## Frosted glass

The panel lets a blurred picture of what is behind it through, and the cards on it stay solid enough to read. Hyprland draws the blur, and Omarchy leaves it off by default, so switch it on in `~/.config/hypr/looknfeel.lua`:

```lua
hl.config({
  decoration = {
    blur = { enabled = true, size = 8, passes = 3, noise = 0.02, vibrancy = 0.2, brightness = 0.9 },
  },
})
```

While blur is off, or with `Background` set to `Solid`, the panel has your theme's plain colour. It follows the theme either way, light ones included.

<img src="screenshots/light.png" alt="The same panel on Catppuccin Latte" width="620">

## Widgets

Beside the notifications there can be a column of widgets, as wide as the list: clocks, a few share prices, what you downloaded last, or anything you write yourself. The panel grows to the left for it and the notifications stay where they were.

<img src="screenshots/widgets.png" alt="The panel twice as wide: world clocks, share prices and the newest downloads on the left, the notifications on the right" width="820">

A widget is one QML file in `~/.config/omarchy/notification-center/widgets/`. There are none until you put one there, and without them the panel is as it always was. The plugin comes with three to start from:

```bash
mkdir -p ~/.config/omarchy/notification-center/widgets
cp ~/.config/omarchy/plugins/jankeesvw.notification-center/widgets/*.qml ~/.config/omarchy/notification-center/widgets/
```

| | |
| --- | --- |
| `1-clocks.qml` | Four clocks in other time zones, white by day and black at night. |
| `2-stocks.qml` | Prices from Yahoo Finance with a line for the day so far. No key needed; it refreshes every minute while the panel is open. |
| `3-downloads.qml` | The five newest files in `~/Downloads`. Click one to open it, or drag it into another window. |

The cities, the symbols and the number of files are at the top of each file, to change. Widgets are shown in the order of their file names, and only on a screen at least twice as wide as the panel; on a narrower one the column stays away.

### Writing one

```qml
import QtQuick

Item {
  readonly property string title: "Note"
  readonly property string detail: "for today"
  implicitHeight: words.implicitHeight

  Text {
    id: words
    text: "Milk, bread, tea"
    color: center.foreground
    font.family: center.textFamily
    font.pixelSize: 14
  }
}
```

The card around it, the title and the width are the panel's; how tall it is, is the widget's. Save the file and the open panel shows the new version, and a widget that does not load says why on its card, with the line it went wrong on. Anything Quickshell can do, a widget can do: the clocks ask `date` for time zones, the prices come from the web. `center` hands it the theme's colours and type, whether the panel is open, and a way to close it. All of that is in [`widgets/README.md`](widgets/README.md).

A widget is code, and it runs inside the shell with everything you can do yourself. Read one you got from somebody else before you put it in the folder.

## Settings

| Setting | Default | |
| --- | --- | --- |
| Mark what you have not read | Dot | `Dot`, `Highlight`, `Count` or `None` on the bell. `Highlight` colours the bell itself instead of adding anything to it. |
| Keep notifications for | 30 days | Older than this is deleted, icon and all. |
| Keep at most | 1000 | A ceiling regardless of age. |
| Clicking a notification | Auto | Opens the picture, the web page or the Slack conversation, or focuses the app. Or neither. |
| Show the message text | on | Off leaves the sender and subject only. |
| Show pictures | on | Off stops keeping copies as well. |
| Panel width | 420 | In the shell's spacing units. |
| Background | Frosted glass | Or `Solid`. See above. |
| Open at the edge of the screen | off | Push the pointer against the right edge and the panel slides out; move off it and it slides back. The keyboard stays with the window you were working in. It does nothing over a fullscreen window, or with the bar on the right. |

Leave the bell at the far right of the bar: the panel is pinned to the right edge of the screen, so a bell in the middle is a bell whose panel opens somewhere else.

## How it works

Omarchy's notification service writes notifications to disk. Older builds keep only the last ten per-notification files; newer builds keep up to a day and 100 closed notifications in `history.json`. This reads every history rewrite and copies new entries, icon and all, into an archive of its own. On newer builds a notification reaches the center when it closes; `live.json` and `quiet.json` are left alone.

Cameras and screenshot tools hand their file to the notification's action rather than setting an image on it, so the path is read out of there and a scaled copy is kept.

Avatars and album art are sent along with the notification itself, and the service draws those and lets go of them. So a small helper, `bin/notification-pictures`, listens on the session bus for notifications being sent, and for nothing else, and puts the picture aside until the notification is archived. It is Python, standard library only. Without `python3` or `busctl`, or with `Show pictures` off, it does not run and everything else works the same.

## Where things are kept

`~/.local/state/omarchy-notification-center/`, one line of JSON per notification plus a copy of every icon and picture. The directory is `0700` and the archive `0600`, and only files that are actually images are copied into it.

Worth knowing for one reason: **that is every notification you have been sent**, chat messages and two-factor codes included. It never leaves the machine, but it is not something to sync or back up carelessly. `Keep notifications for` is the setting that limits the damage, and one day is a perfectly reasonable answer to it.

Removing the plugin leaves the archive alone, on purpose:

```bash
omarchy plugin remove jankeesvw.notification-center
rm -rf ~/.local/state/omarchy-notification-center
```

## The command line

`bin/notification-center` is the storage side, and how you search further back than the panel loads:

```
list [LIMIT]       the archive as JSON, newest first
remove KEY...      drop these notifications
clear              draw a line under all of them
seed [N]           fill it with test traffic
backfill           give older entries the picture their action points at
```

`watch`, `sync`, `seen`, `unread` and `prune` are in there too; everything prints JSON.

```bash
# everything Slack sent you last week, as text
notification-center list 2000 | jq -r '.[] | select(.app == "Slack") | "\(.summary): \(.body)"'
```

## Tests

Run `node --test` from the plugin directory for the JavaScript unit tests and the store's CLI tests. The CLI tests use synthetic notifications in scratch directories and need `jq`; watcher tests also need `inotifywait` and `setpriv`. Tests whose dependencies are missing are skipped.

## Licence

MIT.
