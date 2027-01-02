# SqueezeJam 0.9.7 beta

- Fixed: on macOS 27, clicking the menu bar icon again didn't close the menu in 0.9.6.

# SqueezeJam 0.9.6 beta

- The menu hangs at the same height as other menus, instead of a little lower, and lines up with its icon.
- Fixed: on macOS 27, the icon wasn't highlighted while the menu was open.

# SqueezeJam 0.9.5 beta

- New name, icon and color: SqueezDAC is now SqueezeJam, in grape. Your settings carry over. To update,
  quit SqueezDAC and move it to the Trash before you open SqueezeJam.
- Fixed: turning LDAC on and off again without turning the headphones on still showed an error.
- The Mac's sound comes back within a few seconds when that happens, instead of staying muted for about 25.
- Messages in the menu use the normal text color instead of red.

# SqueezDAC 0.9.4 beta

- Fixed: turning LDAC off when the headphones were already off showed an error, although nothing was wrong.

# SqueezDAC 0.9.3 beta

- Headphones that pause when you take them off now do that with LDAC on too, and play again when you put them back on.
- The headphones are now told when music is playing. Before, some could think they weren't in use and turn themselves
  off while you were listening.
- If the headphones drop out while music is playing, it picks back up once they reconnect.
- The speaker icons sit the same distance from the volume bar as in the Mac's Sound menu.

# SqueezDAC 0.9.2 beta

- New look: the menu uses Liquid Glass and the current macOS controls. Liquid Glass needs macOS 26 or later.
- The volume works like the Mac's Sound menu. Click a speaker to change it by 10%.
- New option: untick Show bitrate for a simpler menu.
- The bitrate graph fills the full width from the start.
- The menu changes size smoothly, and stays in place while it's open.

# SqueezDAC 0.9.1 beta

- The menu bar icon is now dimmed while LDAC is off, so it's easier to tell off from on.
- Fixed: the last bitrate stayed in the menu bar after LDAC was turned off.
- The menu bar icon is redrawn only when it changes, instead of many times a second.

# SqueezDAC 0.9.0 beta

First public beta. LDAC for your Mac, from the menu bar.

**Needs** an Apple silicon Mac with macOS 15 or later, and paired headphones that support LDAC.

- Turn LDAC on and off, with your music picking up where it left off
- Live bitrate, up to 990 kbps, with Stable, Balanced and Best quality
- Headphone volume from the menu or your Mac's volume keys
- Reconnects by itself, and can open at login

**Before you install:** this beta isn't notarized by Apple, so macOS blocks it the first time you open it. The README
explains how to allow it. It has only been tested on one Mac (M4 Max, macOS 27.2.1) with the Sony WH-1000XM4, and a
macOS update could break it.

Built on [btpipe](https://github.com/situ2001/btpipe) by situ2001. LDAC is a trademark of Sony Corporation. This
project is not affiliated with Sony or Apple.
