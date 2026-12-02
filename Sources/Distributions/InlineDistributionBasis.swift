import Assert
import Random

/// A stack-allocated, pre-processed, sorted, and compacted distribution over at most
/// `chunks * 4` targets.
///
/// Unlike ``DistributionBasis``, all target and CDF storage lives inline in fixed-size
/// `InlineArray`s, avoiding heap allocations on hot paths whose target count has a static
/// upper bound. Callers whose target count is not statically bounded should use
/// ``DistributionBasis`` instead.
@available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *)
@frozen public struct InlineDistributionBasis<let chunks: Int, Target> {
    @usableFromInline var weightCDF: InlineArray<chunks, SIMD4<Float>>
    @usableFromInline var targets: InlineArray<chunks, InlineArray<4, Target?>>
    @usableFromInline var activeChunks: Int

    @inlinable init(
        weightCDF: InlineArray<chunks, SIMD4<Float>>,
        targets: InlineArray<chunks, InlineArray<4, Target?>>,
        activeChunks: Int
    ) {
        self.weightCDF = weightCDF
        self.targets = targets
        self.activeChunks = activeChunks
    }
}
@available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *)
extension InlineDistributionBasis: Sendable where Target: Sendable {}
@available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *)
extension InlineDistributionBasis {
    /// The maximum number of targets with positive admitted weight this basis can hold
    /// (`chunks * 4`).
    @inlinable public static var capacity: Int { chunks * 4 }

    /// Creates a stack-allocated distribution basis using a channel builder.
    ///
    /// -   Precondition:
    ///     The total number of targets added with positive admitted weight across all channels
    ///     must not exceed ``capacity`` (`chunks * 4`); exceeding it traps.
    ///
    /// -   Returns:
    ///     A new basis, or `nil` if no target receives positive admitted weight.
    @inlinable public static func create<E>(
        _ build: (inout Builder) throws(E) -> ()
    ) throws(E) -> Self? {
        var builder: Builder = .init()
        try build(&builder)
        return builder.finish()
    }
}
@available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *)
extension InlineDistributionBasis {
    /// Distributes counts from each element of `sources` and passes non-zero bins to `yield`.
    ///
    /// When any channel rejected part of its weight (via `admitted < 1` or
    /// ``Builder.Channel/reject(weight:)``), the rejected share stays unallocated and the sum
    /// of yielded counts may be less than `count(source)`.
    @inlinable public func distribute<Source, E>(
        sources: [Source],
        count: (Source) -> Int64,
        using random: inout PseudoRandom,
        yield: (Target, Int32) throws(E) -> ()
    ) throws(E) {
        for source: Source in sources {
            try self.distribute(
                count: count(source),
                using: &random,
                yield: yield
            )
        }
    }

    /// Distributes `count` across targets and passes non-zero bins to `yield`.
    ///
    /// When any channel rejected part of its weight (via `admitted < 1` or
    /// ``Builder.Channel/reject(weight:)``), the rejected share stays unallocated and the sum
    /// of yielded counts may be less than `count`.
    @inlinable public func distribute<E>(
        count: Int64,
        using random: inout PseudoRandom,
        yield: (Target, Int32) throws(E) -> ()
    ) throws(E) {
        let N: SIMD4<Float> = .init(repeating: Float.init(count))
        let u: SIMD4<Float> = .init(
            repeating: Float.random(in: 0 ..< 1, using: &random.generator)
        )
        var carry: Int32 = 0
        for c: Int in 0 ..< self.activeChunks {
            let weightCDF: SIMD4<Float> = self.weightCDF[c]
            let n: SIMD4<Int32> = .init((N * weightCDF) + u)
            let m: SIMD4<Int32> = .init(carry, n[0], n[1], n[2])

            carry = n[3]

            let k: SIMD4<Int32> = n &- m

            if  k.x > 0, let target: Target = self.targets[c][0] {
                try yield(target, k.x)
            }
            if  k.y > 0, let target: Target = self.targets[c][1] {
                try yield(target, k.y)
            }
            if  k.z > 0, let target: Target = self.targets[c][2] {
                try yield(target, k.z)
            }
            if  k.w > 0, let target: Target = self.targets[c][3] {
                try yield(target, k.w)
            }
        }
    }
}
