defmodule BikeBrigade.AuthenticationMessenger.PendingCode do
  @moduledoc """
  A texted sign-in code waiting to be entered, and the rules for checking it.
  """

  @max_wrong_attempts 5

  @enforce_keys [:phone, :code]
  defstruct [:phone, :code, wrong_attempts: 0]

  @type t :: %__MODULE__{
          phone: String.t(),
          code: pos_integer(),
          wrong_attempts: non_neg_integer()
        }

  @doc """
  Checks `attempt` against the pending code.

  Returns the code's phone number on a match, and nil as the next state so the
  code can't be used twice. A wrong attempt counts toward
  #{@max_wrong_attempts}, after which the code is dropped.
  """
  @spec check(t() | nil, String.t()) ::
          {{:ok, String.t()} | {:error, :token_invalid | :token_expired}, t() | nil}
  def check(nil, _attempt), do: {{:error, :token_expired}, nil}

  def check(%__MODULE__{} = pending, attempt) when is_binary(attempt) do
    cond do
      String.trim(attempt) == Integer.to_string(pending.code) ->
        {{:ok, pending.phone}, nil}

      pending.wrong_attempts + 1 >= @max_wrong_attempts ->
        {{:error, :token_expired}, nil}

      true ->
        {{:error, :token_invalid}, %{pending | wrong_attempts: pending.wrong_attempts + 1}}
    end
  end
end
