#!/usr/bin/env python3
"""Run the prepared SDK's fetch workers with one blocked BLE peripheral."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
base = root / '.build/airquick-app/nearby-sdk-product/connections/implementation/mediums/ble'
cc = (base / 'discovered_peripheral_tracker.cc').read_text()
header = (base / 'discovered_peripheral_tracker.h').read_text()
worker = cc[cc.index('void DiscoveredPeripheralTracker::GattFetchingLoop()'):
            cc.index('void DiscoveredPeripheralTracker::UpdateCommonStateForFoundBleAdvertisement(')]
start = cc[cc.index('void DiscoveredPeripheralTracker::StartFetchExecutorIfNeeded()'):
           cc.index('void DiscoveredPeripheralTracker::Shutdown()')]
count = next(line for line in cc.splitlines() if line.startswith('constexpr int kGattThreadCount'))
fields = header[header.index('  std::deque<GattFetchTask> gatt_fetch_tasks_'):
                header.index('  // Maps an advertisement header')]
with tempfile.TemporaryDirectory() as tmp:
    source = Path(tmp) / 'worker.cc'
    source.write_text(r'''
#include <algorithm>
#include <atomic>
#include <cassert>
#include <condition_variable>
#include <deque>
#include <functional>
#include <future>
#include <memory>
#include <mutex>
#include <optional>
#include <set>
#include <thread>
#include <vector>
using namespace std::chrono_literals;
#define ABSL_GUARDED_BY(x)
struct Log { template<class T> Log& operator<<(T) { return *this; } };
#define VLOG(x) Log()
#define LOG(x) Log()
namespace absl { template<class T> using flat_hash_set = std::set<T>;
struct BytesToHexString { BytesToHexString(int) {} }; }
namespace api::ble { struct BlePeripheral { using UniqueId = int; }; }
struct BleAdvertisementHeader {
  int id; auto operator<=>(const BleAdvertisementHeader&) const = default;
  struct Hash { int AsStringView() { return 0; } }; Hash GetAdvertisementHash() { return {}; }
};
struct Peripheral { int id; std::optional<int> GetUniqueId() const { return id; } };
struct SystemClock { static int ElapsedRealtime() { return 1; } };
constexpr int kAdvertisementHeaderExpiry = 15;
struct MutexLock : std::lock_guard<std::mutex> { explicit MutexLock(std::mutex* m) : lock_guard(*m) {} };
struct Condition {
  std::mutex& mutex; std::condition_variable_any cv;
  void Notify() { cv.notify_all(); } void Wait() { cv.wait(mutex); }
};
struct MultiThreadExecutor {
  std::vector<std::thread> workers; explicit MultiThreadExecutor(int) {}
  void Execute(std::function<void()> f) { workers.emplace_back(std::move(f)); }
  ~MultiThreadExecutor() { for (auto& w : workers) w.join(); }
};
struct DiscoveredPeripheralTracker {
  using Fetch = std::function<void()>;
  struct GattFetchTask { Peripheral peripheral; BleAdvertisementHeader advertisement_header;
                         Fetch advertisement_fetcher; int scheduled_time; };
  std::unique_ptr<MultiThreadExecutor> executor_;
  std::mutex task_mutex_; std::atomic_bool shutting_down_{false}; Condition cond_{task_mutex_};
  void StartFetchExecutorIfNeeded(); void GattFetchingLoop();
  void FetchRawAdvertisementsInThread(Peripheral, BleAdvertisementHeader, Fetch f) { f(); }
''' + fields + '};\n' + count + '\n' + start + worker + r'''
int main() {
  DiscoveredPeripheralTracker t;
  std::promise<void> slowStarted, release, newHeader, android;
  auto gate = release.get_future();
  t.gatt_fetch_tasks_.push_back({{1}, {10}, [&]{ slowStarted.set_value(); gate.wait(); }, 1});
  t.StartFetchExecutorIfNeeded();
  assert(slowStarted.get_future().wait_for(2s) == std::future_status::ready);
  {
    MutexLock lock(&t.task_mutex_);
    // A new advertisement from the slow peer must not occupy the spare worker.
    t.gatt_fetch_tasks_.push_back({{1}, {11}, [&]{ newHeader.set_value(); }, 1});
    t.gatt_fetch_tasks_.push_back({{2}, {20}, [&]{ android.set_value(); }, 1});
    t.cond_.Notify();
  }
  assert(android.get_future().wait_for(2s) == std::future_status::ready);
  auto changed = newHeader.get_future();
  assert(changed.wait_for(0s) == std::future_status::timeout);
  release.set_value();
  assert(changed.wait_for(2s) == std::future_status::ready);
  { MutexLock lock(&t.task_mutex_); t.shutting_down_ = true; t.cond_.Notify(); }
  t.executor_.reset();
}
''')
    binary = Path(tmp) / 'worker'
    subprocess.run(['clang++', '-std=c++20', '-pthread', str(source), '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True, timeout=10)
print('Slow peer does not block another peer; same-peripheral fetches remain serial: PASS')
