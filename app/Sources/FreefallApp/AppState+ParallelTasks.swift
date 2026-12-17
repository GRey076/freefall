import AppKit
import FreefallClient
import FreefallCore

struct ParallelTask: Identifiable, Equatable {
    enum State: String { case starting, working, done, stopped, failed }
    let id: UUID
    let app: String
    let prompt: String
    var title: String
    var state: State
    var detail: String?
}

extension AppState {
    static let maxParallelTasks = 3

    var parallelCapacity: Int { max(0, Self.maxParallelTasks - parallelSessions.count) }

    func startParallelTask(app: String, prompt: String) -> String? {
        let text = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "Add a task first." }
        guard disclosureAccepted else { return "Accept the data sharing notice before starting background work." }
        guard status == .connected, let primary = session else { return "Freefall is not connected yet." }
        guard parallelSessions.count < Self.maxParallelTasks else { return "You can run up to three background tasks." }
        guard !parallelSessions.values.contains(where: { $0.config.targetApp == app }) else {
            return "There is already a worker for \(app)."
        }
        guard Self.shareableApps().contains(app) else { return "That app is no longer running. Refresh the app list." }

        var config = primary.config
        config.mode = .background
        config.driveConsent = false
        config.targetApp = app
        config.captureMode = .app
        config.capture.targetApp = app
        config.capture.includeOwnWindows = false
        config.captureEnabled = true
        config.sendsMicrophone = false
        config.speakLive = false
        config.inputTap = false
        config.interruptOnUserInput = false
        config.flyToTargets = false
        config.drawingsVisible = false

        let id = UUID()
        let worker = ClientSession(config: config)
        parallelSessions[id] = worker
        parallelTasks.insert(ParallelTask(id: id, app: app, prompt: text, title: app,
                                          state: .starting, detail: "Connecting privately to \(app)…"), at: 0)

        worker.events.connected = { [weak self, weak worker] _ in
            guard let self, let worker, self.parallelSessions[id] === worker else { return }
            guard self.disclosureAccepted else {
                self.finishParallelTask(id, state: .failed, detail: "Sharing consent changed before the task started.")
                return
            }
            self.updateParallelTask(id) { $0.state = .working; $0.detail = "Working in \(app), in the background." }
            worker.sendText(text)
        }
        worker.events.task = { [weak self, weak worker] update in
            guard let self, let worker, self.parallelSessions[id] === worker else { return }
            let state: ParallelTask.State
            switch update.state {
            case "done": state = .done
            case "stopped": state = .stopped
            default: state = .working
            }
            self.updateParallelTask(id) {
                $0.title = update.title.isEmpty ? app : update.title
                $0.state = state
                $0.detail = state == .done ? "Finished." : (state == .stopped ? "Stopped." : "Working in \(app), in the background.")
            }
            if state == .done || state == .stopped { self.releaseParallelSession(id) }
        }
        worker.events.error = { [weak self, weak worker] error in
            guard let self, let worker, self.parallelSessions[id] === worker else { return }
            if error.code == "capture_start" {
                self.finishParallelTask(id, state: .failed, detail: error.message)
            }
        }
        worker.events.disconnected = { [weak self, weak worker] reason in
            guard let self, let worker, self.parallelSessions[id] === worker else { return }
            self.finishParallelTask(id, state: .failed, detail: reason)
        }
        worker.start()
        return nil
    }

    func stopParallelTask(_ id: UUID) {
        finishParallelTask(id, state: .stopped, detail: "Stopped by you.")
    }

    func stopAllParallelTasks() {
        for id in Array(parallelSessions.keys) {
            finishParallelTask(id, state: .stopped, detail: "Stopped because the main connection changed.")
        }
    }

    private func updateParallelTask(_ id: UUID, _ change: (inout ParallelTask) -> Void) {
        guard let i = parallelTasks.firstIndex(where: { $0.id == id }) else { return }
        change(&parallelTasks[i])
    }

    private func finishParallelTask(_ id: UUID, state: ParallelTask.State, detail: String) {
        updateParallelTask(id) { $0.state = state; $0.detail = detail }
        releaseParallelSession(id)
    }

    private func releaseParallelSession(_ id: UUID) {
        guard let worker = parallelSessions.removeValue(forKey: id) else { return }
        worker.events.connected = { _ in }
        worker.events.task = { _ in }
        worker.events.error = { _ in }
        worker.events.disconnected = { _ in }
        worker.close()
    }
}
