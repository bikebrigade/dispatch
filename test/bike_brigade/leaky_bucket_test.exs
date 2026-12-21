defmodule BikeBrigade.LeakyBucketTest do
  use ExUnit.Case, async: true

  alias BikeBrigade.LeakyBucket

  # 3 requests per 900 ms: one drains every 300 ms
  @limit 3
  @window 900

  defp add_all(times, bucket \\ nil) do
    Enum.map_reduce(times, bucket, fn now, bucket ->
      case LeakyBucket.add(bucket, now, @limit, @window) do
        {:ok, next} -> {:ok, next}
        {:error, {:wait, _ms}} -> {:full, bucket}
      end
    end)
  end

  test "takes a burst up to the limit, then refuses" do
    assert {[:ok, :ok, :ok, :full], _} = add_all([0, 0, 0, 0])
  end

  test "drains one request every window / limit ms" do
    assert {[:ok, :ok, :ok, :full, :ok, :full, :ok], _} =
             add_all([0, 0, 0, 299, 300, 300, 600])
  end

  test "a steady rate at the drain rate is never refused" do
    {results, _} = add_all(Enum.map(0..20, &(&1 * 300)))
    assert Enum.all?(results, &(&1 == :ok))
  end

  test "has no window edge: a full bucket stays full across where a window would end" do
    {_, bucket} = add_all([899, 899, 899])
    assert {:error, {:wait, _}} = LeakyBucket.add(bucket, 900, @limit, @window)
  end

  test "refused requests don't fill the bucket" do
    {_, bucket} = add_all([0, 0, 0, 0, 0, 0])
    assert {:ok, _} = LeakyBucket.add(bucket, 300, @limit, @window)
  end

  test "an accepted request from the past doesn't move the bucket's clock back" do
    # 2 requests per 1000 ms. The request stamped 0 after one stamped 500 must not let
    # the next request at 500 drain the same 500 ms a second time.
    {:ok, bucket} = LeakyBucket.add(nil, 0, 2, 1_000)
    {:ok, bucket} = LeakyBucket.add(bucket, 500, 2, 1_000)
    {:ok, bucket} = LeakyBucket.add(bucket, 0, 2, 1_000)

    assert bucket.updated_at == 500
    assert {:error, {:wait, _}} = LeakyBucket.add(bucket, 500, 2, 1_000)
  end

  test "a clock that steps back doesn't drain the bucket" do
    {_, bucket} = add_all([1_000, 1_000, 1_000])
    assert {:error, {:wait, _}} = LeakyBucket.add(bucket, 0, @limit, @window)
  end

  test "a refusal says how long until one more request fits" do
    {_, bucket} = add_all([0, 0, 0])
    assert LeakyBucket.add(bucket, 0, @limit, @window) == {:error, {:wait, 300}}
    assert LeakyBucket.add(bucket, 299, @limit, @window) == {:error, {:wait, 1}}
    assert {:ok, _} = LeakyBucket.add(bucket, 300, @limit, @window)
  end

  test "the wait rounds up to a whole ms" do
    # 2 requests per 3 ms: one drains every 1.5 ms
    {:ok, bucket} = LeakyBucket.add(nil, 0, 2, 3)
    {:ok, bucket} = LeakyBucket.add(bucket, 0, 2, 3)
    assert LeakyBucket.add(bucket, 0, 2, 3) == {:error, {:wait, 2}}
    assert {:ok, _} = LeakyBucket.add(bucket, 2, 2, 3)
  end

  test "empty_at is when the level reaches zero" do
    {_, bucket} = add_all([0, 0])
    assert LeakyBucket.empty_at(bucket, @limit) == 600
  end
end
