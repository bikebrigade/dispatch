defmodule BikeBrigadeWeb.AuthenticationHTMLTest do
  use ExUnit.Case, async: true

  alias BikeBrigadeWeb.AuthenticationHTML

  test "wait_text rounds up to whole seconds, then whole minutes" do
    assert AuthenticationHTML.wait_text(1) == "a second"
    assert AuthenticationHTML.wait_text(1_000) == "a second"
    assert AuthenticationHTML.wait_text(1_001) == "2 seconds"
    assert AuthenticationHTML.wait_text(59_000) == "59 seconds"
    assert AuthenticationHTML.wait_text(59_001) == "a minute"
    assert AuthenticationHTML.wait_text(60_000) == "a minute"
    assert AuthenticationHTML.wait_text(60_001) == "2 minutes"
    assert AuthenticationHTML.wait_text(180_000) == "3 minutes"
  end
end
