import os

/// Notes for tracking down a fault on the test Macs. The app from the App Store has none of this.
func trace(_ words: @autoclosure () -> String) {
    #if DEBUG && targetEnvironment(simulator)
    let line = words()
    Logger(subsystem: "app.ohthree.camera", category: "trace").notice("\(line, privacy: .public)")
    #endif
}
