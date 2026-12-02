import Distributions
import Random
import Testing

@Suite struct InlineDistributionBasisTests {
    @Test static func FullMassConservation() {
        guard #available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *) else {
            return
        }
        let basis: InlineDistributionBasis<2, Int>? = .create {
            $0.channel(weight: 1) {
                $0.add(0, weight: 3)
                $0.add(1, weight: 1)
                $0.add(2, weight: 2)
                $0.add(3, weight: 4)
                $0.add(4, weight: 5)
            }
        }
        guard let basis: InlineDistributionBasis<2, Int> else {
            Issue.record("expected non-nil basis")
            return
        }

        var random: PseudoRandom = .init(seed: 1)
        var totals: [Int64] = .init(repeating: 0, count: 5)
        let trials: Int = 10_000
        let count: Int64 = 150

        for _: Int in 0 ..< trials {
            var drawn: Int64 = 0
            basis.distribute(count: count, using: &random) {
                totals[$0] += Int64.init($1)
                drawn += Int64.init($1)
            }
            // Full-mass basis locks tail to 1.0, conserving every single unit.
            #expect(drawn == count)
        }

        let expected: [Double] = [30, 10, 20, 40, 50]
        for i: Int in 0 ..< 5 {
            let mean: Double = Double.init(totals[i]) / Double.init(trials)
            #expect(abs(mean - expected[i]) < 0.05)
        }
    }

    @Test static func LossyAdmittedDoesNotReinflateSurvivors() {
        guard #available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *) else {
            return
        }
        let basis: InlineDistributionBasis<2, Int>? = .create {
            $0.channel(weight: 1) {
                $0.add(0, weight: 1, admitted: 1)
                $0.add(1, weight: 3, admitted: 0)
                $0.add(2, weight: 2, admitted: 0.5)
                $0.reject(weight: 4)
            }
        }
        guard let basis: InlineDistributionBasis<2, Int> else {
            Issue.record("expected non-nil basis")
            return
        }

        // Raw channel total = 1 + 3 + 2 + 4 = 10.
        // Target 0 should get 1/10 = 10%, target 2 should get 1/10 = 10%, 80% stay unallocated.
        var random: PseudoRandom = .init(seed: 2)
        var totals: [Int: Int64] = [:]
        let trials: Int = 10_000
        let count: Int64 = 100

        for _: Int in 0 ..< trials {
            basis.distribute(count: count, using: &random) {
                totals[$0, default: 0] += Int64.init($1)
            }
        }

        #expect(totals[1] == nil)
        let mean0: Double = Double.init(totals[0, default: 0]) / Double.init(trials)
        let mean2: Double = Double.init(totals[2, default: 0]) / Double.init(trials)
        #expect(abs(mean0 - 10) < 0.05)
        #expect(abs(mean2 - 10) < 0.05)
    }

    @Test static func FullyRejectedChannelPreservesOtherChannelShare() {
        guard #available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *) else {
            return
        }
        // Channel A (weight 3) has all mass rejected; Channel B (weight 1) is fully admitted.
        // Channel B must receive 1/4 = 25% of draws, NOT 100%.
        let basis: InlineDistributionBasis<1, Int>? = .create {
            $0.channel(weight: 3) {
                $0.add(0, weight: 2, admitted: 0)
                $0.reject(weight: 1)
            }
            $0.channel(weight: 1) {
                $0.add(1, weight: 1, admitted: 1)
                $0.add(2, weight: 3, admitted: 1)
            }
        }
        guard let basis: InlineDistributionBasis<1, Int> else {
            Issue.record("expected non-nil basis")
            return
        }

        var random: PseudoRandom = .init(seed: 3)
        var totals: [Int: Int64] = [:]
        let trials: Int = 10_000

        for _: Int in 0 ..< trials {
            basis.distribute(count: 400, using: &random) {
                totals[$0, default: 0] += Int64.init($1)
            }
        }

        #expect(totals[0] == nil)
        let mean1: Double = Double.init(totals[1, default: 0]) / Double.init(trials)
        let mean2: Double = Double.init(totals[2, default: 0]) / Double.init(trials)
        #expect(abs(mean1 - 25) < 0.05)
        #expect(abs(mean2 - 75) < 0.05)
    }

    @Test static func InactiveOrEmptyChannelsIgnoredAndNilWhenNothingSurvives() {
        guard #available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *) else {
            return
        }
        let none: InlineDistributionBasis<1, Int>? = .create {
            $0.channel(weight: 1) {
                $0.add(0, weight: 2, admitted: 0)
                $0.reject(weight: 3)
            }
            $0.channel(weight: 0) {
                $0.add(1, weight: 5, admitted: 1)
            }
        }
        #expect(none == nil)

        // A channel with zero raw weight (no eligible targets) does not dilute other channels.
        let active: InlineDistributionBasis<1, Int>? = .create {
            $0.channel(weight: 5) { _ in }
            $0.channel(weight: 1) {
                $0.add(7, weight: 1)
            }
        }
        guard let active: InlineDistributionBasis<1, Int> else {
            Issue.record("expected non-nil basis")
            return
        }

        var random: PseudoRandom = .init(seed: 4)
        var total: Int64 = 0
        active.distribute(count: 100, using: &random) {
            #expect($0 == 7)
            total += Int64.init($1)
        }
        #expect(total == 100)
    }

    @Test(arguments: [1, 2, 3, 4, 5, 7, 8, 12, 15, 16])
    static func SimdChunkBoundariesNeverAccessPadding(_ targetCount: Int) {
        guard #available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *) else {
            return
        }
        let basis: InlineDistributionBasis<4, Int>? = .create {
            $0.channel(weight: 1) {
                for i: Int in 0 ..< targetCount {
                    $0.add(i, weight: Float.init(targetCount - i), admitted: 0.5)
                }
            }
        }
        guard let basis: InlineDistributionBasis<4, Int> else {
            Issue.record("expected non-nil basis")
            return
        }

        var random: PseudoRandom = .init(seed: UInt64.init(targetCount + 100))
        var drawnTotal: Int64 = 0
        let trials: Int = 1_000

        for _: Int in 0 ..< trials {
            basis.distribute(count: 200, using: &random) { (target: Int, count: Int32) in
                #expect(target >= 0 && target < targetCount)
                #expect(count > 0)
                drawnTotal += Int64.init(count)
            }
        }

        let meanDrawn: Double = Double.init(drawnTotal) / Double.init(trials)
        #expect(abs(meanDrawn - 100) < 0.2)
    }

    @Test static func ThrowingChannelRollsBackUnfinishedEntries() {
        guard #available(macOS 26, iOS 26, tvOS 26, visionOS 26, watchOS 26, *) else {
            return
        }
        struct SampleError: Error {}

        let basis: InlineDistributionBasis<1, Int>? = .create {
            $0.channel(weight: 1) {
                $0.add(1, weight: 1)
            }
            do {
                try $0.channel(weight: 10) {
                    $0.add(2, weight: 5)
                    throw SampleError.init()
                }
            } catch {
            }
        }
        guard let basis: InlineDistributionBasis<1, Int> else {
            Issue.record("expected non-nil basis")
            return
        }

        var random: PseudoRandom = .init(seed: 5)
        var total: Int64 = 0
        basis.distribute(count: 100, using: &random) {
            #expect($0 == 1)
            total += Int64.init($1)
        }
        #expect(total == 100)
    }
}
