//
//  MicrophoneRankingView.swift
//  Fluid
//
//  Ranked microphone preference list.
//  Devices are ordered by priority; the highest-ranked connected device
//  is automatically selected as the dictation microphone.
//

import SwiftUI

/// Reorderable list of microphone preferences.
/// - Connected devices are shown normally with a checkmark on the active one.
/// - Disconnected (cached) devices are shown dimmed; they retain their rank so they slot
///   back into position when reconnected.
struct MicrophoneRankingView: View {
    @ObservedObject private var settings = SettingsStore.shared
    @Environment(\.theme) private var theme

    /// UIDs of currently connected input devices — refreshed on appear and on hardware change.
    var connectedDeviceUIDs: Set<String>
    /// UID of the currently active system-default input device.
    var activeDeviceUID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Microphone Priority")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Drag to reorder")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }

            if self.settings.microphoneRanking.isEmpty {
                Text("No microphones found. Connect a microphone to get started.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                List {
                    ForEach(self.settings.microphoneRanking) { entry in
                        self.rankRow(for: entry)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                    }
                    .onMove(perform: self.moveEntries)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .frame(minHeight: CGFloat(self.settings.microphoneRanking.count) * 36,
                       maxHeight: 200)
            }
        }
    }

    // MARK: - Row

    private func rankRow(for entry: SettingsStore.MicrophoneRankEntry) -> some View {
        let isConnected = self.connectedDeviceUIDs.contains(entry.uid)
        let isActive = entry.uid == self.activeDeviceUID

        return HStack(spacing: 8) {
            // Drag handle
            Image(systemName: "line.3.horizontal")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.tertiary)
                .frame(width: 16)

            // Status dot
            Circle()
                .fill(isActive ? self.theme.palette.accent :
                      isConnected ? self.theme.palette.success.opacity(0.6) :
                      Color.secondary.opacity(0.3))
                .frame(width: 6, height: 6)

            // Mic name
            Text(entry.name.isEmpty ? entry.uid : entry.name)
                .font(.body)
                .foregroundStyle(isConnected ? .primary : .secondary)
                .lineLimit(1)

            Spacer()

            // Status badge
            if isActive {
                Text("Active")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(self.theme.palette.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(self.theme.palette.accent.opacity(0.15))
                    )
            } else if !isConnected {
                Text("Disconnected")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isActive ?
                      self.theme.palette.accent.opacity(0.07) :
                      Color.clear)
        )
        .opacity(isConnected ? 1.0 : 0.55)
    }

    // MARK: - Reorder

    private func moveEntries(from source: IndexSet, to destination: Int) {
        var ranking = self.settings.microphoneRanking
        ranking.move(fromOffsets: source, toOffset: destination)
        self.settings.microphoneRanking = ranking

        // If the reorder changed which device is now top-ranked among connected ones,
        // switch the system default to match.
        let connectedDevices = AudioDevice.listInputDevices()
        if let bestDevice = self.settings.preferredInputDeviceByRanking(from: connectedDevices) {
            let currentDefault = AudioDevice.getDefaultInputDevice()
            if currentDefault?.uid != bestDevice.uid {
                SettingsStore.shared.preferredInputDeviceUID = bestDevice.uid
                _ = AudioDevice.setDefaultInputDevice(uid: bestDevice.uid)
            }
        }
    }
}
