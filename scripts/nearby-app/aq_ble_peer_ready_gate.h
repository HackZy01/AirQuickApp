#ifndef AIRQUICK_BLE_PEER_READY_GATE_H_
#define AIRQUICK_BLE_PEER_READY_GATE_H_
#include <chrono>
#include <condition_variable>
#include <mutex>

namespace nearby::connections {
// Writes on an incoming BLE channel wait until the peer has proved it is encrypted.
class AQBlePeerReadyGate {
 public:
  explicit AQBlePeerReadyGate(std::chrono::steady_clock::duration timeout = std::chrono::seconds(30))
      : timeout_(timeout) {}
  bool Arm() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (closed_ || armed_ || authenticated_) return false;
    armed_ = true;
    deadline_ = std::chrono::steady_clock::now() + timeout_;
    return true;
  }
  bool AuthenticatedFrame() {
    std::lock_guard<std::mutex> lock(mutex_);
    if (closed_ || authenticated_) return false;
    authenticated_ = true;
    condition_.notify_all();
    return true;
  }
  bool Wait() {
    std::unique_lock<std::mutex> lock(mutex_);
    if (armed_ && !authenticated_ && !closed_ &&
        !condition_.wait_until(lock, deadline_, [this] { return authenticated_ || closed_; })) {
      timed_out_ = true;
    }
    return !closed_ && !timed_out_;
  }
  bool CanWrite() {
    std::lock_guard<std::mutex> lock(mutex_);
    return !closed_ && !timed_out_ && (!armed_ || authenticated_);
  }
  bool TimedOut() {
    std::lock_guard<std::mutex> lock(mutex_);
    return timed_out_;
  }
  void Close() {
    std::lock_guard<std::mutex> lock(mutex_);
    closed_ = true;
    condition_.notify_all();
  }
 private:
  std::mutex mutex_;
  std::condition_variable condition_;
  const std::chrono::steady_clock::duration timeout_;
  std::chrono::steady_clock::time_point deadline_;
  bool armed_ = false, authenticated_ = false, closed_ = false, timed_out_ = false;
};
}  // namespace nearby::connections
#endif
