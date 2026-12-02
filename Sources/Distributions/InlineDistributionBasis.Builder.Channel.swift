import Assert

@available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *)
extension InlineDistributionBasis.Builder {
    /// A scoped handle for populating a single normalization channel of an
    /// ``InlineDistributionBasis``.
    @frozen public struct Channel: ~Copyable {
        @usableFromInline var builder: InlineDistributionBasis<chunks, Target>.Builder
        @usableFromInline var rawTotal: Float
        @usableFromInline var lossy: Bool

        @inlinable init(
            builder: consuming InlineDistributionBasis<chunks, Target>.Builder
        ) {
            self.builder = builder
            self.rawTotal = 0
            self.lossy = false
        }

        @inlinable consuming func finish() -> InlineDistributionBasis<chunks, Target>.Builder {
            self.builder
        }
    }
}
@available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *)
extension InlineDistributionBasis.Builder.Channel {
    /// Adds a target to the current normalization channel.
    ///
    /// `weight` always contributes to the channel’s normalization denominator, while
    /// `weight * admitted` determines the mass allocated to `target`. Any unadmitted share
    /// `1 - admitted` remains unallocated rather than being redistributed to other targets in
    /// the channel.
    ///
    /// -   Precondition:
    ///     The total number of targets with positive admitted weight across all channels must
    ///     not exceed ``InlineDistributionBasis/capacity`` (`chunks * 4`); exceeding it traps.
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

        let i: Int = self.builder.count
        #assert(i < chunks * 4, "InlineDistributionBasis capacity (\(chunks * 4)) exceeded!")
        self.builder.targets[i >> 2][i & 3] = target
        self.builder.weightCDF[i >> 2][i & 3] = effective
        self.builder.count = i + 1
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
