defmodule BikeBrigadeWeb.CoreComponents do
  use Phoenix.Component
  alias Phoenix.LiveView.JS

  alias BikeBrigade.LocalizedDateTime
  alias BikeBrigadeWeb.Components.{Icons, RiderSelectionComponent, UserSelectionComponent}

  alias BikeBrigade.Locations.Location

  # TODO get rid of livehelpers?
  import BikeBrigadeWeb.LiveHelpers, only: [lat: 1, lng: 1]

  defguardp is_clickable(rest)
            when is_map_key(rest, :href) or is_map_key(rest, :patch) or
                   is_map_key(rest, :navigate) or is_map_key(rest, :"phx-click")

  @doc """
  Renders button

  ## Examples

      <.button patch={~p"/campaigns/new"} class="ml-2">
      <.button type="submit" phx-click={hide_scheduling()} color={:secondary} class="ml-3">
  """
  attr :type, :string, default: nil

  attr :variant, :any,
    default: nil,
    doc: "primary, secondary, neutral, success, warning, error, info, outline, ghost or link"

  attr :size, :any, default: :medium

  attr :color, :atom,
    default: :primary,
    values: [:primary, :secondary, :white, :green, :red, :lightred, :clear, :black, :disabled]

  attr :rounded, :atom, default: :normal, values: [:none, :small, :normal, :medium, :full]
  attr :class, :any, default: nil

  attr :rest, :global,
    include: ~w(href patch navigate disabled replace method target rel download name value form)

  slot :inner_block, required: true

  def button(assigns) do
    link = Enum.any?([:href, :patch, :navigate], &assigns.rest[&1])
    # A :disabled link (e.g. "Completed" on a past campaign) still navigates, styled as muted
    disabled_link = link && assigns.color == :disabled && !assigns.variant

    variant =
      cond do
        assigns.variant -> to_string(assigns.variant)
        disabled_link -> "soft"
        true -> button_color(assigns.color)
      end

    disabled = assigns.rest[:disabled] || (assigns.color == :disabled && !disabled_link)

    assigns =
      assigns
      |> assign(:link, link)
      |> assign(:disabled, disabled)
      |> assign(:classes, [
        "btn",
        button_variant(variant),
        button_size(assigns.size),
        button_rounded(assigns.rounded),
        disabled && "btn-disabled",
        assigns.class
      ])

    ~H"""
    <.link :if={@link && !@disabled} class={@classes} {@rest}>
      {render_slot(@inner_block)}
    </.link>
    <button
      :if={!@link || @disabled}
      type={@type || if(@rest[:"phx-click"], do: "button", else: "submit")}
      class={@classes}
      {Map.drop(@rest, [:href, :patch, :navigate, :replace, :method, :target, :rel, :download])}
      disabled={@disabled}
    >
      {render_slot(@inner_block)}
    </button>
    """
  end

  defp button_size(size) do
    case to_string(size) do
      "xxsmall" -> "btn-xs p-0"
      size when size in ["xsmall", "xs"] -> "btn-xs"
      size when size in ["small", "sm"] -> "btn-sm"
      size when size in ["medium", "md"] -> "btn-md"
      size when size in ["large", "lg"] -> "btn-lg"
      size when size in ["xlarge", "xl"] -> "btn-xl"
    end
  end

  defp button_color(color) do
    case color do
      :primary -> "primary"
      :secondary -> "secondary"
      :white -> "soft"
      :green -> "success"
      :red -> "error"
      :lightred -> "error-outline"
      :clear -> "ghost"
      :black -> "neutral"
      :disabled -> "neutral"
    end
  end

  defp button_variant(variant) do
    case variant do
      "primary" -> "btn-primary"
      "secondary" -> "btn-secondary"
      "accent" -> "btn-accent"
      "neutral" -> "btn-neutral"
      "success" -> "btn-success"
      "warning" -> "btn-warning"
      "error" -> "btn-error"
      "info" -> "btn-info"
      "outline" -> "btn-outline"
      "ghost" -> "btn-ghost"
      "link" -> "btn-link"
      "soft" -> "btn-soft"
      "error-outline" -> "btn-error btn-outline"
      "error-soft" -> "btn-error btn-soft"
    end
  end

  defp button_rounded(rounded) do
    case rounded do
      :none -> "rounded-none"
      :small -> "rounded-xs"
      :normal -> nil
      :medium -> "rounded-md"
      :full -> "rounded-full"
    end
  end

  @doc """
  Renders content clamped to `max_height`, with a "Show More" toggle when it overflows.

  ## Examples

      <.collapsible id="campaign-details">{@campaign.details}</.collapsible>
  """
  attr :id, :string, required: true
  attr :max_height, :string, default: "max-h-20", values: ["max-h-20", "max-h-24"]
  attr :class, :string, default: nil
  slot :inner_block, required: true

  def collapsible(assigns) do
    ~H"""
    <div id={@id} phx-hook="Collapsible" data-collapsed-class={@max_height} class="relative">
      <div data-collapsible-content class={["overflow-hidden", @max_height, @class]}>
        {render_slot(@inner_block)}
      </div>
      <div
        data-collapsible-controls
        class="hidden absolute inset-x-0 bottom-0 p-1.5 text-center bg-base-100/90"
      >
        <button
          data-collapsible-toggle
          type="button"
          class="btn btn-outline btn-xs"
        >
          Show More...
        </button>
      </div>
    </div>
    """
  end

  @doc ~S"""
  Renders date.

  ## Examples

      <.date date={@date} />
      <.date date={@date} navigate={~p"/campaigns/#{@campaign}"}/>

  """
  attr :date, Date, required: true
  attr :class, :string, default: ""
  attr :rest, :global, include: ~w(href patch navigate)

  def date(%{rest: rest} = assigns) when is_clickable(rest) do
    ~H"""
    <.link
      class={"inline-flex border border-base-content/20 rounded-sm hover:bg-primary/10 #{@class}"}
      {@rest}
    >
      <.date_inner date={@date} />
    </.link>
    """
  end

  def date(assigns) do
    ~H"""
    <div class={"inline-flex border border-base-content/20 rounded-sm #{@class}"} {@rest}>
      <.date_inner date={@date} />
    </div>
    """
  end

  defp date_inner(assigns) do
    assigns = assign(assigns, :today, LocalizedDateTime.today())

    ~H"""
    <time datetime={@date} class="inline-flex items-center p-1 text-center">
      <span class="mr-1 text-sm font-semibold text-base-content/60">
        {Calendar.strftime(@date, "%a")}
      </span>
      <span class="mr-1 text-sm font-bold text-base-content/70">
        {Calendar.strftime(@date, "%d")}
      </span>
      <span class="text-sm font-semibold">
        {Calendar.strftime(@date, "%b")}
      </span>
      <Icons.circle :if={@date == @today} class="w-2 h-2 ml-1 text-primary" />
      <span :if={@date.year != @today.year} class="ml-1 text-sm font-semibold">
        {Calendar.strftime(@date, "%y")}
      </span>
    </time>
    """
  end

  @doc """
  Renders flash notices.

  ## Examples

      <.flash kind={:info} flash={@flash} />
      <.flash id="welcome" kind={:info}>Welcome Back!</.flash>
  """
  attr :id, :string, doc: "the optional id of flash container, defaults to flash-<kind>"
  attr :flash, :map, default: %{}, doc: "the map of flash messages to display"
  attr :title, :string, default: nil
  attr :rest, :global
  attr :kind, :atom, doc: "one of :info, :warn, :error used for styling and flash lookup"
  attr :class, :any, default: nil
  attr :autoshow, :boolean, default: true, doc: "wether to auto show the flash on mount"
  attr :close, :boolean, default: true, doc: "whether the flash can be closed"

  attr :dismiss_after, :integer,
    default: 5_000,
    doc: "milliseconds before dismissal; 0 disables it"

  slot :inner_block, doc: "the optional inner block that renders the flash message"

  def flash(assigns) do
    assigns = assign_new(assigns, :id, fn -> "flash-#{assigns.kind}" end)

    ~H"""
    <div
      :if={msg = render_slot(@inner_block) || Phoenix.Flash.get(@flash, @kind)}
      id={@id}
      role="alert"
      phx-hook={@autoshow && @close && "Flash"}
      data-dismiss-after={@dismiss_after}
      data-show={show("##{@id}")}
      phx-mounted={@autoshow && show("##{@id}")}
      phx-click={JS.push("lv:clear-flash", value: %{key: @kind}) |> hide("##{@id}")}
      class={
        [
          "alert alert-soft fixed bottom-4 inset-x-4 z-50 w-auto shadow-lg md:bottom-auto md:inset-x-auto md:top-4 md:right-4 md:w-96",
          !@autoshow && "hidden",
          # :info is what we use for confirmations ("Success!"), so it's green
          @kind == :info && "alert-success",
          @kind == :warn && "alert-warning",
          @kind == :error && "alert-error",
          @class
        ]
      }
      {@rest}
    >
      <Heroicons.check_circle :if={@kind == :info} solid class="size-5 shrink-0" aria-hidden="true" />
      <Heroicons.exclamation_triangle
        :if={@kind == :warn}
        solid
        class="size-5 shrink-0"
        aria-hidden="true"
      />
      <Heroicons.exclamation_circle
        :if={@kind == :error}
        solid
        class="size-5 shrink-0"
        aria-hidden="true"
      />
      <div>
        <p :if={@title} class="font-semibold">{@title}</p>
        <p class="text-sm">{msg}</p>
      </div>
      <button
        :if={@close}
        type="button"
        class="btn btn-ghost btn-sm btn-square"
        aria-label="Close"
      >
        <Heroicons.x_mark solid class="size-5" />
      </button>
    </div>
    """
  end

  @doc "Renders flash messages and LiveView connection status in a stack of toasts."
  attr :flash, :map, required: true
  attr :id, :string, default: "flash-group"

  def flash_group(assigns) do
    ~H"""
    <div
      id={@id}
      class="toast toast-bottom max-md:inset-x-4 max-md:w-auto md:toast-top md:toast-end z-50"
      aria-live="polite"
    >
      <.flash
        :for={{kind, title} <- [info: "Success!", warn: "Warning!", error: "Error!"]}
        id={"#{@id}-#{kind}"}
        kind={kind}
        title={title}
        flash={@flash}
        class="static! w-full! max-w-96"
      />
      <.flash
        id={"#{@id}-client-error"}
        kind={:error}
        title="Connection lost"
        autoshow={false}
        close={false}
        class="static! w-full! max-w-96"
        phx-disconnected={show(".phx-client-error ##{@id}-client-error")}
        phx-connected={hide("##{@id}-client-error")}
      >
        Attempting to reconnect…
      </.flash>
      <.flash
        id={"#{@id}-server-error"}
        kind={:error}
        title="Server connection lost"
        autoshow={false}
        close={false}
        class="static! w-full! max-w-96"
        phx-disconnected={show(".phx-server-error ##{@id}-server-error")}
        phx-connected={hide("##{@id}-server-error")}
      >
        Attempting to reconnect…
      </.flash>
    </div>
    """
  end

  @doc """
  Renders a button for filtering

  ## Examples
      <.filter_button
        phx-click={JS.push("filter_riders", value: %{capacity: :all})}
        selected={@riders_query[:capacity] == "all"}
      >
  """

  attr :selected, :boolean, default: false
  attr :class, :string, default: nil
  attr :rest, :global
  slot :inner_block

  def filter_button(assigns) do
    ~H"""
    <button
      type="button"
      aria-pressed={to_string(@selected)}
      class={[
        "btn btn-xs rounded-full",
        if(@selected, do: "btn-primary", else: "btn-outline"),
        @class
      ]}
      {@rest}
    >
      <div class="text-xs leading-relaxed text-center">
        {render_slot(@inner_block)}
      </div>
    </button>
    """
  end

  @doc """
  Renders a header with title.
  """
  attr :class, :string, default: nil
  attr :small, :boolean, default: false
  slot :inner_block, required: true
  slot :subtitle
  slot :actions

  def header(assigns) do
    ~H"""
    <header class={[@actions != [] && "sm:flex sm:items-center", @class]}>
      <div class="sm:flex-auto">
        <h1 class={["font-semibold text-base-content", if(@small, do: "text-lg", else: "text-xl")]}>
          {render_slot(@inner_block)}
        </h1>
        <p :if={@subtitle != []} class="mt-2 text-sm text-base-content/80">
          {render_slot(@subtitle)}
        </p>
      </div>
      <div class="mt-4 sm:mt-0 sm:ml-16 sm:flex-none">{render_slot(@actions)}</div>
    </header>
    """
  end

  @doc """
  Renders an input with label and error messages.
  A `%Phoenix.HTML.Form{}` and field name may be passed to the input
  to build input names and error messages, or all the attributes and
  errors may be passed explicitly.
  ## Examples
      <.input field={{f, :email}} type="email" />
      <.input name="my-input" errors={["oh no!"]} />
  """
  attr :id, :any, default: nil
  attr :name, :any, default: nil
  attr :label, :string, default: nil
  attr :help_text, :string, default: nil

  attr :type, :string,
    default: "text",
    values:
      ~w(checkbox color date datetime-local email file hidden month number password range radio search select tel text textarea time url week)

  attr :value, :any, default: nil
  attr :field, :any, default: nil
  attr :errors, :list, default: []
  attr :checked, :boolean
  attr :prompt, :string, default: nil
  attr :options, :list, default: []
  attr :multiple, :boolean, default: false
  attr :class, :any, default: nil
  attr :error_class, :any, default: nil
  attr :extra_class, :any, default: nil, doc: "deprecated alias for class"

  attr :rest, :global,
    include:
      ~w(accept autocomplete checked disabled form max maxlength min minlength multiple pattern placeholder readonly required size step rows cols capture)

  slot :inner_block

  def input(%{field: %Phoenix.HTML.FormField{} = field} = assigns) do
    errors = if Phoenix.Component.used_input?(field), do: field.errors, else: []

    assigns
    |> assign(
      field: nil,
      errors: Enum.map(errors, &translate_error(&1)),
      id: assigns.id || field.id,
      name: assigns.name || if(assigns.multiple, do: field.name <> "[]", else: field.name),
      value: if(is_nil(assigns.value), do: field.value, else: assigns.value)
    )
    |> input()
  end

  def input(%{type: "hidden"} = assigns) do
    ~H"""
    <input
      type="hidden"
      id={@id}
      name={@name}
      value={Phoenix.HTML.Form.normalize_value("hidden", @value)}
      {@rest}
    />
    """
  end

  def input(assigns) do
    id = assigns.id || assigns.name

    describedby =
      Enum.reject(
        [
          assigns.rest[:"aria-describedby"],
          assigns.help_text && id && "#{id}-help",
          assigns.errors != [] && id && "#{id}-errors"
        ],
        &(&1 in [nil, false, ""])
      )
      |> Enum.join(" ")

    assigns =
      assigns
      |> assign(:id, id)
      |> assign(:rest, Map.delete(assigns.rest, :"aria-describedby"))
      |> assign_new(:checked, fn ->
        assigns.type == "checkbox" && Phoenix.HTML.Form.normalize_value("checkbox", assigns.value)
      end)
      |> assign(:describedby, if(describedby == "", do: nil, else: describedby))
      |> assign(:control_class, [
        input_class(assigns.type),
        assigns.errors != [] && input_error_class(assigns.type),
        assigns.errors != [] && assigns.error_class,
        assigns.extra_class,
        assigns.class
      ])

    ~H"""
    <fieldset class="fieldset min-w-0">
      <legend :if={@label && @type != "checkbox"} class="fieldset-legend pb-1">
        <label for={@id}>{@label}</label>
      </legend>
      <label :if={@type == "checkbox"} class="label cursor-pointer gap-2 text-sm text-base-content">
        <input type="hidden" name={@name} value="false" {Map.take(@rest, [:disabled, :form])} />
        <input
          type="checkbox"
          id={@id}
          name={@name}
          value="true"
          checked={@checked}
          class={@control_class}
          aria-invalid={@errors != [] && "true"}
          aria-describedby={@describedby}
          {@rest}
        />
        {@label}
      </label>
      <select
        :if={@type == "select"}
        id={@id}
        name={@name}
        multiple={@multiple}
        aria-label={@label}
        aria-invalid={@errors != [] && "true"}
        aria-describedby={@describedby}
        class={@control_class}
        {@rest}
      >
        <option :if={@prompt} value="">{@prompt}</option>
        {Phoenix.HTML.Form.options_for_select(@options, @value)}
      </select>
      <textarea
        :if={@type == "textarea"}
        id={@id}
        name={@name}
        aria-label={@label}
        aria-invalid={@errors != [] && "true"}
        aria-describedby={@describedby}
        class={@control_class}
        {@rest}
      ><%= Phoenix.HTML.Form.normalize_value("textarea", @value) %></textarea>
      <input
        :if={@type not in ["checkbox", "select", "textarea"]}
        type={@type}
        id={@id}
        name={@name}
        value={@type != "file" && input_value(@type, @value)}
        aria-label={@label}
        aria-invalid={@errors != [] && "true"}
        aria-describedby={@describedby}
        class={@control_class}
        {@rest}
      />
      <p
        :if={@help_text}
        id={@id && "#{@id}-help"}
        class={["text-sm text-base-content/60", @type == "checkbox" && "pl-7"]}
      >
        {@help_text}
      </p>
      <div :if={@errors != []} id={@id && "#{@id}-errors"}>
        <.error :for={msg <- @errors}>{msg}</.error>
      </div>
    </fieldset>
    """
  end

  defp input_value("time", %Time{} = value), do: value |> Time.to_string() |> String.slice(0, 5)
  defp input_value(type, value), do: Phoenix.HTML.Form.normalize_value(type, value)

  defp input_class("checkbox"), do: "checkbox checkbox-sm checkbox-primary"
  defp input_class("radio"), do: "radio radio-sm radio-primary"
  defp input_class("select"), do: "select w-full"
  defp input_class("textarea"), do: "textarea min-h-24 w-full"
  defp input_class("file"), do: "file-input w-full"
  defp input_class("range"), do: "range range-primary w-full"
  defp input_class("time"), do: "input w-full min-w-36"
  defp input_class(_), do: "input w-full"

  defp input_error_class("checkbox"), do: "checkbox-error"
  defp input_error_class("radio"), do: "radio-error"
  defp input_error_class("select"), do: "select-error"
  defp input_error_class("textarea"), do: "textarea-error"
  defp input_error_class("file"), do: "file-input-error"
  defp input_error_class("range"), do: "range-error"
  defp input_error_class(_), do: "input-error"

  attr :enabled, :boolean, required: true
  attr :label, :string, default: nil
  attr :id, :string, default: nil
  attr :name, :string, default: nil
  attr :rest, :global, include: ~w(disabled form value)

  def toggle(assigns) do
    ~H"""
    <label class="label cursor-pointer gap-3 text-base-content">
      <input
        :if={@name}
        type="hidden"
        name={@name}
        value="false"
        {Map.take(@rest, [:disabled, :form])}
      />
      <input
        type="checkbox"
        role="switch"
        id={@id}
        name={@name}
        value="true"
        checked={@enabled}
        class="toggle toggle-primary"
        aria-checked={to_string(@enabled)}
        {@rest}
      />
      <span :if={@label}>{@label}</span>
    </label>
    """
  end

  attr :id, :any, default: nil
  attr :name, :any, default: nil
  attr :value, :any, default: nil
  attr :label, :string, default: nil
  attr :help_text, :string, default: nil
  attr :field, :any, default: nil
  attr :errors, :list, default: []
  attr :rest, :global, include: ~w(disabled form required)

  slot :radio do
    attr :label, :string
    attr :value, :any
  end

  def radio_group(%{field: %Phoenix.HTML.FormField{} = field} = assigns) do
    errors = if Phoenix.Component.used_input?(field), do: field.errors, else: []

    assigns
    |> assign(
      field: nil,
      id: assigns.id || field.id,
      name: assigns.name || field.name,
      value: if(is_nil(assigns.value), do: field.value, else: assigns.value),
      errors: Enum.map(errors, &translate_error(&1))
    )
    |> radio_group()
  end

  def radio_group(assigns) do
    assigns = assign(assigns, :id, assigns.id || assigns.name)

    ~H"""
    <fieldset class="fieldset" aria-describedby={@id && "#{@id}-details"}>
      <legend :if={@label} class="fieldset-legend">{@label}</legend>
      <div class="flex flex-col gap-4 sm:flex-row sm:flex-wrap sm:gap-10">
        <label
          :for={{radio, i} <- Enum.with_index(@radio)}
          class="label cursor-pointer text-base-content"
        >
          <input
            id={@id && "#{@id}_#{i}"}
            name={@name}
            type="radio"
            value={Phoenix.HTML.html_escape(radio[:value])}
            checked={input_equals?(@value, radio[:value])}
            aria-invalid={@errors != [] && "true"}
            class={["radio radio-sm radio-primary", @errors != [] && "radio-error"]}
            {@rest}
          />
          {radio[:label]}
        </label>
      </div>
      <div id={@id && "#{@id}-details"}>
        <p :if={@help_text} class="text-sm text-base-content/60">{@help_text}</p>
        <.error :for={msg <- @errors}>{msg}</.error>
      </div>
    </fieldset>
    """
  end

  attr :id, :any
  attr :name, :any
  attr :field, :any, doc: "a %Phoenix.HTML.FormField{} struct, for example: f[:email]"
  attr :label, :string, default: nil
  attr :help_text, :string, default: nil
  attr :multi, :boolean, default: false
  attr :selected_rider, :any, default: nil
  attr :rest, :global, include: ~w(selected_riders)

  def rider_select(%{field: %Phoenix.HTML.FormField{} = field} = assigns) do
    assigns
    |> assign(field: nil)
    |> assign_new(:name, fn ->
      name = field.name
      if assigns.multi, do: name <> "[]", else: name
    end)
    |> assign_new(:id, fn -> field.id end)
    |> rider_select()
  end

  def rider_select(assigns) do
    ~H"""
    <div>
      <.label for={@id}>{@label}</.label>

      <.live_component
        module={RiderSelectionComponent}
        id={@id}
        input_name={@name}
        selected_rider={@selected_rider}
        multi={@multi}
        {@rest}
      />
      <p :if={@help_text} class="mt-2 text-sm text-base-content/60">
        {@help_text}
      </p>
    </div>
    """
  end

  attr :id, :any
  attr :name, :any
  attr :field, :any, doc: "a %Phoenix.HTML.FormField{} struct, for example: f[:email]"
  attr :selected_user_id, :integer
  attr :label, :string, default: nil
  attr :help_text, :string, default: nil
  attr :rest, :global, include: ~w(multi)

  def user_select(%{field: %Phoenix.HTML.FormField{} = field} = assigns) do
    assigns =
      assigns
      |> assign_new(:name, fn -> field.name end)
      |> assign_new(:id, fn -> field.id end)
      |> assign_new(:selected_user_id, fn -> field.value end)

    ~H"""
    <div>
      <.label for={@id}>{@label}</.label>

      <.live_component
        module={UserSelectionComponent}
        id={@id}
        input_name={@name}
        selected_user_id={@selected_user_id}
        {@rest}
      />
      <p :if={@help_text} class="mt-2 text-sm text-base-content/60">
        {@help_text}
      </p>
    </div>
    """
  end

  @doc """
  Renders a label.
  """
  attr :for, :string, default: nil
  slot :inner_block, required: true

  def label(assigns) do
    ~H"""
    <label for={@for} class="fieldset-legend pb-1 text-xs text-base-content">
      {render_slot(@inner_block)}
    </label>
    """
  end

  @doc """
  Generates a generic error message.
  """
  attr :rest, :global
  slot :inner_block, required: true

  def error(assigns) do
    ~H"""
    <p class="flex items-start gap-2 mt-1 text-sm text-error" {@rest}>
      <Heroicons.exclamation_circle mini class="mt-0.5 h-5 w-5 flex-none fill-error" />
      {render_slot(@inner_block)}
    </p>
    """
  end

  @doc """
  Renders a location

  ## Examples

      <.location location={@location} />
  """

  attr :location, Location

  def location(assigns) do
    ~H"""
    <div class="inline-flex shrink-0 leading-normal">
      <Heroicons.map_pin mini aria-label="Location" class="w-4 h-4 mt-1 mr-1 text-base-content/60" />
      <div class="grid grid-cols-2 gap-y-0 gap-x-1">
        <div class="col-span-2">{@location.address}</div>
        <div :if={@location.unit} class="text-sm">
          <span class="font-bold">Unit:</span> {@location.unit}
        </div>
        <div :if={@location.buzzer} class="text-sm">
          <span class="font-bold">Buzz:</span> {@location.buzzer}
        </div>
      </div>
    </div>
    """
  end

  @doc """

  Renders a map.

  ## Examples

      <.map
        id="rider-map"
        coords={coords(@rider.location)}
        initial_layers={[rider_marker(@rider)]}
        class="w-full h-32 sm:h-40"
      />
  """
  attr :id, :string, required: true
  attr :class, :string, default: "h-full"
  attr :initial_layers, :list, default: []
  attr :coords, Geo.Point
  attr :lat, :float
  attr :lng, :float

  def map(assigns) do
    ~H"""
    <div :if={@coords} class={@class}>
      <div
        phx-hook="LeafletMap"
        id={@id}
        data-lat={lat(@coords)}
        data-lng={lng(@coords)}
        data-mapbox_access_token="pk.eyJ1IjoibXZleXRzbWFuIiwiYSI6ImNrYWN0eHV5eTBhMTMycXI4bnF1czl2ejgifQ.xGiR6ANmMCZCcfZ0x_Mn4g"
        data-initial_layers={Jason.encode!(@initial_layers)}
        class="h-full"
      >
      </div>
    </div>
    """
  end

  @doc """
  Renders a modal.
  ## Examples
      <.modal id="confirm-modal">
        Are you sure?
        <:confirm>OK</:confirm>
        <:cancel>Cancel</:cancel>
      </.modal>
  JS commands may be passed to the `:on_cancel` and `on_confirm` attributes
  for the caller to react to each button press, for example:
      <.modal id="confirm" on_confirm={JS.push("delete")} on_cancel={JS.navigate(~p"/posts")}>
        Are you sure you?
        <:confirm>OK</:confirm>
        <:cancel>Cancel</:cancel>
      </.modal>
  """
  attr :id, :string, required: true
  attr :show, :boolean, default: false
  attr :on_cancel, JS, default: %JS{}
  attr :on_confirm, JS, default: %JS{}

  slot :inner_block, required: true
  slot :title
  slot :subtitle
  slot :confirm
  slot :cancel

  def modal(assigns) do
    ~H"""
    <div
      id={@id}
      phx-mounted={@show && open_modal(JS.push_focus(to: ":focus"), @id)}
      phx-remove={hide_modal(@id)}
      class="modal hidden"
      role="dialog"
      aria-modal="true"
      aria-label={@title == [] && "Dialog"}
      aria-labelledby={@title != [] && "#{@id}-title"}
      aria-describedby={@subtitle != [] && "#{@id}-description"}
    >
      <div id={"#{@id}-bg"} class="fixed inset-0 bg-base-content/40" aria-hidden="true" />
      <.focus_wrap
        id={"#{@id}-container"}
        phx-window-keydown={hide_modal(@on_cancel, @id)}
        phx-key="escape"
        phx-click-away={hide_modal(@on_cancel, @id)}
        class="modal-box relative hidden w-[calc(100%-2rem)] max-w-3xl bg-base-100 p-6 md:p-10"
      >
        <button
          phx-click={hide_modal(@on_cancel, @id)}
          type="button"
          class="btn btn-ghost btn-sm btn-square absolute top-3 right-3"
          aria-label="Close"
        >
          <Heroicons.x_mark solid class="size-5" />
        </button>
        <div id={"#{@id}-content"} tabindex="-1" class="[&_header_h1]:pr-10">
          <header :if={@title != []} class="pr-8">
            <h2 id={"#{@id}-title"} class="text-lg font-semibold">{render_slot(@title)}</h2>
            <p
              :if={@subtitle != []}
              id={"#{@id}-description"}
              class="mt-2 text-sm text-base-content/70"
            >
              {render_slot(@subtitle)}
            </p>
          </header>
          {render_slot(@inner_block)}
          <div :if={@confirm != [] or @cancel != []} class="modal-action flex-wrap gap-3">
            <.button
              :for={cancel <- @cancel}
              variant="outline"
              phx-click={hide_modal(@on_cancel, @id)}
            >
              {render_slot(cancel)}
            </.button>
            <.button
              :for={confirm <- @confirm}
              id={"#{@id}-confirm"}
              phx-click={@on_confirm}
              phx-disable-with="Working…"
            >
              {render_slot(confirm)}
            </.button>
          </div>
        </div>
      </.focus_wrap>
    </div>
    """
  end

  @doc """
  Renders a simple form.
  ## Examples
      <.simple_form :let={f} for={:user} phx-change="validate" phx-submit="save">
        <.input field={{f, :email}} label="Email"/>
        <.input field={{f, :username}} label="Username" />
        <:actions>
          <.button>Save</.button>
        </:actions>
      </.simple_form>
  """
  attr :for, :any, default: nil, doc: "the datastructure for the form"
  attr :as, :any, default: nil, doc: "the server side parameter to collect all input under"

  attr :rest, :global,
    include: ~w(autocomplete name rel action enctype method novalidate target),
    doc: "the arbitrary HTML attributes to apply to the form tag"

  slot :inner_block, required: true
  slot :actions, doc: "the slot for form actions, such as a submit button"

  def simple_form(assigns) do
    ~H"""
    <.form :let={f} for={@for} as={@as} {@rest}>
      <div class="mt-4 space-y-4">
        {render_slot(@inner_block, f)}
        <div :for={action <- @actions} class="flex items-center justify-end gap-6 mt-2">
          {render_slot(action, f)}
        </div>
      </div>
    </.form>
    """
  end

  @doc """
    Renders a slideover.
  """

  attr :id, :string, required: true
  attr :show, :boolean, default: false
  attr :wide, :boolean, default: false
  attr :on_cancel, JS, default: %JS{}
  attr :on_confirm, JS, default: %JS{}

  slot :inner_block, required: true
  slot :title
  slot :subtitle

  slot :confirm do
    attr :form, :string
    attr :type, :string
    attr :"phx-disable-with", :string
  end

  slot :cancel
  slot :extra_actions

  def slideover(assigns) do
    ~H"""
    <div
      id={@id}
      phx-mounted={@show && open_slideover(JS.push_focus(to: ":focus"), @id)}
      phx-remove={hide_slideover(@id)}
      phx-hook="SlideoverFocus"
      class="drawer drawer-end fixed inset-0 z-50 hidden"
      role="dialog"
      aria-modal="true"
      aria-label={@title == [] && "Panel"}
      aria-labelledby={@title != [] && "#{@id}-title"}
      aria-describedby={@subtitle != [] && "#{@id}-description"}
    >
      <input
        id={"#{@id}-toggle"}
        type="checkbox"
        class="drawer-toggle"
        tabindex="-1"
        aria-hidden="true"
      />
      <div class="drawer-side h-full">
        <div
          id={"#{@id}-bg"}
          class="drawer-overlay"
          aria-hidden="true"
        />
        <.focus_wrap
          id={"#{@id}-container"}
          phx-window-keydown={hide_slideover(@on_cancel, @id)}
          phx-key="escape"
          phx-click-away={hide_slideover(@on_cancel, @id)}
          class={[
            "relative flex h-full w-[calc(100vw-2rem)] flex-col overflow-y-auto bg-base-100 shadow-xl focus:outline-none",
            if(@wide, do: "max-w-4xl", else: "max-w-2xl")
          ]}
        >
          <div id={"#{@id}-content"} class="flex-1" tabindex="-1">
            <div class="flex items-start justify-between gap-3 bg-base-200 px-4 py-6 sm:px-6">
              <header :if={@title != []}>
                <h2 id={"#{@id}-title"} class="text-lg font-semibold">{render_slot(@title)}</h2>
                <p
                  :if={@subtitle != []}
                  id={"#{@id}-description"}
                  class="mt-1 text-sm text-base-content/70"
                >
                  {render_slot(@subtitle)}
                </p>
              </header>
              <button
                phx-click={hide_slideover(@on_cancel, @id)}
                type="button"
                class="btn btn-ghost btn-sm btn-square ml-auto"
                aria-label="Close panel"
              >
                <Heroicons.x_mark mini class="size-6" />
              </button>
            </div>
            <div id={"#{@id}-body"} class="p-4 sm:p-6">{render_slot(@inner_block)}</div>
          </div>
          <div
            :if={@confirm != [] or @cancel != [] or @extra_actions != []}
            class="sticky bottom-0 flex flex-wrap items-center justify-end gap-3 border-t border-base-300 bg-base-100 px-4 py-5 sm:px-6"
          >
            <div :if={@extra_actions != []} class="mr-auto">{render_slot(@extra_actions)}</div>
            <.button
              :for={cancel <- @cancel}
              phx-click={hide_slideover(@on_cancel, @id)}
              variant="outline"
            >
              {render_slot(cancel)}
            </.button>
            <.button
              :for={confirm <- @confirm}
              id={"#{@id}-confirm"}
              phx-click={@on_confirm}
              {Map.take(confirm, [:form, :type, :"phx-disable-with"])}
            >
              {render_slot(confirm)}
            </.button>
          </div>
        </.focus_wrap>
      </div>
    </div>
    """
  end

  @doc """
  Renders a link used for sorting (with the correct icon)

  ## Examples
      <.sort_link
        phx-click="sort"
        current_field={:program_lead}
        default_order={:asc}
        sort_field={@sort_field}
        sort_order={@sort_order}
        class="pl-2"
      />
  """
  # TODO: these attributes could use better names
  attr :current_field, :atom, required: true
  attr :default_order, :atom, values: [:asc, :desc], default: :asc
  attr :sort_field, :atom, required: true
  attr :sort_order, :atom, values: [:asc, :desc], required: true
  attr :rest, :global

  def sort_link(assigns) do
    selected = assigns.sort_field == assigns.current_field

    assigns =
      assigns
      |> assign(
        :order,
        if(selected, do: next_sort_order(assigns.sort_order), else: assigns.default_order)
      )
      |> assign(:icon_class, [
        "w-5 h-5 hover:text-base-content/80",
        if(selected, do: "text-base-content/60", else: "text-base-content/30")
      ])

    ~H"""
    <button
      type="button"
      aria-label={"Sort by #{Phoenix.Naming.humanize(@current_field)} #{@order}"}
      phx-value-field={@current_field}
      phx-value-order={@order}
      {@rest}
    >
      <%= if @order == :asc do %>
        <Heroicons.bars_arrow_up mini class={@icon_class} />
      <% else %>
        <Heroicons.bars_arrow_down mini class={@icon_class} />
      <% end %>
    </button>
    """
  end

  defp next_sort_order(:asc), do: :desc
  defp next_sort_order(:desc), do: :asc

  @doc ~S"""
  Renders a table with generic styling.

  ## Examples

      <.table id="users" rows={@users}>
        <:col :let={user} label="id"><%= user.id %></:col>
        <:col :let={user} label="username"><%= user.username %></:col>
      </.table>

  Stream row IDs come from the stream itself; use `stream_configure/3` to customize them.
  A `row_id` callback applies only to list rows.

  For selectable streams, pass `row_count` and re-insert each affected record with
  `stream_insert/3` whenever `checkboxes_selected` changes. The owning LiveView must
  do this alongside the assign update: a function component cannot re-insert records
  into its caller's socket, and unchanged stream rows are not sent to the client.

  Below the `sm` breakpoint (640px) each row renders as a card: the first column is
  the card title, the other columns are label/value pairs using each `:col`'s `label`
  (`show_at`/`unstack_at` are ignored, so every column shows), and actions sit in a
  row at the bottom. The header turns into a bar with "Select all" and a chip for each
  sortable column. It is the same markup restyled with `max-sm:` utilities, so
  streams, checkboxes and `row_click` work unchanged.

  `row_click` is a pointer convenience. Supply an equivalent named link or button in
  an `:action` slot for keyboard users. Action cells have no row click binding, so a
  button there dispatches its event once.
  """
  attr :id, :string, required: true
  attr :rows, :any, required: true
  attr :row_id, :any, default: nil
  attr :row_click, :any, default: nil
  attr :row_item, :any, default: &Function.identity/1
  attr :row_count, :integer, default: nil, doc: "total selectable rows when using streams"

  attr :row_class, :string,
    default: "",
    doc: "optional css class to apply to each row, also useful for getting elements in tests."

  attr :checkboxes, :string, default: nil, doc: "form to use for checkboxes"
  attr :checkboxes_selected, MapSet, default: MapSet.new()

  attr :sort_click, JS
  attr :sort_field, :atom
  attr :sort_order, :atom, values: [:asc, :desc]

  slot :col, required: true do
    attr :show_at, :atom, values: [:small, :medium, :large, :xlarge]
    attr :unstack_at, :atom, values: [:small, :medium, :large, :xlarge]
    attr :label, :string

    attr :sortable_field, :atom
    attr :default_order, :atom, values: [:asc, :desc]
  end

  slot :action, doc: "the slot for showing user actions in the last table column"
  slot :bulk_action, doc: "the slot for showing bulk user actions at the top of the table"
  slot :footer, doc: "table footer"

  def table(assigns) do
    stream? = match?(%Phoenix.LiveView.LiveStream{}, assigns.rows)

    if stream? && assigns.checkboxes && is_nil(assigns.row_count) do
      raise ArgumentError, "table row_count is required for selectable stream tables"
    end

    assigns =
      assigns
      |> assign(:num_checked, Enum.count(assigns.checkboxes_selected))
      |> assign(:stream?, stream?)
      |> assign(
        :num_rows,
        assigns.row_count ||
          if(stream?, do: length(assigns.rows.inserts), else: length(assigns.rows))
      )
      |> assign(
        :row_id,
        if(stream?,
          do: fn {id, _record} -> id end,
          else: assigns.row_id || fn row -> "#{assigns.id}-#{table_key(row)}" end
        )
      )
      |> assign(:first_sortable, Enum.find_index(assigns.col, & &1[:sortable_field]))
      |> assign(
        :phone_header?,
        !!assigns.checkboxes or Enum.any?(assigns.col, & &1[:sortable_field])
      )

    ~H"""
    <div id={@id} class="flex flex-col mt-8">
      <div class="-mx-4 -my-2 overflow-x-auto sm:-mx-6 lg:-mx-8 max-sm:mx-0 max-sm:overflow-x-visible">
        <div class="inline-block min-w-full py-2 align-middle md:px-6 lg:px-8 max-sm:block">
          <div class="relative overflow-hidden shadow-sm ring-1 ring-base-content/10 md:rounded-lg max-sm:overflow-visible max-sm:shadow-none max-sm:ring-0">
            <div
              :if={@num_checked > 0 && @bulk_action != []}
              class="flex flex-wrap items-center gap-3 bg-base-200 px-4 py-3 max-sm:mb-3 max-sm:rounded-box"
              role="toolbar"
              aria-label="Bulk actions"
            >
              <span :for={bulk_action <- @bulk_action}>
                {render_slot(bulk_action)}
              </span>
            </div>
            <table class="table w-full max-sm:block">
              <thead class={[
                "bg-base-200",
                if(@phone_header?, do: "max-sm:block max-sm:bg-transparent", else: "max-sm:hidden")
              ]}>
                <tr class="max-sm:flex max-sm:flex-wrap max-sm:items-center max-sm:gap-2 max-sm:border-0 max-sm:pb-3 max-sm:*:border-0">
                  <th
                    :if={@checkboxes}
                    scope="col"
                    class="relative w-12 px-4 sm:w-16 sm:px-8 max-sm:basis-full max-sm:p-0"
                  >
                    <input
                      type="hidden"
                      name={Phoenix.HTML.Form.input_name(@checkboxes, "all")}
                      value="false"
                      form={@checkboxes}
                    />
                    <label class="contents">
                      <input
                        type="checkbox"
                        id={Phoenix.HTML.Form.input_id(@checkboxes, "all")}
                        name={Phoenix.HTML.Form.input_name(@checkboxes, "all")}
                        value="true"
                        form={@checkboxes}
                        phx-hook="CheckboxAll"
                        data-num-checked={@num_checked}
                        data-num-rows={@num_rows}
                        aria-label="Select all rows"
                        class="checkbox checkbox-primary checkbox-sm"
                      />
                      <span
                        class="hidden pl-2 text-sm font-medium text-base-content max-sm:inline"
                        aria-hidden="true"
                      >
                        Select all
                      </span>
                    </label>
                  </th>
                  <th
                    :for={{col, i} <- Enum.with_index(@col)}
                    scope="col"
                    aria-sort={
                      col[:sortable_field] && col[:sortable_field] == @sort_field &&
                        if(@sort_order == :asc, do: "ascending", else: "descending")
                    }
                    class={[
                      "py-3.5 text-left text-sm font-semibold text-base-content",
                      if(i == 0, do: "pl-4 pr-3 sm:pl-6", else: "px-3"),
                      if(col[:show_at], do: "hidden " <> table_cell_at_size(col[:show_at])),
                      if(col[:unstack_at],
                        do: "hidden " <> table_cell_at_size(col[:unstack_at])
                      ),
                      if(col[:sortable_field],
                        do: "max-sm:flex max-sm:items-center max-sm:gap-2 max-sm:p-0",
                        else: "max-sm:hidden"
                      )
                    ]}
                  >
                    <span
                      :if={i == @first_sortable}
                      class="hidden text-xs font-medium text-base-content/60 max-sm:inline"
                      aria-hidden="true"
                    >
                      Sort
                    </span>
                    <div class="inline-flex items-center gap-1 max-sm:rounded-field max-sm:border max-sm:border-base-300 max-sm:bg-base-100 max-sm:py-0.5 max-sm:pr-1 max-sm:pl-2 max-sm:text-xs">
                      {col[:label]}
                      <.sort_link
                        :if={col[:sortable_field]}
                        phx-click={@sort_click}
                        data-test-id={"sort_#{col[:sortable_field]}"}
                        current_field={col[:sortable_field]}
                        default_order={col[:default_order]}
                        sort_field={@sort_field}
                        sort_order={@sort_order}
                      />
                    </div>
                  </th>
                  <th
                    :if={@action != []}
                    scope="col"
                    class="relative py-3.5 pl-3 pr-4 sm:pr-6 max-sm:hidden"
                  >
                    <span class="sr-only">Actions</span>
                  </th>
                </tr>
              </thead>
              <tbody
                id={"#{@id}-rows"}
                phx-update={@stream? && "stream"}
                class="bg-base-100 max-sm:flex max-sm:flex-col max-sm:gap-3 max-sm:bg-transparent"
              >
                <tr
                  :for={row <- @rows}
                  id={@row_id.(row)}
                  class={[
                    @row_class,
                    "max-sm:relative max-sm:flex max-sm:flex-col max-sm:gap-2 max-sm:rounded-box max-sm:border max-sm:border-base-300 max-sm:p-4 max-sm:*:border-b-0",
                    if(@checkboxes && MapSet.member?(@checkboxes_selected, table_record(row).id),
                      do: "bg-base-200 max-sm:border-primary",
                      else: "max-sm:bg-base-100"
                    ),
                    @row_click && "hover:bg-base-200"
                  ]}
                >
                  <td
                    :if={@checkboxes}
                    class="relative w-12 px-4 sm:w-16 sm:px-8 max-sm:absolute max-sm:top-2 max-sm:right-2 max-sm:w-auto max-sm:p-2"
                  >
                    <div
                      :if={MapSet.member?(@checkboxes_selected, table_record(row).id)}
                      class="absolute inset-y-0 left-0 w-0.5 bg-primary max-sm:hidden"
                    />
                    <input
                      type="hidden"
                      name={Phoenix.HTML.Form.input_name(@checkboxes, table_key(table_record(row)))}
                      value="false"
                      form={@checkboxes}
                    />
                    <input
                      type="checkbox"
                      id={Phoenix.HTML.Form.input_id(@checkboxes, table_key(table_record(row)))}
                      name={Phoenix.HTML.Form.input_name(@checkboxes, table_key(table_record(row)))}
                      value="true"
                      checked={MapSet.member?(@checkboxes_selected, table_record(row).id)}
                      form={@checkboxes}
                      class="checkbox checkbox-primary checkbox-sm"
                      aria-label={"Select row #{table_key(table_record(row))}"}
                    />
                  </td>
                  <td
                    :for={{col, i} <- Enum.with_index(@col)}
                    class={[
                      "py-4 text-sm text-base-content/60",
                      if(i == 0, do: "pl-4 pr-3 sm:pl-6 font-medium", else: "px-3"),
                      if(col[:show_at], do: "hidden " <> table_cell_at_size(col[:show_at])),
                      if(col[:unstack_at],
                        do: "hidden " <> table_cell_at_size(col[:unstack_at])
                      ),
                      "max-sm:flex max-sm:gap-3 max-sm:p-0",
                      if(i == 0,
                        do: "max-sm:text-base max-sm:font-semibold max-sm:text-base-content",
                        else: "max-sm:text-base-content/80"
                      ),
                      i == 0 && @checkboxes && "max-sm:pr-8"
                    ]}
                    phx-click={@row_click && @row_click.(row)}
                  >
                    <span
                      :if={i > 0 && col[:label]}
                      class="hidden w-28 shrink-0 font-medium text-base-content/60 max-sm:block"
                    >
                      {col[:label]}
                    </span>
                    <div class="contents max-sm:block max-sm:min-w-0 max-sm:flex-1 max-sm:wrap-anywhere">
                      {render_slot(col, @row_item.(row))}
                    </div>
                    <dl :if={i == 0} class="max-sm:hidden">
                      <div
                        :for={col <- Enum.drop(@col, 1)}
                        :if={col[:unstack_at]}
                        class={hidden_at_size(col[:unstack_at])}
                      >
                        <dt class="sr-only">
                          {col[:label]}
                        </dt>
                        <dd class="mt-1 text-base-content/80 truncate">
                          {render_slot(col, @row_item.(row))}
                        </dd>
                      </div>
                    </dl>
                  </td>

                  <td
                    :if={@action != []}
                    class="py-4 pl-2 pr-4 text-sm font-medium text-right sm:pr-6 max-sm:flex max-sm:flex-wrap max-sm:items-center max-sm:gap-x-4 max-sm:gap-y-2 max-sm:border-t max-sm:border-base-300 max-sm:p-0 max-sm:pt-3 max-sm:text-left max-sm:[&:not(:has(>span>*))]:hidden"
                  >
                    <span
                      :for={action <- @action}
                      class="flex ml-1 max-sm:ml-0 max-sm:min-h-8 max-sm:items-center"
                    >
                      {render_slot(action, @row_item.(row))}
                    </span>
                  </td>
                </tr>
              </tbody>
            </table>
            {render_slot(@footer)}
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp table_key(%{id: id}), do: to_string(id)
  defp table_key(record), do: Phoenix.Param.to_param(record)

  defp table_record({id, record}) when is_binary(id), do: record
  defp table_record(record), do: record

  # These need to be written as two functions and not generalized to take a size & class name
  # so tailwind sees the full class names
  defp hidden_at_size(size) do
    case size do
      :small -> "sm:hidden"
      :medium -> "md:hidden"
      :large -> "lg:hidden"
      :xlarge -> "xl:hidden"
      nil -> ""
    end
  end

  defp table_cell_at_size(size) do
    case size do
      :small -> "sm:table-cell"
      :medium -> "md:table-cell"
      :large -> "lg:table-cell"
      :xlarge -> "xl:table-cell"
      nil -> ""
    end
  end

  @doc """
  Wraps the content with a hoverable tooltip.

  ## Examples
      <.with_tooltip>
        <Heroicons.question_mark_circle solid class="w-4 h-4 ml-0.5 " />
        <:tooltip>
          <div class="w-40">
            Messages over 1600 characters in length tend to get broken up into multiple texts.
          </div>
        </:tooltip>
      </.with_tooltip>
  """
  slot :tooltip, required: true

  slot :inner_block, required: true

  def with_tooltip(assigns) do
    ~H"""
    <span class="tooltip" tabindex="0">
      {render_slot(@inner_block)}
      <span class="tooltip-content">{render_slot(@tooltip)}</span>
    </span>
    """
  end

  @doc "Renders an inline status badge."
  attr :variant, :string,
    default: "neutral",
    values: ~w(neutral primary secondary accent info success warning error)

  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def badge(assigns) do
    ~H"""
    <span class={["badge", theme_class("badge", @variant), @class]} {@rest}>{render_slot(@inner_block)}</span>
    """
  end

  @doc "Renders a card with an optional title and actions."
  attr :class, :any, default: nil
  attr :rest, :global
  slot :title
  slot :inner_block, required: true
  slot :actions

  def card(assigns) do
    ~H"""
    <section class={["card border border-base-300 bg-base-100", @class]} {@rest}>
      <div class="card-body">
        <h2 :if={@title != []} class="card-title">{render_slot(@title)}</h2>
        {render_slot(@inner_block)}
        <div :if={@actions != []} class="card-actions justify-end">{render_slot(@actions)}</div>
      </div>
    </section>
    """
  end

  @doc "Renders a statistic inside a stats container."
  attr :title, :string, required: true
  attr :value, :any, required: true
  attr :description, :string, default: nil
  attr :class, :any, default: nil
  attr :rest, :global

  def stat(assigns) do
    ~H"""
    <div class={["stat", @class]} {@rest}>
      <div class="stat-title">{@title}</div>
      <div class="stat-value">{@value}</div>
      <div :if={@description} class="stat-desc">{@description}</div>
    </div>
    """
  end

  @doc "Renders an empty collection with an optional action."
  attr :title, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block
  slot :actions

  def empty_state(assigns) do
    ~H"""
    <div class={["rounded-box border border-dashed border-base-300 p-8 text-center", @class]}>
      <h3 class="font-semibold">{@title}</h3>
      <div :if={@inner_block != []} class="mt-2 text-sm text-base-content/60">
        {render_slot(@inner_block)}
      </div>
      <div :if={@actions != []} class="mt-4 flex justify-center gap-3">{render_slot(@actions)}</div>
    </div>
    """
  end

  @doc "A native keyboard-operable disclosure menu. Put links or buttons in list items."
  attr :id, :string, required: true
  attr :label, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def dropdown(assigns) do
    ~H"""
    <details
      id={@id}
      class={["dropdown", @class]}
      phx-click-away={JS.remove_attribute("open", to: "##{@id}")}
      phx-window-keydown={JS.remove_attribute("open", to: "##{@id}")}
      phx-key="escape"
    >
      <summary class="btn btn-outline">{@label}</summary>
      <ul class="dropdown-content menu z-10 mt-2 w-max min-w-48 rounded-box border border-base-300 bg-base-100 p-2 shadow-lg">
        {render_slot(@inner_block)}
      </ul>
    </details>
    """
  end

  @doc "Shows text on hover or keyboard focus. Use with_tooltip for rich content."
  attr :text, :string, required: true
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def tooltip(assigns) do
    ~H"""
    <span class={["tooltip", @class]} data-tip={@text} tabindex="0" aria-label={@text}>
      {render_slot(@inner_block)}
    </span>
    """
  end

  # Keep complete class names visible to Tailwind's scanner.
  defp theme_class("badge", variant) do
    case variant do
      "neutral" -> "badge-neutral"
      "primary" -> "badge-primary"
      "secondary" -> "badge-secondary"
      "accent" -> "badge-accent"
      "info" -> "badge-info"
      "success" -> "badge-success"
      "warning" -> "badge-warning"
      "error" -> "badge-error"
    end
  end

  @doc "Renders labeled details."
  slot :item, required: true do
    attr :title, :string
  end

  def list(assigns) do
    ~H"""
    <dl class="divide-y divide-base-300">
      <div :for={item <- @item} class="grid gap-2 py-4 sm:grid-cols-3 sm:gap-4">
        <dt class="font-medium">{item[:title]}</dt>
        <dd class="text-base-content/70 sm:col-span-2">{render_slot(item)}</dd>
      </div>
    </dl>
    """
  end

  ## JS Commands

  def show(js \\ %JS{}, selector) do
    JS.show(js,
      to: selector,
      transition:
        {"transition-all transform ease-out duration-300",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95",
         "opacity-100 translate-y-0 sm:scale-100"}
    )
  end

  def hide(js \\ %JS{}, selector) do
    JS.hide(js,
      to: selector,
      time: 200,
      transition:
        {"transition-all transform ease-in duration-200",
         "opacity-100 translate-y-0 sm:scale-100",
         "opacity-0 translate-y-4 sm:translate-y-0 sm:scale-95"}
    )
  end

  def show_modal(js \\ %JS{}, id) when is_binary(id) do
    js |> JS.push_focus() |> open_modal(id)
  end

  defp open_modal(js, id) do
    js
    |> JS.show(to: "##{id}", display: "grid")
    |> JS.add_class("modal-open", to: "##{id}")
    |> JS.show(
      to: "##{id}-bg",
      transition: {"transition-all transform ease-out duration-300", "opacity-0", "opacity-100"}
    )
    |> show("##{id}-container")
    |> JS.focus_first(to: "##{id}-content")
  end

  def hide_modal(js \\ %JS{}, id) do
    js
    |> JS.hide(
      to: "##{id}-bg",
      transition: {"transition-all transform ease-in duration-200", "opacity-100", "opacity-0"}
    )
    |> hide("##{id}-container")
    |> JS.hide(to: "##{id}", transition: {"block", "block", "hidden"})
    |> JS.remove_class("modal-open", to: "##{id}")
    |> JS.pop_focus()
  end

  def show_slideover(js \\ %JS{}, id) when is_binary(id) do
    js |> JS.push_focus() |> open_slideover(id)
  end

  defp open_slideover(js, id) do
    js
    |> JS.show(to: "##{id}", display: "grid")
    |> JS.add_class("drawer-open", to: "##{id}")
    |> JS.set_attribute({"checked", ""}, to: "##{id}-toggle")
    |> JS.show(to: "##{id}-bg")
    |> JS.show(
      to: "##{id}-container",
      display: "flex",
      time: 500,
      transition: {
        "transform transition ease-in-out duration-500",
        "translate-x-full",
        "translate-x-0"
      }
    )

    # The first field is focused by the SlideoverFocus hook once the panel is visible
  end

  def hide_slideover(js \\ %JS{}, id) do
    js
    |> JS.hide(to: "##{id}-bg")
    |> JS.hide(
      to: "##{id}-container",
      time: 500,
      transition:
        {"transform transition ease-in-out duration-500", "translate-x-0", "translate-x-full"}
    )
    |> JS.hide(to: "##{id}", transition: {"block", "block", "hidden"})
    |> JS.remove_class("drawer-open", to: "##{id}")
    |> JS.remove_attribute("checked", to: "##{id}-toggle")
    |> JS.pop_focus()
  end

  @doc """
  Translates an error message.
  """
  def translate_error({msg, opts}) do
    # Because the error messages we show in our forms and APIs
    # are defined inside Ecto, we need to translate them dynamically.
    Enum.reduce(opts, msg, fn {key, value}, acc ->
      String.replace(acc, "%{#{key}}", fn _ -> to_string(value) end)
    end)
  end

  @doc """
  Translates the errors for a field from a keyword list of errors.
  """
  def translate_errors(errors, field) when is_list(errors) do
    for {^field, {msg, opts}} <- errors, do: translate_error({msg, opts})
  end

  defp input_equals?(val1, val2) do
    Phoenix.HTML.html_escape(val1) == Phoenix.HTML.html_escape(val2)
  end
end

# Impelemntation of Phoenix.Param for results of Enum.with_index(foo)

defimpl Phoenix.Param, for: Tuple do
  def to_param({term, _i}), do: Phoenix.Param.to_param(term)
end
