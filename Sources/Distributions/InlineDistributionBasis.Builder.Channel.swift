import Assert

extension InlineDistributionBasis.Builder {
    /// A scoped handle for populating a single normalization channel of an
    /// ``InlineDistributionBasis``.
    @frozen public struct Channel: ~Copyable {
        @usableFromInline let builder:
        UnsafeMutablePointer<InlineDistributionBasis<chunks, Target>.Builder>
        @usableFromInline var rawTotal: Float
        @usableFromInline var lossy: Bool

        @inlinable init(
            builder: UnsafeMutablePointer<InlineDistributionBasis<chunks, Target>.Builder>
        ) {
            self.builder = builder
            self.rawTotal = 0
            self.lossy = false
        }
    }
}
extension InlineDistributionBasis.Builder.Channel {
    /// Adds a target to the current normalization channel.
    ///
    /// `weight` always contributes to the channel’s normalization denominator, while
    /// `weight * admitted` determines the mass allocated to `target`. Any unadmitted share
    /// `1 - admitted` remains unallocated rather than being redistributed to other targets in
    /// the channel.
    @inlinable public mutating func add(
        _ target: Target,
        weight: Float,
        admitted: Float = 1
    ) {
        guard weight > 0 else {
            return
        }

        #assert(admitted >= 0 && admitted <= 1, "admitted share must be in 0 ... 1!")

        self.rawTotal += weight

        if  admitted < 1 {
            self.lossy = true
        }

        let effective: Float = weight * admitted
        guard effective > 0 else {
            return
        }

        let i: Int = self.builder.pointee.count
        #assert(i < chunks * 4, "InlineDistributionBasis capacity (\(chunks * 4)) exceeded!")
        self.builder.pointee.targets[i >> 2][i & 3] = target
        self.builder.pointee.weightCDF[i >> 2][i & 3] = effective
        self.builder.pointee.count = i + 1
    }

    /// Adds `weight` to the channel’s normalization denominator without allocating it to any
    /// target, leaving that share unallocated.
    @inlinable public mutating func reject(weight: Float) {
        guard weight > 0 else {
            return
        }

        self.rawTotal += weight
        self.lossy = true
    }
}
