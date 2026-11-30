defmodule BikeBrigadeWeb.Mockups.FridgeSignupLive.MockA do
  @moduledoc """
  Mock A: preference checklist.

  Riders tick any number of fridges (or "any fridge in an area"), add notes,
  optionally ask for a buddy ride, and submit. Dispatch assigns the final fridge.
  """
  use BikeBrigadeWeb, :live_view

  on_mount BikeBrigadeWeb.LiveHooks.Authentication

  import BikeBrigadeWeb.Mockups.FridgeSignupComponents
  alias BikeBrigadeWeb.Mockups.FridgeSignupData, as: Data

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page, :campaign_signup)
     |> assign(:page_title, "Mock A · Fridge signup")
     |> assign(:selected, [])
     |> assign(:buddy, false)
     |> assign(:notes, "")
     |> assign(:submitted, false)}
  end

  @impl true
  def handle_event("toggle", %{"pick" => pick}, socket) do
    pick = parse_pick(pick)
    selected = socket.assigns.selected

    selected =
      if pick in selected, do: List.delete(selected, pick), else: selected ++ [pick]

    {:noreply, assign(socket, :selected, selected)}
  end

  def handle_event("toggle_buddy", _, socket) do
    {:noreply, update(socket, :buddy, &(!&1))}
  end

  def handle_event("change", %{"notes" => notes}, socket) do
    {:noreply, assign(socket, :notes, notes)}
  end

  def handle_event("submit", _, socket) do
    {:noreply, assign(socket, :submitted, true)}
  end

  def handle_event("edit", _, socket) do
    {:noreply, assign(socket, :submitted, false)}
  end

  def handle_event("withdraw", _, socket) do
    {:noreply,
     socket
     |> assign(selected: [], buddy: false, notes: "", submitted: false)
     |> put_flash(:info, "You've withdrawn from this delivery.")}
  end

  defp parse_pick("any:" <> _ = pick), do: pick
  defp parse_pick(id) when is_integer(id), do: id
  defp parse_pick(id), do: String.to_integer(id)

  defp can_submit?(assigns), do: assigns.selected != [] or assigns.buddy

  @impl true
  def render(assigns) do
    ~H"""
    <div class="max-w-6xl pb-24 mx-auto">
      <.mock_nav current="a" />
      <.campaign_header />

      <%= if @submitted do %>
        <.confirmation selected={@selected} buddy={@buddy} notes={@notes} />
      <% else %>
        <div class="grid grid-cols-1 gap-8 lg:grid-cols-3">
          <div class="space-y-8 lg:col-span-2">
            <div>
              <h2 class="text-lg font-semibold text-gray-900">
                Which fridge(s) would you like to deliver to?
              </h2>
              <p class="text-sm text-gray-600">
                Pick as many as you like. We'll do our best to match you to one of them, but depending on availability we may ask you to deliver to a different fridge.
              </p>
            </div>

            <section :for={area <- Data.areas()}>
              <div class="flex items-center justify-between mb-3">
                <h3 class="flex items-center gap-2 font-semibold text-gray-800">
                  <.area_badge area={area.id} />
                  <span class="text-sm font-normal text-gray-500">
                    {length(Data.fridges_in(area.id))} fridges
                  </span>
                </h3>
              </div>

              <.any_area_card area={area} selected={"any:#{area.id}" in @selected} />

              <div class="grid grid-cols-1 gap-3 mt-3 sm:grid-cols-2">
                <.fridge_card
                  :for={fridge <- Data.fridges_in(area.id)}
                  fridge={fridge}
                  selected={fridge.id in @selected}
                  covered={"any:#{area.id}" in @selected}
                />
              </div>
            </section>
          </div>

          <aside class="lg:sticky lg:top-4 lg:self-start">
            <.summary_card
              selected={@selected}
              buddy={@buddy}
              notes={@notes}
              can_submit={can_submit?(assigns)}
            />
          </aside>
        </div>
      <% end %>
    </div>
    """
  end

  attr :area, :map, required: true
  attr :selected, :boolean, required: true

  defp any_area_card(assigns) do
    assigns = assign(assigns, :names, Data.interested("any:#{assigns.area.id}"))

    ~H"""
    <button
      type="button"
      phx-click={JS.push("toggle", value: %{pick: "any:#{@area.id}"})}
      class={[
        "w-full flex items-center gap-3 p-3 text-left rounded-lg border-2 border-dashed transition",
        if(@selected,
          do: "border-indigo-500 bg-indigo-50",
          else: "border-gray-300 bg-white hover:border-gray-400"
        )
      ]}
    >
      <.check selected={@selected} />
      <div class="flex-1">
        <div class="font-medium text-gray-900">I'm flexible: any {@area.name} fridge</div>
        <.interest names={@names} you={@selected} />
      </div>
    </button>
    """
  end

  attr :fridge, :map, required: true
  attr :selected, :boolean, required: true
  attr :covered, :boolean, required: true

  defp fridge_card(assigns) do
    assigns = assign(assigns, :names, Data.interested(assigns.fridge.id))

    ~H"""
    <button
      type="button"
      phx-click={JS.push("toggle", value: %{pick: @fridge.id})}
      class={[
        "flex gap-3 p-3 text-left bg-white rounded-lg ring-1 transition shadow-sm",
        if(@selected,
          do: "ring-2 ring-indigo-500 bg-indigo-50/50",
          else: "ring-gray-200 hover:ring-gray-300"
        )
      ]}
    >
      <.check selected={@selected} dim={@covered and not @selected} />
      <div class="flex-1 min-w-0">
        <div class="flex items-start justify-between gap-2">
          <div class="font-medium text-gray-900">{@fridge.name}</div>
          <span class="text-xs text-gray-500 whitespace-nowrap">
            {@fridge.distance_km} km
          </span>
        </div>
        <div class="text-sm text-gray-600">{@fridge.address}</div>
        <div :if={@fridge.pair_preferred} class="mt-1">
          <span class="inline-flex items-center gap-1 px-1.5 py-0.5 text-xs rounded bg-sky-100 text-sky-800">
            <Heroicons.user_group mini class="w-3 h-3" /> Pairs preferred
          </span>
        </div>
        <p class="mt-1 text-xs text-gray-500">{@fridge.description}</p>
        <div class="mt-2"><.interest names={@names} you={@selected} /></div>
      </div>
    </button>
    """
  end

  attr :selected, :boolean, required: true
  attr :dim, :boolean, default: false

  defp check(assigns) do
    ~H"""
    <span class={[
      "mt-0.5 flex items-center justify-center w-5 h-5 rounded border shrink-0",
      cond do
        @selected -> "bg-indigo-600 border-indigo-600 text-white"
        @dim -> "bg-indigo-100 border-indigo-300 text-indigo-500"
        true -> "bg-white border-gray-300 text-transparent"
      end
    ]}>
      <Heroicons.check mini class="w-4 h-4" />
    </span>
    """
  end

  attr :selected, :list, required: true
  attr :buddy, :boolean, required: true
  attr :notes, :string, required: true
  attr :can_submit, :boolean, required: true

  defp summary_card(assigns) do
    ~H"""
    <div class="p-4 bg-white rounded-lg shadow ring-1 ring-gray-200">
      <h3 class="font-semibold text-gray-900">Your signup</h3>

      <div class="mt-3">
        <div class="text-xs font-medium tracking-wide text-gray-500 uppercase">
          Preferred fridges
        </div>
        <p :if={@selected == []} class="mt-1 text-sm italic text-gray-400">
          None yet. Tap fridges on the left.
        </p>
        <div class="flex flex-wrap gap-1.5 mt-2">
          <button
            :for={pick <- @selected}
            type="button"
            phx-click={JS.push("toggle", value: %{pick: pick})}
            class="inline-flex items-center gap-1 px-2 py-1 text-xs font-medium rounded-full bg-indigo-100 text-indigo-800 hover:bg-indigo-200"
          >
            {Data.pick_label(pick)} <Heroicons.x_mark mini class="w-3 h-3" />
          </button>
        </div>
      </div>

      <div class="pt-4 mt-4 border-t">
        <label class="flex items-start gap-3 cursor-pointer">
          <button
            type="button"
            role="switch"
            aria-checked={to_string(@buddy)}
            phx-click="toggle_buddy"
            class={[
              "relative mt-0.5 inline-flex h-5 w-9 shrink-0 rounded-full transition",
              if(@buddy, do: "bg-indigo-600", else: "bg-gray-200")
            ]}
          >
            <span class={[
              "inline-block h-4 w-4 mt-0.5 rounded-full bg-white shadow transition",
              if(@buddy, do: "translate-x-4", else: "translate-x-0.5")
            ]} />
          </button>
          <span class="text-sm">
            <span class="font-medium text-gray-900">Buddy ride</span>
            <span class="block text-gray-500">
              First fridge delivery? Ride along with another rider. You don't have to carry anything.
            </span>
          </span>
        </label>
      </div>

      <form id="mock-a-form" phx-change="change" phx-submit="submit" class="pt-4 mt-4 border-t">
        <label for="notes" class="text-xs font-medium tracking-wide text-gray-500 uppercase">
          Notes for us <span class="normal-case">(optional)</span>
        </label>
        <textarea
          id="notes"
          name="notes"
          rows="3"
          phx-debounce="300"
          placeholder="e.g. I have a trailer, or I can do East End too"
          class="block w-full mt-1 text-sm border-gray-300 rounded-md shadow-sm focus:border-indigo-500 focus:ring-indigo-500"
        >{@notes}</textarea>

        <.button
          type="submit"
          class="w-full mt-4"
          color={if @can_submit, do: :primary, else: :disabled}
          disabled={!@can_submit}
        >
          Sign up
        </.button>
        <p :if={!@can_submit} class="mt-2 text-xs text-center text-gray-400">
          Pick at least one fridge, or choose a buddy ride
        </p>
      </form>
    </div>
    """
  end

  attr :selected, :list, required: true
  attr :buddy, :boolean, required: true
  attr :notes, :string, required: true

  defp confirmation(assigns) do
    ~H"""
    <div class="max-w-xl p-6 mx-auto bg-white rounded-lg shadow ring-1 ring-gray-200">
      <div class="flex items-center gap-3">
        <span class="flex items-center justify-center w-10 h-10 rounded-full bg-indigo-100">
          <Heroicons.check mini class="w-6 h-6 text-indigo-700" />
        </span>
        <div>
          <h2 class="text-lg font-semibold text-gray-900">You're signed up!</h2>
          <p class="text-sm text-gray-600">
            We'll text you which fridge you're going to before the delivery.
          </p>
        </div>
      </div>

      <dl class="mt-6 space-y-4 text-sm">
        <div :if={@selected != []}>
          <dt class="text-xs font-medium tracking-wide text-gray-500 uppercase">
            Your preferences
          </dt>
          <dd class="flex flex-wrap gap-1.5 mt-1">
            <span
              :for={pick <- @selected}
              class="px-2 py-1 text-xs font-medium rounded-full bg-indigo-100 text-indigo-800"
            >
              {Data.pick_label(pick)}
            </span>
          </dd>
        </div>
        <div :if={@buddy}>
          <dt class="text-xs font-medium tracking-wide text-gray-500 uppercase">Buddy ride</dt>
          <dd class="mt-1">Yes, we'll pair you with an experienced rider.</dd>
        </div>
        <div :if={@notes != ""}>
          <dt class="text-xs font-medium tracking-wide text-gray-500 uppercase">Notes</dt>
          <dd class="mt-1 text-gray-700">{@notes}</dd>
        </div>
      </dl>

      <div class="flex gap-2 mt-6">
        <.button type="button" phx-click="edit" color={:white} class="flex-1">Edit preferences</.button>
        <.button type="button" phx-click="withdraw" color={:lightred} class="flex-1">Withdraw</.button>
      </div>
    </div>
    """
  end
end
