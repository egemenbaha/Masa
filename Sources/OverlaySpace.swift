import AppKit

/// An optional, process-owned overlay space outside the sliding desktops.
/// WindowServer can omit even stationary, all-Spaces panels from the animation
/// while AppKit still reports isVisible and isOnActiveSpace. No event arrives
/// early enough to fix that by ordering the window again.
///
/// These CoreGraphics interfaces are private. Resolve the whole group before
/// creating anything. Keep AppKit's ordinary Space membership as the fallback.
@MainActor final class OverlaySpace {
    private typealias Connection = @convention(c) () -> Int32
    private typealias Create = @convention(c) (Int32, UInt, CFDictionary?) -> UInt64
    private typealias Kind = @convention(c) (Int32, UInt64) -> Int32
    private typealias SetLevel = @convention(c) (Int32, UInt64, Int32) -> Void
    private typealias Visibility = @convention(c) (Int32, CFArray) -> Void
    private typealias Add = @convention(c) (Int32, CFArray, CFArray) -> Void
    private typealias Membership = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias Destroy = @convention(c) (Int32, UInt64) -> Void

    private let connection: Int32
    private let id: UInt64
    private let add: Add
    private let membership: Membership
    private let hide: Visibility
    private let destroy: Destroy

    init?() {
        guard !UserDefaults.standard.bool(forKey: "MasaUseStandardOverlay") else { return nil }
        func resolve<T>(_ name: String, as type: T.Type) -> T? {
            // RTLD_DEFAULT searches already loaded frameworks.
            guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) else { return nil }
            return unsafeBitCast(symbol, to: T.self)
        }
        guard let main = resolve("CGSMainConnectionID", as: Connection.self),
              let create = resolve("CGSSpaceCreate", as: Create.self),
              let kind = resolve("CGSSpaceGetType", as: Kind.self),
              let setLevel = resolve("CGSSpaceSetAbsoluteLevel", as: SetLevel.self),
              let show = resolve("CGSShowSpaces", as: Visibility.self),
              let hide = resolve("CGSHideSpaces", as: Visibility.self),
              let destroy = resolve("CGSSpaceDestroy", as: Destroy.self),
              let add = resolve("CGSAddWindowsToSpaces", as: Add.self),
              let membership = resolve("CGSCopySpacesForWindows", as: Membership.self) else { return nil }

        let connection = main()
        guard connection > 0 else { return nil }
        // Flag 1 requests a transient overlay, never a user desktop.
        let id = create(connection, 1, nil)
        guard id != 0, id != UInt64.max else { return nil }
        guard kind(connection, id) == 3 else {
            destroy(connection, id)
            return nil
        }
        self.connection = connection
        self.id = id
        self.add = add
        self.membership = membership
        self.hide = hide
        self.destroy = destroy
        // At zero, regular window levels still put the controls above the grain.
        setLevel(connection, id, 0)
        show(connection, [id] as CFArray)
    }

    func contains(_ window: Veil) -> Bool {
        guard window.windowNumber > 0 else { return false }
        let allSpaces: Int32 = 0xF
        let ids = membership(connection, allSpaces, [window.windowNumber] as CFArray)?
            .takeRetainedValue() as? [UInt64]
        return ids?.contains(id) == true
    }

    @discardableResult
    func include(_ window: Veil) -> Bool {
        guard window.windowNumber > 0 else { return false }
        if contains(window) { return true }
        add(connection, [window.windowNumber] as CFArray, [id] as CFArray)
        return contains(window)
    }

    deinit {
        hide(connection, [id] as CFArray)
        destroy(connection, id)
    }
}
