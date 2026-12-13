import Foundation
import WatchConnectivity
import Combine

final class ReadingList: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = ReadingList()
    static let key = "wf.snapshot.v1"
    @Published private(set) var videos: [SavedVideo] = []
    @Published private(set) var source = "等待手表同步"
    @Published private(set) var cloud = "直连模式"
    private var newest: Int64 = 0
    private var observer: NSObjectProtocol?
    private var active = false
    private var accountChanged = false

    // State is only changed on the main thread. WCSession callbacks use a private queue.
    func start() {
        if active { refresh(); return }
        active = true
        receive(UserDefaults.standard.data(forKey: Self.key), from: "本机记录")
        #if WF_ICLOUD
        let store = NSUbiquitousKeyValueStore.default
        observer = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: store, queue: .main) { [weak self] event in
                let reason = event.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
                if reason == NSUbiquitousKeyValueStoreQuotaViolationChange {
                    self?.cloud = "iCloud 空间不足"
                    return
                }
                if reason == NSUbiquitousKeyValueStoreAccountChange {
                    self?.accountChanged = true
                    self?.cloud = "iCloud 账号已更改，请重启"
                    return
                }
                guard self?.accountChanged == false else { return }
                self?.receive(store.data(forKey: Self.key), from: "iCloud")
            }
        #endif
        refresh()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func refresh() {
        #if WF_ICLOUD
        let store = NSUbiquitousKeyValueStore.default
        if !accountChanged {
            cloud = store.synchronize() ? "iCloud 已启用" : "iCloud 暂不可用"
            receive(store.data(forKey: Self.key), from: "iCloud")
        }
        #endif
        #if os(iOS)
        if WCSession.isSupported(), WCSession.default.activationState == .activated {
            receive(WCSession.default.receivedApplicationContext[Self.key] as? Data, from: "配对手表")
        }
        #endif
    }

    #if os(watchOS)
    func publish(_ items: [SavedVideo]) {
        let stamp = max(newest + 1, Int64(Date().timeIntervalSince1970 * 1000))
        guard let data = Snapshot(stamp: stamp, videos: items).encoded() else { return }
        receive(data, from: "本机记录")
        #if WF_ICLOUD
        if !accountChanged { NSUbiquitousKeyValueStore.default.set(data, forKey: Self.key) }
        #endif
        sendToPhone()
    }

    private func sendToPhone() {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated,
              let data = UserDefaults.standard.data(forKey: Self.key) else { return }
        do {
            try WCSession.default.updateApplicationContext([Self.key: data])
            source = "已提交给配对手机"
        } catch { source = "手机同步待重试" }
    }
    #endif

    private func receive(_ data: Data?, from route: String) {
        guard let data, let snapshot = Snapshot.latest(data, after: newest) else { return }
        newest = snapshot.stamp
        videos = snapshot.videos
        source = route
        UserDefaults.standard.set(data, forKey: Self.key)
        #if os(iOS) && WF_ICLOUD
        if route == "配对手表" && !accountChanged {
            let store = NSUbiquitousKeyValueStore.default
            if Snapshot.latest(store.data(forKey: Self.key), after: newest - 1) == nil {
                store.set(data, forKey: Self.key)
            }
        }
        #endif
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                 error: Error?) {
        guard activationState == .activated else { return }
        DispatchQueue.main.async {
            #if os(watchOS)
            self.sendToPhone()
            #else
            self.refresh()
            #endif
        }
    }

    #if os(iOS)
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        let data = applicationContext[Self.key] as? Data
        DispatchQueue.main.async { self.receive(data, from: "配对手表") }
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    #endif
}
