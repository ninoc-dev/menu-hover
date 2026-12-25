<p align="center"><img src="icon/icon.png" width="128" alt="MenuHover icon"></p>
<h1 align="center">MenuHover</h1>
<p align="center">Hides your Mac's menu titles and status icons until you hover over the menu bar.</p>

![Menus and icons fade in when the pointer reaches the menu bar and fade out when it leaves](docs/demo.gif)

macOS 27 has a hidden setting that hides File, Edit, View and the other menu titles until you hover over the menu bar. MenuHover turns it on for you, and does the same for the status icons on the right. The Apple menu, the app name and the system icons beside the clock stay.

- Menus on the left and icons on the right fade in where they are. Nothing slides or jumps.
- Hovering can show both sides, or only the side you point at.
- Each side can also stay always visible or always hidden.
- Clicks go straight to the icon you clicked. While its menu or popover is open, the icons stay.
- When the pointer is somewhere else, the app does nothing. I measured 0.0% CPU and 17 MB of memory on an M2.

## Settings

Click the MenuHover icon to turn hiding on or off. Right-click it for the settings.

<img src="docs/menu.png" width="320" alt="The right-click menu with separate settings for menus and icons">

If you hide the icons completely, the MenuHover icon goes with them. Open the app again to get this menu.

## Requirements

- macOS 27 on Apple silicon
- A MacBook with a notch, for hiding the icons. On other screens only the menu titles hide.
- Xcode or the Command Line Tools with the macOS 27 SDK, to build it

## Install

```sh
git clone https://github.com/ninoc-dev/menu-hover.git
cd menu-hover
./build.sh
```

The script builds the app, copies it to `/Applications` and opens it. The app adds itself to your login items on the first launch, which you can turn off in its menu.

If you have an Apple Development or Developer ID certificate, the script signs the app with it. Without one the app still runs, but macOS asks you to grant the permissions again after every rebuild.

### Permissions

**Full Disk Access** is required. macOS keeps the menu bar setting in a protected folder and offers no smaller permission for it. MenuHover reads and writes that one setting.

**Accessibility** is needed only if you want the two sides to react separately, or the menus always hidden. macOS shows the menus as soon as it notices the pointer anywhere in the menu bar, so MenuHover has to keep the pointer from it until you click.

The app makes no network connections and collects nothing. It is about 600 lines of Swift, so you can check.

## Uninstall

Right-click the icon and choose **Restore Menu Bar and Quit**, then delete the app from `/Applications`.

If you deleted the app first and the menus are still hidden, run this:

```sh
defaults -container com.apple.MenuBar delete com.apple.MenuBar MenuBarShowMenuItemsOnHover
```

## How it works

**Menus.** The app sets `MenuBarShowMenuItemsOnHover` in `com.apple.MenuBar`. macOS does the hiding and the fade.

**Icons.** macOS drops status icons that don't fit beside the notch. MenuHover makes its own icon wider than that space, so macOS fades out everything to the left of it. When you hover, it shrinks back.

**Pointer.** Invisible windows over the menu bar tell the app when the pointer arrives, so it doesn't have to track the mouse all the time.

[`BarController.swift`](BarController.swift) has the details, and [`main.swift`](main.swift) has the settings menu.

## Known limits

- The hidden setting is not documented. Apple can change or remove it in any update.
- Icons to the right of MenuHover stay visible. Hold ⌘ and drag the MenuHover icon to choose where hiding starts.
- When the sides are separate, clicking an icon also shows the menus, because macOS then notices the pointer.
- I haven't tested it with an external monitor.

## Credits

[@itspdfu](https://x.com/itspdfu) posted the hidden setting on X.

## License

[MIT](LICENSE)
