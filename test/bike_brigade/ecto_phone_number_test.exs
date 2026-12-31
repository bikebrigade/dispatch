defmodule BikeBrigade.EctoPhoneNumberTest do
  use ExUnit.Case, async: true

  alias BikeBrigade.EctoPhoneNumber.Canadian

  test "casts a Canadian number to E.164" do
    assert Canadian.cast("(647) 555-0100") == {:ok, "+16475550100"}
  end

  test "a value that isn't a string or parsed number is an error, not a crash" do
    for value <- [%{"a" => "b"}, ["6475550100"], 6_475_550_100, nil] do
      assert Canadian.cast(value) == :error
    end
  end
end
