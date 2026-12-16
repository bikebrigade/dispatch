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
end
