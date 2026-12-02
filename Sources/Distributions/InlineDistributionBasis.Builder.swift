@available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *)
extension InlineDistributionBasis {
    /// A stack-allocated builder that collects one or more normalization channels into an
    /// ``InlineDistributionBasis``.
    @frozen public struct Builder: ~Copyable {
        @usableFromInline var weightCDF: InlineArray<chunks, SIMD4<Float>>
        @usableFromInline var targets: InlineArray<chunks, InlineArray<4, Target?>>
        @usableFromInline var count: Int
        @usableFromInline var grandTotal: Float
        @usableFromInline var lossy: Bool

        @inlinable init() {
            self.weightCDF = .init(repeating: .zero)
            self.targets = .init(repeating: .init(repeating: nil))
            self.count = 0
            self.grandTotal = 0
            self.lossy = false
        }
    }
}
@available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *)
extension InlineDistributionBasis.Builder {
    @inlinable @inline(__always) subscript(weight i: Int) -> Float {
        _read { yield self.weightCDF[i >> 2][i & 3] }
        _modify { yield &self.weightCDF[i >> 2][i & 3] }
    }

    @inlinable @inline(__always) subscript(target i: Int) -> Target? {
        _read { yield self.targets[i >> 2][i & 3] }
        _modify { yield &self.targets[i >> 2][i & 3] }
    }

    /// Adds a normalization channel whose full pre-rejection mass contributes `weight` to the
    /// distribution.
    ///
    /// Channels with `weight <= 0`, or channels in which no positive target weight is added or
    /// rejected, are ignored. If every target in the channel is rejected, `weight` still
    /// contributes to the distribution’s total mass so other channels do not absorb its share.
    @inlinable public mutating func channel<E>(
        weight: Float,
        _ body: (inout Channel) throws(E) -> ()
    ) throws(E) {
        guard weight > 0 else {
            return
        }

        let start: Int = self.count
        var channel: Channel = .init(builder: consume self)
        do {
            try body(&channel)
        } catch {
            self = channel.builder
            self.count = start
            throw error
        }

        let rawTotal: Float = channel.rawTotal
        let channelLossy: Bool = channel.lossy
        self = channel.builder

        guard rawTotal > 0 else {
            return
        }

        let end: Int = self.count
        self.grandTotal += weight

        if  channelLossy || end == start {
            self.lossy = true
        }

        if  end > start {
            let scale: Float = weight / rawTotal
            for i: Int in start ..< end {
                self[weight: i] *= scale
            }
        }
    }

    @inlinable mutating func finish() -> InlineDistributionBasis<chunks, Target>? {
        let count: Int = self.count
        guard count > 0, self.grandTotal > 0 else {
            return nil
        }

        // Insertion sort ascending by final weight (in-place on the stack)
        for i: Int in 1 ..< count {
            let target: Target? = self[target: i]
            let weight: Float = self[weight: i]
            var j: Int = i
            while j > 0 {
                let previous: Int = j - 1
                let previousWeight: Float = self[weight: previous]
                if  previousWeight <= weight {
                    break
                }
                let previousTarget: Target? = self[target: previous]
                self[target: j] = previousTarget
                self[weight: j] = previousWeight
                j = previous
            }
            self[target: j] = target
            self[weight: j] = weight
        }

        let activeChunks: Int = (count + 3) >> 2
        let scale: Float = 1 / self.grandTotal
        var sum: Float = 0

        for i: Int in 0 ..< count {
            let weight: Float = self[weight: i]
            sum = min(1, sum + weight * scale)
            self[weight: i] = sum
        }

        let tail: Float
        if  self.lossy {
            tail = sum
        } else {
            tail = 1
            self[weight: count - 1] = 1
        }

        for i: Int in count ..< (activeChunks << 2) {
            self[weight: i] = tail
        }

        return .init(
            weightCDF: self.weightCDF,
            targets: self.targets,
            activeChunks: activeChunks
        )
    }
}
