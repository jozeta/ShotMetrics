import Foundation

/// A place of its own for work that waits, such as reading a video or its sound.
///
/// On the threads that all of the app's tasks share, many such waits would leave none for the work that they wait for.
public final class WaitingQueue: TaskExecutor {
    private let queue = DispatchQueue(label: "app.shotmetrics.waiting", qos: .userInitiated)

    public init() {}

    public func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}
