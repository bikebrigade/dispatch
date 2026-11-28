defmodule BikeBrigadeWeb.CoreComponentsTest do
  use BikeBrigadeWeb.ConnCase, async: true
  import Phoenix.LiveViewTest
  import Phoenix.Component
  import BikeBrigadeWeb.CoreComponents

  defmodule StreamView do
    use Phoenix.LiveView, layout: false
    alias Phoenix.LiveView.JS

    def mount(_, _, socket),
      do: {:ok, stream(socket, :rows, [%{id: 1, name: "Ada"}, %{id: 2, name: "Grace"}])}

    def handle_event("replace", _, socket) do
      {:noreply,
       socket
       |> stream_delete(:rows, %{id: 1})
       |> stream_insert(:rows, %{id: 3, name: "Katherine"})}
    end

    def handle_event("select", %{"id" => id}, socket),
      do: {:noreply, Phoenix.LiveView.put_flash(socket, :info, "Selected #{id}")}

    def render(assigns) do
      ~H"""
      <.button phx-click="replace">Replace</.button>
      <.table
        id="people"
        rows={@streams.rows}
        row_item={fn {_id, row} -> row end}
        row_click={fn {_id, row} -> JS.push("select", value: %{id: row.id}) end}
      >
        <:col :let={row} label="Name">{row.name}</:col>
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
      """)
      |> Floki.parse_fragment!()

    assert Floki.find(html, "button.btn-outline[type=submit]") != []
    assert Floki.find(html, "button.btn-ghost[type=button]") != []
    assert Floki.find(html, "a.btn-primary[href='/riders']") != []
    assert Floki.find(html, "button[disabled]") != []
    assert length(Floki.find(html, "a")) == 1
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

  test "stream tables update, transform slot items and retain row click callbacks", %{conn: conn} do
    {:ok, view, _} = live_isolated(conn, StreamView)
    assert has_element?(view, "#people-rows[phx-update=stream] #rows-1", "Ada")
    view |> element("#rows-2 td") |> render_click()
    assert has_element?(view, "[role=alert]", "Selected 2")
    view |> element("button", "Replace") |> render_click()
    refute has_element?(view, "#rows-1")
    assert has_element?(view, "#rows-3", "Katherine")
    assert has_element?(view, "#rows-2", "Grace")
  end
end
