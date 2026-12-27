import Foundation

public enum LiveSignal: Sendable {
    /// Connected, also after a gap: whatever is on screen has to be read again.
    case connected
    case event(LiveEvent)
    /// `.frontDoor` and `.signedOut` end the stream, because only the person can go on. Anything else is retried.
    case lost(CrewError)
}

extension Gateway {
    /// Live events for as long as the stream is read. Start a new one to reconnect at once.
    public nonisolated func live() -> AsyncStream<LiveSignal> {
        AsyncStream { continuation in
            let task = Task {
                await self.runLive(continuation)
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func runLive(_ out: AsyncStream<LiveSignal>.Continuation) async {
        let pauses: [Double] = [1, 2, 5, 10, 30]
        var failures = 0
        while !Task.isCancelled {
            var reason = CrewError.unreachable
            var wasConnected = false
            do {
                let socket = try await openLive()
                defer { socket.cancel(with: .goingAway, reason: nil) }
                socket.resume()
                while !Task.isCancelled {
                    let message = try await Self.receive(socket)
                    if !wasConnected {
                        wasConnected = true
                        out.yield(.connected)
                    }
                    if case .string(let text) = message { out.yield(.event(LiveEvent(JSON(text: text)))) }
                }
            } catch let error as CrewError { reason = error } catch {}
            if Task.isCancelled { return }
            if reason == .unreachable {
                do { try await probe() } catch let error as CrewError { reason = error } catch {}
            }
            if Task.isCancelled { return }
            out.yield(.lost(reason))
            if reason == .frontDoor || reason == .signedOut { return }
            if wasConnected { failures = 0 }
            try? await Task.sleep(for: .seconds(pauses[min(failures, pauses.count - 1)]))
            failures += 1
        }
    }

    /// The server says something every five seconds. Twenty silent ones mean the connection is dead.
    private static func receive(_ socket: URLSessionWebSocketTask) async throws -> URLSessionWebSocketTask.Message {
        let watchdog = Task {
            try await Task.sleep(for: .seconds(20))
            socket.cancel(with: .goingAway, reason: nil)
        }
        defer { watchdog.cancel() }
        return try await withTaskCancellationHandler { try await socket.receive() } onCancel: { socket.cancel(with: .goingAway, reason: nil) }
    }
}
