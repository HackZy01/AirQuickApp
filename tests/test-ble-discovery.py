#!/usr/bin/env python3
"""Compile the actual patched discovery callbacks against small SDK stubs."""
from pathlib import Path
import subprocess
import tempfile
root = Path(__file__).resolve().parents[1]
source = root / 'AirQuickCore/.build/nearby-sdk-product/connections/implementation/base_pcp_handler.cc'
patch = root / 'scripts/nearby-app/patch-ble-discovery.py'
with tempfile.TemporaryDirectory() as tmp:
    tree = Path(tmp)
    path = tree / 'connections/implementation/base_pcp_handler.cc'
    path.parent.mkdir(parents=True)
    path.write_text(source.read_text())
    subprocess.run(['python3', str(patch), str(tree)], check=True)
    text = path.read_text()
    methods = text[text.index('void BasePcpHandler::OnEndpointFound('):text.index('void BasePcpHandler::OnInstantLost(')]
    prefix = r'''
#include <cassert>
#include <map>
#include <memory>
#include <string>
#include <utility>
namespace location::nearby::proto::connections {
enum class Medium { BLE, WIFI_LAN };
const char* Medium_Name(Medium) { return "medium"; }
}
namespace absl {
template<class K, class V> using btree_multimap = std::multimap<K, V>;
template<class T> std::string BytesToHexString(T) { return {}; }
}
using Medium = location::nearby::proto::connections::Medium;
struct Log { template<class T> Log& operator<<(const T&) { return *this; } };
#define LOG(x) Log()
struct MutexLock { explicit MutexLock(int*) {} };
struct ClientProxy {
  int found=0, lost=0;
  void OnEndpointFound(const std::string&, const std::string&, const std::string&, Medium m) { assert(m == Medium::BLE); ++found; }
  void OnEndpointLost(const std::string&, const std::string&) { ++lost; }
};
struct BasePcpHandler {
  struct DiscoveredEndpoint { std::string endpoint_id, endpoint_info, service_id; Medium medium; };
  int discovered_endpoint_mutex_ = 0;
  absl::btree_multimap<std::string, std::shared_ptr<DiscoveredEndpoint>> discovered_endpoints_;
  void StopEndpointLostByMediumAlarm(const std::string&, Medium) {}
  void OnEndpointFound(ClientProxy*, std::shared_ptr<DiscoveredEndpoint>);
  void OnEndpointLost(ClientProxy*, const DiscoveredEndpoint&);
};
'''
    suffix = r'''
auto ep(Medium m, std::string info="info") {
  return std::make_shared<BasePcpHandler::DiscoveredEndpoint>(BasePcpHandler::DiscoveredEndpoint{"id", info, "service", m});
}
int main() {
  ClientProxy c; BasePcpHandler h;
  auto lan=ep(Medium::WIFI_LAN), ble=ep(Medium::BLE);
  h.OnEndpointFound(&c,lan); assert(c.found==0 && h.discovered_endpoints_.size()==1);
  h.OnEndpointFound(&c,ble); assert(c.found==1 && h.discovered_endpoints_.size()==2);
  h.OnEndpointFound(&c,ble); assert(c.found==1 && h.discovered_endpoints_.size()==2);
  h.OnEndpointLost(&c,*lan); assert(c.lost==0);
  h.OnEndpointFound(&c,ep(Medium::WIFI_LAN,"other")); assert(c.lost==0 && h.discovered_endpoints_.size()==1);
  h.OnEndpointFound(&c,lan); assert(h.discovered_endpoints_.size()==2);
  h.OnEndpointLost(&c,*ble); assert(c.lost==1 && h.discovered_endpoints_.size()==1);
  h.OnEndpointFound(&c,ble); assert(c.found==2);
  auto changed=ep(Medium::BLE,"new"); h.OnEndpointFound(&c,changed);
  assert(c.lost==2 && c.found==3 && h.discovered_endpoints_.size()==1);
  h.OnEndpointLost(&c,*ble); assert(c.lost==2 && h.discovered_endpoints_.size()==1);
  h.OnEndpointLost(&c,*changed); assert(c.lost==3);
  h.OnEndpointFound(&c,ep(Medium::WIFI_LAN,"old"));
  h.OnEndpointFound(&c,ep(Medium::BLE,"new")); assert(c.found==4 && c.lost==3);
}
'''
    cpp = tree / 'test.cc'
    cpp.write_text(prefix + methods + suffix)
    binary = tree / 'test'
    subprocess.run(['clang++', '-std=c++17', str(cpp), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
    # The patch refuses modified and double-applied input.
    assert subprocess.run(['python3', str(patch), str(tree)], capture_output=True).returncode != 0
print('BLE discovery publication, cache identity and loss: PASS')
