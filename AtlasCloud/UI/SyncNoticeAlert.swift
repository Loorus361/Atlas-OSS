import SwiftUI

struct SyncNoticeAlert: ViewModifier {
    let sync: SyncEngine

    func body(content: Content) -> some View {
        @Bindable var notices = sync.notices
        let ready = !sync.isSyncing && notices.canPresent
        content
            .task(id: ready) {
                if ready && !sync.isSyncing { notices.presentIfNeeded() }
            }
            .alert(notices.presented?.area ?? "Abgleich", item: $notices.presented) { _ in
                Button("OK") {}
            } message: { notice in
                Text(notice.text)
            }
    }
}
