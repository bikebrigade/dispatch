defmodule BikeBrigadeWeb.CoreComponentsTest do
  use BikeBrigadeWeb.ConnCase, async: true
  import Phoenix.LiveViewTest
  import Phoenix.Component
  import BikeBrigadeWeb.CoreComponents

  defmodule StreamView do
    use Phoenix.LiveView, layout: false
    alias Phoenix.LiveView.JS

    def mount(_, _, socket) do
      records = [%{id: 1, name: "Ada"}, %{id: 2, name: "Grace"}]

      {:ok,
       socket
       |> assign(records: records, selected: MapSet.new(), clicks: 0)
       |> stream_configure(:rows, dom_id: &"person-#{&1.id}")
       |> stream(:rows, records)}
    end

    def handle_event("replace", _, socket) do
      {:noreply,
       socket
       |> stream_delete(:rows, %{id: 1})
       |> stream_insert(:rows, %{id: 3, name: "Katherine"})}
    end

    def handle_event("select", %{"id" => id}, socket) do
      {:noreply,
       socket
       |> update(:clicks, &(&1 + 1))
       |> Phoenix.LiveView.put_flash(:info, "Selected #{id}")}
    end

    def handle_event("selection", %{"stream-selection" => values}, socket) do
      selected =
        for {id, "true"} <- values, id != "all", into: MapSet.new(), do: String.to_integer(id)

      changed = MapSet.symmetric_difference(selected, socket.assigns.selected)

      socket =
        Enum.reduce(socket.assigns.records, socket, fn record, socket ->
          if MapSet.member?(changed, record.id),
            do: stream_insert(socket, :rows, record),
            else: socket
        end)

      {:noreply, Phoenix.Component.assign(socket, :selected, selected)}
    end

    def render(assigns) do
      ~H"""
      <.button phx-click="replace">Replace</.button>
      <p id="row-click-count">{@clicks}</p>
      <form id="stream-selection" phx-change="selection"></form>
      <.table
        id="people"
        row_id={fn {_id, row} -> "wrong-#{row.id}" end}
        checkboxes="stream-selection"
        row_count={2}
        checkboxes_selected={@selected}
        rows={@streams.rows}
        row_item={fn {_id, row} -> row end}
        row_click={fn {_id, row} -> JS.push("select", value: %{id: row.id}) end}
      >
        <:col :let={row} label="Name">{row.name}</:col>
        <:action :let={row}>
          <.button phx-click={JS.push("select", value: %{id: row.id})}>Select {row.name}</.button>
        </:action>
        <:bulk_action>
          <.button type="button">Message selected</.button>
        </:bulk_action>
      </.table>
      <.flash_group flash={@flash} />
      """
    end
  end

  test "standalone inputs have safe defaults and labels", _ do
    html = render_component(&input/1, name: "email", label: "Email") |> Floki.parse_fragment!()
    assert Floki.find(html, "input#email[name=email]") != []
    assert Floki.find(html, "label[for=email]") != []
    assert Floki.find(html, "[aria-invalid=true]") == []
  end

  test "field inputs associate help and validation errors, and preserve classes" do
    form = to_form(%{"email" => "bad"}, as: :rider, errors: [email: {"is invalid", []}])

    html =
      render_component(&input/1,
        field: form[:email],
        help_text: "Contact address",
        class: "custom",
        error_class: "invalid"
      )
      |> Floki.parse_fragment!()

    assert Floki.find(
             html,
             "input#rider_email.custom.invalid[aria-invalid=true][aria-describedby='rider_email-help rider_email-errors']"
           ) != []

    assert Floki.text(Floki.find(html, "#rider_email-errors")) =~ "is invalid"
  end

  test "unused field errors are hidden" do
    form =
      to_form(%{"email" => "", "_unused_email" => ""},
        as: :rider,
        errors: [email: {"is invalid", []}]
      )

    html = render_component(&input/1, field: form[:email])
    refute html =~ "is invalid"
  end

  test "hidden inputs have no fieldset and normalize dates" do
    html =
      render_component(&input/1, type: "hidden", name: "token", value: "abc")
      |> Floki.parse_fragment!()

    assert Floki.find(html, "input[type=hidden][value=abc]") != []
    assert Floki.find(html, "fieldset") == []
    html = render_component(&input/1, type: "date", name: "date", value: ~D[2026-11-28])
    assert html =~ ~s(value="2026-11-28")
  end

  test "checkboxes normalize false and preserve disabled/form on hidden fallback" do
    html =
      render_component(&input/1,
        type: "checkbox",
        name: "active",
        value: "false",
        disabled: true,
        form: "profile"
      )
      |> Floki.parse_fragment!()

    assert Floki.find(html, "input[type=checkbox][checked]") == []
    assert Floki.find(html, "input[type=hidden][disabled][form=profile][value=false]") != []
  end

  test "multiple selects accept integer IDs and checkboxes keep explicit checked values" do
    html =
      render_component(&input/1,
        type: "select",
        name: "ids[]",
        multiple: true,
        options: [{"Selected", 300}, {"Other", 301}],
        value: [300]
      )
      |> Floki.parse_fragment!()

    assert Floki.find(html, "option[value='300'][selected]") != []
    assert Floki.find(html, "option[value='301'][selected]") == []

    html =
      render_component(&input/1, type: "checkbox", name: "active", value: false, checked: true)
      |> Floki.parse_fragment!()

    assert Floki.find(html, "input[type=checkbox][checked]") != []
  end

  test "toggles are labeled native checkbox switches" do
    html =
      render_component(&toggle/1, enabled: true, name: "active", label: "Active")
      |> Floki.parse_fragment!()

    assert Floki.find(html, "label input[type=checkbox][role=switch][checked]") != []
    assert Floki.find(html, "input[type=hidden][name=active][value=false]") != []
  end

  test "button aliases, navigation, submit and disabled behavior" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.button color={:white}>Save</.button>
      <.button color={:clear} phx-click="close">Close</.button>
      <.button variant="primary" navigate="/riders">Riders</.button>
      <.button navigate="/riders" disabled>Unavailable</.button>
      <.button type="submit" navigate={nil}>Save with nil navigate</.button>
      <.button type="submit" href={nil}>Save with nil href</.button>
      <.button type="submit" patch={nil}>Save with nil patch</.button>
      """)
      |> Floki.parse_fragment!()

    assert Floki.find(html, "button.btn-soft[type=submit]") != []
    assert Floki.find(html, "button.btn-ghost[type=button]") != []
    assert Floki.find(html, "a.btn-primary[href='/riders']") != []
    assert Floki.find(html, "button[disabled]") != []
    assert length(Floki.find(html, "a")) == 1
    assert length(Floki.find(html, "button[type=submit]:not([disabled])")) == 4
  end

  test "disabled-color link buttons stay links, and :lightred is an error outline" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.button color={:disabled} navigate="/campaigns/signup/1">Completed</.button>
      <.button color={:disabled}>Not a link</.button>
      <.button color={:lightred}>Delete</.button>
      """)
      |> Floki.parse_fragment!()

    assert Floki.find(html, "a.btn-soft[href='/campaigns/signup/1']") != []
    assert Floki.find(html, "a.btn-disabled") == []
    assert Floki.find(html, "button.btn-disabled[disabled]") != []
    assert Floki.find(html, "button.btn-error.btn-outline") != []
  end

  test "tables only show the bulk toolbar when they have bulk actions" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <form id="sel"></form>
      <.table
        id="t"
        rows={[%{id: 1, name: "Ada"}]}
        checkboxes="sel"
        checkboxes_selected={MapSet.new([1])}
      >
        <:col :let={row} label="Name">{row.name}</:col>
      </.table>
      """)
      |> Floki.parse_fragment!()

    assert Floki.find(html, "[role=toolbar]") == []
  end

  test "time controls preserve minute precision and radio values preserve booleans" do
    html = render_component(&input/1, type: "time", name: "time", value: ~T[12:34:56])
    assert html =~ ~s(value="12:34")
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.radio_group name="enter_building" value={false} label="Enter building">
        <:radio label="Yes" value={true} />
        <:radio label="No" value={false} />
      </.radio_group>
      """)
      |> Floki.parse_fragment!()

    assert Floki.find(html, "input[type=radio][value=false][checked]") != []
    assert Floki.find(html, "input[type=radio][value=true]:not([checked])") != []
  end

  test "dialogs render valid dismissal commands and associate their titles" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.modal id="confirm"><:title>Confirm deletion</:title>Are you sure?</.modal>
      <.slideover id="edit">
        <:title>Edit rider</:title><input name="name" />
      </.slideover>
      """)
      |> Floki.parse_fragment!()

    assert Floki.find(html, "#confirm[role=dialog][aria-labelledby=confirm-title]") != []
    assert Floki.find(html, "#edit[role=dialog][aria-labelledby=edit-title]") != []
    assert Floki.find(html, "#edit-container [name=name]") != []
    # daisyUI locks root scrolling whenever any drawer toggle is checked.
    assert Floki.find(html, ".drawer-toggle[checked]") == []
  end

  test "row_id callbacks still customize list rows" do
    assigns = %{}

    html =
      rendered_to_string(~H"""
      <.table id="list" rows={[%{id: 1, name: "Ada"}]} row_id={fn row -> "custom-#{row.id}" end}>
        <:col :let={row} label="Name">{row.name}</:col>
      </.table>
      """)
      |> Floki.parse_fragment!()

    assert Floki.find(html, "tr#custom-1") != []
  end

  describe "phone card layout" do
    setup do
      assigns = %{selected: MapSet.new([2])}

      html =
        rendered_to_string(~H"""
        <.table
          id="cards"
          rows={[%{id: 1, name: "Ada", role: "Rider"}, %{id: 2, name: "Grace", role: "Dispatcher"}]}
          checkboxes="card-selection"
          checkboxes_selected={@selected}
          sort_click={Phoenix.LiveView.JS.push("sort")}
          sort_field={:name}
          sort_order={:asc}
        >
          <:col :let={row} label="Name" sortable_field={:name} default_order={:asc}>
            {row.name}
          </:col>
          <:col :let={row} label="Role" show_at={:large}>{row.role}</:col>
          <:action :let={row}>
            <.link navigate={"/people/#{row.id}/edit"}>Edit</.link>
          </:action>
        </.table>
        """)
        |> Floki.parse_fragment!()

      %{html: html}
    end

    test "rows become cards below sm, with labels for every column but the title", %{html: html} do
      [row] = Floki.find(html, "tr#cards-1")
      assert row |> Floki.attribute("class") |> hd() =~ "max-sm:flex"

      labels =
        row
        |> Floki.find("td > span[class*='max-sm:block']")
        |> Enum.map(&String.trim(Floki.text(&1)))

      assert labels == ["Role"]
      # show_at columns are hidden in the table but shown in the card
      [role_cell] = Floki.find(row, "td[class*='lg:table-cell']")
      assert role_cell |> Floki.attribute("class") |> hd() =~ "max-sm:flex"
      assert Floki.text(role_cell) =~ "Rider"
    end

    test "actions stay in the card", %{html: html} do
      assert Floki.find(html, "tr#cards-1 td:last-child a[href='/people/1/edit']") != []
      assert Floki.find(html, "tr#cards-2 td:last-child a[href='/people/2/edit']") != []
    end

    test "checkboxes, select all and sorting are reachable above the cards", %{html: html} do
      assert Floki.find(
               html,
               "thead label input#card-selection_all[phx-hook=CheckboxAll][data-num-checked='1']"
             ) != []

      assert Floki.find(html, "tr#cards-2 input#card-selection_2[form=card-selection][checked]") !=
               []

      assert Floki.find(html, "tr#cards-2[class*='max-sm:border-primary']") != []
      assert Floki.find(html, "tr#cards-1 input#card-selection_1:not([checked])") != []

      [sort_th] = Floki.find(html, "thead th[aria-sort=ascending]")
      assert sort_th |> Floki.attribute("class") |> hd() =~ "max-sm:flex"
      assert Floki.find(sort_th, "[data-test-id=sort_name][phx-value-order=desc]") != []
      # non-sortable headers are hidden on phones
      role_th = Floki.find(html, "thead th:not([aria-sort])") |> Enum.at(1)
      assert role_th |> Floki.attribute("class") |> hd() =~ "max-sm:hidden"
    end

    test "tables without checkboxes or sorting hide the header on phones" do
      assigns = %{}

      html =
        rendered_to_string(~H"""
        <.table id="plain" rows={[%{id: 1, name: "Ada"}]}>
          <:col :let={row} label="Name">{row.name}</:col>
        </.table>
        """)
        |> Floki.parse_fragment!()

      assert Floki.find(html, "#plain thead[class*='max-sm:hidden']") != []
    end
  end

  test "stream cards keep their stream ids and phone layout", %{conn: conn} do
    {:ok, view, _} = live_isolated(conn, StreamView)

    assert has_element?(
             view,
             "#people-rows[phx-update=stream] > tr#person-1[class*='max-sm:flex']"
           )

    assert has_element?(view, "#person-2 td:last-child button", "Select Grace")
  end

  test "selectable streams refresh affected rows together with the selection assign", %{
    conn: conn
  } do
    {:ok, view, _} = live_isolated(conn, StreamView)

    view
    |> element("#stream-selection")
    |> render_change(%{"stream-selection" => %{"2" => "true"}})

    assert has_element?(view, "#person-2 input[type=checkbox][checked]")
    assert has_element?(view, "#person-2.bg-base-200")
    assert has_element?(view, "#people [aria-label='Select all rows'][data-num-checked='1']")
    assert has_element?(view, "#people [role=toolbar]")

    view
    |> element("#stream-selection")
    |> render_change(%{"stream-selection" => %{"2" => "false"}})

    refute has_element?(view, "#person-2 input[type=checkbox][checked]")
    refute has_element?(view, "#person-2.bg-base-200")
    assert has_element?(view, "#people [data-num-checked='0']")
    refute has_element?(view, "#people [role=toolbar]")
  end

  test "row actions have a native keyboard control outside clickable cells", %{conn: conn} do
    {:ok, view, _} = live_isolated(conn, StreamView)
    view |> element("#person-2 button", "Select Grace") |> render_click()
    assert has_element?(view, "#row-click-count", "1")
    assert has_element?(view, "#flash-group-info", "Selected 2")
  end

  test "flash timers retain their dismissal action and exempt connection notices" do
    html =
      render_component(&flash_group/1, flash: %{"info" => "Saved"}) |> Floki.parse_fragment!()

    assert Floki.find(
             html,
             "#flash-group-info[phx-hook=Flash][data-dismiss-after='5000'][data-show][phx-click]"
           ) != []

    assert Floki.find(
             html,
             "#flash-group-client-error[phx-hook], #flash-group-server-error[phx-hook]"
           ) == []

    assert Floki.find(html, "#flash-group-info button[phx-click]") == []
  end

  test "stream tables update, transform slot items and retain row click callbacks", %{conn: conn} do
    {:ok, view, _} = live_isolated(conn, StreamView)
    assert has_element?(view, "#people-rows[phx-update=stream] #person-1", "Ada")
    view |> element("#person-2 td:nth-child(2)") |> render_click()
    assert has_element?(view, "[role=alert]", "Selected 2")
    view |> element("#flash-group-info") |> render_click()
    refute has_element?(view, "#flash-group-info")
    view |> element("button", "Replace") |> render_click()
    refute has_element?(view, "#person-1")
    assert has_element?(view, "#person-3", "Katherine")
    assert has_element?(view, "#person-2", "Grace")
  end
end
