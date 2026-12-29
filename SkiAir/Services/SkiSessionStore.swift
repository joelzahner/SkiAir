import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct CSVExportItem: Transferable {
    let filename: String
    let csvText: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { item in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(item.filename)
            try Data(item.csvText.utf8).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}

@MainActor
final class SkiSessionStore: ObservableObject {
    @Published private(set) var sessions: [SkiSession] = []
    @Published var calibration: SkiBootCalibration? {
        didSet {
            saveCalibration()
        }
    }
    @Published private(set) var recoveredDraft: SkiSession?

    private let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.prettyPrinted]
        return encoder
    }()

    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }()

    private let calibrationDefaultsKey = "ch.joelzahner.skiair.bootCalibration"

    private var sessionsFileURL: URL {
        documentsDirectory.appendingPathComponent("skiair_sessions.json")
    }

    private var activeDraftFileURL: URL {
        documentsDirectory.appendingPathComponent("skiair_active_draft.json")
    }

    private var documentsDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    init() {
        loadCalibration()
        loadSessions()
        loadDraftIfPresent()
    }

    func saveSession(_ session: SkiSession) {
        if let index = sessions.firstIndex(where: { $0.id == session.id }) {
            sessions[index] = session
        } else {
            sessions.insert(session, at: 0)
        }
        sessions.sort { $0.startTime > $1.startTime }
        persistSessions()
        clearActiveDraft()
    }

    func deleteSessions(at offsets: IndexSet) {
        sessions.remove(atOffsets: offsets)
        persistSessions()
    }

    func deleteSession(id: UUID) {
        sessions.removeAll { $0.id == id }
        persistSessions()
    }

    func saveActiveDraft(_ draft: SkiSession) {
        guard let data = try? encoder.encode(draft) else { return }
        try? data.write(to: activeDraftFileURL, options: .atomic)
    }

    func clearActiveDraft() {
        recoveredDraft = nil
        if FileManager.default.fileExists(atPath: activeDraftFileURL.path) {
            try? FileManager.default.removeItem(at: activeDraftFileURL)
        }
    }

    func acceptRecoveredDraft() {
        guard let draft = recoveredDraft else { return }
        saveSession(draft)
    }

    func discardRecoveredDraft() {
        clearActiveDraft()
    }

    func resetCalibration() {
        calibration = nil
    }

    // MARK: - Private

    private func loadSessions() {
        guard FileManager.default.fileExists(atPath: sessionsFileURL.path),
              let data = try? Data(contentsOf: sessionsFileURL),
              let decoded = try? decoder.decode([SkiSession].self, from: data) else {
            sessions = []
            return
        }
        sessions = decoded.sorted { $0.startTime > $1.startTime }
    }

    private func persistSessions() {
        guard let data = try? encoder.encode(sessions) else { return }
        try? data.write(to: sessionsFileURL, options: .atomic)
    }

    private func loadDraftIfPresent() {
        guard FileManager.default.fileExists(atPath: activeDraftFileURL.path),
              let data = try? Data(contentsOf: activeDraftFileURL),
              let draft = try? decoder.decode(SkiSession.self, from: data) else {
            return
        }
        if draft.runCount > 0 || draft.totalTurns > 0 {
            recoveredDraft = draft
        } else {
            clearActiveDraft()
        }
    }

    private func loadCalibration() {
        guard let data = UserDefaults.standard.data(forKey: calibrationDefaultsKey),
              let decoded = try? decoder.decode(SkiBootCalibration.self, from: data) else {
            calibration = nil
            return
        }
        calibration = decoded
    }

    private func saveCalibration() {
        if let calibration, let data = try? encoder.encode(calibration) {
            UserDefaults.standard.set(data, forKey: calibrationDefaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: calibrationDefaultsKey)
        }
    }
}
