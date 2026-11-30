defmodule BikeBrigadeWeb.Mockups.FridgeSignupLive.MockC do
  @moduledoc """
  Mock C: claim a spot.

  Each fridge has a fixed number of rider spots. A rider claims exactly one:
  a specific fridge, a "flexible" spot for an area, or a buddy seat alongside
  another rider. First come, first served. No dispatcher matching needed.
  """
  use BikeBrigadeWeb, :live_view

  on_mount BikeBrigadeWeb.LiveHooks.Authentication

  import BikeBrigadeWeb.Mockups.FridgeSignupComponents
  alias BikeBrigadeWeb.Mockups.FridgeSignupData, as: Data

  @you "You"
  @flex_slots 3

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page, :campaign_signup)
     |> assign(:page_title, "Mock C · Fridge signup")
     |> assign(:claims, Data.claims())
     |> assign(:flex, Data.area_flex_claims())
     |> assign(:buddies, Data.buddies())
     |> assign(:mine, nil)
     |> assign(:notes, "")
     |> assign(:flex_slots, @flex_slots)}
  end

  @impl true
  def handle_event("claim", %{"kind" => kind, "target" => target}, socket) do
    target = if kind == "flex", do: target, else: String.to_integer("#{target}")
    new = {String.to_existing_atom(kind), target}
    old = socket.assigns.mine

    socket =
      socket
      |> remove_me()
      |> add_me(new)
      |> assign(:mine, new)
      |> then(fn s ->
        if old,
          do: put_flash(s, :info, "Moved you from #{spot_label(old)} to #{spot_label(new)}."),
          else: s
      end)

    {:noreply, socket}
  end

  def handle_event("leave", _, socket) do
    {:noreply,
     socket
     |> remove_me()
     |> assign(:mine, nil)
     |> put_flash(:info, "You've left this delivery.")}
  end

  def handle_event("change", %{"notes" => notes}, socket) do
    {:noreply, assign(socket, :notes, notes)}
  end

  def handle_event("save_notes", _, socket) do
    {:noreply, put_flash(socket, :info, "Notes saved.")}
  end

  defp remove_me(socket) do
    drop = fn m -> Map.new(m, fn {k, v} -> {k, List.delete(v, @you)} end) end

    socket
    |> update(:claims, drop)
    |> update(:flex, drop)
    |> update(:buddies, drop)
  end

  defp add_me(socket, {:fridge, id}), do: update(socket, :claims, &append(&1, id))
  defp add_me(socket, {:flex, area}), do: update(socket, :flex, &append(&1, area))
  defp add_me(socket, {:buddy, id}), do: update(socket, :buddies, &append(&1, id))

  defp append(map, key), do: Map.update(map, key, [@you], &(&1 ++ [@you]))

  defp spot_label({:fridge, id}), do: Data.fridge(id).name
  defp spot_label({:flex, area}), do: "any #{Data.area(area).name} fridge"
  defp spot_label({:buddy, id}), do: "a buddy ride to #{Data.fridge(id).name}"

  defp totals(claims) do
    fridges = Data.fridges()
    total = Enum.sum(Enum.map(fridges, & &1.slots))
    filled = Enum.sum(Enum.map(fridges, &length(Map.get(claims, &1.id, []))))
    empty = Enum.count(fridges, &(Map.get(claims, &1.id, []) == []))
    {filled, total, empty}
  end

  @impl true
  def render(assigns) do
    assigns = assign(assigns, :totals, totals(assigns.claims))

    ~H"""
    <div class="max-w-6xl pb-24 mx-auto">
      <.mock_nav current="c" />
      <.campaign_header />

      <.my_status :if={@mine} mine={@mine} notes={@notes} />

      <div class="flex flex-wrap items-end justify-between gap-2 mb-4">
        <div>
          <h2 class="text-lg font-semibold text-gray-900">Claim a spot at a fridge</h2>
          <p class="text-sm text-gray-600">
            Pick one. You can switch to another open spot any time before the delivery.
          </p>
        </div>
        <div class="text-sm text-gray-600">
          <span class="font-semibold text-gray-900">{elem(@totals, 0)}/{elem(@totals, 1)}</span>
          spots filled · <span class="font-semibold text-amber-700">{elem(@totals, 2)} fridges</span>
          still need a rider
        </div>
      </div>

      <section :for={area <- Data.areas()} class="mb-8">
        <h3 class="mb-3"><.area_badge area={area.id} class="text-sm" /></h3>

        <div class="grid grid-cols-1 gap-3 md:grid-cols-2 lg:grid-cols-3">
          <.fridge_spot_card
            :for={fridge <- Data.fridges_in(area.id)}
            fridge={fridge}
            riders={Map.get(@claims, fridge.id, [])}
            buddies={Map.get(@buddies, fridge.id, [])}
            mine={@mine}
          />
          <.flex_card
            area={area}
            riders={Map.get(@flex, area.id, [])}
            slots={@flex_slots}
            mine={@mine}
          />
        </div>
      </section>
    </div>
    """
  end

  attr :mine, :any, required: true
  attr :notes, :string, required: true

  defp my_status(assigns) do
    ~H"""
    <div class="sticky top-0 z-10 p-4 mb-6 border rounded-lg shadow-sm bg-indigo-50 border-indigo-200">
      <div class="flex flex-wrap items-center gap-3">
        <span class="flex items-center justify-center w-8 h-8 bg-indigo-600 rounded-full shrink-0">
          <Heroicons.check mini class="w-5 h-5 text-white" />
        </span>
        <div class="flex-1 min-w-0">
          <div class="font-semibold text-indigo-900">
            You're signed up for {spot_label(@mine)}
          </div>
          <div class="text-xs text-indigo-700">
            Pickup {Data.campaign().pickup_time} at Trinity Bellwoods. Tap another open spot to switch.
          </div>
        </div>
        <.button type="button" phx-click="leave" color={:lightred} size={:small}>
          Leave
        </.button>
      </div>
      <form id="mock-c-notes" phx-change="change" phx-submit="save_notes" class="flex gap-2 mt-3">
        <input
          type="text"
          name="notes"
          value={@notes}
          phx-debounce="300"
          placeholder="Notes for us (optional), e.g. I have a trailer"
          class="flex-1 text-sm border-indigo-200 rounded-md focus:border-indigo-500 focus:ring-indigo-500"
        />
        <.button type="submit" size={:small} color={:secondary}>Save</.button>
      </form>
    </div>
    """
  end

  attr :fridge, :map, required: true
  attr :riders, :list, required: true
  attr :buddies, :list, required: true
  attr :mine, :any, required: true

  defp fridge_spot_card(assigns) do
    assigns =
      assigns
      |> assign(:is_mine, assigns.mine == {:fridge, assigns.fridge.id})
      |> assign(:is_buddy, assigns.mine == {:buddy, assigns.fridge.id})
      |> assign(:full, length(assigns.riders) >= assigns.fridge.slots)
      |> assign(:open, max(assigns.fridge.slots - length(assigns.riders), 0))

    ~H"""
    <div class={[
      "flex flex-col p-4 bg-white rounded-lg shadow-sm ring-1",
      cond do
        @is_mine or @is_buddy -> "ring-2 ring-indigo-600"
        @riders == [] -> "ring-amber-300"
        true -> "ring-gray-200"
      end
    ]}>
      <div class="flex items-start justify-between gap-2">
        <div>
          <div class="font-semibold text-gray-900">{@fridge.name}</div>
          <div class="text-sm text-gray-600">{@fridge.address}</div>
        </div>
        <span class="text-xs text-gray-500 whitespace-nowrap">{@fridge.distance_km} km</span>
      </div>

      <div class="flex flex-wrap gap-1 mt-2">
        <span
          :if={@riders == []}
          class="px-1.5 py-0.5 text-xs font-medium rounded bg-amber-100 text-amber-800"
        >
          Needs a rider
        </span>
        <span
          :if={@fridge.pair_preferred}
          class="px-1.5 py-0.5 text-xs rounded bg-sky-100 text-sky-800"
        >
          Pairs preferred
        </span>
      </div>

      <p class="mt-2 text-xs text-gray-500">{@fridge.description}</p>

      <div class="flex items-center gap-2 mt-3">
        <.avatar :for={name <- @riders} name={name} />
        <span
          :for={_ <- List.duplicate(nil, @open)}
          class="flex items-center justify-center w-8 h-8 text-gray-300 border-2 border-gray-300 border-dashed rounded-full"
        >
          <Heroicons.plus mini class="w-4 h-4" />
        </span>
        <span class="ml-1 text-xs text-gray-500">
          {length(@riders)}/{@fridge.slots} riders
        </span>
      </div>

      <div :if={@buddies != []} class="flex items-center gap-1 mt-2 text-xs text-gray-500">
        <Heroicons.user_plus mini class="w-4 h-4 text-gray-400" /> Buddy: {Enum.join(@buddies, ", ")}
      </div>

      <div class="flex flex-col gap-2 pt-3 mt-auto">
        <div class="pt-3 border-t">
          <%= cond do %>
            <% @is_mine -> %>
              <div class="flex items-center justify-center gap-1 py-1.5 text-sm font-medium text-indigo-700">
                <Heroicons.check_circle mini class="w-5 h-5" /> Your spot
              </div>
            <% @full -> %>
              <div class="py-1.5 text-sm text-center text-gray-400">Full</div>
            <% true -> %>
              <.button
                type="button"
                phx-click={JS.push("claim", value: %{kind: "fridge", target: @fridge.id})}
                class="w-full"
                size={:small}
              >
                {if @mine, do: "Switch to this fridge", else: "Claim spot"}
              </.button>
          <% end %>
        </div>
        <button
          :if={@riders != [] and not @is_mine and not @is_buddy}
          type="button"
          phx-click={JS.push("claim", value: %{kind: "buddy", target: @fridge.id})}
          class="text-xs text-center link"
        >
          First time? Ride along with {hd(@riders)} as a buddy
        </button>
        <div :if={@is_buddy} class="text-xs font-medium text-center text-indigo-700">
          ✓ You're riding along as a buddy
        </div>
      </div>
    </div>
    """
  end

  attr :area, :map, required: true
  attr :riders, :list, required: true
  attr :slots, :integer, required: true
  attr :mine, :any, required: true

  defp flex_card(assigns) do
    assigns =
      assigns
      |> assign(:is_mine, assigns.mine == {:flex, assigns.area.id})
      |> assign(:open, max(assigns.slots - length(assigns.riders), 0))

    ~H"""
    <div class={[
      "flex flex-col p-4 rounded-lg border-2 border-dashed",
      if(@is_mine, do: "border-indigo-600 bg-indigo-50/40", else: "border-gray-300 bg-gray-50")
    ]}>
      <div class="font-semibold text-gray-900">I'm flexible</div>
      <div class="text-sm text-gray-600">
        Go wherever we need you in the {@area.name}. We'll text you the fridge on the day.
      </div>
      <div class="flex items-center gap-2 mt-3">
        <.avatar :for={name <- @riders} name={name} />
        <span
          :for={_ <- List.duplicate(nil, @open)}
          class="flex items-center justify-center w-8 h-8 text-gray-300 border-2 border-gray-300 border-dashed rounded-full"
        >
          <Heroicons.plus mini class="w-4 h-4" />
        </span>
      </div>
      <div class="pt-3 mt-auto">
        <%= cond do %>
          <% @is_mine -> %>
            <div class="flex items-center justify-center gap-1 py-1.5 text-sm font-medium text-indigo-700">
              <Heroicons.check_circle mini class="w-5 h-5" /> Your spot
            </div>
          <% @open == 0 -> %>
            <div class="py-1.5 text-sm text-center text-gray-400">Full</div>
          <% true -> %>
            <.button
              type="button"
              color={:white}
              size={:small}
              class="w-full"
              phx-click={JS.push("claim", value: %{kind: "flex", target: @area.id})}
            >
              Claim flexible spot
            </.button>
        <% end %>
      </div>
    </div>
    """
  end

  attr :name, :string, required: true

  defp avatar(assigns) do
    ~H"""
    <span
      title={@name}
      class={[
        "flex items-center justify-center w-8 h-8 text-xs font-semibold rounded-full",
        if(@name == "You", do: "bg-indigo-600 text-white", else: "bg-gray-200 text-gray-700")
      ]}
    >
      {if @name == "You", do: "You", else: initials(@name)}
    </span>
    """
  end
end
