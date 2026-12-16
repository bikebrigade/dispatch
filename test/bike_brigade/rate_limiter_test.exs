defmodule BikeBrigade.RateLimiterTest do
  use ExUnit.Case, async: true

  alias BikeBrigade.RateLimiter

  @window 60_000

  test "allows up to the limit in a window, then refuses" do
    key = {:rate_limiter_test, "limit"}
    now = 10 * @window

    assert RateLimiter.hit(key, 2, @window, now) == :ok
    assert RateLimiter.hit(key, 2, @window, now + 1) == :ok
    assert RateLimiter.hit(key, 2, @window, now + 2) == {:error, :rate_limited}
  end

  test "starts counting again in the next window" do
    key = {:rate_limiter_test, "next window"}
    now = 20 * @window

    assert RateLimiter.hit(key, 1, @window, now) == :ok
    assert RateLimiter.hit(key, 1, @window, now + 1) == {:error, :rate_limited}
    assert RateLimiter.hit(key, 1, @window, now + @window) == :ok
  end

  test "counts each key separately" do
    now = 30 * @window

    assert RateLimiter.hit({:rate_limiter_test, "a"}, 1, @window, now) == :ok
    assert RateLimiter.hit({:rate_limiter_test, "b"}, 1, @window, now) == :ok
  end

  test "delete_expired removes ended windows only" do
    key = {:rate_limiter_test, "expiry"}
    # Far enough in the past that no other test's window ends before it
    now = 1 * @window

    assert RateLimiter.hit(key, 1, @window, now) == :ok
    RateLimiter.delete_expired(now + @window - 1)
    assert RateLimiter.hit(key, 1, @window, now) == {:error, :rate_limited}

    RateLimiter.delete_expired(now + @window)
    assert RateLimiter.hit(key, 1, @window, now) == :ok
  end

  describe "backoff/3" do
    @backoff %{free: 2, base: 1_000, max: 60_000, reset: 900_000}

    test "refuses an attempt that comes before the wait is over" do
      key = {:rate_limiter_test, "backoff"}

      assert RateLimiter.backoff(key, 0, @backoff) == :ok
      assert RateLimiter.backoff(key, 1, @backoff) == :ok
      assert RateLimiter.backoff(key, 500, @backoff) == {:error, {:wait, 501}}
      assert RateLimiter.backoff(key, 1_001, @backoff) == :ok
    end

    test "lets only one of many concurrent attempts through once the free ones are used" do
      key = {:rate_limiter_test, "concurrent backoff"}
      opts = %{@backoff | free: 0}

      results =
        1..200
        |> Task.async_stream(fn _ -> RateLimiter.backoff(key, 0, opts) end)
        |> Enum.map(fn {:ok, result} -> result end)

      assert Enum.count(results, &(&1 == :ok)) == 1
    end

    test "delete_expired removes backoff state after reset" do
      key = {:rate_limiter_test, "backoff expiry"}
      opts = %{@backoff | free: 0, reset: 5_000}

      assert RateLimiter.backoff(key, 1_000, opts) == :ok
      RateLimiter.delete_expired(5_999)
      assert {:error, {:wait, _}} = RateLimiter.backoff(key, 1_500, opts)

      RateLimiter.delete_expired(6_000)
      assert RateLimiter.backoff(key, 1_500, opts) == :ok
    end
  end
end
