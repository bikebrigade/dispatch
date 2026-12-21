defmodule BikeBrigadeWeb.MagicLinkController do
  use BikeBrigadeWeb, :controller

  alias BikeBrigade.Accounts
  alias BikeBrigade.Accounts.User
  alias BikeBrigade.MagicLinkMessenger
  alias BikeBrigadeWeb.AuthenticationController
  alias BikeBrigadeWeb.Plugs.RateLimit

  plug :put_view, html: BikeBrigadeWeb.AuthenticationHTML

  # Known and unknown addresses count the same, so the limit reveals nothing about accounts
  plug RateLimit,
       [
         name: :magic_link_ip,
         limit: 20,
         window: :timer.minutes(15),
         key: &RateLimit.client_ip/1,
         on_reject: &__MODULE__.too_many_attempts/2
       ]
       when action == :create

  plug RateLimit,
       [
         name: :magic_link_email,
         limit: 5,
         window: :timer.minutes(15),
         key: &__MODULE__.email_key/1,
         on_reject: &__MODULE__.too_many_attempts/2
       ]
       when action == :create

  def create(conn, %{"magic_link" => %{"email" => email}}) when is_binary(email) do
    if user = Accounts.get_user_by_email(email) do
      # Fire-and-forget. The messenger logs email send failures.
      _ = MagicLinkMessenger.send_link(user)
    end

    # Same page either way; timing still differs slightly for known accounts
    redirect(conn, to: ~p"/login?sent=email")
  end

  def create(conn, _params), do: redirect(conn, to: ~p"/login?via=email")

  # Only shows a button: email scanners that open links must not use up the token
  def show(conn, %{"token" => token}) do
    render(conn, :magic_link, token: token, layout: false)
  end

  def login(conn, %{"token" => token}) do
    with {:ok, user_id} <- MagicLinkMessenger.consume_token(token),
         %User{} = user <- Accounts.get_user(user_id) do
      conn
      |> put_flash(:info, "Welcome!")
      |> AuthenticationController.do_login(user)
      |> redirect(to: ~p"/")
    else
      _ ->
        conn
        |> put_flash(:error, "That sign-in link is invalid or has expired. Please try again.")
        |> redirect(to: ~p"/login?via=email")
    end
  end

  @doc false
  @spec too_many_attempts(Plug.Conn.t(), pos_integer()) :: Plug.Conn.t()
  def too_many_attempts(conn, wait_ms) do
    email =
      case conn.params do
        %{"magic_link" => %{"email" => email}} when is_binary(email) -> email
        _ -> ""
      end

    conn
    |> put_status(:too_many_requests)
    |> AuthenticationController.render_sign_in(:email, email: email, retry_in: wait_ms)
  end

  @doc false
  def email_key(%Plug.Conn{params: %{"magic_link" => %{"email" => email}}}) when is_binary(email),
    do: email |> String.trim() |> String.downcase()

  def email_key(%Plug.Conn{}), do: nil
end
