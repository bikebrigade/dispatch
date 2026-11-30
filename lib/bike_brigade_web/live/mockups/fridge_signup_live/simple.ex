defmodule BikeBrigadeWeb.Mockups.FridgeSignupLive.Simple do
  @moduledoc "Three simpler, dev-only signup mockups using the existing delivery UI. No data is saved."
  use BikeBrigadeWeb, :live_view

  alias BikeBrigadeWeb.Mockups.FridgeSignupData, as: Data

  defmodule DeliveryRow do
    @moduledoc false
    @derive Phoenix.Param
    defstruct [:id, :name, :address, :area, :pair_preferred, :distance_km, :slots]
  end

  @variants [
    {:table, "d", "D · Delivery rows"},
    {:preferences, "e", "E · Simple preferences"},
    {:area, "f", "F · Area first"}
  ]

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       page: :campaign_signup,
       page_title: "Signup for deliveries",
       campaign: Data.campaign(),
       variants: @variants,
       selected: [],
       area: "any",
       buddy: false,
       notes: "",
       submitted: false,
       mine: nil
     )}
  end

  @impl true
  def handle_params(_params, _url, socket) do
    {:noreply,
     assign(socket,
       selected: [],
       area: "any",
       buddy: false,
       notes: "",
       submitted: false,
       mine: nil
     )}
  end

  @impl true
  def handle_event("change", params, socket) do
    area = Map.get(params, "area", socket.assigns.area)
    area = if area in ["any" | Enum.map(Data.areas(), & &1.id)], do: area, else: "any"
    allowed = if area == "any", do: Data.fridges(), else: Data.fridges_in(area)

    selected =
      allowed
      |> Enum.filter(&(to_string(&1.id) in Map.get(params, "fridges", [])))
      |> Enum.map(& &1.id)

    {:noreply,
     assign(socket,
       area: area,
       selected: selected,
       buddy: params["buddy"] == "true",
       notes: Map.get(params, "notes", "")
     )}
  end

  def handle_event("submit", _params, socket) do
    if socket.assigns.live_action == :area or socket.assigns.selected != [] or
         socket.assigns.buddy do
      {:noreply, assign(socket, :submitted, true)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("claim", %{"id" => id}, socket) do
    fridge = Enum.find(Data.fridges(), &(to_string(&1.id) == id))

    if fridge && length(Data.claims()[fridge.id]) < fridge.slots && is_nil(socket.assigns.mine) do
      {:noreply, assign(socket, mine: fridge.id, buddy: false)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("buddy", _, socket) do
    {:noreply, assign(socket, mine: :buddy, buddy: true)}
  end

  def handle_event("edit", _, socket), do: {:noreply, assign(socket, :submitted, false)}

  def handle_event("cancel", _, socket) do
    {:noreply,
     assign(socket,
       submitted: false,
       mine: nil,
       selected: [],
       buddy: false,
       notes: "",
       area: "any"
     )}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="pb-8">
      <nav
        aria-label="Mockup alternatives"
        class="flex flex-wrap items-center gap-x-5 gap-y-3 pb-4 mb-4 text-sm border-b border-gray-200"
      >
        <.link
          :for={{action, key, label} <- @variants}
          patch={"/mockups/fridge_signup/#{key}"}
          aria-current={if @live_action == action, do: "page"}
          class={
            if @live_action == action,
              do: "font-semibold text-gray-900 underline underline-offset-8",
              else: "link"
          }
        >
          {label}
        </.link>
        <.link navigate="/mockups/fridge_signup/a" class="text-gray-500 underline md:ml-auto">Original mockups</.link>
      </nav>
      <p class="mb-6 text-xs text-gray-500">
        Design preview · Sample riders and destinations. Nothing is saved.
      </p>

      <.header class="mt-4 mb-8 text-center md:text-left">
        <span class="hidden md:inline">{@campaign.program} - {@campaign.date}</span>
        <span class="md:hidden">{@campaign.program}</span>
        <:subtitle>
          <span class="block mb-2 md:hidden">Deliveries for {@campaign.date}</span>
          <span class="font-bold">Pickup: {@campaign.pickup_address} at {@campaign.pickup_time}.</span>
          <span>{@campaign.blurb}</span>
          <span class="block mt-2 text-gray-600">Deliver to a community fridge.
          <a href="/new-rider-guide" target="_blank" rel="noopener" class="link">Read the rider guide</a></span>
        </:subtitle>
      </.header>

      <%= if @live_action == :table do %>
        <.delivery_rows mine={@mine} />
      <% else %>
        <%= if @submitted do %>
          <section class="py-5 border-y border-gray-200" aria-live="polite">
            <h2 class="font-semibold text-gray-900">You're signed up.</h2>
            <p class="mt-2 text-sm text-gray-600">
              We'll text you your assigned fridge before pickup.
            </p>
            <dl class="mt-4 space-y-2 text-sm">
              <div>
                <dt class="inline font-medium">Preferred destinations:</dt><dd class="inline">
                  {preference_label(assigns)}
                </dd>
              </div>
              <div :if={@buddy}>
                <dt class="inline font-medium">Buddy ride:</dt><dd class="inline">
                  Pair me with an experienced rider.
                </dd>
              </div>
              <div :if={@notes != ""}>
                <dt class="inline font-medium">Notes:</dt><dd class="inline whitespace-pre-wrap">
                  {@notes}
                </dd>
              </div>
            </dl>
            <div class="flex flex-wrap gap-3 mt-5">
              <.button type="button" phx-click="edit" color={:secondary} size={:small}>Edit signup</.button>
              <.button type="button" phx-click="cancel" color={:red} size={:small}>Cancel signup</.button>
            </div>
          </section>
        <% else %>
          <form id="simple-signup" phx-change="change" phx-submit="submit">
            <h2 class="text-sm font-semibold text-gray-900">Where can you deliver?</h2>
            <p class="mt-1 mb-4 text-sm text-gray-600">
              {if @live_action == :area,
                do: "Choose an area. We'll assign a fridge before pickup.",
                else: "Select any fridges that work for you. We'll assign one before pickup."}
            </p>

            <%= if @live_action == :area do %>
              <div class="max-w-xl">
                <label for="delivery-area" class="block mb-1 text-sm font-medium text-gray-700">Delivery area</label>
                <select
                  id="delivery-area"
                  name="area"
                  class="w-full text-sm border-gray-300 rounded-md focus:border-indigo-500 focus:ring-indigo-500"
                >
                  <option value="any" selected={@area == "any"}>Anywhere I'm needed</option>
                  <option :for={area <- Data.areas()} value={area.id} selected={@area == area.id}>
                    {area.name}
                  </option>
                </select>
                <details id="optional-fridges" class="mt-4">
                  <summary class="text-sm cursor-pointer link">
                    Prefer specific fridges? (optional)
                  </summary>
                  <div class="mt-3 border border-gray-200">
                    <.preference_row
                      :for={fridge <- area_fridges(@area)}
                      fridge={fridge}
                      selected={@selected}
                    />
                  </div>
                </details>
              </div>
            <% else %>
              <div class="border border-gray-200">
                <section :for={area <- Data.areas()} aria-label={area.name}>
                  <h3 class="px-4 py-2 text-sm font-medium bg-slate-100">{area.name}</h3>
                  <.preference_row
                    :for={fridge <- Data.fridges_in(area.id)}
                    fridge={fridge}
                    selected={@selected}
                  />
                </section>
              </div>
            <% end %>

            <div class="max-w-xl mt-6 space-y-4">
              <label class="flex items-start gap-3 text-sm text-gray-700">
                <input
                  type="checkbox"
                  name="buddy"
                  value="true"
                  checked={@buddy}
                  class="w-4 h-4 mt-0.5 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500"
                />
                <span>I'd like to ride with an experienced rider<span class="block text-gray-500">New to fridge deliveries? We can pair you up.</span></span>
              </label>
              <div>
                <label for="signup-notes" class="block mb-1 text-sm font-medium text-gray-700">Notes for dispatch (optional)</label>
                <textarea
                  id="signup-notes"
                  name="notes"
                  rows="2"
                  placeholder="e.g. I have a trailer"
                  class="block w-full text-sm border-gray-300 rounded-md focus:border-indigo-500 focus:ring-indigo-500"
                >{@notes}</textarea>
              </div>
              <.button
                type="submit"
                color={:secondary}
                size={:small}
                disabled={@live_action == :preferences and @selected == [] and not @buddy}
              >Sign up</.button>
              <p
                :if={@live_action == :preferences and @selected == [] and not @buddy}
                class="text-xs text-gray-500"
              >
                Choose a fridge or a buddy ride to sign up.
              </p>
            </div>
          </form>
        <% end %>
      <% end %>
    </div>
    """
  end

  attr :mine, :any, required: true

  defp delivery_rows(assigns) do
    assigns = assign(assigns, :fridges, Enum.map(Data.fridges(), &struct(DeliveryRow, &1)))

    ~H"""
    <p :if={@mine} class="mb-4 text-sm font-medium text-gray-700" role="status">
      {if @mine == :buddy,
        do: "You're signed up for a buddy ride. We'll text you who you're riding with.",
        else: "You're signed up for #{Data.fridge(@mine).name}. See you at pickup!"}
    </p>
    <section class="hidden md:block">
      <.table id="fridge-deliveries" rows={@fridges}>
        <:col :let={_fridge} label="Pickup time">{Data.campaign().pickup_time}</:col>
        <:col :let={fridge} label="Delivery">
          <span class="font-medium">{fridge.name}</span><span class="block text-gray-500">{fridge.address}</span>
        </:col>
        <:col :let={fridge} label="Neighbourhood">{Data.area(fridge.area).name}</:col>
        <:col :let={fridge} label="Signup notes">
          {if fridge.pair_preferred, do: "Pairs preferred · "}{fridge.distance_km} km from pickup
        </:col>
        <:col :let={fridge} label="Riders">
          {Enum.join(Data.claims()[fridge.id], ", ")}<span :if={@mine == fridge.id}> · You</span>
        </:col>
        <:action :let={fridge}><.row_action fridge={fridge} mine={@mine} /></:action>
      </.table>
    </section>
    <ul class="space-y-6 md:hidden">
      <li :for={fridge <- @fridges} class="text-sm bg-white shadow-sm">
        <div class="flex items-start justify-between gap-3 px-4 py-3 font-bold bg-slate-200">
          <span>{fridge.name}</span><span class="shrink-0">{Data.campaign().pickup_time}</span>
        </div>
        <div class="px-4 py-2 border-b">{fridge.address} · {Data.area(fridge.area).name}</div>
        <div class="px-4 py-2 border-b">
          {fridge.distance_km} km from pickup{if fridge.pair_preferred, do: " · Pairs preferred"}
        </div>
        <div class="px-4 py-2 border-b">
          <span class="font-medium">Riders: </span>{Enum.join(Data.claims()[fridge.id], ", ")
          |> empty_riders()}<span :if={@mine == fridge.id}> · You</span>
        </div>
        <div class="px-4 py-3 border-b-2"><.row_action fridge={fridge} mine={@mine} /></div>
      </li>
    </ul>
    <section class="flex flex-col gap-3 pt-5 mt-8 border-t sm:flex-row sm:items-center sm:justify-between">
      <div>
        <h2 class="text-sm font-medium">Buddy ride</h2><p class="mt-1 text-sm text-gray-600">
          First fridge delivery? Ride with an experienced rider.
        </p>
      </div>
      <.button :if={is_nil(@mine)} type="button" phx-click="buddy" color={:secondary} size={:small}>Sign up for a buddy ride</.button>
      <.button :if={@mine == :buddy} type="button" phx-click="cancel" color={:red} size={:small}>Cancel buddy signup</.button>
    </section>
    """
  end

  attr :fridge, :map, required: true
  attr :mine, :any, required: true

  defp row_action(assigns) do
    ~H"""
    <%= cond do %>
      <% @mine == @fridge.id -> %>
        <.button type="button" phx-click="cancel" color={:red} size={:xsmall} class="w-full md:w-28">Unassign me</.button>
      <% length(Data.claims()[@fridge.id]) >= @fridge.slots -> %>
        <span class="text-sm text-gray-500">Full</span>
      <% is_nil(@mine) -> %>
        <.button
          type="button"
          phx-click="claim"
          phx-value-id={@fridge.id}
          color={:secondary}
          size={:xsmall}
          class="w-full md:w-28"
        >Sign up</.button>
      <% true -> %>
        <span class="text-sm text-gray-500">{max(@fridge.slots - length(Data.claims()[@fridge.id]), 0)} spots open</span>
    <% end %>
    """
  end

  attr :fridge, :map, required: true
  attr :selected, :list, required: true

  defp preference_row(assigns) do
    ~H"""
    <label class="flex items-start gap-3 px-4 py-3 text-sm border-b border-gray-200 last:border-b-0 hover:bg-gray-50">
      <input
        type="checkbox"
        name="fridges[]"
        value={@fridge.id}
        checked={@fridge.id in @selected}
        class="w-4 h-4 mt-0.5 text-indigo-600 border-gray-300 rounded focus:ring-indigo-500"
      />
      <span class="flex-1"><span class="font-medium text-gray-900">{@fridge.name}</span><span class="block text-gray-500 sm:inline sm:ml-2">{@fridge.address}</span><span
        :if={@fridge.pair_preferred}
        class="block text-xs text-gray-500"
      >Pairs preferred</span></span>
      <span class="text-gray-500 whitespace-nowrap">{@fridge.distance_km} km</span>
    </label>
    """
  end

  defp area_fridges("any"), do: Data.fridges()
  defp area_fridges(area), do: Data.fridges_in(area)
  defp empty_riders(""), do: "No riders yet"
  defp empty_riders(names), do: names

  defp preference_label(%{selected: [_ | _] = selected}),
    do: Enum.map_join(selected, ", ", &Data.pick_label/1)

  defp preference_label(%{buddy: true, live_action: :preferences}),
    do: "Ride with an experienced rider"

  defp preference_label(%{area: "any"}), do: "Anywhere I'm needed"
  defp preference_label(%{area: area}), do: "Any #{Data.area(area).name} fridge"
end
