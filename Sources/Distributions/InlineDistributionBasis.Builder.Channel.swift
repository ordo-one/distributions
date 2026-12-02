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
    }
}
@available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *)
extension InlineDistributionBasis.Builder.Channel {
    /// Adds a target to the current normalization channel.
    ///
    /// To leave part of a target’s weight unallocated without redistributing it to other
    /// targets in the channel, pass the allocated portion here and the remainder to
    /// ``reject(weight:)``.
    ///
    /// -   Precondition:
    ///     The total number of targets added with positive weight across all channels must not
    ///     exceed ``InlineDistributionBasis/capacity`` (`chunks * 4`); exceeding it traps.
    @inlinable public mutating func add(_ target: Target, weight: Float) {
        guard weight > 0 else {
            return
        }

        self.rawTotal += weight

        let i: Int = self.builder.count
        #assert(i < chunks * 4, "InlineDistributionBasis capacity (\(chunks * 4)) exceeded!")
        self.builder[target: i] = target
        self.builder[weight: i] = weight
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
