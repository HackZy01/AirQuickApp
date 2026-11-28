#!/usr/bin/env python3
"""Remove hotspot credential logging from the isolated app SDK."""
from pathlib import Path
import sys
root = Path(sys.argv[1])
replacements = {
'internal/platform/implementation/apple/wifi_hotspot.mm': [
('  GNCLoggerInfo(@"ConnectWifiHotspot SSID: %@ Password: %s", ssid,\n                masker::Mask(hotspot_password).c_str());', '  GNCLoggerInfo(@"ConnectWifiHotspot requested");'),
('GNCLoggerInfo(@"Successfully connected to %@", ssid);', 'GNCLoggerInfo(@"Hotspot connected");'),
('GNCLoggerError(@"Failed to connect to %@", ssid);', 'GNCLoggerError(@"Hotspot connection failed");'),
('GNCLoggerInfo(@"DisconnectWifiHotspot SSID: %@", hotspot_ssid_);', 'GNCLoggerInfo(@"DisconnectWifiHotspot requested");'),
],
'connections/implementation/mediums/wifi_hotspot/wifi_hotspot_bwu_handler.cc': [
('  LOG(INFO) << "Start SoftAP with SSID:" << ssid\n            << ",  Password:" << masker::Mask(password)\n            << ",  Frequency:" << frequency;', '  LOG(INFO) << "Start SoftAP";'),
('  LOG(INFO) << "Received Hotspot credential SSID: "\n            << hotspot_credentials.GetSSID()\n            << ",  Password:" << masker::Mask(hotspot_credentials.GetPassword())\n            << ",  Frequency:" << hotspot_credentials.GetFrequency();', '  LOG(INFO) << "Received Hotspot credentials";'),
]}
for name, changes in replacements.items():
    path = root / name
    text = path.read_text()
    for old, new in changes:
        if text.count(old) != 1:
            raise SystemExit(f'unexpected source in {path}')
        text = text.replace(old, new)
    path.write_text(text)
