defmodule BikeBrigade.AuthenticationMessenger do
  import BikeBrigade.Utils
  alias BikeBrigade.Messaging
  alias BikeBrigade.SmsService
  require Logger

  use BikeBrigade.SingleGlobalGenServer, initial_state: %{}

  alias BikeBrigade.AuthenticationMessenger.PendingCode

  @expires_in :timer.seconds(60)
  @max_attempt_bytes 32

  # Client

  @doc """
  Texts a new code to `phone`, to be entered by the session that holds `login_id`.

  Codes are kept per session so nobody else can use, guess at or cancel them.
  """
  @spec generate_token(String.t(), String.t()) :: :ok | {:error, String.t()}
  def generate_token(login_id, phone), do: generate_token(@name, login_id, phone)

  @spec generate_token(GenServer.server(), String.t(), String.t()) :: :ok | {:error, String.t()}
  def generate_token(pid, login_id, phone) do
    GenServer.call(pid, {:generate_token, login_id, phone})
  end

  @doc "Checks a code entered by the session holding `login_id`, returning its phone number"
  @spec validate_token(String.t() | nil, String.t()) ::
          {:ok, String.t()} | {:error, :token_invalid | :token_expired}
  def validate_token(login_id, token_attempt), do: validate_token(@name, login_id, token_attempt)

  @spec validate_token(GenServer.server(), String.t() | nil, String.t()) ::
          {:ok, String.t()} | {:error, :token_invalid | :token_expired}
  def validate_token(_pid, nil, _token_attempt), do: {:error, :token_expired}

  # Request params can be megabytes; keep them out of the shared process
  def validate_token(_pid, _login_id, token_attempt)
      when is_binary(token_attempt) and byte_size(token_attempt) > @max_attempt_bytes,
      do: {:error, :token_invalid}

  def validate_token(pid, login_id, token_attempt) when is_binary(token_attempt) do
    GenServer.call(pid, {:validate_token, login_id, token_attempt})
  end

  @spec clear_token(String.t()) :: :ok
  def clear_token(login_id), do: clear_token(@name, login_id)

  @spec clear_token(GenServer.server(), String.t()) :: :ok
  def clear_token(pid, login_id) do
    GenServer.cast(pid, {:clear, login_id})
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
  def handle_call({:generate_token, login_id, phone}, _from, state) do
    # Generate a 6 digit token
    code = :rand.uniform(899_999) + 100_000

    case send_message(phone, code) do
      {:ok, _msg} ->
        Process.send_after(self(), {:expire, login_id}, @expires_in)
        {:reply, :ok, Map.put(state, login_id, %PendingCode{phone: phone, code: code})}

      {:error, error} ->
        {:reply, {:error, "Twilio error: #{error}"}, state}
    end
  end

  def handle_call({:validate_token, login_id, token_attempt}, _from, state) do
    pending = Map.get(state, login_id)

    # In dev any code works, as long as one was sent to this session
    {reply, next} =
      if dev?() and pending != nil,
        do: {{:ok, pending.phone}, nil},
        else: PendingCode.check(pending, token_attempt)

    state =
      if next == nil, do: Map.delete(state, login_id), else: Map.put(state, login_id, next)

    {:reply, reply, state}
  end

  if Mix.env() == :test do
    @impl GenServer
    def handle_call(:get_state, _from, state) do
      {:reply, state, state}
    end
  end

  @impl GenServer
  def handle_info({:expire, login_id}, state) do
    {:noreply, Map.delete(state, login_id)}
  end

  @impl GenServer
  def handle_cast({:clear, login_id}, state) do
    {:noreply, Map.delete(state, login_id)}
  end

  defp send_message(phone, token) do
    msg = [
      from: Messaging.outbound_number(),
      to: phone,
      body:
        "Your BikeBrigade access code is #{token}.\n\n@#{BikeBrigadeWeb.Endpoint.host()} ##{token}"
    ]

    SmsService.send_sms(msg)
  end
end
