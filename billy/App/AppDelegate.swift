//
//  AppDelegate.swift
//  billy
//
//  SwiftUI has no hook for "somebody tapped a CloudKit invitation link": the system calls the (old) app or scene
//  delegate, so we add a tiny one. Think of it as a window-level event listener that the framework doesn't expose.
//

import CloudKit
import SwiftUI

#if os(macOS)
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        InvitationInbox.shared.accept(metadata)
    }
}
#else
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    /// The app was closed: the invitation comes with the launch.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let metadata = connectionOptions.cloudKitShareMetadata {
            InvitationInbox.shared.accept(metadata)
        }
    }

    /// The app was already open.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        InvitationInbox.shared.accept(cloudKitShareMetadata)
    }
}
#endif
