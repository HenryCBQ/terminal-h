import AppKit

extension VTSurfaceView {
    private static let blinkInterval: TimeInterval = 0.6

    func observeKeyState() {
        keyObservers.forEach(NotificationCenter.default.removeObserver)
        keyObservers = []
        updateFocus()
        guard let window else { return }
        keyObservers = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.updateFocus() }
            }
        }
    }

    private func updateFocus() {
        let value = isFirstResponder && window?.isKeyWindow == true
        guard focused != value else { return }
        focused = value
        session.reportFocus(value)
        restartBlink()
    }

    func restartBlink() {
        blinkTimer?.invalidate()
        blinkVisible = true
        setNeedsDisplay(rowRect(frameState.cursor.row))
        guard focused, config.cursorBlink else { return }
        let timer = Timer(timeInterval: Self.blinkInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.blinkVisible.toggle()
            if self.frameState.cursor.blinking { self.setNeedsDisplay(self.rowRect(self.frameState.cursor.row)) }
        }
        RunLoop.main.add(timer, forMode: .common)
        blinkTimer = timer
    }

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted {
            isFirstResponder = true
            updateFocus()
            delegate?.terminalSurfaceDidFocus(self)
        }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted {
            inputContext?.discardMarkedText()
            unmarkText()
            isFirstResponder = false
            updateFocus()
        }
        return accepted
    }
}
