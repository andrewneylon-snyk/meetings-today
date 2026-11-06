import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// A system-wide keyboard shortcut (works even when another app is in front, needs no extra permission).
enum HotKey {
    private static var action: (() -> Void)?
    private static var ref: EventHotKeyRef?

    /// Returns 0 when the shortcut was registered successfully.
    @discardableResult
    static func register(keyCode: Int, modifiers: Int, action: @escaping () -> Void) -> Int32 {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { HotKey.action?() }
            return noErr
        }, 1, &spec, nil, nil)
        let id = EventHotKeyID(signature: OSType(0x4D544459), id: 1)
        return RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref)
    }
}

/// Start-at-login switch, backed by macOS's own login-items list.
@MainActor
final class LoginItem: ObservableObject {
    static let shared = LoginItem()
    @Published private(set) var enabled = SMAppService.mainApp.status == .enabled
    @Published private(set) var note: String?

    /// Always starts at login. Only done from an installed copy (in /Applications or ~/Applications), so test builds never register.
    /// To turn it off: System Settings › General › Login Items.
    func enableAutomatically() {
        let path = Bundle.main.bundlePath
        guard path.hasPrefix(NSHomeDirectory() + "/Applications") || path.hasPrefix("/Applications"), !enabled else { return }
        set(true)
    }

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            note = SMAppService.mainApp.status == .requiresApproval ? "Approve it in System Settings › Login Items." : nil
        } catch {
            note = "Couldn't change this setting."
        }
        enabled = SMAppService.mainApp.status == .enabled
    }
}
