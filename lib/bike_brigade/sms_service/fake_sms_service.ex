defmodule BikeBrigade.SmsService.FakeSmsService do
  use GenServer

  require Logger

  alias BikeBrigade.SmsService
  alias BikeBrigade.Utils

  @behaviour SmsService

  @delay_before_callback 1500

  def start_link(_opts \\ []) do
    GenServer.start_link(__MODULE__, [], name: __MODULE__)
  end

  @impl GenServer
  def init(_opts) do
    {:ok, %{sent: [], failing: MapSet.new()}}
  end

  @impl SmsService
  def send_sms(message) do
    case GenServer.call(__MODULE__, {:send_sms, message}) do
      {:ok, result} ->
        enqueue_callback(__MODULE__, message, result)
        {:ok, result}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @impl SmsService
  def request_valid?(_url, _params, _signature) do
    true
  end

  def last_message() do
    GenServer.call(__MODULE__, :last_message)
  end

  @doc "Makes every later send to the number `to` fail, as Twilio would for a bad number"
  def fail_sends_to(to) do
    GenServer.call(__MODULE__, {:fail_sends_to, to})
  end

  @impl GenServer
  def handle_call({:send_sms, message}, _from, state) do
    if MapSet.member?(state.failing, message[:to]) do
      {:reply, {:error, "fake send failure to #{message[:to]}"}, state}
    else
      record_send(message, state)
    end
  end

  def handle_call(:last_message, _from, state) do
    {:reply, hd(state.sent), state}
  end

  def handle_call({:fail_sends_to, to}, _from, state) do
    {:reply, :ok, %{state | failing: MapSet.put(state.failing, to)}}
  end

  defp record_send(message, state) do
    Logger.info("SMS Not Sent. FakeSmsService#send_sms(#{inspect(message)})")

    message_id =
      "BB#{Ecto.UUID.generate()}"
      |> String.replace("-", "")
      |> String.slice(0..34)

    status = "queued"

    {:reply, {:ok, %{status: status, sid: message_id}}, %{state | sent: [message | state.sent]}}
  end

  @impl GenServer
  def handle_info({:send_callback, url, sid, status}, state) do
    send_status_callback(url, sid, status)
    {:noreply, state}
  end

  defp enqueue_callback(pid, message, result) do
    case Keyword.get(message, :statusCallback) do
      url when is_binary(url) ->
        %{sid: message_id} = result
        msg = {:send_callback, url, message_id, "delivered"}

        unless Utils.test?() do
          Process.send_after(pid, msg, @delay_before_callback)
        end

      nil ->
        :ok
    end
  end

  defp send_status_callback(url, message_id, status) do
    body =
      %{"SmsSid" => message_id, "SmsStatus" => status}
      |> Jason.encode!()

    headers = [
      {"content-type", "application/json"}
    ]

    HTTPoison.post!(url, body, headers)
  end
end
