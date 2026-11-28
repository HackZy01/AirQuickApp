#!/usr/bin/env python3
"""Enable the app's reviewed ingress graph in ordinary SwiftPM/Xcode builds."""
from pathlib import Path
import sys

path = Path(sys.argv[1]) / 'Package.swift'
text = path.read_text()
assert 'AQ_INGRESS_GATE_EXPERIMENT' not in text and 'AQ_P2P_GRAPH_READY' not in text
anchor = '        .define("NO_WEBRTC"),'
assert text.count(anchor) == 3, 'unexpected Nearby native target settings'
text = text.replace(anchor, anchor + '''
        .define("AQ_INGRESS_GATE_EXPERIMENT", to: "1"),
        .define("AQ_P2P_GRAPH_READY", to: "1"),''')
anchor = '      sources: ["connections/swift/NearbyConnections/Sources"]'
assert text.count(anchor) == 1, 'unexpected Nearby Swift target settings'
text = text.replace(anchor, anchor + ''',
      swiftSettings: [
        .unsafeFlags(["-Xcc", "-DAQ_INGRESS_GATE_EXPERIMENT=1", "-Xcc", "-DAQ_P2P_GRAPH_READY=1"])
      ]''')
path.write_text(text)
