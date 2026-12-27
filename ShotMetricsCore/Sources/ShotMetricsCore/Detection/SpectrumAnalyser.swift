import Accelerate

/// Splits short pieces of sound into tones.
final class SpectrumAnalyser {
    let windowLength: Int
    /// Hertz between two neighbouring values in the spectrum.
    let binWidth: Double
    private let log2Length: vDSP_Length
    private let setup: FFTSetup
    private let window: [Float]
    private var windowed: [Float]
    private var real: [Float]
    private var imaginary: [Float]
    /// Keeps levels comparable whatever the window length is.
    private var scale: Float

    /// - Parameter seconds: roughly how long a piece is. The nearest power of two samples is used.
    init(seconds: Double, sampleRate: Int) {
        let exponent = max(5, Int((log2(seconds * Double(sampleRate))).rounded()))
        windowLength = 1 << exponent
        binWidth = Double(sampleRate) / Double(windowLength)
        log2Length = vDSP_Length(exponent)
        guard let setup = vDSP_create_fftsetup(log2Length, FFTRadix(kFFTRadix2)) else {
            // Only happens when the system is out of memory.
            preconditionFailure("Could not prepare the frequency analysis")
        }
        self.setup = setup
        window = vDSP.window(
            ofType: Float.self, usingSequence: .hanningDenormalized, count: windowLength, isHalfWindow: false
        )
        windowed = [Float](repeating: 0, count: windowLength)
        real = [Float](repeating: 0, count: windowLength / 2)
        imaginary = [Float](repeating: 0, count: windowLength / 2)
        // The transform returns doubled values, so powers are four times too large.
        let lengthRatio = 512 / Float(windowLength)
        scale = lengthRatio * lengthRatio / 4
    }

    deinit {
        vDSP_destroy_fftsetup(setup)
    }

    /// The power of each tone in the piece that starts at `start`. Parts outside the recording count as silence.
    func powers(of samples: [Float], from start: Int, into powers: inout [Float]) {
        for index in 0..<windowLength {
            let source = start + index
            windowed[index] = source >= 0 && source < samples.count ? samples[source] : 0
        }
        vDSP.multiply(windowed, window, result: &windowed)

        real.withUnsafeMutableBufferPointer { realPart in
            imaginary.withUnsafeMutableBufferPointer { imaginaryPart in
                guard let realBase = realPart.baseAddress, let imaginaryBase = imaginaryPart.baseAddress else { return }
                var split = DSPSplitComplex(realp: realBase, imagp: imaginaryBase)
                windowed.withUnsafeBytes { bytes in
                    let pairs = bytes.bindMemory(to: DSPComplex.self)
                    guard let pairsBase = pairs.baseAddress else { return }
                    vDSP_ctoz(pairsBase, 2, &split, 1, vDSP_Length(windowLength / 2))
                }
                vDSP_fft_zrip(setup, &split, 1, log2Length, FFTDirection(FFT_FORWARD))
                // The highest tone is packed into the first imaginary value. Neither end of the spectrum is used.
                imaginaryPart[0] = 0
                vDSP_zvmags(&split, 1, &powers, 1, vDSP_Length(windowLength / 2))
            }
        }
        vDSP.multiply(scale, powers, result: &powers)
    }

    /// The values that cover a range of tones, or `nil` if the recording can't contain them.
    func bins(from low: Double, to high: Double) -> Range<Int>? {
        let first = Int((low / binWidth).rounded(.up))
        let end = Int((high / binWidth).rounded(.up))
        return first < end && end <= windowLength / 2 ? first..<end : nil
    }
}
