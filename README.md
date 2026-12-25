<p align="center"><img src="icon/icon.png" width="128" alt="MenuHover icon"></p>
<h1 align="center">MenuHover</h1>
<p align="center">Hides your Mac's menu titles and status icons until you hover over the menu bar.</p>

![Menus and icons fade in when the pointer reaches the menu bar and fade out when it leaves](docs/demo.gif)

macOS 27 has a hidden setting that hides File, Edit, View and the other menu titles until you hover over the menu bar. MenuHover turns it on for you, and does the same for the status icons on the right. The Apple menu, the app name and the system icons beside the clock stay.

- Hover on any display to reveal the status icons on all displays together. The menu titles on the left follow the pointer on each display separately.
- Hovering can show both sides, or only the side you point at.
- Each side can also stay always visible or always hidden.
- Clicks go straight to the icon you clicked. While its menu or popover is open, the icons stay.
- When the pointer is somewhere else, the app does nothing.

## Settings

Click the MenuHover icon to turn hiding on or off. Right-click it for the settings.

<img src="docs/menu.png" width="320" alt="The right-click menu with separate settings for menus and icons">

If you hide the icons completely, the MenuHover icon goes with them. Open the app again to get this menu.

## How light is it

Measured on a MacBook Air with an M2 and an external display.

| | |
|---|---|
| CPU when the pointer is elsewhere | 0.0% |
| Memory after repeated hovers | About 49 MB |

No timer runs in the background. The app follows the mouse only while the pointer is in the menu bar, and checks twice a second for as long as a menu opened from it stays open.

## Requirements

- macOS 27 on Apple silicon

## Install

The release download is signed with an Apple Developer ID certificate and notarized by Apple. If you'd rather not trust a prebuilt binary, you can build it yourself.

### Download

1. Download [MenuHover.zip](https://github.com/ninoc-dev/menu-hover/releases/latest/download/MenuHover.zip) and unzip it.
2. Move `MenuHover.app` to `/Applications` (don't run it directly from Downloads).
3. Open MenuHover from `/Applications` and grant **Full Disk Access** when prompted, then choose **Quit & Reopen**.

### Build it yourself

You need Xcode or the Command Line Tools with the macOS 27 SDK.

```sh
git clone https://github.com/ninoc-dev/menu-hover.git
cd menu-hover
./build.sh
```

The script builds the app, copies it to `/Applications` and opens it. If you have your own Apple Development or Developer ID certificate, it signs the app with that, and the permissions survive a rebuild.

The app adds itself to your login items on the first launch. You can turn that off in its menu.

### Permissions

**Full Disk Access** is required. macOS keeps the menu bar setting in a protected folder and offers no smaller permission for it. MenuHover reads and writes that one setting.

**Accessibility** is needed only if you want the two sides to react separately, or the menus always hidden. macOS shows the menus as soon as it notices the pointer anywhere in the menu bar, so MenuHover has to keep the pointer from it until you click.

The app makes no network connections and collects nothing. It is about 700 lines of Swift, so you can check.

## Uninstall

Right-click the icon and choose **Restore Menu Bar and Quit**, then delete the app from `/Applications`.

If you deleted the app first and the menus are still hidden, run this:

```sh
defaults -container com.apple.MenuBar delete com.apple.MenuBar MenuBarShowMenuItemsOnHover
```

## How it works

**Menus.** The app sets `MenuBarShowMenuItemsOnHover` in `com.apple.MenuBar`. macOS does the hiding and the fade.

**Icons.** MenuHover places blank status items next to its icon. When the icons need to hide, the blanks take up enough space to put the icons into overflow on every display. On hover, the blanks grow past half the width of the widest display. macOS ignores items that wide, so the icons can fade back into their usual positions. A short delay keeps them visible when the pointer briefly leaves the bar or moves between displays.

**Pointer.** Invisible windows over the menu bar tell the app when the pointer arrives, so it doesn't have to track the mouse all the time.

[`BarController.swift`](BarController.swift) handles hover and clicks, [`IconHider.swift`](IconHider.swift) manages the spacers, and [`main.swift`](main.swift) has the settings menu.

## Known limits

- The hidden setting is not documented. Apple can change or remove it in any update.
- Icons to the right of MenuHover stay visible. Hold ⌘ and drag the MenuHover icon to choose where hiding starts.
- macOS may show its overflow arrow (`«`) when space is tight. The system screen recording indicator can move when the icons appear or disappear.
- When the sides are separate, clicking an icon also shows the menus, because macOS then notices the pointer.

## Credits

[@itspdfu](https://x.com/itspdfu) posted the hidden setting on X.

## License

[MIT](LICENSE)
