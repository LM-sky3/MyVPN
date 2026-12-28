// RunBlocking.swift — 在同步环境里跑异步代码的小工具
// NEPacketTunnelProvider 的回调是同步风格，Libbox 启动需要 await，用信号量桥接。
import Foundation

func runBlocking<T>(_ block: @escaping () async throws -> T) throws -> T {
    let semaphore = DispatchSemaphore(value: 0)
    let box = BlockingResultBox<T>()

    Task.detached(priority: .userInitiated) {
        do {
            box.result = .success(try await block())
        } catch {
            box.result = .failure(error)
        }
        semaphore.signal()
    }

    semaphore.wait()
    return try box.result.get()
}

private final class BlockingResultBox<T>: @unchecked Sendable {
    var result: Result<T, Error>!
}