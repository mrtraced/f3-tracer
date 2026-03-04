// F3SDTesterApp.swift
// F3 SD Card Tester — macOS 14+ SwiftUI
// Wraps f3write + f3read for full card integrity testing

import SwiftUI

@main
struct F3SDTesterApp: App {
    @State private var showAbout = false

    var body: some Scene {
        WindowGroup {
            ContentView()
                .frame(minWidth: 720, minHeight: 620)
                .sheet(isPresented: $showAbout) {
                    AboutView()
                }
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 780, height: 700)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About F3 Tracer") {
                    showAbout = true
                }
            }
        }
    }
}

// MARK: - About View

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    private let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    private let buildNumber = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"

    var body: some View {
        VStack(spacing: 20) {
            // App icon
            if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "png"),
               let img = NSImage(contentsOf: url) {
                Image(nsImage: img)
                    .resizable()
                    .frame(width: 80, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .padding(.top, 8)
            } else {
                Image(systemName: "sdcard.fill")
                    .font(.system(size: 48))
                    .foregroundStyle(.green)
                    .padding(.top, 8)
            }

            // App name + version
            VStack(spacing: 4) {
                Text("F3 Tracer")
                    .font(.system(size: 18, weight: .bold))
                Text("Version \(appVersion) (\(buildNumber))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()
                .padding(.horizontal, 40)

            // Credits
            VStack(spacing: 12) {
                Text("Created by Trace Dominguez with Claude Code")
                    .font(.system(size: 12, weight: .medium))

                VStack(spacing: 4) {
                    Text("Powered by f3 (Fight Flash Fraud)")
                        .font(.system(size: 11, weight: .semibold))
                    Text("by Michel Machado — GPLv3")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Link("github.com/AltraMayor/f3",
                         destination: URL(string: "https://github.com/AltraMayor/f3")!)
                        .font(.system(size: 11))
                }
            }

            Divider()
                .padding(.horizontal, 40)

            // License note
            VStack(spacing: 4) {
                Text("This application is a GUI wrapper for f3 and does not")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text("modify or redistribute f3 source code. f3 must be")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text("installed separately (e.g. via Homebrew).")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            // License link
            Text("This project is open source — MIT License")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)

            Button("Close") { dismiss() }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.bottom, 8)
        }
        .padding(24)
        .frame(width: 380)
    }
}
