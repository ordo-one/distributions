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

    // 1. Single active channel, 9 targets (1 self-rejected), 2nd channel inactive
    Benchmark(
        "DistributionBasis - single channel (9 targets)",
        configuration: config
    ) { (benchmark: Benchmark) in
        var random: PseudoRandom = .init(seed: 42)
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
        var random: PseudoRandom = .init(seed: 42)
        for _: Int in benchmark.scaledIterations {
            if  let basis: InlineDistributionBasis<4, BenchmarkTarget> = .create(
                    {
                        $0.channel(weight: 0.002) {
                            for i: Int in 0 ..< 9 {
                                if  i == 0 {
                                    $0.reject(weight: weightsPrimary[i])
                                } else {
                                    $0.add(
                                        .init(channel: .primary, id: UInt8.init(i)),
                                        weight: weightsPrimary[i]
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

    // 2. Dual channel, 15 raw targets (13 admitted), 2 draws per basis
    Benchmark(
        "DistributionBasis - dual channel (13 targets)",
        configuration: config
    ) { (benchmark: Benchmark) in
        var random: PseudoRandom = .init(seed: 42)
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
        var random: PseudoRandom = .init(seed: 42)
        for _: Int in benchmark.scaledIterations {
            if  let basis: InlineDistributionBasis<4, BenchmarkTarget> = .create(
                    {
                        $0.channel(weight: 0.002) {
                            for i: Int in 0 ..< 6 {
                                if  i == 0 {
                                    $0.reject(weight: weightsPrimary[i])
                                } else {
                                    $0.add(
                                        .init(channel: .primary, id: UInt8.init(i)),
                                        weight: weightsPrimary[i]
                                    )
                                }
                            }
                        }
                        $0.channel(weight: 0.001) {
                            for i: Int in 0 ..< 9 {
                                if  i == 0 {
                                    $0.reject(weight: weightsSecondary[i])
                                } else {
                                    $0.add(
                                        .init(channel: .secondary, id: UInt8.init(i)),
                                        weight: weightsSecondary[i]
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

    // 3. Dual channel, heavily rejected (lossy: only open targets admitted)
    Benchmark(
        "DistributionBasis - lossy dual channel",
        configuration: config
    ) { (benchmark: Benchmark) in
        var random: PseudoRandom = .init(seed: 42)
        for _: Int in benchmark.scaledIterations {
            var targets: [(target: BenchmarkTarget, weight: Float)] = []
            targets.reserveCapacity(20)
            var stayingPrimary: Float = 0
            var stayingSecondary: Float = 0
            for i: Int in 0 ..< 6 {
                let w: Float = weightsPrimary[i]
                if  openMask[i] {
                    targets.append((.init(channel: .primary, id: UInt8.init(i)), w))
                } else {
                    stayingPrimary += w
                }
            }
            for i: Int in 0 ..< 9 {
                let w: Float = weightsSecondary[i]
                if  openMask[i] {
                    targets.append((.init(channel: .secondary, id: UInt8.init(i)), w))
                } else {
                    stayingSecondary += w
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
        var random: PseudoRandom = .init(seed: 42)
        for _: Int in benchmark.scaledIterations {
            if  let basis: InlineDistributionBasis<4, BenchmarkTarget> = .create(
                    {
                        $0.channel(weight: 0.002) {
                            for i: Int in 0 ..< 6 {
                                let admitted: Float = (i == 0 || !openMask[i]) ? 0 : 1
                                $0.add(
                                    .init(channel: .primary, id: UInt8.init(i)),
                                    weight: weightsPrimary[i],
                                    admitted: admitted
                                )
                            }
                        }
                        $0.channel(weight: 0.001) {
                            for i: Int in 0 ..< 9 {
                                let admitted: Float = (i == 0 || !openMask[i]) ? 0 : 1
                                $0.add(
                                    .init(channel: .secondary, id: UInt8.init(i)),
                                    weight: weightsSecondary[i],
                                    admitted: admitted
                                )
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
