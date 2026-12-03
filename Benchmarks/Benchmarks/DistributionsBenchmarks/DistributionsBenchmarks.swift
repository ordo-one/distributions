import Benchmark
import Distributions
import Random

private struct BenchmarkTarget: DistributionTarget {
    enum Channel: UInt8 {
        case primary
        case secondary
    }

    struct ChannelMap: DistributionChannelMap {
        var primary: Float
        var secondary: Float

        static var zero: Self { .init(primary: 0, secondary: 0) }
        var sum: Float { self.primary + self.secondary }

        subscript(channel: Channel) -> Float {
            get {
                switch channel {
                case .primary: self.primary
                case .secondary: self.secondary
                }
            }
            set(value) {
                switch channel {
                case .primary: self.primary = value
                case .secondary: self.secondary = value
                }
            }
        }

        consuming func mapKeyedValues(_ transform: (Channel, Float) -> Float) -> Self {
            self.primary = transform(.primary, self.primary)
            self.secondary = transform(.secondary, self.secondary)
            return self
        }
    }

    let channel: Channel
    let id: UInt8
}

private let weightsPrimary: [Float] = [1, 1, 1, 1, 1, 1, 1, 1, 0.325]
private let weightsSecondary: [Float] = [0.30, 0.35, 0.37, 0.32, 0.27, 0.36, 0.29, 0.23, 0.25]
private let openMask: [Bool] = [false, false, true, false, false, false, false, true, true]

