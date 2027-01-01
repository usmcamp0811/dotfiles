push!(LOAD_PATH, joinpath(@__DIR__, "..", "src"))
using StreetStudies, Dates, Test

@testset "the calendar" begin
    @test is_closed(Date(2026, 12, 27)) && is_closed(Date(2026, 12, 25)) && is_closed(Date(2027, 1, 18))
    @test !is_closed(Date(2026, 12, 28))
end

@testset "only full days are used" begin
    days = load_days()
    @test length(days) >= 11 && issorted(d.date for d in days)
    @test !(Date(2026, 12, 19) in [d.date for d in days])
    @test all(d.north + d.south <= sum(d.cars_by_hour) for d in days)
end

@testset "permutation test, by hand" begin
    # 3 ways to choose one of three days. Only the real one has a difference this large.
    result = permutation_test([3.0], [1.0, 2.0])
    @test result.difference == 1.5 && result.ways == 3 && result.p ≈ 1 / 3
    # No difference at all: every division is as large.
    @test permutation_test([1.0, 1.0], [1.0]).p == 1
end

@testset "the turn count" begin
    # 10 coins: 9 or more heads has a chance of 11/1024, and 8 or more 56/1024, which is above 5%.
    @test smallest_count_that_rejects(10, 0.5) == 9
    @test chance_to_reject(10, 0.5, 0.5) ≈ 11 / 1024
    # When the null hypothesis is true, the test is wrong at most 5% of the time.
    @test all(chance_to_reject(n, 0.1, 0.1) <= 0.05 for n in 5:300)
    @test cars_needed(0.1, 0.4) < cars_needed(0.1, 0.25) < cars_needed(0.1, 0.2)
    low, high = share_interval(25, 100)
    @test low ≈ 0.1755 atol = 0.001
    @test high ≈ 0.3430 atol = 0.001
end
