import Testing
@testable import ShotMetricsCore

struct DetectionReportTests {
    @Test func countsHitsMissesAndFalseShots() {
        var report = DetectionReport()
        report.add(detected: [1.002, 2, 5], correct: [1, 2, 3], tolerance: 0.03)
        #expect(report.correctShots == 2)
        #expect(report.falseShots == 1)
        #expect(report.missedShots == 1)
        #expect(abs(report.precision - 2.0 / 3) < 1e-9)
        #expect(abs(report.recall - 2.0 / 3) < 1e-9)
        #expect(abs(report.largestTimingError - 0.002) < 1e-9)
    }

    @Test func oneDetectionCannotCountForTwoShots() {
        var report = DetectionReport()
        report.add(detected: [1.01], correct: [1, 1.02], tolerance: 0.03)
        #expect(report.correctShots == 1)
        #expect(report.missedShots == 1)
    }

    @Test func addsUpSeveralRecordings() {
        var report = DetectionReport()
        report.add(detected: [1], correct: [1], tolerance: 0.03)
        report.add(detected: [], correct: [4], tolerance: 0.03)
        #expect(report.recall == 0.5)
        #expect(report.precision == 1)
    }

    @Test func anEmptyReportIsNotADivisionByZero() {
        #expect(DetectionReport().precision == 1)
        #expect(DetectionReport().recall == 1)
        #expect(DetectionReport().largestTimingError == 0)
    }
}
