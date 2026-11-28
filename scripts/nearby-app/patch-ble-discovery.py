#!/usr/bin/env python3
"""Publish only BLE-discovered peers, retaining matching LAN endpoints for connect."""
from pathlib import Path
import sys
path = Path(sys.argv[1]) / 'connections/implementation/base_pcp_handler.cc'
s = path.read_text()
def replace(old, new):
    global s
    if s.count(old) != 1:
        raise SystemExit(f'unexpected SDK source: {old[:90]!r}')
    s = s.replace(old, new)
replace('''  bool is_range_empty = range.first == range.second;
  DiscoveredEndpoint* owned_endpoint = nullptr;''', '''  bool had_ble = false;
  for (auto item = range.first; item != range.second; ++item)
    had_ble |= item->second->medium == Medium::BLE;
  DiscoveredEndpoint* owned_endpoint = nullptr;''')
replace('''    if (client->IsDctEnabled()) {
      // Because the DCT endpoint info is mocked on BLE, we need to specially
      // handle it to avoid device refresh between different mediums.
      if (discovered_endpoint->medium == endpoint->medium) {
        LOG(INFO) << "Ignore the dup endpoint info on medium "
                  << location::nearby::proto::connections::Medium_Name(
                         endpoint->medium);
        return;
      }
    } else {
      if (discovered_endpoint->endpoint_info != endpoint->endpoint_info) {''', '''    {
      if (discovered_endpoint->endpoint_info != endpoint->endpoint_info) {''')
replace('''      if (discovered_endpoint->endpoint_info != endpoint->endpoint_info) {
        // Endpoint info should be same''', '''      if (discovered_endpoint->endpoint_info != endpoint->endpoint_info) {
        // LAN is only an address hint for the BLE identity, never a replacement.
        if (endpoint->medium != Medium::BLE) return;
        // Endpoint info should be same''')
replace('''        // Report endpoint lost
        client->OnEndpointLost(endpoint->service_id, endpoint->endpoint_id);''', '''        // Only BLE endpoints have been published to the app.
        if (had_ble) client->OnEndpointLost(endpoint->service_id, endpoint->endpoint_id);''')
replace('''  // Range is empty: this is the first endpoint we discovered so far.
  // Report this endpoint_id to client.
  if (is_range_empty) {''', '''  // A matching LAN address is cached, but only BLE makes a peer visible.
  if (owned_endpoint->medium == Medium::BLE) {''')
replace('''  int count = discovered_endpoints_.count(endpoint.endpoint_id);
  absl::btree_multimap''', '''  absl::btree_multimap''')
replace('''    if (discovered_endpoint->endpoint_info != endpoint.endpoint_info) {
      LOG(INFO) << "Previous endpoint name mismatch; passed="
                << absl::BytesToHexString(endpoint.endpoint_info.data())
                << "; expected="
                << absl::BytesToHexString(
                       discovered_endpoint->endpoint_info.data());
    }''', '''    // An old advertisement's delayed loss must not remove its replacement.
    if (discovered_endpoint->endpoint_info != endpoint.endpoint_info) return;''')
replace('''    if (--count == 0) {
      client->OnEndpointLost(endpoint.service_id, endpoint.endpoint_id);
    }''', '''    if (discovered_endpoint->medium == Medium::BLE) {
      client->OnEndpointLost(endpoint.service_id, endpoint.endpoint_id);
    }''')
path.write_text(s)
