"""AlchemyTrainer's tests: unit tests of its pure files, and whole-addon simulations against the core's fake
client (core/testing/fake_eso.lua), including levelling from rank 1 to 50.

Usage: py -3 tests/run.py   (needs lupa: py -3 -m pip install lupa; and the core submodule:
git submodule update --init)
"""

import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "core", "testing"))
import harness  # noqa: E402

SUITES = [("AlchemyTrainer", ["Data.lua", "Logic/Candidates.lua", "Logic/Discovery.lua"], ["tests/alchemy_test.lua"])]
SIMS = [
    ("AlchemyTrainer", "tests/sim_alchemy_setup.lua", "tests/sim_alchemy.lua"),
    ("AlchemyTrainer", "tests/sim_alchemy_setup.lua", "tests/sim_alchemy_xp.lua"),
]

if __name__ == "__main__":
    harness.main(harness.Repo(ROOT), suites=SUITES, sims=SIMS)
