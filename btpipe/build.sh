#!/bin/bash
# Builds btpipe 0.3.0 from its reviewed commit with this folder's patch applied.
# The patch adds headphone volume control for driver-free streaming. Needs Rust (brew install rust).
set -euo pipefail
cd "$(dirname "$0")"
COMMIT=d1aea009af3a49b455b126db575cddb568ec0d86
if [ ! -d source/.git ]; then
  git clone -q https://github.com/situ2001/btpipe source
fi
cd source
git checkout -q --force "$COMMIT"
git clean -qfd -e target
git submodule update --init -q
[ -f ../volume.patch ] && git apply ../volume.patch
# Keep this Mac's user name and folders out of the finished program.
SEP=$'\x1f'
export CARGO_ENCODED_RUSTFLAGS="--remap-path-prefix=${CARGO_HOME:-$HOME/.cargo}=/cargo${SEP}--remap-path-prefix=$PWD=/btpipe${SEP}--remap-path-prefix=$HOME=/home"
cargo build --release --locked
