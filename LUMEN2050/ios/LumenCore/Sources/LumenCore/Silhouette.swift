/// Measures torso proportions from a person mask and four body joints, entirely on the device.
public enum Silhouette {
    public struct Mask: Sendable {
        public let width: Int
        public let height: Int
        public let pixels: [UInt8]

        public init?(width: Int, height: Int, pixels: [UInt8]) {
            guard width > 0, height > 0, pixels.count == width * height else { return nil }
            self.width = width
            self.height = height
            self.pixels = pixels
        }

        /// Width of the unbroken stretch of person pixels through `x` on row `y`.
        func run(x: Int, y: Int) -> Int? {
            guard (0..<width).contains(x), (0..<height).contains(y) else { return nil }
            let start = y * width
            func isPerson(_ column: Int) -> Bool { pixels[start + column] >= 128 }
            guard isPerson(x) else { return nil }
            var left = x, right = x
            while left > 0, isPerson(left - 1) { left -= 1 }
            while right < width - 1, isPerson(right + 1) { right += 1 }
            return right - left + 1
        }
    }

    /// Normalised image coordinates, origin at the top left.
    public struct Point: Sendable {
        public let x: Double
        public let y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public struct Torso: Sendable {
        public let leftShoulder, rightShoulder, leftHip, rightHip: Point

        public init(leftShoulder: Point, rightShoulder: Point, leftHip: Point, rightHip: Point) {
            self.leftShoulder = leftShoulder
            self.rightShoulder = rightShoulder
            self.leftHip = leftHip
            self.rightHip = rightHip
        }
    }

    public struct Proportions: Codable, Sendable, Equatable {
        public let shoulderToWaist: Double
        public let waistToHip: Double
    }

    /// Returns nil when the photo does not allow a trustworthy measurement, for example arms against the body.
    public static func proportions(mask: Mask, torso: Torso) -> Proportions? {
        let shoulderY = (torso.leftShoulder.y + torso.rightShoulder.y) / 2
        let hipY = (torso.leftHip.y + torso.rightHip.y) / 2
        let shoulderX = (torso.leftShoulder.x + torso.rightShoulder.x) / 2
        let hipX = (torso.leftHip.x + torso.rightHip.x) / 2
        let length = hipY - shoulderY
        guard length * Double(mask.height) >= 20 else { return nil }

        /// Widths on the rows between two fractions of the way from shoulders to hips.
        func widths(_ from: Double, _ to: Double) -> [Int] {
            stride(from: from, through: to, by: 0.025).compactMap { fraction in
                let x = shoulderX + (hipX - shoulderX) * fraction
                let y = shoulderY + length * fraction
                return mask.run(x: Int(x * Double(mask.width)), y: Int(y * Double(mask.height)))
            }
        }

        guard let shoulders = widths(0.05, 0.15).max(),
              let waist = widths(0.55, 0.8).min(),
              let hips = widths(0.95, 1.1).max(),
              // A waist as wide as the shoulders' surroundings usually means the arms are merged into it.
              Double(waist) < Double(shoulders) * 1.1
        else { return nil }

        let shoulderToWaist = Double(shoulders) / Double(waist)
        let waistToHip = Double(waist) / Double(hips)
        guard (0.8...2.5).contains(shoulderToWaist), (0.5...1.4).contains(waistToHip) else { return nil }
        return Proportions(shoulderToWaist: shoulderToWaist, waistToHip: waistToHip)
    }
}
