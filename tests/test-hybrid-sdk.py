#!/usr/bin/env python3
"""Validate app-only overlays against copies of the pinned SDK sources."""
from pathlib import Path
import json
import shutil
import subprocess
import tempfile
root = Path(__file__).resolve().parents[1]
base = root / 'AirQuickCore/.build/nearby-sdk-product'
app = root / 'scripts/nearby-app'
files = [
 'connections/implementation/endpoint_channel.h',
 'connections/implementation/base_endpoint_channel.h',
 'connections/implementation/base_endpoint_channel.cc',
 'connections/implementation/base_pcp_handler.cc',
 'connections/implementation/mediums/ble.cc',
 'internal/platform/implementation/apple/ble_medium.mm',
 'internal/platform/implementation/apple/Mediums/BLE/GNCBLEMedium.h',
 'internal/platform/implementation/apple/Mediums/BLE/GNCBLEMedium.m',
 'internal/platform/implementation/apple/wifi_hotspot.mm',
 'connections/implementation/mediums/wifi_hotspot/wifi_hotspot_bwu_handler.cc',
 'internal/platform/implementation/apple/Mediums/WiFiCommon/GNCNWParameters.m',
 'connections/implementation/bwu_manager.cc',
 'connections/implementation/bwu_manager.h',
 'connections/swift/NearbyConnections/Sources/Discoverer.swift',
 'Package.swift',
]
with tempfile.TemporaryDirectory() as tmp:
    tree = Path(tmp)
    for name in files:
        p = tree / name
        p.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(base / name, p)
    for name in ('peer-recovered.patch', 'ble-peripheral-lifecycle.patch'):
        with (app / name).open('rb') as f:
            subprocess.run(['patch', '-s', '-p1'], cwd=tree, stdin=f, check=True)
    for name in ('redact-hotspot.py', 'patch-ble-discovery.py', 'patch-lan-cache-wait.py', 'patch-network.py', 'patch-package.py'):
        subprocess.run(['python3', str(app / name), str(tree)], check=True)
    manifest = json.loads(subprocess.check_output(['swift', 'package', '--package-path', str(tree), 'dump-package']))
    targets = {target['name']: target for target in manifest['targets']}
    for name in ('NearbyCommon', 'NearbyCoreAdapter', 'NearbyConnectionsC'):
        defines = {setting['kind']['define']['_0'] for setting in targets[name]['settings']
                   if setting['tool'] == 'c' and 'define' in setting['kind']}
        assert {'AQ_INGRESS_GATE_EXPERIMENT=1', 'AQ_P2P_GRAPH_READY=1'} <= defines
    swift_settings = targets['NearbyConnections']['settings']
    assert any(setting['tool'] == 'swift' and setting['kind'].get('unsafeFlags', {}).get('_0') ==
               ['-Xcc', '-DAQ_INGRESS_GATE_EXPERIMENT=1', '-Xcc', '-DAQ_P2P_GRAPH_READY=1']
               for setting in swift_settings)
    assert subprocess.run(['python3', str(app / 'patch-package.py'), str(tree)], capture_output=True).returncode != 0
    pcp = (tree / files[3]).read_text()
    assert 'AQArmBlePeerReadyGate();' in pcp
    assert 'owned_endpoint->medium == Medium::BLE' in pcp
    ble = (tree / files[5]).read_text()
    assert '[socketPeripheralManager_ start]' not in ble and '[socketPeripheralManager_ stop]' not in ble
    assert ble.count('SetSocketPeripheralManagerStarted(socketPeripheralManager_, true);') == 3
    assert ble.count('SetSocketPeripheralManagerStarted(socketPeripheralManager_, false);') == 2
    wifi = (tree / files[8]).read_text()
    bwu = (tree / files[9]).read_text()
    for unsafe in ('ConnectWifiHotspot SSID:', 'Successfully connected to %@', 'Failed to connect to %@', 'DisconnectWifiHotspot SSID:'):
        assert unsafe not in wifi
    for unsafe in ('Start SoftAP with SSID:', 'Received Hotspot credential SSID:'):
        assert unsafe not in bwu
    params = (tree / files[10]).read_text()
    assert params.count('nw_parameters_set_include_peer_to_peer(parameters, false);') == 2
    manager = (tree / files[11]).read_text()
    incoming = manager.split('void BwuManager::OnIncomingConnection(', 1)[1].split('#endif', 1)[0]
    assert 'channel->Close()' in incoming and 'return;' in incoming
    assert 'Medium::WIFI_HOTSPOT, true' in manager
    priority = (base / 'connections/implementation/p2p_point_to_point_pcp_handler.cc').read_text()
    assert priority.index('mediums.push_back(location::nearby::proto::connections::WIFI_LAN);') < priority.index('mediums.push_back(location::nearby::proto::connections::BLE);')
    assert 'std::sort(result.begin(), result.end(),' in pcp
    for anchor in ('    if ((channel_manager_->isWifiLanConnected()',
                   '  if ((channel_manager_->isWifiLanConnected()'):
        guard = manager.split(anchor, 1)[1].split('\n    }' if anchor.startswith('    ') else '\n  }', 1)[0]
        assert 'Medium::WIFI_HOTSPOT' in guard and 'return;' in guard
print('Pinned SDK overlays, LAN priority/AP guards, ingress gate, peer-to-peer and redaction: PASS')
