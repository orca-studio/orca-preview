#!/usr/bin/env swift
import Foundation

// Ask the running helper for its own status. No UI, AX access or permission prompts.
let center = DistributedNotificationCenter.default()
let prefix = "orca-studio.preview.finder."
let responses: [(String, Int32, String)] = [
    ("running", 0, "Finder 已连接，空格键监听已启用。"),
    ("permission", 2, "当前组件未获得访问 Finder 的授权。"),
    ("unavailable", 3, "组件正在运行，暂时无法连接 Finder。"),
    ("stopped", 4, "组件已退出。")
]
for (state, code, message) in responses {
    _ = center.addObserver(forName: Notification.Name(prefix + state), object: nil, queue: .main) { _ in
        print("\(state) · \(message)")
        exit(code)
    }
}
center.postNotificationName(Notification.Name(prefix + "query"), object: nil, userInfo: nil,
                            deliverImmediately: true)
RunLoop.main.run(until: Date().addingTimeInterval(2))
print("timeout · 组件没有响应，请检查 Orca Preview 和 Finder 空格预览是否已开启。")
exit(1)
