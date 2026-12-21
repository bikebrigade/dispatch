defmodule BikeBrigade.RateLimiterTest do
  # Shares the app's table with the controller tests, which clear it
  use ExUnit.Case, async: false

  alias BikeBrigade.RateLimiter

  setup do
    :ets.delete_all_objects(RateLimiter)
    :ok
  end

  @window 60_000
  # Far in the future, so the app's own once-a-minute sweep never deletes these rows mid-test
  @t0 100_000_000 * @window

  test "allows a burst up to the limit, then refuses" do
    key = {:rate_limiter_test, "limit"}
    now = @t0 + 10 * @window

    assert RateLimiter.hit(key, 2, @window, now) == :ok
    assert RateLimiter.hit(key, 2, @window, now + 1) == :ok
    assert RateLimiter.hit(key, 2, @window, now + 2) == {:error, {:wait, 29_998}}
  end

  test "lets one more through each time a request's worth drains" do
    key = {:rate_limiter_test, "drain"}
    now = @t0 + 20 * @window

    for _ <- 1..4, do: assert(RateLimiter.hit(key, 4, @window, now) == :ok)
    assert RateLimiter.hit(key, 4, @window, now + div(@window, 4) - 1) == {:error, {:wait, 1}}
    assert RateLimiter.hit(key, 4, @window, now + div(@window, 4)) == :ok
    assert RateLimiter.hit(key, 4, @window, now + div(@window, 4)) == {:error, {:wait, 15_000}}
  end

  test "counts each key separately" do
    now = @t0 + 30 * @window

    assert RateLimiter.hit({:rate_limiter_test, "a"}, 1, @window, now) == :ok
    assert RateLimiter.hit({:rate_limiter_test, "b"}, 1, @window, now) == :ok
  end

  test "lets exactly the limit through when many requests arrive at once" do
    # Callers wait at a gate so they really race; repeated because one round rarely collides
    for round <- 1..100 do
      key = {:rate_limiter_test, "concurrent hit", round}
      test_pid = self()

      tasks =
        for _ <- 1..50 do
          Task.async(fn ->
            send(test_pid, {:ready, self()})

            receive do
              :go -> RateLimiter.hit(key, 5, @window, @t0)
            end
          end)
        end

      for _ <- tasks, do: assert_receive({:ready, _})
      Enum.each(tasks, &send(&1.pid, :go))

      assert tasks |> Task.await_many() |> Enum.count(&(&1 == :ok)) == 5
    end
  end

  test "delete_expired removes buckets once they have drained" do
    key = {:rate_limiter_test, "expiry"}
    now = @t0 + 1 * @window

    assert RateLimiter.hit(key, 2, @window, now) == :ok
    assert RateLimiter.hit(key, 2, @window, now) == :ok

    # Two requests drain in one window. Hit at `now` again so only deleting can let it through.
    RateLimiter.delete_expired(now + @window - 1)
    assert RateLimiter.hit(key, 2, @window, now) == {:error, {:wait, 30_000}}

    RateLimiter.delete_expired(now + @window)
    assert RateLimiter.hit(key, 2, @window, now) == :ok
  end

  describe "backoff/3" do
    @backoff %{free: 2, base: 1_000, max: 60_000, reset: 900_000}

    test "refuses an attempt that comes before the wait is over" do
      key = {:rate_limiter_test, "backoff"}

      assert RateLimiter.backoff(key, @t0, @backoff) == :ok
      assert RateLimiter.backoff(key, @t0 + 1, @backoff) == :ok
      assert RateLimiter.backoff(key, @t0 + 500, @backoff) == {:error, {:wait, 501}}
      assert RateLimiter.backoff(key, @t0 + 1_001, @backoff) == :ok
    end

    test "lets exactly the free attempts through when many arrive at once" do
      opts = %{@backoff | free: 3}

      # Callers wait at a gate so they really race; repeated because one round rarely collides
      for round <- 1..100 do
        key = {:rate_limiter_test, "concurrent backoff", round}
        test_pid = self()

        tasks =
          for _ <- 1..50 do
            Task.async(fn ->
              send(test_pid, {:ready, self()})

              receive do
                :go -> RateLimiter.backoff(key, @t0, opts)
              end
            end)
          end

        for _ <- tasks, do: assert_receive({:ready, _})
        Enum.each(tasks, &send(&1.pid, :go))

        assert tasks |> Task.await_many() |> Enum.count(&(&1 == :ok)) == 3
      end
    end

    test "delete_expired removes backoff state after reset" do
      key = {:rate_limiter_test, "backoff expiry"}
      opts = %{@backoff | free: 1, reset: 5_000}

      assert RateLimiter.backoff(key, @t0 + 1_000, opts) == :ok
      RateLimiter.delete_expired(@t0 + 5_999)
      assert {:error, {:wait, _}} = RateLimiter.backoff(key, @t0 + 1_500, opts)

      RateLimiter.delete_expired(@t0 + 6_000)
      assert RateLimiter.backoff(key, @t0 + 1_500, opts) == :ok
    end
  end
end
