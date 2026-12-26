# Widgets

A widget is one QML file in `~/.config/omarchy/notification-center/widgets/`. Put a file there and a second column appears beside the notifications; take the last one away and it is gone again. They are shown in the order of their names, and a file is read again the moment it is saved.

The three in this folder are examples to start from:

```bash
mkdir -p ~/.config/omarchy/notification-center/widgets
cp ~/.config/omarchy/plugins/jankeesvw.notification-center/widgets/*.qml ~/.config/omarchy/notification-center/widgets/
```

## Writing one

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

The card around it, the title and the width are taken care of. `implicitHeight` is how tall it is.

| On your Item | |
|---|---|
| `title` | Above the widget. Leave it out for none. |
| `detail` | Small, to the right of the title. |
| `titleClicked()` | A function; with it the title can be clicked. |

| `center` | |
|---|---|
| `opened` | Whether the panel is out. Run your timers on it, so nothing happens while nobody is looking. |
| `translations` | Look up strings from the notification center's catalogs with `t(key)` and `tn(key, count)`. |
| `foreground`, `accent` | The theme's colours. |
| `textFamily`, `fontFamily` | The type of the notifications, and of the bar. |
| `close()` | Closes the panel. |
| `openUrl(url)` | Opens a web page and closes the panel. |
| `carrying` | Set it while something is dragged out of the panel, so it can be dropped on the windows behind. |

Anything Quickshell has can be imported: `Quickshell.Io` to run a command or read a file, `qs.Commons` for the shell's own sizes and colours. A file that starts with a capital is not a widget but a part, which your widgets can use by its name.

A widget that does not load says why on its card, with the line it went wrong on.

## Other people's

A widget is code, and it runs inside the Omarchy shell with everything you can do yourself. Read one before you put it in the folder.
