#!/usr/bin/env python3
"""Keep Nearby's app-only Network.framework connections off AWDL."""
from pathlib import Path
import sys
p = Path(sys.argv[1]) / 'internal/platform/implementation/apple/Mediums/WiFiCommon/GNCNWParameters.m'
s = p.read_text()
a = 'nw_parameters_set_include_peer_to_peer(parameters, includePeerToPeer);'
assert s.count(a) == 2, 'unexpected Nearby NW parameters'
p.write_text(s.replace(a, 'nw_parameters_set_include_peer_to_peer(parameters, false);'))
