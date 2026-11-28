#!/usr/bin/env python3
"""Fail closed if the app's clean P2P SDK graph missed required build flags."""
import pathlib
import re
import sys

if len(sys.argv) != 3:
    raise SystemExit('Usage: audit-p2p-build-flags.py DERIVED_DATA BUILD_LOG')
base, log_path = map(pathlib.Path, sys.argv[1:])
responses = list((base / 'Build' / 'Intermediates.noindex').rglob('*common-args.resp'))
targets = ('NearbyCommon-t.build', 'NearbyCoreAdapter-t.build', 'NearbyConnectionsC-t.build')
for target in targets[:2]:
    if not any(target in path.parts for path in responses):
        raise SystemExit(f'P2P SDK compiler responses missing: {target}')
required = ('-DAQ_INGRESS_GATE_EXPERIMENT=1', '-DAQ_P2P_GRAPH_READY=1')
checked = 0
for path in responses:
    args = path.read_text()
    if any(x in args for x in ('AQ_INGRESS_GATE_TEST_HOOKS', 'AQ_CONTROL_TEST_HOOKS')):
        raise SystemExit(f'P2P SDK flag mismatch: {path}')
    if any(target in path.parts for target in targets):
        if any(flag not in args for flag in required):
            raise SystemExit(f'P2P SDK flag mismatch: {path}')
        checked += 1
lines = [line.replace('\\=', '=') for line in log_path.read_text(errors='replace').splitlines() if 'swiftc ' in line]
for module in ('AirQuickApp', 'NearbyConnections'):
    commands = [line for line in lines if f'-module-name {module} ' in line]
    if not commands or not all('-Xcc -DAQ_INGRESS_GATE_EXPERIMENT=1' in line and '-Xcc -DAQ_P2P_GRAPH_READY=1' in line for line in commands):
        raise SystemExit(f'P2P Swift importer flags missing: {module}')
    if module == 'AirQuickApp':
        flags = ('AIRQUICK_APP_PUBLIC_TRANSPORT', 'AIRQUICK_P2P_TRANSPORT', 'AIRQUICK_P2P_SDK_GATE', 'AIRQUICK_P2P_PUBLISH_ACK', 'AIRQUICK_P2P_EPOCH_OPERATIONS')
        if not all(all(re.search(r'(?:^|\s)-D\s*' + flag + r'(?=\s|$)', line) for flag in flags) for line in commands):
            raise SystemExit('P2P Swift capability flags missing: AirQuickApp')
print(f'P2P app graph flags verified: {checked} Nearby C/C++/ObjC++ response files; both Swift importers')
