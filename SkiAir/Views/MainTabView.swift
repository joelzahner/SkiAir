import SwiftUI

struct MainTabView: View {
    @ObservedObject var coordinator: SkiRecordingCoordinator
    @Environment(\.scenePhase) private var scenePhase

    @State private var selectedTab: Tab = .ride
    @State private var presentedSession: SkiSession?

    private enum Tab: Hashable {
        case ride
        case history
        case sensor
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            SkiSessionView(coordinator: coordinator) { session in
                selectedTab = .history
                presentedSession = session
            }
            .tabItem {
                Label("Fahrt", systemImage: "figure.skiing.downhill")
            }
            .tag(Tab.ride)

            HistoryListView(coordinator: coordinator, selectedSession: $presentedSession)
                .tabItem {
                    Label("Analyse", systemImage: "chart.bar")
                }
                .tag(Tab.history)

            SensorMonitorView(coordinator: coordinator)
                .tabItem {
                    Label("Sensor", systemImage: "waveform.path.ecg")
                }
                .tag(Tab.sensor)
        }
        .onAppear {
            coordinator.handleScenePhase(scenePhase)
        }
        .onChange(of: scenePhase) { newPhase in
            coordinator.handleScenePhase(newPhase)
        }
    }
}
