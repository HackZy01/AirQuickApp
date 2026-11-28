#include "../scripts/nearby-app/aq_ble_peer_ready_gate.h"
#include <cassert>
#include <chrono>
#include <future>
using nearby::connections::AQBlePeerReadyGate;
using namespace std::chrono_literals;
int main() {
  AQBlePeerReadyGate ready;
  assert(ready.CanWrite());
  assert(ready.Arm());
  assert(!ready.CanWrite());
  auto pending = std::async(std::launch::async, [&] { return ready.Wait(); });
  assert(pending.wait_for(10ms) == std::future_status::timeout);
  assert(ready.AuthenticatedFrame());
  assert(pending.get() && ready.CanWrite());
  assert(!ready.Arm());
  AQBlePeerReadyGate cancelled;
  assert(cancelled.Arm());
  auto waiting = std::async(std::launch::async, [&] { return cancelled.Wait(); });
  cancelled.Close();
  assert(!waiting.get() && !cancelled.CanWrite());
  AQBlePeerReadyGate timed_out(20ms);
  assert(timed_out.Arm());
  assert(!timed_out.Wait() && timed_out.TimedOut() && !timed_out.CanWrite());
  AQBlePeerReadyGate early;
  assert(early.AuthenticatedFrame());
  assert(!early.Arm() && early.Wait() && early.CanWrite());
}
