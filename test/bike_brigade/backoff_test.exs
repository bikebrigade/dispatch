defmodule BikeBrigade.BackoffTest do
  use ExUnit.Case, async: true

  alias BikeBrigade.Backoff

  @opts %{free: 3, base: 2_000, max: 60_000, reset: 900_000}

  defp attempts(times, opts \\ @opts) do
    Enum.reduce(times, {nil, []}, fn now, {state, results} ->
      case Backoff.attempt(state, now, opts) do
        {:ok, next} -> {next, [:ok | results]}
        {:error, {:wait, ms}} -> {state, [{:wait, ms} | results]}
      end
    end)
    |> then(fn {state, results} -> {state, Enum.reverse(results)} end)
  end

  test "lets the free attempts through, then doubles the wait" do
    {_state, results} = attempts([0, 0, 0, 0, 2_000, 2_000, 6_000])
    assert results == [:ok, :ok, :ok, {:wait, 2_000}, :ok, {:wait, 4_000}, :ok]
  end

  test "refused attempts don't grow the wait" do
    {state, _} = attempts([0, 0, 0])
    assert Backoff.attempt(state, 500, @opts) == {:error, {:wait, 1_500}}
    assert Backoff.attempt(state, 1_000, @opts) == {:error, {:wait, 1_000}}
    assert {:ok, %Backoff{attempts: 4}} = Backoff.attempt(state, 2_000, @opts)
  end

  test "caps the wait at max" do
    state = %Backoff{attempts: 20, allowed_at: 0, expires_at: 900_000}
    assert {:ok, %Backoff{allowed_at: 60_000}} = Backoff.attempt(state, 0, @opts)
  end

  test "starts over after reset passes without an allowed attempt" do
    state = %Backoff{attempts: 8, allowed_at: 60_000, expires_at: 900_000}

    assert {:ok, %Backoff{attempts: 1, allowed_at: 900_000}} =
             Backoff.attempt(state, 900_000, @opts)
  end
end
