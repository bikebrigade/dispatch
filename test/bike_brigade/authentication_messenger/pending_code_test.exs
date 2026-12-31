defmodule BikeBrigade.AuthenticationMessenger.PendingCodeTest do
  use ExUnit.Case, async: true

  alias BikeBrigade.AuthenticationMessenger.PendingCode

  @pending %PendingCode{phone: "+16475550100", code: 123_456}

  test "the right code returns the phone and uses the code up" do
    assert PendingCode.check(@pending, "123456") == {{:ok, "+16475550100"}, nil}
    assert PendingCode.check(@pending, " 123456 ") == {{:ok, "+16475550100"}, nil}
  end

  test "a wrong code counts against the code" do
    assert {{:error, :token_invalid}, %PendingCode{wrong_attempts: 1}} =
             PendingCode.check(@pending, "654321")

    assert {{:error, :token_invalid}, %PendingCode{wrong_attempts: 1}} =
             PendingCode.check(@pending, "not a code")
  end

  test "a fourth wrong code still keeps it" do
    pending = %{@pending | wrong_attempts: 3}

    assert {{:error, :token_invalid}, %PendingCode{wrong_attempts: 4} = pending} =
             PendingCode.check(pending, "654321")

    assert PendingCode.check(pending, "123456") == {{:ok, "+16475550100"}, nil}
  end

  test "a huge attempt is just a wrong code" do
    assert {{:error, :token_invalid}, %PendingCode{wrong_attempts: 1}} =
             PendingCode.check(@pending, String.duplicate("1", 2_000_000))
  end

  test "the fifth wrong code drops it" do
    pending = %{@pending | wrong_attempts: 4}
    assert PendingCode.check(pending, "654321") == {{:error, :token_expired}, nil}
  end

  test "no pending code means it expired" do
    assert PendingCode.check(nil, "123456") == {{:error, :token_expired}, nil}
  end
end
