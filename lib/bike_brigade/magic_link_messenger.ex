defmodule BikeBrigade.MagicLinkMessenger do
  use Phoenix.VerifiedRoutes, endpoint: BikeBrigadeWeb.Endpoint, router: BikeBrigadeWeb.Router

  alias BikeBrigade.Accounts.User
  alias BikeBrigade.EmailService
  require Logger

  use BikeBrigade.SingleGlobalGenServer, initial_state: %{}

  @expires_in :timer.minutes(15)

  # Client

  @doc "Emails `user` a single-use sign-in link"
  def send_link(%User{} = user), do: send_link(@name, user)

  def send_link(pid, %User{} = user) do
    GenServer.call(pid, {:send_link, user})
  end

  @doc """
  Returns the user id for `token` and the address the link was sent to, and
  removes the token so the link can't be used again
  """
  def consume_token(token), do: consume_token(@name, token)

  def consume_token(pid, token) when is_binary(token) do
    GenServer.call(pid, {:consume_token, token})
  end

  if Mix.env() == :test do
    def get_state(), do: get_state(@name)

    def get_state(pid) do
      GenServer.call(pid, :get_state)
    end
  end

  # Server (callbacks)

  @impl GenServer
  def init(state) do
    {:ok, state}
  end

  @impl GenServer
  def handle_call({:send_link, user}, _from, state) do
    # Store the token first, reply, then send the email in a task so a slow
    # provider can't block token consumption or trip the caller's call timeout
    token = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    Process.send_after(self(), {:expire, token}, @expires_in)

    Task.Supervisor.start_child(BikeBrigade.TaskSupervisor, fn ->
      case send_email(user, token) do
        :ok ->
          :ok

        {:error, error} ->
          Logger.error("Could not email sign-in link to user #{user.id}: #{error}")
      end
    end)

    {:reply, :ok, Map.put(state, token, {user.id, user.email})}
  end

  def handle_call({:consume_token, token}, _from, state) do
    # Popping the token in the same call that reads it makes the link single-use
    case Map.pop(state, token) do
      {nil, state} -> {:reply, {:error, :token_invalid}, state}
      {{user_id, email}, state} -> {:reply, {:ok, user_id, email}, state}
    end
  end

  if Mix.env() == :test do
    @impl GenServer
    def handle_call(:get_state, _from, state) do
      {:reply, state, state}
    end
  end

  @impl GenServer
  def handle_info({:expire, token}, state) do
    {:noreply, Map.delete(state, token)}
  end

  defp send_email(user, token) do
    EmailService.send_email(
      to: user.email,
      subject: "Sign into Bike Brigade",
      text_body: """
      Hi #{user.name},

      Use this link to sign into Bike Brigade. It works once and expires in 15 minutes.

      #{url(~p"/login?#{%{token: token}}")}

      If you didn't ask to sign in, you can ignore this email.
      """
    )
  end
end
