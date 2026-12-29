import Quickshell
import QtQuick
import QtTest

Scope {
  id: testRoot
  property bool ready: false
  Timer { interval: 50; running: true; onTriggered: testRoot.ready = true }
  PowerService {
    id: service
    executable: String(Qt.resolvedUrl("tests/fake-power-command")).replace(/^file:\/\//, "")
  }

  SignalSpy { id: results; target: service; signalName: "finished" }

  TestCase {
    name: "PowerService"
    when: testRoot.ready

    function test_requests() {
      verify(!service.busy);
      compare(service.error, "");
      verify(!service.run("unsupported"));
      verify(service.error.length > 0);
      compare(results.count, 0);

      verify(service.run("reboot"));
      verify(service.busy);
      compare(service.error, "");
      verify(!service.run("shutdown"), "Duplicate click started another power request");
      tryCompare(results, "count", 1);
      compare(results.signalArguments[0][0], "reboot");
      compare(results.signalArguments[0][1], false);
      compare(service.error, "Interactive authentication required.");
      verify(!service.busy);

      for (const action of ["shutdown", "suspend"]) {
        const previous = results.count;
        verify(service.run(action));
        compare(service.error, "");
        tryCompare(results, "count", previous + 1);
        compare(results.signalArguments[previous][0], action);
        compare(results.signalArguments[previous][1], true);
        compare(service.error, "");
        verify(!service.busy);
      }

      const previous = results.count;
      service.executable = "/nonexistent-quickshell-power-test";
      verify(service.run("reboot"));
      tryCompare(results, "count", previous + 1);
      compare(results.signalArguments[previous][1], false);
      verify(service.error.length > 0);
      verify(!service.busy);
    }

    function cleanupTestCase() {
      if (qtest_results.failCount > 0) console.error("POWER_SERVICE_TEST_FAIL");
      else console.log("POWER_SERVICE_TEST_PASS", "failure details, duplicate guard, poweroff mapping, suspend, success and retry");
      Qt.quit();
    }
  }
}
