defmodule BikeBrigadeWeb.AuthenticationController do
  use BikeBrigadeWeb, :controller

  import Plug.Conn

  alias BikeBrigade.Accounts
  alias BikeBrigade.Accounts.User
  alias BikeBrigade.AuthenticationMessenger
  alias BikeBrigade.MagicLinkMessenger
  alias BikeBrigadeWeb.Plugs.{Backoff, RateLimit}
  alias BikeBrigade.EctoPhoneNumber

  defmodule Login do
    use BikeBrigade.Schema
    import Ecto.Changeset

    alias BikeBrigade.EctoPhoneNumber

    @primary_key false
    embedded_schema do
      field :type, Ecto.Enum, values: [:phone, :email, :email_link]
      field :phone, EctoPhoneNumber.Canadian
      field :token_attempt, :string
    end

    @doc "Casts the sign-in method a `POST /login` asks for"
    @spec cast_type(map()) :: {:ok, :phone | :email | :email_link} | {:error, Ecto.Changeset.t()}
    def cast_type(attrs) do
      with {:ok, %Login{type: type}} <-
             %Login{}
             |> cast(attrs, [:type])
             |> validate_required([:type])
             |> apply_action(:validate) do
        {:ok, type}
      end
    end

    def validate_phone(attrs) do
      %Login{}
      |> cast(attrs, [:phone])
      |> validate_required([:phone])
      |> validate_user_exists(:phone)
      |> Ecto.Changeset.apply_action(:insert)
    end

    defp validate_user_exists(changeset, field) when is_atom(field) do
      validate_change(changeset, field, fn _, phone ->
        case Accounts.get_user_by_phone(phone) do
          nil -> [{field, "We can't find your number. Have you signed up for Bike Brigade?"}]
          _ -> []
        end
      end)
    end
  end

  # Wrong codes are capped per session by AuthenticationMessenger, and a session
  # gets a code only by texting one, so the phone limits count only requests that
  # text a code. Emailed links are unguessable and single use, so using one isn't
  # limited.
  @login_ip [
    name: :login_ip,
    limit: 30,
    window: :timer.minutes(15),
    key: &__MODULE__.client_ip_key/1
  ]

  @login_client_phone [
    name: :login_client_phone,
    limit: 10,
    window: :timer.minutes(15),
    key: &__MODULE__.client_phone_key/1
  ]

  # Slows texting one number from many addresses.
  # Someone taking every slot first can still delay a rider's code.
  @login_phone [
    name: :login_phone,
    key: &__MODULE__.phone_key/1,
    free: 3,
    base: :timer.seconds(2),
    max: :timer.minutes(1),
    reset: :timer.minutes(15)
  ]

  # Known and unknown addresses count the same, so the limit reveals nothing about accounts
  @magic_link_ip [
    name: :magic_link_ip,
    limit: 20,
    window: :timer.minutes(15),
    key: &__MODULE__.email_client_ip_key/1
  ]

  @magic_link_email [
    name: :magic_link_email,
    limit: 5,
    window: :timer.minutes(15),
    key: &__MODULE__.email_key/1
  ]

  @on_reject [on_reject: &__MODULE__.too_many_attempts/2]

  plug RateLimit, @login_ip ++ @on_reject when action == :login
  plug RateLimit, @login_client_phone ++ @on_reject when action == :login
  plug Backoff, @login_phone ++ @on_reject when action == :login
  plug RateLimit, @magic_link_ip ++ @on_reject when action == :login
  plug RateLimit, @magic_link_email ++ @on_reject when action == :login

  # Only shows a button: email scanners that open links must not use up the token
  def show(conn, %{"token" => token}) when is_binary(token) do
    render(conn, :magic_link, token: token, layout: false)
  end

  def show(conn, %{"sent" => "email"}) do
    render(conn, :show, state: :link_sent, error: nil, retry_in: nil, layout: false)
  end

  def show(conn, params) do
    via = if params["via"] == "email", do: :email, else: :phone
    render_sign_in(conn, via)
  end

  @doc """
  Renders the sign-in page with the `:phone` or `:email` form showing. Takes the
  phone form's `:changeset`, the `:email` to fill in, and `:retry_in`, the ms
  until a rate-limited request may try again.
  """
  @spec render_sign_in(Plug.Conn.t(), :phone | :email, keyword()) :: Plug.Conn.t()
  def render_sign_in(conn, via, opts \\ []) do
    render(conn, :show,
      state: :sign_in,
      via: via,
      changeset: Keyword.get_lazy(opts, :changeset, fn -> Ecto.Changeset.change(%Login{}) end),
      email_form:
        Phoenix.Component.to_form(%{"email" => Keyword.get(opts, :email, "")}, as: :login),
      error: nil,
      retry_in: Keyword.get(opts, :retry_in),
      layout: false
    )
  end

  @doc false
  @spec too_many_attempts(Plug.Conn.t(), pos_integer()) :: Plug.Conn.t()
  def too_many_attempts(conn, wait_ms) do
    wait_ms = max(wait_ms, longest_wait(conn, System.system_time(:millisecond)))
    conn = put_status(conn, :too_many_requests)

    case {sign_in_type(conn), conn.params} do
      {:email, %{"login" => %{"email" => email}}} when is_binary(email) ->
        render_sign_in(conn, :email, email: email, retry_in: wait_ms)

      {_type, params} ->
        phone =
          case params do
            %{"login" => %{"phone" => phone}} when is_binary(phone) -> phone
            _ -> ""
          end

        # No action on the changeset, so the number keeps what was typed without showing errors
        changeset = Ecto.Changeset.cast(%Login{}, %{"phone" => phone}, [:phone])
        render_sign_in(conn, :phone, changeset: changeset, retry_in: wait_ms)
    end
  end

  # The limits before the one that refused have already counted this request,
  # so the next one has to wait until it fits all of them
  defp longest_wait(conn, now_ms) do
    bucket_waits =
      for limit <- [@login_ip, @login_client_phone, @magic_link_ip, @magic_link_email],
          do: RateLimit.wait(conn, limit, now_ms)

    Enum.max([Backoff.wait(conn, @login_phone, now_ms) | bucket_waits])
  end

  defp render_code_form(conn, phone, error \\ nil) do
    render(conn, :show,
      state: :token,
      changeset: Ecto.Changeset.change(%Login{phone: phone}),
      error: error,
      retry_in: nil,
      layout: false
    )
  end

  def login(conn, %{"login" => %{} = attrs}) do
    case Login.cast_type(attrs) do
      {:ok, type} -> sign_in(conn, type, attrs)
      {:error, _changeset} -> bad_request(conn)
    end
  end

  def login(conn, _params), do: bad_request(conn)

  defp sign_in(conn, :phone, %{"token_attempt" => token_attempt})
       when is_binary(token_attempt) do
    with {:ok, phone} <-
           AuthenticationMessenger.validate_token(get_session(conn, :login_id), token_attempt),
         %User{} = user <- Accounts.get_user_by_phone(phone) do
      conn
      |> put_flash(:info, "Welcome!")
      |> do_login(user)
      |> redirect(to: signed_in_path(conn))
    else
      {:error, :token_invalid} ->
        render_code_form(
          conn,
          get_session(conn, :login_phone),
          "Access code is invalid. Please try again."
        )

      # Expired, or the account went away after the code was sent
      _ ->
        conn
        |> clear_pending_code()
        |> put_flash(:error, "Access code is expired. Please try again.")
        |> redirect(to: ~p"/login")
    end
  end

  defp sign_in(conn, :phone, %{"phone" => phone}) when is_binary(phone) do
    login_id = :crypto.strong_rand_bytes(16) |> Base.url_encode64(padding: false)

    with {:ok, login} <- Login.validate_phone(%{"phone" => phone}),
         :ok <- AuthenticationMessenger.generate_token(login_id, login.phone) do
      conn
      |> clear_pending_code()
      |> put_session(:login_id, login_id)
      |> put_session(:login_phone, login.phone)
      |> render_code_form(login.phone)
    else
      {:error, %Ecto.Changeset{} = changeset} ->
        render_sign_in(conn, :phone, changeset: changeset)

      {:error, err} ->
        conn
        |> put_flash(:error, err)
        |> redirect(to: ~p"/login")
    end
  end

  defp sign_in(conn, :email, %{"email" => email}) when is_binary(email) do
    if user = Accounts.get_user_by_email(email) do
      # Fire-and-forget. The messenger logs email send failures.
      _ = MagicLinkMessenger.send_link(user)
    end

    # Same page either way; timing still differs slightly for known accounts
    redirect(conn, to: ~p"/login?sent=email")
  end

  defp sign_in(conn, :email_link, %{"token" => token}) when is_binary(token) do
    # A link only works while the account still has the address it was sent to,
    # so changing the email revokes it
    with {:ok, user_id, sent_to} <- MagicLinkMessenger.consume_token(token),
         %User{email: ^sent_to} = user <- Accounts.get_user(user_id) do
      conn
      |> put_flash(:info, "Welcome!")
      |> do_login(user)
      |> redirect(to: signed_in_path(conn))
    else
      _ ->
        conn
        |> put_flash(:error, "That sign-in link is invalid or has expired. Please try again.")
        |> redirect(to: ~p"/login?via=email")
    end
  end

  defp sign_in(conn, _type, _attrs), do: bad_request(conn)

  defp bad_request(conn) do
    conn
    |> put_status(:bad_request)
    |> render_sign_in(:phone)
  end

  def cancel(conn, _params) do
    conn
    |> clear_pending_code()
    |> redirect(to: ~p"/login")
  end

  defp clear_pending_code(conn) do
    if login_id = get_session(conn, :login_id) do
      AuthenticationMessenger.clear_token(login_id)
    end

    conn
    |> delete_session(:login_id)
    |> delete_session(:login_phone)
  end

  @doc "Set the session token and live socket for the user"
  def do_login(conn, user) do
    conn
    |> renew_session()
    |> put_session(:user_id, user.id)
    |> put_session(:live_socket_id, "users_socket:#{user.id}")
  end

  def logout(conn, _params) do
    if live_socket_id = get_session(conn, :live_socket_id) do
      BikeBrigadeWeb.Endpoint.broadcast(live_socket_id, "disconnect", %{})
    end

    conn
    |> renew_session()
    |> put_flash(:info, "Goodbye")
    |> redirect(to: ~p"/login")
  end

  # TODO
  # The functions below are plugs and should be moved
  def get_user_from_session(conn, _opts) do
    if user_id = get_session(conn, :user_id) do
      case Accounts.get_user(user_id) do
        user when not is_nil(user) ->
          assign(conn, :current_user, user)

        nil ->
          conn
          |> renew_session()
          |> put_flash(:error, "Logged in as user that does not exist")
      end
    else
      conn
    end
  end

  def require_authenticated_user(conn, _opts) do
    if conn.assigns[:current_user] do
      conn
    else
      conn
      |> put_flash(:error, "You must login to access this page.")
      |> redirect(to: ~p"/login")
      |> halt()
    end
  end

  def require_dispatcher(conn, _opts) do
    case conn.assigns[:current_user] do
      %{is_dispatcher: true} ->
        conn

      _ ->
        conn
        |> put_flash(:error, "You must be a dispatcher to access this page.")
        |> redirect(to: ~p"/login")
        |> halt()
    end
  end

  def redirect_if_user_is_authenticated(conn, _opts) do
    if conn.assigns[:current_user] do
      conn
      |> redirect(to: signed_in_path(conn))
      |> halt()
    else
      conn
    end
  end

  # Plugs run before the action casts the type, so the limit keys cast it themselves
  defp sign_in_type(%Plug.Conn{params: %{"login" => %{} = attrs}}) do
    case Login.cast_type(attrs) do
      {:ok, type} -> type
      {:error, _changeset} -> nil
    end
  end

  defp sign_in_type(%Plug.Conn{}), do: nil

  # A phone request without a code texts one; with a code it only checks it
  defp texts_code?(conn),
    do: sign_in_type(conn) == :phone and not is_binary(conn.params["login"]["token_attempt"])

  @doc false
  @spec phone_key(Plug.Conn.t()) :: String.t() | nil
  def phone_key(%Plug.Conn{params: %{"login" => %{"phone" => phone}}} = conn)
      when is_binary(phone) do
    # Normalize so "416-555-0100" and "(416) 555 0100" share a counter. A number
    # that doesn't parse texts nothing, so there's nothing to count.
    with true <- texts_code?(conn),
         {:ok, e164} <- EctoPhoneNumber.Canadian.cast(phone) do
      e164
    else
      _ -> nil
    end
  end

  def phone_key(%Plug.Conn{}), do: nil

  @doc false
  @spec client_ip_key(Plug.Conn.t()) :: :inet.ip_address() | String.t() | nil
  def client_ip_key(conn) do
    # Malformed requests count too; checking codes and email sign-in don't
    case sign_in_type(conn) do
      type when type in [:email, :email_link] -> nil
      :phone -> if texts_code?(conn), do: RateLimit.client_ip(conn)
      nil -> RateLimit.client_ip(conn)
    end
  end

  @doc false
  @spec client_phone_key(Plug.Conn.t()) :: {:inet.ip_address() | String.t(), String.t()} | nil
  def client_phone_key(conn) do
    case phone_key(conn) do
      nil -> nil
      phone -> {RateLimit.client_ip(conn), phone}
    end
  end

  @doc false
  @spec email_client_ip_key(Plug.Conn.t()) :: :inet.ip_address() | String.t() | nil
  def email_client_ip_key(conn) do
    if sign_in_type(conn) == :email, do: RateLimit.client_ip(conn)
  end

  @doc false
  @spec email_key(Plug.Conn.t()) :: String.t() | nil
  def email_key(%Plug.Conn{params: %{"login" => %{"email" => email}}} = conn)
      when is_binary(email) do
    if sign_in_type(conn) == :email, do: email |> String.trim() |> String.downcase()
  end

  def email_key(%Plug.Conn{}), do: nil

  defp signed_in_path(_conn), do: "/"

  defp renew_session(conn) do
    conn
    |> configure_session(renew: true)
    |> clear_session()
  end
end
