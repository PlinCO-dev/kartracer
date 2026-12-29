#!/bin/bash
# Regenerates every generated asset. GODOT points at the engine binary.
set -e; cd "$(dirname "$0")/.."; G=${GODOT:-godot}
node tools/track.mjs; node tools/kart.mjs; python3 tools/concrete.py; python3 tools/bake.py
$G --headless --path . -s tools/rest_pose.gd; python3 tools/driver.py; $G --headless --path . --import
