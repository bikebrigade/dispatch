defmodule BikeBrigadeWeb.Mockups.FridgeSignupLive.MockB do
  @moduledoc """
  Mock B: step-by-step map wizard.

  1. How are you riding? (carry / buddy ride)
  2. Pick preferred fridges on a map (or "any in an area")
  3. Review, add notes, confirm

  Like mock A this collects *preferences*; dispatch assigns the final fridge.
  """
  use BikeBrigadeWeb, :live_view

  on_mount BikeBrigadeWeb.LiveHooks.Authentication

  import BikeBrigadeWeb.Mockups.FridgeSignupComponents
  alias BikeBrigadeWeb.Mockups.FridgeSignupData, as: Data

  @steps [{1, "How you're riding"}, {2, "Pick fridges"}, {3, "Confirm"}]
  @selected_color "#057a55"

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page, :campaign_signup)
     |> assign(:page_title, "Mock B · Fridge signup")
     |> assign(:steps, @steps)
     |> assign(:step, 1)
     |> assign(:ride_type, nil)
     |> assign(:selected, [])
     |> assign(:area_filter, "all")
     |> assign(:notes, "")
     |> assign(:map_layers, [])
     |> assign(:submitted, false)}
  end

  @impl true
  def handle_event("ride_type", %{"type" => type}, socket) do
    {:noreply, assign(socket, :ride_type, type)}
  end

  def handle_event("goto", %{"step" => step}, socket) do
    step = if is_binary(step), do: String.to_integer(step), else: step

    socket =
      if step == 2,
        do: assign(socket, :map_layers, map_layers(socket.assigns.selected)),
        else: socket

    {:noreply, assign(socket, :step, step)}
  end

  def handle_event("toggle", %{"pick" => pick}, socket) do
    pick = parse_pick(pick)
    selected = socket.assigns.selected
    was_selected? = pick in selected

    selected =
      if was_selected?, do: List.delete(selected, pick), else: selected ++ [pick]

    socket =
      socket
      |> assign(:selected, selected)
      |> recolor_markers(pick, selected)

    {:noreply, socket}
  end

  def handle_event("filter", %{"area" => area}, socket) do
    {:noreply, assign(socket, :area_filter, area)}
  end

  def handle_event("change", %{"notes" => notes}, socket) do
    {:noreply, assign(socket, :notes, notes)}
  end

  def handle_event("submit", _, socket) do
    {:noreply, assign(socket, :submitted, true)}
  end

  def handle_event("edit", _, socket) do
    {:noreply, assign(socket, submitted: false, step: 3)}
  end

  defp parse_pick("any:" <> _ = pick), do: pick
  defp parse_pick(id) when is_integer(id), do: id
  defp parse_pick(id), do: String.to_integer(id)

  # Recolour the affected markers: a single fridge, or every fridge in an area
  defp recolor_markers(socket, "any:" <> area_id, selected) do
    Data.fridges_in(area_id)
    |> Enum.reduce(socket, &push_marker_color(&2, &1, selected))
  end

  defp recolor_markers(socket, id, selected) do
    push_marker_color(socket, Data.fridge(id), selected)
  end

  defp push_marker_color(socket, fridge, selected) do
    push_event(socket, "leaflet:update_layer", %{
      id: "fridge-#{fridge.id}",
      type: :marker,
      data: %{color: marker_color(fridge, selected)}
    })
  end

  defp marker_color(fridge, selected) do
    if fridge.id in selected or "any:#{fridge.area}" in selected,
      do: @selected_color,
      else: Data.area_marker_color(fridge.area)
  end

  defp map_layers(selected) do
    campaign = Data.campaign()

    pickup = %{
      id: "pickup",
      type: :marker,
      data: %{
        lat: campaign.pickup_lat,
        lng: campaign.pickup_lng,
        icon: "bicycle",
        color: "#111827",
        tooltip: "Pickup: Trinity Bellwoods"
      }
    }

    fridges =
      for fridge <- Data.fridges() do
        count = length(Data.interested(fridge.id))

        %{
          id: "fridge-#{fridge.id}",
          type: :marker,
          data: %{
            lat: fridge.lat,
            lng: fridge.lng,
            icon: "warehouse",
            color: marker_color(fridge, selected),
            tooltip: "#{fridge.name}: #{count} interested",
            clickEvent: "toggle",
            clickValue: %{pick: fridge.id}
          }
        }
      end

    [pickup | fridges]
  end

  defp visible_fridges("all"), do: Data.fridges()
  defp visible_fridges(area), do: Data.fridges_in(area)

  @impl true
  def render(assigns) do
    ~H"""
    <div class="max-w-6xl pb-24 mx-auto">
      <.mock_nav current="b" />
      <.campaign_header />

      <%= if @submitted do %>
        <.done selected={@selected} ride_type={@ride_type} notes={@notes} />
      <% else %>
        <.stepper steps={@steps} step={@step} />

        <div class="mt-6">
          <.step_ride_type :if={@step == 1} ride_type={@ride_type} />
          <.step_pick
            :if={@step == 2}
            selected={@selected}
            ride_type={@ride_type}
            area_filter={@area_filter}
            map_layers={@map_layers}
          />
          <.step_confirm :if={@step == 3} selected={@selected} ride_type={@ride_type} notes={@notes} />
        </div>
      <% end %>
    </div>
    """
  end

  attr :steps, :list, required: true
  attr :step, :integer, required: true

  defp stepper(assigns) do
    ~H"""
    <ol class="flex items-center w-full gap-2 text-sm">
      <li :for={{n, label} <- @steps} class="flex items-center flex-1 gap-2">
        <span class={[
          "flex items-center justify-center w-7 h-7 rounded-full text-xs font-semibold shrink-0",
          cond do
            n < @step -> "bg-indigo-600 text-white"
            n == @step -> "bg-indigo-100 text-indigo-700 ring-2 ring-indigo-600"
            true -> "bg-gray-100 text-gray-500"
          end
        ]}>
          <%= if n < @step do %>
            <Heroicons.check mini class="w-4 h-4" />
          <% else %>
            {n}
          <% end %>
        </span>
        <span class={[
          "hidden sm:inline",
          if(n == @step, do: "font-semibold text-gray-900", else: "text-gray-500")
        ]}>
          {label}
        </span>
        <span :if={n < length(@steps)} class="flex-1 h-px bg-gray-200" />
      </li>
    </ol>
    """
  end

  attr :ride_type, :string

  defp step_ride_type(assigns) do
    ~H"""
    <div class="max-w-2xl">
      <h2 class="text-lg font-semibold text-gray-900">How are you riding this one?</h2>
      <div class="grid grid-cols-1 gap-3 mt-4 sm:grid-cols-2">
        <.choice
          value="carry"
          selected={@ride_type == "carry"}
          icon="shopping_bag"
          title="I'll carry a load"
          body="Pick up donations at the market and drop them at a fridge."
        />
        <.choice
          value="buddy"
          selected={@ride_type == "buddy"}
          icon="user_group"
          title="Buddy ride"
          body="First fridge delivery? Ride along with an experienced rider. You don't have to carry anything."
        />
      </div>
      <div class="flex justify-end mt-6">
        <.button
          type="button"
          phx-click={JS.push("goto", value: %{step: 2})}
          disabled={is_nil(@ride_type)}
          color={if @ride_type, do: :primary, else: :disabled}
        >
          Next: pick fridges →
        </.button>
      </div>
    </div>
    """
  end

  attr :value, :string, required: true
  attr :selected, :boolean, required: true
  attr :icon, :string, required: true
  attr :title, :string, required: true
  attr :body, :string, required: true

  defp choice(assigns) do
    ~H"""
    <button
      type="button"
      phx-click={JS.push("ride_type", value: %{type: @value})}
      class={[
        "p-4 text-left bg-white rounded-lg ring-1 shadow-sm transition",
        if(@selected,
          do: "ring-2 ring-indigo-600 bg-indigo-50/60",
          else: "ring-gray-200 hover:ring-gray-300"
        )
      ]}
    >
      <div class="flex items-center gap-2">
        <span class="flex items-center justify-center w-9 h-9 text-indigo-700 bg-indigo-100 rounded-full">
          <Heroicons.shopping_bag :if={@icon == "shopping_bag"} mini class="w-5 h-5" />
          <Heroicons.user_group :if={@icon == "user_group"} mini class="w-5 h-5" />
        </span>
        <span class="font-semibold text-gray-900">{@title}</span>
      </div>
      <p class="mt-2 text-sm text-gray-600">{@body}</p>
    </button>
    """
  end

  attr :selected, :list, required: true
  attr :ride_type, :string
  attr :area_filter, :string, required: true
  attr :map_layers, :list, required: true

  defp step_pick(assigns) do
    ~H"""
    <div>
      <div class="flex flex-wrap items-end justify-between gap-2">
        <div>
          <h2 class="text-lg font-semibold text-gray-900">
            Which fridge(s) would you prefer?
          </h2>
          <p class="text-sm text-gray-600">
            <%= if @ride_type == "buddy" do %>
              Optional. We'll pair you with a rider heading to one of these.
            <% else %>
              Tap pins or rows to add them. We'll do our best to match you to one of them.
            <% end %>
          </p>
        </div>
        <div class="flex items-center gap-3 text-xs text-gray-500">
          <span class="flex items-center gap-1">
            <span class="w-3 h-3 rounded-full bg-gray-900"></span> Pickup
          </span>
          <span class="flex items-center gap-1">
            <span class="w-3 h-3 rounded-full" style="background:#057a55"></span> Your picks
          </span>
        </div>
      </div>

      <div class="grid grid-cols-1 gap-4 mt-4 lg:grid-cols-5">
        <div class="overflow-hidden bg-white rounded-lg shadow h-72 lg:h-[60vh] lg:col-span-3">
          <div
            phx-hook="LeafletMap"
            id="mock-b-map"
            data-lat="43.668"
            data-lng="-79.38"
            data-zoom="12"
            data-mapbox_access_token="pk.eyJ1IjoibXZleXRzbWFuIiwiYSI6ImNrYWN0eHV5eTBhMTMycXI4bnF1czl2ejgifQ.xGiR6ANmMCZCcfZ0x_Mn4g"
            data-initial_layers={Jason.encode!(@map_layers)}
            class="h-full"
          >
          </div>
        </div>

        <div class="flex flex-col lg:col-span-2 lg:h-[60vh]">
          <div class="flex gap-1.5 overflow-x-auto pb-2">
            <.filter_chip area="all" label="All" current={@area_filter} />
            <.filter_chip
              :for={area <- Data.areas()}
              area={area.id}
              label={area.name}
              current={@area_filter}
            />
          </div>

          <ul class="flex-1 overflow-y-auto bg-white divide-y rounded-lg shadow ring-1 ring-gray-200">
            <li :for={area <- Data.areas()} :if={@area_filter in ["all", area.id]}>
              <button
                type="button"
                phx-click={JS.push("toggle", value: %{pick: "any:#{area.id}"})}
                class={[
                  "flex items-center w-full gap-3 px-3 py-2 text-left text-sm",
                  if("any:#{area.id}" in @selected,
                    do: "bg-green-50",
                    else: "bg-gray-50 hover:bg-gray-100"
                  )
                ]}
              >
                <.pick_dot selected={"any:#{area.id}" in @selected} />
                <span class="flex-1 font-medium text-gray-700">
                  Any {area.name} fridge
                </span>
                <.count_badge n={length(Data.interested("any:#{area.id}"))} />
              </button>
              <ul class="divide-y">
                <li :for={fridge <- visible_fridges(area.id)}>
                  <button
                    type="button"
                    phx-click={JS.push("toggle", value: %{pick: fridge.id})}
                    class={[
                      "flex items-start w-full gap-3 px-3 py-2.5 text-left",
                      if(fridge.id in @selected, do: "bg-green-50", else: "hover:bg-gray-50")
                    ]}
                  >
                    <.pick_dot
                      selected={fridge.id in @selected}
                      dim={"any:#{area.id}" in @selected}
                    />
                    <span class="flex-1 min-w-0">
                      <span class="block text-sm font-medium text-gray-900">{fridge.name}</span>
                      <span class="block text-xs text-gray-500">
                        {fridge.address} · {fridge.distance_km} km from pickup
                      </span>
                      <span
                        :if={fridge.pair_preferred}
                        class="inline-block mt-1 px-1.5 py-0.5 text-[10px] rounded bg-sky-100 text-sky-800"
                      >
                        Pairs preferred
                      </span>
                    </span>
                    <.count_badge n={length(Data.interested(fridge.id))} />
                  </button>
                </li>
              </ul>
            </li>
          </ul>
        </div>
      </div>

      <div class="sticky bottom-0 flex flex-wrap items-center gap-3 p-3 mt-4 -mx-2 border-t bg-white/95 backdrop-blur">
        <.button type="button" color={:white} phx-click={JS.push("goto", value: %{step: 1})}>
          ← Back
        </.button>
        <div class="flex flex-wrap flex-1 gap-1">
          <span :if={@selected == []} class="text-sm text-gray-400">No fridges picked yet</span>
          <span
            :for={pick <- @selected}
            class="px-2 py-0.5 text-xs font-medium text-green-800 bg-green-100 rounded-full"
          >
            {Data.pick_label(pick)}
          </span>
        </div>
        <.button
          type="button"
          phx-click={JS.push("goto", value: %{step: 3})}
          disabled={@selected == [] and @ride_type != "buddy"}
          color={if @selected != [] or @ride_type == "buddy", do: :primary, else: :disabled}
        >
          Next: confirm →
        </.button>
      </div>
    </div>
    """
  end

  attr :area, :string, required: true
  attr :label, :string, required: true
  attr :current, :string, required: true

  defp filter_chip(assigns) do
    ~H"""
    <button
      type="button"
      phx-click={JS.push("filter", value: %{area: @area})}
      class={[
        "px-3 py-1 text-xs font-medium rounded-full ring-1 whitespace-nowrap",
        if(@area == @current,
          do: "bg-gray-900 text-white ring-gray-900",
          else: "bg-white text-gray-700 ring-gray-300 hover:bg-gray-50"
        )
      ]}
    >
      {@label}
    </button>
    """
  end

  attr :selected, :boolean, required: true
  attr :dim, :boolean, default: false

  defp pick_dot(assigns) do
    ~H"""
    <span class={[
      "mt-0.5 flex items-center justify-center w-5 h-5 rounded-full border shrink-0",
      cond do
        @selected -> "bg-green-600 border-green-600 text-white"
        @dim -> "bg-green-100 border-green-300 text-green-600"
        true -> "border-gray-300 text-transparent"
      end
    ]}>
      <Heroicons.check mini class="w-3.5 h-3.5" />
    </span>
    """
  end

  attr :n, :integer, required: true

  defp count_badge(assigns) do
    ~H"""
    <span
      title={"#{@n} other riders picked this"}
      class={[
        "inline-flex items-center gap-0.5 px-1.5 py-0.5 text-xs rounded-full shrink-0",
        if(@n == 0, do: "bg-amber-100 text-amber-800", else: "bg-gray-100 text-gray-600")
      ]}
    >
      <Heroicons.user mini class="w-3 h-3" />{@n}
    </span>
    """
  end

  attr :selected, :list, required: true
  attr :ride_type, :string
  attr :notes, :string, required: true

  defp step_confirm(assigns) do
    ~H"""
    <div class="max-w-xl">
      <h2 class="text-lg font-semibold text-gray-900">Look good?</h2>
      <div class="p-4 mt-4 space-y-4 text-sm bg-white rounded-lg shadow ring-1 ring-gray-200">
        <.review_row label="Riding" step={1}>
          {if @ride_type == "buddy", do: "Buddy ride (no carrying)", else: "Carrying a load"}
        </.review_row>
        <.review_row label="Preferred fridges" step={2}>
          <span :if={@selected == []} class="italic text-gray-400">No preference</span>
          <ol class="space-y-0.5 list-decimal list-inside">
            <li :for={pick <- @selected}>{Data.pick_label(pick)}</li>
          </ol>
        </.review_row>
        <form phx-change="change" phx-submit="submit" id="mock-b-confirm">
          <label for="notes-b" class="block font-medium text-gray-700">
            Notes for us <span class="font-normal text-gray-400">(optional)</span>
          </label>
          <textarea
            id="notes-b"
            name="notes"
            rows="3"
            phx-debounce="300"
            placeholder="e.g. I have a trailer, or I can do East End too"
            class="block w-full mt-1 text-sm border-gray-300 rounded-md shadow-sm focus:border-indigo-500 focus:ring-indigo-500"
          >{@notes}</textarea>
        </form>
      </div>
      <div class="flex justify-between mt-6">
        <.button type="button" color={:white} phx-click={JS.push("goto", value: %{step: 2})}>
          ← Back
        </.button>
        <button
          type="submit"
          form="mock-b-confirm"
          class="px-4 py-2 text-sm font-medium text-white bg-indigo-600 rounded-md shadow-xs hover:bg-indigo-700"
        >
          Sign me up
        </button>
      </div>
    </div>
    """
  end

  attr :label, :string, required: true
  attr :step, :integer, required: true
  slot :inner_block, required: true

  defp review_row(assigns) do
    ~H"""
    <div class="flex items-start justify-between gap-4 pb-4 border-b">
      <div>
        <div class="text-xs font-medium tracking-wide text-gray-500 uppercase">{@label}</div>
        <div class="mt-1 text-gray-900">{render_slot(@inner_block)}</div>
      </div>
      <button
        type="button"
        phx-click={JS.push("goto", value: %{step: @step})}
        class="text-xs link"
      >
        Change
      </button>
    </div>
    """
  end

  attr :selected, :list, required: true
  attr :ride_type, :string
  attr :notes, :string, required: true

  defp done(assigns) do
    ~H"""
    <div class="max-w-xl p-6 mx-auto text-center bg-white rounded-lg shadow ring-1 ring-gray-200">
      <span class="inline-flex items-center justify-center w-12 h-12 bg-green-100 rounded-full">
        <Heroicons.check mini class="text-green-700 w-7 h-7" />
      </span>
      <h2 class="mt-3 text-lg font-semibold text-gray-900">You're on the list!</h2>
      <p class="mt-1 text-sm text-gray-600">
        <%= if @ride_type == "buddy" do %>
          We'll pair you with a rider and text you the details.
        <% else %>
          We'll text you which fridge you're going to before the delivery.
        <% end %>
      </p>
      <div :if={@selected != []} class="flex flex-wrap justify-center gap-1.5 mt-4">
        <span
          :for={pick <- @selected}
          class="px-2 py-1 text-xs font-medium text-green-800 bg-green-100 rounded-full"
        >
          {Data.pick_label(pick)}
        </span>
      </div>
      <p :if={@notes != ""} class="mt-3 text-sm italic text-gray-500">"{@notes}"</p>
      <div class="flex justify-center gap-2 mt-6">
        <.button type="button" color={:white} phx-click="edit">Edit signup</.button>
        <.button navigate="/mockups/fridge_signup/b" color={:lightred}>Withdraw</.button>
      </div>
    </div>
    """
  end
end
