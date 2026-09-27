import Foundation
@preconcurrency import ActivityKit

/// Serialisierte ActivityKit-Aufrufe. GPS ersetzt wartende GPS-Werte; Aktionen verdrängen sie sofort.
@MainActor
final class GassiLiveActivity {
    private struct Session: Codable {
        var walkID: UUID
        var sessionID: UUID
        // Vor Activity.request gespeichert: auch nach Absturz oder Wegwischen kein zweiter Request.
        var attempted: Bool
    }
    private var session: Session?
    private var loaded = false
    private var fileFailed = false
    private var currentWalkID: UUID?
    private var desired: GassiActivityAttributes.ContentState?
    private var throttle = GassiActivityThrottle()
    private var delayed: Task<Void, Never>?
    private var tail: Task<Void, Never>?
    private var revision = 0
    var onError: ((String) -> Void)?

    func synchronize(walk: GassiWalk?, state: GassiActivityAttributes.ContentState?, immediate: Bool) {
        currentWalkID = walk?.id
        desired = state
        if immediate || walk == nil {
            delayed?.cancel(); delayed = nil
            enqueue()
        } else if delayed == nil {
            let delay = throttle.delay(at: Date())
            if delay == 0 { enqueue() }
            else {
                delayed = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                    self?.delayed = nil
                    self?.enqueue()
                }
            }
        }
    }

    /// Ein Intent wartet auf seine Activity-Auslieferung, bevor iOS den Prozess wieder suspendieren darf.
    func drain() async { await tail?.value }

    private func enqueue() {
        revision += 1
        let revision = revision
        let previous = tail
        tail = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, self.revision == revision else { return }
            await self.deliver(revision: revision)
        }
    }

    private func deliver(revision: Int) async {
        if !loaded {
            loaded = true
            do { session = try GassiRuntimeFiles.load(Session.self, name: "activity-session") }
            catch { fileFailed = true; onError?(error.localizedDescription) }
        }
        // Auch ohne lesbare Sitzungsdatei werden verwaiste Activities entfernt.
        for activity in Activity<GassiActivityAttributes>.activities {
            let matches = activity.attributes.walkID == currentWalkID &&
                activity.attributes.sessionID == session?.sessionID && !fileFailed
            if !matches { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        guard revision == self.revision, let id = currentWalkID, let state = desired, !fileFailed else { return }
        if session?.walkID != id {
            let next = Session(walkID: id, sessionID: UUID(), attempted: false)
            do { try GassiRuntimeFiles.save(next, name: "activity-session"); session = next }
            catch { onError?(error.localizedDescription); return }
        }
        guard var binding = session else { return }
        let matching = Activity<GassiActivityAttributes>.activities.filter {
            $0.attributes.walkID == id && $0.attributes.sessionID == binding.sessionID
        }
        let live = matching.first { $0.activityState == .active || $0.activityState == .stale }
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(60))
        if let live {
            for duplicate in matching where duplicate.id != live.id {
                await duplicate.end(nil, dismissalPolicy: .immediate)
            }
            guard revision == self.revision else { return }
            throttle.sent(at: Date())
            await live.update(content)
        } else if !binding.attempted {
            binding.attempted = true
            do {
                try GassiRuntimeFiles.save(binding, name: "activity-session")
                session = binding
                guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
                _ = try Activity.request(attributes: GassiActivityAttributes(walkID: id, sessionID: binding.sessionID),
                                         content: content, pushType: nil)
                throttle.sent(at: Date())
            } catch { onError?(error.localizedDescription) }
        }
    }
}
