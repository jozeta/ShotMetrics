import Foundation

/// How long the processor worked on something. Other work on the computer doesn't change it, as it does the time on a clock.
func processorTime(_ work: () throws -> Void) rethrows -> Duration {
    let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
    try work()
    return .nanoseconds(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start)
}
