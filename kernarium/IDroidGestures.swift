// SPDX-License-Identifier: GPL-2.0-or-later

import AndariumCore
import SwiftUI
import UIKit

/// iDroid's answer to iPadOS and Android both wanting the screen's edges:
/// Android's panels open from buttons too. How it is navigated is the person's
/// choice in Android's own settings.
extension LiveRuntime {
    func statusBar(_ command: String) {
        Task { [weak self] in
            guard let self else { return }
            _ = try? await self.operations.shell("cmd statusbar \(command)", limit: .seconds(15))
        }
    }
}

/// Shown at the top of the screen while the side keys are open.
struct IDroidPanelBar: View {
    let notifications: () -> Void
    let quickSettings: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 12) {
                Button(action: notifications) { Label("Notifications", systemImage: "bell.fill") }
                Button(action: quickSettings) { Label("Quick settings", systemImage: "switch.2") }
            }
            .buttonStyle(.glass)
            if !UIAccessibility.isGuidedAccessEnabled {
                Text("To turn off iOS's own swipes and hide its bar, turn on Guided Access in iOS Settings, then triple-click the \(UIDevice.current.userInterfaceIdiom == .pad ? "top" : "side") button here.")
                    .multilineTextAlignment(.center)
                    .font(.caption)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial, in: .capsule)
            }
        }
        .padding(.top, 28)
        .transition(.opacity)
    }
}
