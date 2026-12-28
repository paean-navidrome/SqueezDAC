# Credits

SqueezeJam is a small app around other people's hard work.

- **[btpipe](https://github.com/situ2001/btpipe) 0.3.0**, by situ2001. It connects to the headphones, captures the
  Mac's sound and streams it. SqueezeJam includes a modified copy. Apache License 2.0.
- **[libldac](https://android.googlesource.com/platform/external/libldac)**, the LDAC encoder from the Android Open
  Source Project, by Sony. btpipe includes it with a small change to its bitrate settings. Apache License 2.0.
- **The Rust libraries btpipe uses**, and Rust's standard library. Their license texts are in `btpipe/licenses`.

## Changes made to btpipe

`btpipe/volume.patch` has every change:

- The headphones' own volume can be changed while streaming without btpipe's audio driver.
- If the headphones refuse the volume connection at first, it is tried again.
- The headphones are told whether sound is playing, so they can pause when taken off and don't turn themselves off.
- Play and Pause from those headphones do exactly that, instead of switching between the two.

## Trademarks

LDAC is a trademark of Sony Corporation. SqueezeJam is an independent project. It is not made, endorsed or
certified by Sony, Apple or the authors of btpipe.

The notice that comes with libldac says that products using LDAC have to go through
[Sony's certification process](https://www.sony.net/Products/LDAC/aosp/). SqueezeJam has not been certified.
