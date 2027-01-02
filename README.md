# SqueezeJam

LDAC for your Mac. SqueezeJam is a free menu bar app that plays your Mac's sound on LDAC headphones, using the
Bluetooth that's already built in. No dongle and no audio driver.

![SqueezeJam's menu, in dark and light mode](docs/menu.png)

- Turn LDAC on and off from the menu bar
- See the live bitrate, up to 990 kbps, or hide it for a simpler menu
- Change the headphones' volume from the menu or with your Mac's volume keys
- Choose between best quality and the steadiest connection
- Reconnects by itself, and picks your music back up after switching or a dropout
- Works with headphones that pause when you take them off

> **This is a beta.** It has only been tested on one Mac (M4 Max, macOS 27.2.1) with one pair of headphones
> (Sony WH-1000XM4). It relies on private parts of macOS, so a macOS update can break it.

## What you need

- A Mac with Apple silicon, running macOS 15 or later
- Headphones that support LDAC, already paired with your Mac. Some need LDAC turned on in their own app first.

## Install

1. Download the zip from the Releases page, open it, and move SqueezeJam to your Applications folder.
2. Open it. This beta isn't notarized by Apple, so macOS will block it the first time.
3. Go to **System Settings > Privacy & Security**, scroll down, and click **Open Anyway** next to SqueezeJam.
   Only do this if you downloaded it from this project.
4. Click the sound wave in your menu bar and turn LDAC on. Allow **Bluetooth** and **System Audio Recording** when
   macOS asks. The second one is how the app gets your Mac's sound. Nothing is recorded, saved or sent anywhere
   except to your headphones.

## Good to know

- The headphones' microphone can't be used while LDAC is on.
- Turning LDAC on or off takes about 5 to 15 seconds. Your Mac's speakers stay muted during the switch.
- While LDAC is on, the volume keys control your headphones. The Mac's own volume is put back afterwards.
- LDAC is still lossy. For lossless sound, use a cable.
- After an update, macOS may ask for the two permissions again.

## If something goes wrong

- **It can't reach the headphones:** turn them off and on, wait for them to connect to your Mac, and try again.
  Disconnect them from your phone too.
- **It connects but there's no sound:** check SqueezeJam under System Audio Recording in Privacy & Security.
- **It keeps dropping out:** choose Balanced or Stable, or move closer to your Mac.

To remove the app, untick **Open at login**, quit it, and move it to the Trash.

To report a problem, include your Mac, macOS version, headphones and the app's log:

    log show --last 10m --info --predicate 'subsystem == "local.ldacswitch"'

The log can include your headphones' Bluetooth address. Remove it before you post.

## Build it yourself

You need Xcode 27 and Rust (`brew install rust`).

    ./build.sh      # creates build/SqueezeJam.app
    ./package.sh    # also creates the zip for a release, in release/
    swift test

`build.sh` downloads btpipe at a fixed version, applies `btpipe/volume.patch` and builds it. Set `SIGN_ID` to a
code-signing identity to sign with it. The app was called LDAC Switch and then SqueezDAC, and the code and log names
still say LDAC Switch.

## License

[Apache License 2.0](LICENSE). SqueezeJam is built on btpipe and libldac; see [CREDITS](CREDITS.md).
LDAC is a trademark of Sony Corporation. This project is not affiliated with Sony or Apple.