let benchmarks: @Sendable () -> Void = {
    let config: Benchmark.Configuration = .init(
        metrics: [.wallClock, .throughput, .mallocCountTotal],
        scalingFactor: .kilo
    )

    // 1. Single active channel (9 raw targets, 1 rejected) with a second inactive channel.
    //    `DistributionBasis` always normalizes each channel over its surviving entries and
    //    locks the CDF tail to 1.0, so it must carry the rejected sink target (`id == 0`)
    //    and filter it out in `yield` (and still pass the inactive channel’s targets before
    //    `rescale` zeros them). `InlineDistributionBasis` expresses rejected mass directly
    //    via `reject(weight:)` and skips inactive channels before adding targets.
    Benchmark(
        "DistributionBasis - single channel (9 targets)",
        configuration: config
    ) { (benchmark: Benchmark) in
        var random: PseudoRandom = .init(seed: 13)
        for _: Int in benchmark.scaledIterations {
            var targets: [(target: BenchmarkTarget, weight: Float)] = []
            targets.reserveCapacity(20)
            for i: Int in 0 ..< 9 {
                targets.append((.init(channel: .primary, id: UInt8.init(i)), weightsPrimary[i]))
            }
            for i: Int in 0 ..< 5 {
                targets.append(
                    (.init(channel: .secondary, id: UInt8.init(i)), weightsSecondary[i])
                )
            }
            if  let basis: DistributionBasis<BenchmarkTarget> = .create(
                    from: targets,
                    rescale: { $0 == .primary ? 0.002 : 0 }
                ) {
                var sum: Int32 = 0
                basis.distribute(count: 50, using: &random) {
                    if  $0.id != 0 {
                        sum &+= $1
                    }
                }
                blackHole(sum)
            }
        }
    }

    Benchmark(
        "InlineDistributionBasis - single channel (9 targets)",
        configuration: config
    ) { (benchmark: Benchmark) in
        guard #available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *) else {
            return
        }
        var random: PseudoRandom = .init(seed: 13)
        for _: Int in benchmark.scaledIterations {
            if  let basis: InlineDistributionBasis<4, BenchmarkTarget> = .create(
                    {
                        $0.channel(weight: 0.002) {
                            for i: Int in 0 ..< 9 {
                                if  i == 0 {
                                    $0.reject(weight: weightsPrimary[i])
                                } else {
                                    $0.accept(
                                        weight: weightsPrimary[i],
                                        target: .init(channel: .primary, id: UInt8.init(i))
                                    )
                                }
                            }
                        }
                    }
                ) {
                var sum: Int32 = 0
                basis.distribute(count: 50, using: &random) {
                    sum &+= $1
                }
                blackHole(sum)
            }
        }
    }

    // 2. Dual active channels (15 raw targets: 6 + 9, with `id == 0` rejected in each) and
    //    two draws per basis. As above, `DistributionBasis` keeps `id == 0` in both channels
    //    as a sink target and discards it in `yield`, whereas `InlineDistributionBasis`
    //    rejects `id == 0` up front so only the 13 admitted targets enter the basis.
    Benchmark(
        "DistributionBasis - dual channel (13 targets)",
        configuration: config
    ) { (benchmark: Benchmark) in
        var random: PseudoRandom = .init(seed: 13)
        for _: Int in benchmark.scaledIterations {
            var targets: [(target: BenchmarkTarget, weight: Float)] = []
            targets.reserveCapacity(20)
            for i: Int in 0 ..< 6 {
                targets.append((.init(channel: .primary, id: UInt8.init(i)), weightsPrimary[i]))
            }
            for i: Int in 0 ..< 9 {
                targets.append(
                    (.init(channel: .secondary, id: UInt8.init(i)), weightsSecondary[i])
                )
            }
            if  let basis: DistributionBasis<BenchmarkTarget> = .create(
                    from: targets,
                    rescale: { $0 == .primary ? 0.002 : 0.001 }
                ) {
                var sum: Int32 = 0
                for _: Int in 0 ..< 2 {
                    basis.distribute(count: 100, using: &random) {
                        if  $0.id != 0 {
                            sum &+= $1
                        }
                    }
                }
                blackHole(sum)
            }
        }
    }

    Benchmark(
        "InlineDistributionBasis - dual channel (13 targets)",
        configuration: config
    ) { (benchmark: Benchmark) in
        guard #available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *) else {
            return
        }
        var random: PseudoRandom = .init(seed: 13)
        for _: Int in benchmark.scaledIterations {
            if  let basis: InlineDistributionBasis<4, BenchmarkTarget> = .create(
                    {
                        $0.channel(weight: 0.002) {
                            for i: Int in 0 ..< 6 {
                                if  i == 0 {
                                    $0.reject(weight: weightsPrimary[i])
                                } else {
                                    $0.accept(
                                        weight: weightsPrimary[i],
                                        target: .init(channel: .primary, id: UInt8.init(i))
                                    )
                                }
                            }
                        }
                        $0.channel(weight: 0.001) {
                            for i: Int in 0 ..< 9 {
                                if  i == 0 {
                                    $0.reject(weight: weightsSecondary[i])
                                } else {
                                    $0.accept(
                                        weight: weightsSecondary[i],
                                        target: .init(channel: .secondary, id: UInt8.init(i))
                                    )
                                }
                            }
                        }
                    }
                ) {
                var sum: Int32 = 0
                for _: Int in 0 ..< 2 {
                    basis.distribute(count: 100, using: &random) {
                        sum &+= $1
                    }
                }
                blackHole(sum)
            }
        }
    }

    // 3. Heavily rejected (lossy) dual channel: only targets with `openMask[i]` are included.
    //    To prevent `DistributionBasis.create(from:rescale:)` from redistributing rejected
    //    mass onto surviving targets, the `DistributionBasis` case accumulates rejected weight
    //    into synthetic `staying*` sink entries (`id == 0`) and filters them out in `yield`.
    //    `InlineDistributionBasis` calls `reject(weight:)` directly and keeps the rejected
    //    share unallocated in the sub-unit CDF tail.
    Benchmark(
        "DistributionBasis - lossy dual channel",
        configuration: config
    ) { (benchmark: Benchmark) in
        var random: PseudoRandom = .init(seed: 13)
        for _: Int in benchmark.scaledIterations {
            var targets: [(target: BenchmarkTarget, weight: Float)] = []
            targets.reserveCapacity(20)
            var stayingPrimary: Float = 0
            var stayingSecondary: Float = 0
            for i: Int in 0 ..< 6 {
                let weight: Float = weightsPrimary[i]
                if  openMask[i] {
                    targets.append((.init(channel: .primary, id: UInt8.init(i)), weight))
                } else {
                    stayingPrimary += weight
                }
            }
            for i: Int in 0 ..< 9 {
                let weight: Float = weightsSecondary[i]
                if  openMask[i] {
                    targets.append((.init(channel: .secondary, id: UInt8.init(i)), weight))
                } else {
                    stayingSecondary += weight
                }
            }
            if  stayingPrimary > 0 {
                targets.append((.init(channel: .primary, id: 0), stayingPrimary))
            }
            if  stayingSecondary > 0 {
                targets.append((.init(channel: .secondary, id: 0), stayingSecondary))
            }
            if  let basis: DistributionBasis<BenchmarkTarget> = .create(
                    from: targets,
                    rescale: { $0 == .primary ? 0.002 : 0.001 }
                ) {
                var sum: Int32 = 0
                for _: Int in 0 ..< 2 {
                    basis.distribute(count: 100, using: &random) {
                        if  $0.id != 0 {
                            sum &+= $1
                        }
                    }
                }
                blackHole(sum)
            }
        }
    }

    Benchmark(
        "InlineDistributionBasis - lossy dual channel",
        configuration: config
    ) { (benchmark: Benchmark) in
        guard #available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *) else {
            return
        }
        var random: PseudoRandom = .init(seed: 13)
        for _: Int in benchmark.scaledIterations {
            if  let basis: InlineDistributionBasis<4, BenchmarkTarget> = .create(
                    {
                        $0.channel(weight: 0.002) {
                            for i: Int in 0 ..< 6 {
                                if  i == 0 || !openMask[i] {
                                    $0.reject(weight: weightsPrimary[i])
                                } else {
                                    $0.accept(
                                        weight: weightsPrimary[i],
                                        target: .init(channel: .primary, id: UInt8.init(i))
                                    )
                                }
                            }
                        }
                        $0.channel(weight: 0.001) {
                            for i: Int in 0 ..< 9 {
                                if  i == 0 || !openMask[i] {
                                    $0.reject(weight: weightsSecondary[i])
                                } else {
                                    $0.accept(
                                        weight: weightsSecondary[i],
                                        target: .init(channel: .secondary, id: UInt8.init(i))
                                    )
                                }
                            }
                        }
                    }
                ) {
                var sum: Int32 = 0
                for _: Int in 0 ..< 2 {
                    basis.distribute(count: 100, using: &random) {
                        sum &+= $1
                    }
                }
                blackHole(sum)
            }
        }
    }
}
