import SwiftUI

struct HistoryListView: View {
    @ObservedObject var coordinator: SkiRecordingCoordinator
    @Binding var selectedSession: SkiSession?

    var body: some View {
        NavigationStack {
            List {
                if coordinator.isRecording, let liveSnapshot = coordinator.currentActiveSessionSnapshot() {
                    Section("Laufender Skitag") {
                        NavigationLink(value: liveSnapshot) {
                            sessionRowContent(liveSnapshot, isLive: true)
                        }
                    }
                }

                if coordinator.sessionStore.sessions.isEmpty && !coordinator.isRecording {
                    Section {
                        VStack(spacing: 10) {
                            Image(systemName: "figure.skiing.downhill")
                                .font(.largeTitle)
                                .foregroundStyle(.tertiary)
                            Text("Noch keine Skitage gespeichert")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            Text("Starte im Tab «Fahrt» deinen ersten Skitag. Danach erscheinen hier alle Abfahrten, Kurven, Kräfte und Symmetrie-Analysen.")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 36)
                        .listRowBackground(Color.clear)
                    }
                } else if !coordinator.sessionStore.sessions.isEmpty {
                    Section("Gespeicherte Skitage") {
                        ForEach(coordinator.sessionStore.sessions) { session in
                            NavigationLink(value: session) {
                                sessionRowContent(session, isLive: false)
                            }
                        }
                        .onDelete { offsets in
                            coordinator.sessionStore.deleteSessions(at: offsets)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Analyse")
            .navigationDestination(for: SkiSession.self) { session in
                SessionDetailView(session: session)
            }
            .sheet(item: $selectedSession) { session in
                NavigationStack {
                    SessionDetailView(session: session)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                Button("Schliessen") {
                                    selectedSession = nil
                                }
                            }
                        }
                }
            }
        }
    }

    private func sessionRowContent(_ session: SkiSession, isLive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                if isLive {
                    Circle()
                        .fill(.green)
                        .frame(width: 7, height: 7)
                }
                Text(session.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Text(SkiFormat.timeOnly(session.startTime))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }

            HStack(spacing: 14) {
                metricText("\(session.runCount) F.")
                metricText("\(session.totalTurns) K.")
                metricText(String(format: "%.0f°", session.maxEdgeAngleDeg))
                metricText(String(format: "%.2f g", session.maxGForce))
                if session.totalVerticalDropMeters >= 10 {
                    metricText(SkiFormat.vertical(session.totalVerticalDropMeters))
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func metricText(_ text: String) -> some View {
        Text(text)
            .font(.caption.monospacedDigit())
            .foregroundStyle(.secondary)
    }
}
