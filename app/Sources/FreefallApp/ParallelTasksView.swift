import AppKit
import SwiftUI

struct ParallelTasksView: View {
    @ObservedObject var state: AppState
    @State private var choices: [String] = []
    @State private var selectedApp = ""
    @State private var prompt = ""
    @State private var error: String?

    private var canStart: Bool {
        state.status == .connected && !selectedApp.isEmpty && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && state.parallelCapacity > 0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Background tasks").font(.title2.weight(.semibold))
                Text("Run up to three independent tasks in different open apps. Each worker sees only its selected app and keeps the pointer and keyboard free.")
                    .font(.callout).foregroundStyle(.secondary)
            }

            GroupBox("Start a task") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Picker("App", selection: $selectedApp) {
                            Text("Choose an open app…").tag("")
                            ForEach(choices, id: \.self) { Text($0).tag($0) }
                        }
                        .labelsHidden()
                        Button("Refresh") { refreshApps() }
                            .buttonStyle(.borderless)
                    }
                    TextField("What should it do in this app?", text: $prompt, axis: .vertical)
                        .lineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        if let error { Text(error).font(.caption).foregroundStyle(.red).lineLimit(2) }
                        Spacer()
                        Button("Start in background") { start() }
                            .keyboardShortcut(.return, modifiers: [.command])
                            .disabled(!canStart)
                    }
                }
                .padding(.top, 5)
            }

            HStack {
                Text("Running and recent").font(.headline)
                Spacer()
                Text("\(state.parallelSessions.count)/\(AppState.maxParallelTasks) running")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if state.parallelTasks.isEmpty {
                ContentUnavailableView("No background tasks", systemImage: "rectangle.on.rectangle",
                                       description: Text("Choose an open app and start a task above."))
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(state.parallelTasks.prefix(20)) { task in
                            taskRow(task)
                        }
                    }
                }
                .frame(minHeight: 100, maxHeight: 310)
            }
        }
        .padding(20)
        .frame(width: 560, height: 620)
        .onAppear(perform: refreshApps)
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didLaunchApplicationNotification)) { _ in refreshApps() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didTerminateApplicationNotification)) { _ in refreshApps() }
    }

    @ViewBuilder private func taskRow(_ task: ParallelTask) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon(for: task.state)).foregroundStyle(color(for: task.state)).frame(width: 18)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(task.title).font(.subheadline.weight(.medium)).lineLimit(1)
                    Text("· \(task.app)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(task.detail ?? task.prompt).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if task.state == .starting || task.state == .working {
                    Text(task.prompt).font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if task.state == .starting || task.state == .working {
                Button("Stop") { state.stopParallelTask(task.id) }.buttonStyle(.borderless)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 9))
    }

    private func start() {
        error = state.startParallelTask(app: selectedApp, prompt: prompt)
        if error == nil { prompt = "" }
    }

    private func refreshApps() {
        choices = AppState.shareableApps()
        if !choices.contains(selectedApp) { selectedApp = "" }
    }

    private func icon(for state: ParallelTask.State) -> String {
        switch state {
        case .starting: return "ellipsis.circle"
        case .working: return "circle.lefthalf.filled"
        case .done: return "checkmark.circle.fill"
        case .stopped: return "stop.circle"
        case .failed: return "exclamationmark.circle.fill"
        }
    }

    private func color(for state: ParallelTask.State) -> Color {
        switch state {
        case .starting: return .orange
        case .working: return .blue
        case .done: return .green
        case .stopped: return .secondary
        case .failed: return .red
        }
    }
}
