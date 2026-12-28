import Foundation

/// A place of its own for an export to run.
///
/// Reading a video waits for the next picture. On the threads that all of the app's tasks share, many such waits would leave none for
/// the work that makes the pictures.
final class ExportQueue: TaskExecutor {
    private let queue = DispatchQueue(label: "app.shotmetrics.export", qos: .userInitiated)

    func enqueue(_ job: consuming ExecutorJob) {
        let job = UnownedJob(job)
        queue.async { job.runSynchronously(on: self.asUnownedTaskExecutor()) }
    }
}
