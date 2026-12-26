import os
import UIKit

/// Notes for tracking down a fault on the test Macs. The app from the App Store has none of this.
func trace(_ words: @autoclosure () -> String) {
    #if DEBUG && targetEnvironment(simulator)
    let line = words()
    Logger(subsystem: "app.ohthree.camera", category: "trace").notice("\(line, privacy: .public)")
    #endif
}

#if DEBUG && targetEnvironment(simulator)
/// Writes down what iOS says about each finger, without taking part in anything.
final class TouchNotes: UIGestureRecognizer {
    static func start() {
        guard let window = UIApplication.shared.connectedScenes.lazy.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return }
        let notes = TouchNotes()
        notes.cancelsTouchesInView = false
        notes.delaysTouchesEnded = false
        window.addGestureRecognizer(notes)
    }
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { trace("finger down") }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { trace("finger up"); state = .failed }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { trace("finger cancelled by iOS"); state = .failed }
}
#endif
