"""Entry point of the build, see vtube-studio.spec."""

import sys

from vtube_launcher import bundle
from vtube_launcher.__main__ import main

if __name__ == "__main__":
    bundle.hold_mutex()
    sys.exit(main())
