defmodule BikeBrigadeWeb.Dev.ComponentGalleryLive do
  @moduledoc """
  Dev-only page (/dev/components) rendering every core component in each of its
  states, so UI changes can be checked in the browser in one place.
  """
  use BikeBrigadeWeb, :live_view

  defmodule Row do
    @moduledoc false
    @derive {Phoenix.Param, key: :id}
    defstruct [:id, :name, :role, :email]
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page, :dev_components)
     |> assign(:page_title, "Component gallery")
     |> assign(:rows, sort_rows(rows(), :name, :asc))
     |> assign(:selected, MapSet.new())
     |> assign(:sort_field, :name)
     |> assign(:sort_order, :asc)
     |> assign(:server_dialog, nil)
     |> assign(:dialog_cancellations, 0)
     |> assign(:toggle_on, true)
     |> assign(:filter, "all")
     |> assign(:form, blank_form())
     |> assign(:error_form, error_form())}
  end

  @impl true
  def handle_event("flash", %{"kind" => kind}, socket) do
    kind = String.to_existing_atom(kind)
    {:noreply, put_flash(socket, kind, "This is a #{kind} flash message.")}
  end

  def handle_event("open_server_dialog", %{"kind" => kind}, socket)
      when kind in ["modal", "slideover"] do
    {:noreply, assign(socket, :server_dialog, kind)}
  end

  def handle_event("close_server_dialog", _, socket) do
    {:noreply, socket |> assign(:server_dialog, nil) |> update(:dialog_cancellations, &(&1 + 1))}
  end

  def handle_event("toggle", _params, socket) do
    {:noreply, update(socket, :toggle_on, &(!&1))}
  end

  def handle_event("filter", %{"filter" => value}, socket) do
    {:noreply, assign(socket, :filter, value)}
  end

  def handle_event("sort", %{"field" => field, "order" => order}, socket) do
    field = String.to_existing_atom(field)
    order = String.to_existing_atom(order)

    {:noreply,
     assign(socket,
       rows: sort_rows(socket.assigns.rows, field, order),
       sort_field: field,
       sort_order: order
     )}
  end

  # The table names its checkboxes after the `checkboxes` form id
  def handle_event(
        "select",
        %{"_target" => ["gallery-rows", "all"], "gallery-rows" => rows},
        socket
      ) do
    selected =
      if rows["all"] == "true",
        do: MapSet.new(socket.assigns.rows, & &1.id),
        else: MapSet.new()

    {:noreply, assign(socket, :selected, selected)}
  end

  def handle_event("select", %{"gallery-rows" => rows}, socket) do
    selected =
      for {id, "true"} <- rows, id != "all", into: MapSet.new(), do: String.to_integer(id)

    {:noreply, assign(socket, :selected, selected)}
  end

  def handle_event("slideover_save", _params, socket) do
    {:noreply, put_flash(socket, :info, "Slide-over form submitted.")}
  end

  def handle_event(_event, _params, socket), do: {:noreply, socket}

  defp sort_rows(rows, field, order), do: Enum.sort_by(rows, &Map.fetch!(&1, field), order)

  defp rows do
    [
      %Row{id: 1, name: "Lindsay Walton", role: "Dispatcher", email: "lindsay@example.com"},
      %Row{id: 2, name: "Courtney Henry", role: "Rider", email: "courtney@example.com"},
      %Row{id: 3, name: "Tom Cook", role: "Rider", email: "tom@example.com"}
    ]
  end

  defp blank_form do
    to_form(
      %{
        "name" => "Ada Lovelace",
        "notes" => "",
        "role" => "dispatcher",
        "capacity" => "medium",
        "active" => "true",
        "start_date" => "2026-10-21",
        "start_time" => "12:00"
      },
      as: :demo
    )
  end

  defp error_form do
    to_form(%{"email" => "not-an-email", "notes" => "", "role" => ""},
      as: :demo_errors,
      errors: [
        email: {"is not a valid email", []},
        notes: {"can't be blank", []},
        role: {"can't be blank", []}
      ]
    )
  end

  # Full class names, not interpolated, so Tailwind's source scan generates them
  defp alert_variants do
    [
      {"Solid (default)",
       [
         info: "alert-info",
         success: "alert-success",
         warning: "alert-warning",
         error: "alert-error"
       ]},
      {"Soft (alert-soft)",
       [
         info: "alert-info alert-soft",
         success: "alert-success alert-soft",
         warning: "alert-warning alert-soft",
         error: "alert-error alert-soft"
       ]},
      {"Outline (alert-outline)",
       [
         info: "alert-info alert-outline",
         success: "alert-success alert-outline",
         warning: "alert-warning alert-outline",
         error: "alert-error alert-outline"
       ]},
      {"Dash (alert-dash)",
       [
         info: "alert-info alert-dash",
         success: "alert-success alert-dash",
         warning: "alert-warning alert-dash",
         error: "alert-error alert-dash"
       ]}
    ]
  end

  attr :title, :string, required: true
  slot :inner_block, required: true

  defp section(assigns) do
    ~H"""
    <section class="py-6 border-b border-base-300">
      <h2 class="mb-4 text-sm font-semibold tracking-wide uppercase text-base-content/60">
        {@title}
      </h2>
      {render_slot(@inner_block)}
    </section>
    """
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="bg-base-100 px-4 pb-24 text-base-content sm:px-6 lg:px-8">
      <.header>
        Component gallery
        <:subtitle>Every core component in each of its states. Dev only.</:subtitle>
      </.header>

      <.section title="Buttons: colors">
        <div class="flex flex-wrap items-center gap-2">
          <.button
            :for={color <- ~w(primary secondary white green red lightred clear black disabled)a}
            color={color}
            type="button"
          >
            {color}
          </.button>
          <.button type="button" disabled>disabled attr</.button>
          <.button navigate={~p"/dev/components"}>as link</.button>
        </div>
      </.section>

      <.section title="Buttons: sizes and rounding">
        <div class="flex flex-wrap items-center gap-2">
          <.button
            :for={size <- ~w(xxsmall xsmall small medium large xlarge)a}
            size={size}
            type="button"
          >
            {size}
          </.button>
        </div>
        <div class="flex flex-wrap items-center gap-2 mt-3">
          <.button
            :for={rounded <- ~w(none small normal medium full)a}
            rounded={rounded}
            type="button"
          >
            rounded {rounded}
          </.button>
        </div>
      </.section>

      <.section title="Buttons: a row that wraps (resize to check alignment)">
        <div class="max-w-xs">
          <div class="flex flex-col items-start gap-2 md:flex-row md:flex-wrap">
            <.button size={:xsmall} color={:white} navigate={~p"/dev/components"}>Edit</.button>
            <.button size={:xsmall} color={:white} navigate={~p"/dev/components"}>
              Duplicate
            </.button>
            <.button size={:xsmall} color={:lightred} navigate={~p"/dev/components"}>
              Delete
            </.button>
          </div>
        </div>
      </.section>

      <.section title="In context: list rows, links, dates and status">
        <div class="flex flex-col gap-6">
          <div class="flex flex-wrap items-center justify-between gap-3 rounded-box border border-base-300 p-4">
            <div class="flex flex-wrap items-center gap-3">
              <.date date={~D[2026-11-05]} navigate={~p"/dev/components"} />
              <.link navigate={~p"/dev/components"} class="link font-medium">Hauck-Gusikowski</.link>
              <.badge variant="error" class="badge-soft badge-sm">Private</.badge>
            </div>
            <div class="flex flex-wrap items-center gap-1 md:gap-2">
              <.button size={:xsmall} color={:white} navigate={~p"/dev/components"}>Edit</.button>
              <.button size={:xsmall} color={:white} navigate={~p"/dev/components"}>
                Duplicate
              </.button>
              <.button size={:xsmall} color={:lightred} type="button">Delete</.button>
            </div>
          </div>

          <div class="flex flex-wrap items-center gap-4 text-sm">
            <.link navigate={~p"/dev/components"} class="link">Text link</.link>
            <.link navigate={~p"/dev/components"} class="link">Edit</.link>
            <.link navigate={~p"/dev/components"} class="link link-error">Delete</.link>
            <span class="text-base-content/60">Dates:</span>
            <.date date={~D[2026-10-21]} />
            <.date date={~D[2025-03-14]} navigate={~p"/dev/components"} />
          </div>

          <div class="flex flex-wrap items-center gap-3">
            <.button color={:green} type="button">
              <Heroicons.check_circle mini class="w-5 h-5 mr-1 -ml-0.5" /> I'm done!
            </.button>
            <span role="status" class="btn btn-success btn-soft pointer-events-none">
              <Heroicons.check_circle mini class="w-5 h-5 -ml-0.5" /> Completed
            </span>
            <.button color={:disabled} navigate={~p"/dev/components"}>
              Completed (past campaign, still a link)
            </.button>
            <.button color={:disabled}>Disabled</.button>
          </div>
        </div>
      </.section>

      <.section title="Badges, cards, stats, empty states, dropdowns">
        <div class="flex flex-wrap gap-2 mb-4">
          <.badge
            :for={variant <- ~w(neutral primary secondary accent info success warning error)}
            variant={variant}
          >
            {variant}
          </.badge>
        </div>
        <div class="grid gap-4 sm:grid-cols-2">
          <.card>
            <:title>Campaign summary</:title>
            <p>A themed card with actions.</p>
            <:actions><.button variant="primary">View campaign</.button></:actions>
          </.card>
          <div class="stats border border-base-300 bg-base-100">
            <.stat title="Deliveries" value="42" description="This week" />
          </div>
          <.empty_state title="No deliveries yet">
            Deliveries will appear here.
            <:actions><.button variant="outline">Create delivery</.button></:actions>
          </.empty_state>
          <div class="flex items-start gap-4">
            <.dropdown id="gallery-dropdown" label="Actions">
              <li><.link navigate={~p"/dev/components"}>View gallery</.link></li>
              <li>
                <button type="button" phx-click="flash" phx-value-kind="info">Show message</button>
              </li>
            </.dropdown>
            <.tooltip text="Available on hover and keyboard focus"><span>Help</span></.tooltip>
          </div>
        </div>
      </.section>

      <.section title="Form inputs">
        <.simple_form for={@form} phx-change="noop" phx-submit="noop">
          <div class="grid max-w-3xl grid-cols-1 gap-4 sm:grid-cols-2">
            <.input field={@form[:name]} label="Text" help_text="Help text under the input" />
            <.input field={@form[:start_date]} type="date" label="Date" />
            <.input field={@form[:start_time]} type="time" label="Time" />
            <.input
              field={@form[:capacity]}
              type="select"
              label="Select"
              options={[Small: "small", Medium: "medium", Large: "large"]}
            />
            <.input field={@form[:notes]} type="textarea" label="Textarea" placeholder="Placeholder" />
            <.input
              id="demo_disabled"
              errors={[]}
              name="disabled"
              value="Can't touch this"
              label="Disabled"
              disabled
            />
            <.input
              field={@form[:active]}
              type="checkbox"
              label="Checkbox"
              help_text="Checkbox help text"
            />
            <.radio_group field={@form[:role]} label="Radio group">
              <:radio value="dispatcher" label="Dispatcher" />
              <:radio value="rider" label="Rider" />
            </.radio_group>
          </div>
          <:actions>
            <.button type="button" color={:white}>Cancel</.button>
            <.button type="submit">Save</.button>
          </:actions>
        </.simple_form>
      </.section>

      <.section title="Form inputs with errors">
        <.simple_form for={@error_form} phx-change="noop" phx-submit="noop">
          <div class="grid max-w-3xl grid-cols-1 gap-4 sm:grid-cols-2">
            <.input field={@error_form[:email]} type="email" label="Email" />
            <.input
              field={@error_form[:role]}
              type="select"
              label="Role"
              prompt="Choose a role"
              options={[Dispatcher: "dispatcher", Rider: "rider"]}
            />
            <.input field={@error_form[:notes]} type="textarea" label="Notes" />
          </div>
        </.simple_form>
      </.section>

      <.section title="Toggle, filter buttons, date, tooltip">
        <div class="flex flex-wrap items-center gap-6">
          <.toggle enabled={@toggle_on} label="Toggle" phx-click="toggle" />
          <div class="flex gap-2">
            <.filter_button
              :for={value <- ~w(all available assigned)}
              selected={@filter == value}
              phx-click="filter"
              phx-value-filter={value}
            >
              {value}
            </.filter_button>
          </div>
          <.date date={~D[2026-10-21]} />
          <.date date={~D[2025-03-14]} navigate={~p"/dev/components"} />
          <.with_tooltip>
            <span class="text-sm underline decoration-dotted">Hover for tooltip</span>
            <:tooltip>Tooltip text</:tooltip>
          </.with_tooltip>
        </div>
      </.section>

      <.section title="Header">
        <.header>
          Page title
          <:subtitle>A subtitle explaining the page.</:subtitle>
          <:actions>
            <.button type="button">Primary action</.button>
          </:actions>
        </.header>
        <.header small class="mt-6">Small header</.header>
      </.section>

      <.section title="Table: checkboxes, sorting, actions, stacked columns, cards on phones">
        <form id="gallery-rows" phx-change="select"></form>
        <.table
          id="gallery-table"
          rows={@rows}
          checkboxes="gallery-rows"
          checkboxes_selected={@selected}
          sort_click={JS.push("sort")}
          sort_field={@sort_field}
          sort_order={@sort_order}
        >
          <:bulk_action>
            <.button size={:xsmall} color={:white} type="button">Bulk action</.button>
          </:bulk_action>
          <:col :let={row} label="Name" sortable_field={:name} default_order={:asc}>
            {row.name}
          </:col>
          <:col :let={row} label="Role" unstack_at={:small}>{row.role}</:col>
          <:col :let={row} label="Email" show_at={:large}>{row.email}</:col>
          <:action :let={_row}>
            <.link navigate={~p"/dev/components"} class="link">Edit</.link>
          </:action>
        </.table>
      </.section>

      <.section title="Alerts: colors and variants">
        <div class="grid gap-6 md:grid-cols-2">
          <div :for={{variant, alerts} <- alert_variants()} class="flex flex-col gap-2">
            <h3 class="text-xs font-medium text-base-content/60">{variant}</h3>
            <div :for={{kind, class} <- alerts} role="alert" class={["alert", class]}>
              <span><span class="font-semibold">{kind}</span>: alert text</span>
            </div>
          </div>
        </div>
      </.section>

      <.section title="Flash, modal, slide-over">
        <div class="flex flex-wrap gap-2">
          <.button
            :for={kind <- ~w(info warn error)}
            type="button"
            color={:white}
            phx-click="flash"
            phx-value-kind={kind}
          >
            Flash {kind}
          </.button>
          <.button type="button" phx-click={show_modal("gallery-modal")}>Open modal</.button>
          <.button type="button" phx-click={show_slideover("gallery-slideover")}>
            Open slide-over
          </.button>
        </div>

        <div class="mt-4 flex flex-wrap gap-2">
          <.button
            :for={kind <- ["modal", "slideover"]}
            id={"gallery-server-#{kind}-open"}
            type="button"
            phx-click="open_server_dialog"
            phx-value-kind={kind}
            variant="outline"
          >
            Mount {kind} from server
          </.button>
          <span id="gallery-dialog-cancellations" class="self-center text-sm text-base-content/60">
            Dialog cancellations: {@dialog_cancellations}
          </span>
        </div>
        <.modal
          :if={@server_dialog == "modal"}
          id="gallery-server-modal"
          show
          on_cancel={JS.push("close_server_dialog")}
        >
          <:title>Server-mounted modal</:title>
          <p class="py-4">Cancel or press Escape to return focus to the opener.</p>
          <:cancel>Cancel</:cancel>
        </.modal>
        <.slideover
          :if={@server_dialog == "slideover"}
          id="gallery-server-slideover"
          show
          on_cancel={JS.push("close_server_dialog")}
        >
          <:title>Server-mounted slide-over</:title>
          <p>Cancel, click the backdrop, or press Escape to return focus to the opener.</p>
          <:cancel>Cancel</:cancel>
        </.slideover>

        <.modal id="gallery-modal" on_confirm={hide_modal("gallery-modal")}>
          <:title>Modal title</:title>
          <:subtitle>Modal subtitle</:subtitle>
          <p class="py-4 text-sm">Modal body text.</p>
          <:confirm>Confirm</:confirm>
          <:cancel>Cancel</:cancel>
        </.modal>

        <.slideover id="gallery-slideover">
          <:title>Slide-over title</:title>
          <:subtitle>Slide-over subtitle</:subtitle>
          <.simple_form
            id="gallery-slideover-form"
            for={@form}
            phx-change="noop"
            phx-submit="slideover_save"
          >
            <.input field={@form[:name]} label="Name" />
            <.input field={@form[:notes]} type="textarea" label="Notes" />
          </.simple_form>
          <:cancel>Cancel</:cancel>
          <:confirm type="submit" form="gallery-slideover-form">Save</:confirm>
        </.slideover>
      </.section>
    </div>
    """
  end
end
