"""Regenerates the reagent trait table in Data.lua from an installed LibAlchemy.

Caution: LibAlchemy lists some reagents' traits in a different order from the game, and Data.REAGENTS
must keep the game's order (the addon reads trait knowledge by index). Reorder the output to match
the game (LazyAlchemyLearner's table was dumped from it) before pasting.

Usage: py -3 tools/gen_reagents.py [path/to/LibAlchemy_Database.lua]
Prints the Data.REAGENTS block; paste it over the one in Data.lua.
"""
import io
import os
import sys

from lupa.lua51 import LuaRuntime

DEFAULT = os.path.join(os.path.expanduser("~"), "Documents", "Elder Scrolls Online", "live",
                       "AddOns", "LibAlchemy", "LibAlchemy_Database.lua")


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else DEFAULT
    lua = LuaRuntime()
    lua.execute("LibAlchemy = {}")
    with io.open(path, encoding="utf-8") as handle:
        lua.execute(handle.read())
    reagents = lua.globals().LibAlchemy.reagents
    print("Data.REAGENTS = {")
    for item_id in sorted(reagents.keys()):
        traits = [reagents[item_id][3][i] for i in range(1, 5) if reagents[item_id][3][i]]
        print("    [%d] = { %s }," % (item_id, ", ".join('"%s"' % t for t in traits)))
    print("}")


if __name__ == "__main__":
    main()
