#include "../../firmware/esp32_ph_sensor/publishing_mode.h"
#include <iostream>
#include <stdexcept>

void require(bool value, const char* message) {
  if (!value) throw std::runtime_error(message);
}

int main() {
  try {
    PhPublishingMode mode;
    require(!mode.mayPublishFish(true, true), "Boot must not publish");

    require(!mode.startFish(false, true), "START must require verification");
    require(!mode.fish(), "Failed verification must remain idle");

    require(!mode.enableLive(true), "LIVE must require prior fish selection");
    require(mode.startFish(true, false), "FISH must allow verified local mode");
    require(mode.fish() && !mode.live(), "FISH must remain local-only");
    require(!mode.mayPublishFish(true, true), "Local FISH must not publish");
    require(mode.enableLive(true), "Legacy LIVE must arm local FISH");
    require(mode.mayPublishFish(true, true), "LIVE must publish eligible data");

    require(mode.startFish(true, true), "START must arm verified fish mode");
    require(!mode.mayPublishFish(false, true), "Unstable/stale data must pause");
    require(!mode.mayPublishFish(true, false), "Offline/expired auth must pause");
    mode.transportLost();
    require(mode.live(), "Network loss must retain an armed START");
    require(mode.mayPublishFish(true, true), "Ready transport must resume START");
    require(!mode.enableLive(false), "Failed LIVE verification must disarm");
    require(!mode.mayPublishFish(true, true), "Failed LIVE cannot retain arming");
    require(mode.startFish(true, true), "Verified START may explicitly resume");

    mode.stop();
    for (int reconnect = 0; reconnect < 100; ++reconnect) {
      mode.transportLost();
      require(!mode.mayPublishFish(true, false), "STOP must hold while offline");
      require(!mode.mayPublishFish(true, true), "Reconnect must not undo STOP");
    }
    require(!mode.enableLive(true), "STOP requires a new specimen selection");

    require(mode.startDiagnostic(true), "Verified diagnostics must be available");
    require(mode.diagnostic() && !mode.fish(), "Diagnostics must be separate");
    require(!mode.mayPublishFish(true, true), "Buffers must never publish fish");
    require(!mode.enableLive(true), "LIVE must not convert diagnostics to fish");
    mode.transportLost();
    require(!mode.diagnostic(), "Network loss must disarm diagnostics as before");

    require(mode.startFish(true, true), "Explicit START may replace diagnostics");
    require(!mode.diagnostic(), "START must stop diagnostics");
    require(!mode.startDiagnostic(false), "Failed diagnostic checks must disarm");
    require(!mode.mayPublishFish(true, true), "Failed mode changes stay idle");

    std::cout << "PASS: boot, verification, legacy local/LIVE, START readiness, "
                 "reconnect, STOP, diagnostic isolation, failed transitions\n";
    return 0;
  } catch (const std::exception& error) {
    std::cerr << "FAIL: " << error.what() << '\n';
    return 1;
  }
}
