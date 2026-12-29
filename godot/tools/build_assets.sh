#!/bin/bash
# Regenerates every generated asset. GODOT points at the engine binary.
set -e; cd "$(dirname "$0")/.."; G=${GODOT:-godot}
node tools/track.mjs; node tools/kart.mjs; python3 tools/concrete.py; python3 tools/bake.py
$G --headless --path . -s tools/rest_pose.gd; python3 tools/driver.py
${BLENDER:-blender} --background --factory-startup --python-exit-code 1 --python tools/fix_driver_anatomy.py; python3 tools/make_suit_textures.py; python3 tools/make_helmets.py; ${BLENDER:-blender} --background --factory-startup --python-exit-code 1 --python tools/make_marshal.py; $G --headless --path . --import
