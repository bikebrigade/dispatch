defmodule BikeBrigade.MagicLinkMessengerTest do
  use BikeBrigade.DataCase, async: false

  alias BikeBrigade.MagicLinkMessenger
  alias BikeBrigade.EmailService.FakeEmailService

  setup do
    %{user: fixture(:user)}
  end

  test "emails the user a sign-in link", %{user: user} do
    :ok = MagicLinkMessenger.send_link(user)

    email = wait_for_email(user.email)
    assert Keyword.fetch!(email, :to) == user.email
    assert Keyword.fetch!(email, :text_body) =~ "/login?token=#{token_from(email)}"
  end

  test "a token can only be consumed once", %{user: user} do
    :ok = MagicLinkMessenger.send_link(user)
    token = token_from(wait_for_email(user.email))

    assert MagicLinkMessenger.consume_token(token) == {:ok, user.id, user.email}
    assert MagicLinkMessenger.consume_token(token) == {:error, :token_invalid}
  end

  test "an expired token can't be consumed", %{user: user} do
    :ok = MagicLinkMessenger.send_link(user)
    token = token_from(wait_for_email(user.email))

    send(GenServer.whereis(MagicLinkMessenger.name()), {:expire, token})

    assert MagicLinkMessenger.consume_token(token) == {:error, :token_invalid}
  end

  test "an unknown token can't be consumed" do
    assert MagicLinkMessenger.consume_token("not-a-token") == {:error, :token_invalid}
  end

  defp token_from(email) do
    [_, token] = Regex.run(~r{/login\?token=([\w-]+)}, Keyword.fetch!(email, :text_body))
    token
  end

  # The email is sent from a task, so it may arrive after the request returns.
  # Fixture emails are unique, so matching the recipient ignores other tests' emails.
  defp wait_for_email(address, attempts \\ 50) do
    case FakeEmailService.last_message_to(address) do
      nil when attempts > 0 ->
        Process.sleep(10)
        wait_for_email(address, attempts - 1)

      nil ->
        flunk("no email was sent to #{address}")

      email ->
        email
    end
  end
end
