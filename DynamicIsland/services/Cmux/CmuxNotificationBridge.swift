/*
 * Notchy (DynamicIsland)
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 */

import AppKit
import Defaults
import AtollExtensionKit

/// Shows cmux agent notifications (permission requests and finished turns) in the notch.
///
/// cmux pipes every notification's policy JSON through user hooks, stdin to stdout. Ours is
/// a tiny JXA script run by the system `osascript`: it echoes the JSON back unchanged, so
/// cmux keeps its normal behaviour, and posts a copy to Notchy as a distributed
/// notification. Nothing to compile at install time and no port involved.
@MainActor
final class CmuxNotificationBridge {
    static let shared = CmuxNotificationBridge()

    static let notificationName = Notification.Name("com.notchy.app.cmux")
    /// Owner of the live activities this bridge shows. Internal, never an authorised extension.
    static let activityOwner = "com.notchy.app.cmux"

    private var observer: NSObjectProtocol?
    private var pendingDismissals: [String: DispatchWorkItem] = [:]

    private init() {}

    static var configURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/cmux/cmux.json")
    }

    static var scriptURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Notchy/cmux-notification-hook.js")
    }

    static var hookCommand: String {
        "/usr/bin/osascript -l JavaScript '\(scriptURL.path.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    /// `$()` for userInfo matters: passing `null` makes the post silently fail.
    static var hookScript: String {
        """
        // Notchy cmux hook: echoes cmux's notification JSON unchanged and forwards a copy to Notchy.
        ObjC.import('Foundation');
        function run() {
          var input = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
          $.NSFileHandle.fileHandleWithStandardOutput.writeData(input);
          var text = $.NSString.alloc.initWithDataEncoding(input, $.NSUTF8StringEncoding);
          $.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately('\(notificationName.rawValue)', text, $(), true);
        }

        """
    }

    func start() {
        guard observer == nil else { return }
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Self.notificationName, object: nil, queue: .main
        ) { [weak self] note in
            guard let json = note.object as? String else { return }
            MainActor.assumeIsolated { self?.handle(json) }
        }
        // Keep the installed script current with this build.
        if Defaults[.enableCmuxNotifications] { try? Self.writeScript() }
    }

    // MARK: - Showing notifications

    private func handle(_ json: String) {
        guard Defaults[.enableCmuxNotifications],
              let event = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
              let category = (event["agent"] as? [String: Any])?["category"] as? String,
              category == "needs-permission" || category == "turn-complete",
              let notification = event["notification"] as? [String: Any]
        else { return }

        let nonEmpty: (Any?) -> String? = { ($0 as? String).flatMap { $0.isEmpty ? nil : $0 } }
        present(
            needsPermission: category == "needs-permission",
            title: nonEmpty(notification["title"]) ?? "cmux",
            detail: nonEmpty(notification["subtitle"]) ?? nonEmpty(notification["body"])
        )
    }

    private func present(needsPermission: Bool, title: String, detail: String?) {
        let id = needsPermission ? "cmux-needs-permission" : "cmux-turn-complete"
        let descriptor = AtollLiveActivityDescriptor(
            id: id,
            bundleIdentifier: Self.activityOwner,
            priority: needsPermission ? .high : .normal,
            title: title,
            subtitle: detail,
            leadingIcon: .symbol(name: needsPermission ? "hand.raised.fill" : "checkmark.circle.fill", size: 16, weight: .semibold),
            accentColor: needsPermission ? .orange : .green,
            sneakPeekConfig: AtollSneakPeekConfig(duration: 4, showOnUpdate: true)
        )
        do {
            try ExtensionLiveActivityManager.shared.present(descriptor: descriptor, bundleIdentifier: Self.activityOwner, trusted: true)
        } catch {
            Logger.log("cmux notification not shown: \(error)", category: .extensions)
            return
        }

        pendingDismissals[id]?.cancel()
        let dismissal = DispatchWorkItem {
            ExtensionLiveActivityManager.shared.dismiss(activityID: id, bundleIdentifier: Self.activityOwner)
        }
        pendingDismissals[id] = dismissal
        DispatchQueue.main.asyncAfter(deadline: .now() + (needsPermission ? 15 : 6), execute: dismissal)
    }

    // MARK: - Installing the hook

    /// Adds or removes our hook in cmux.json, backing the file up first. Throws, leaving the
    /// file untouched, when that can't be done safely.
    static func setHookInstalled(_ installed: Bool) throws {
        let fm = FileManager.default
        let target = configURL.resolvingSymlinksInPath() // dotfile setups often symlink it
        let existing = try? String(contentsOf: target, encoding: .utf8)
        if installed { try writeScript() }

        if let existing {
            let updated = try CmuxConfigEditor.updatedConfig(existing, hookCommand: installed ? hookCommand : nil)
            if updated != existing {
                let stamp = ISO8601DateFormatter.string(from: .now, timeZone: .current, formatOptions: [.withFullDate, .withTime])
                try? fm.copyItem(at: target, to: target.deletingLastPathComponent().appendingPathComponent("cmux.json.bak-\(stamp)"))
                try updated.write(to: target, atomically: true, encoding: .utf8)
            }
        } else if installed {
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try CmuxConfigEditor.updatedConfig("{\n}\n", hookCommand: hookCommand).write(to: target, atomically: true, encoding: .utf8)
        }

        if !installed { try? fm.removeItem(at: scriptURL) }
        reloadCmux()
    }

    private static func writeScript() throws {
        try FileManager.default.createDirectory(at: scriptURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try hookScript.write(to: scriptURL, atomically: true, encoding: .utf8)
    }

    /// cmux picks up config changes on reload; harmless if cmux isn't installed or running.
    private static func reloadCmux() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.cmuxterm.app") else { return }
        let cli = app.appendingPathComponent("Contents/Resources/bin/cmux")
        guard FileManager.default.isExecutableFile(atPath: cli.path) else { return }
        let process = Process()
        process.executableURL = cli
        process.arguments = ["reload-config"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}
