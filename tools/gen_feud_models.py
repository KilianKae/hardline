"""Models all of Feudline: soldiers, horses, engines, buildings, trees and stones (tools/feud_models).

  /Applications/Blender.app/Contents/MacOS/Blender -b --python-exit-code 1 --python tools/gen_feud_models.py -- [names]
  $GODOT --headless --path . --import

Writes assets/feud/<name>.glb; without names all of them. A name ending in * makes all that begin so.

What assets/shaders/feud_figure.gdshader expects, and this keeps to:
  colour   sRGB paint with the shade of corners baked in; alpha 0: cloth in the side's colour, its red says how bright
  UV.x     what moves: 1 / 2 legs, 3 weapon arm, 4 cloth in the wind (UV.y: how far from the pole), 5 / 6 a horse's legs
Here x is right, y is back and z is up, a figure faces -y; in the game that is +z.
_far: the plainer one for the view from high above, where hundreds stand in the picture."""
import os, sys
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "feud_models"))
sys.dont_write_bytecode = True
import people, engines, houses, land

MAKE = {}
for n in people.PEOPLE:
    MAKE[n] = lambda n=n: people.person(n, True)
    MAKE[n + "_far"] = lambda n=n: people.person(n, False)
MAKE["lord"] = lambda: people.single("lord", people.lord)
MAKE["fallen"] = lambda: people.single("fallen", people.fallen)
MAKE["arms"] = lambda: people.single("arms", people.arms)
MAKE["trebuchet"] = lambda: engines.engine("trebuchet", engines.trebuchet, False)
MAKE["warwolf"] = lambda: engines.engine("warwolf", engines.trebuchet, True)
MAKE["bastion"] = lambda: engines.engine("bastion", engines.bastion, reach=1.2)
MAKE["elephant"] = lambda: engines.engine("elephant", engines.elephant)
MAKE |= houses.MAKE | land.MAKE

args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
for name in MAKE:
    if not args or name in args or any(a[-1] == "*" and name.startswith(a[:-1]) for a in args): MAKE[name]()
