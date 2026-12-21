defmodule BikeBrigade.ReleaseTest do
  use BikeBrigade.DataCase

  import ExUnit.CaptureIO

  alias BikeBrigade.{Accounts, Release}

  describe "feature_flag/4" do
    test "rolls a flag out and prints what changed" do
      dispatcher = fixture(:user, %{is_dispatcher: true})
      rider_user = fixture(:user)

      output =
        capture_io(fn ->
          Release.feature_flag(:users, :signup_map, 100, skip_dispatchers: true)
        end)

      assert output == "Updated signup_map for 1 of 1\n"
      assert Accounts.get_user(rider_user.id).flags.signup_map
      refute Accounts.get_user(dispatcher.id).flags.signup_map
    end

    test "prints an error for an unknown flag" do
      output =
        capture_io(:stderr, fn ->
          assert Release.feature_flag(:users, :not_a_flag, 100) == :error
        end)

      assert output =~ ~s(Unknown flag :not_a_flag)
    end
  end
end
