defmodule BikeBrigadeWeb.CampaignSignupMapLiveTest do
  use BikeBrigadeWeb.ConnCase, async: false
  alias BikeBrigade.{Accounts, Delivery, LocalizedDateTime}

  import Phoenix.LiveViewTest

  describe "Index - General" do
    setup ctx do
      program = fixture(:program, %{name: "ACME Delivery"})
      res = login_as_rider_with_signup_map(ctx)
      Map.merge(res, %{program: program})
    end

    test "It displays the expected number of campaigns for this week", ctx do
      campaigns =
        for _n <- 1..3 do
          fixture(:campaign, %{program_id: ctx.program.id})
        end

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")

      for c <- campaigns do
        assert has_element?(live, "#campaign-#{c.id}")
      end
    end

    test "It doesn't display private campaigns", ctx do
      private_campaigns =
        for _n <- 1..3 do
          fixture(:campaign_private)
        end

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")

      for c <- private_campaigns do
        refute has_element?(live, "#campaign-#{c.id}")
      end
    end

    test "It displays a campaign in a future week", ctx do
      campaign =
        fixture(:campaign, %{
          program_id: ctx.program.id,
          delivery_start: LocalizedDateTime.now() |> DateTime.add(7, :day),
          delivery_end:
            LocalizedDateTime.now() |> DateTime.add(7, :day) |> DateTime.add(60, :second)
        })

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")
      refute has_element?(live, "#campaign-#{campaign.id}")

      week_ahead = LocalizedDateTime.now() |> Date.add(7)
      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map?current_week=#{week_ahead}")
      assert has_element?(live, "#campaign-#{campaign.id}")
    end

    test "It displays a campaign in a previous week; button says 'Completed'", ctx do
      campaign = make_campaign_in_past(ctx.program.id)

      fixture(:task, %{campaign: campaign, rider: nil})

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")
      refute has_element?(live, "#campaign-#{campaign.id}")

      week_ago = LocalizedDateTime.now() |> Date.add(-7)
      {:ok, live, html} = live(ctx.conn, ~p"/campaigns/signup/map?current_week=#{week_ago}")
      assert has_element?(live, "#campaign-#{campaign.id}")
      assert html =~ "Completed"
    end

    test "Campaigns with no tasks display correct copy", ctx do
      campaign = fixture(:campaign, %{program_id: ctx.program.id})
      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")
      assert has_element?(live, "#campaign-#{campaign.id}", "Not ready")
    end

    test "It shows every day of the week, with a heading and a button in the day strip", ctx do
      fixture(:campaign, %{program_id: ctx.program.id})
      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")

      week = LocalizedDateTime.today() |> Date.beginning_of_week()

      for date <- Date.range(week, Date.add(week, 6)) do
        assert has_element?(live, "section#day-#{date}")
        assert has_element?(live, ~s{[data-day-button="day-#{date}"]})
      end
    end

    test "Each card is under its own day, including an evening delivery", ctx do
      monday = LocalizedDateTime.today() |> Date.beginning_of_week() |> Date.add(7)
      tuesday = Date.add(monday, 1)

      # 8 PM in Toronto is already the next day in UTC
      [noon, evening, next_noon] =
        for {date, time} <- [
              {monday, ~T[12:00:00]},
              {monday, ~T[20:00:00]},
              {tuesday, ~T[12:00:00]}
            ] do
          start = LocalizedDateTime.new!(date, time)

          fixture(:campaign, %{
            program_id: ctx.program.id,
            delivery_start: start,
            delivery_end: DateTime.add(start, 30, :minute)
          })
        end

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map?current_week=#{monday}")

      assert has_element?(live, "section#day-#{monday} #campaign-#{noon.id}")
      assert has_element?(live, "section#day-#{monday} #campaign-#{evening.id}")
      assert has_element?(live, "section#day-#{tuesday} #campaign-#{next_noon.id}")
      refute has_element?(live, "section#day-#{tuesday} #campaign-#{evening.id}")
    end

    test "A rescheduled campaign moves to its new day while the page is open", ctx do
      monday = LocalizedDateTime.today() |> Date.beginning_of_week() |> Date.add(7)
      tuesday = Date.add(monday, 1)
      start = LocalizedDateTime.new!(monday, ~T[12:00:00])

      campaign =
        fixture(:campaign, %{
          program_id: ctx.program.id,
          delivery_start: start,
          delivery_end: DateTime.add(start, 30, :minute)
        })

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map?current_week=#{monday}")
      assert has_element?(live, "section#day-#{monday} #campaign-#{campaign.id}")

      new_start = LocalizedDateTime.new!(tuesday, ~T[15:00:00])

      {:ok, _} =
        Delivery.update_campaign(campaign, %{
          delivery_start: new_start,
          delivery_end: DateTime.add(new_start, 30, :minute)
        })

      assert has_element?(live, "section#day-#{tuesday} #campaign-#{campaign.id}")
      refute has_element?(live, "section#day-#{monday} #campaign-#{campaign.id}")
    end

    test "A campaign rescheduled into the week appears while the page is open", ctx do
      monday = LocalizedDateTime.today() |> Date.beginning_of_week() |> Date.add(7)
      start = LocalizedDateTime.new!(Date.add(monday, 7), ~T[12:00:00])

      campaign =
        fixture(:campaign, %{
          program_id: ctx.program.id,
          delivery_start: start,
          delivery_end: DateTime.add(start, 30, :minute)
        })

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map?current_week=#{monday}")
      refute has_element?(live, "#campaign-#{campaign.id}")

      new_start = LocalizedDateTime.new!(monday, ~T[15:00:00])

      {:ok, _} =
        Delivery.update_campaign(campaign, %{
          delivery_start: new_start,
          delivery_end: DateTime.add(new_start, 30, :minute)
        })

      assert has_element?(live, "section#day-#{monday} #campaign-#{campaign.id}")
    end

    test "A day or week is only called full when every delivery is known to be filled", ctx do
      monday = LocalizedDateTime.today() |> Date.beginning_of_week() |> Date.add(7)
      tuesday = Date.add(monday, 1)
      path = ~p"/campaigns/signup/map?current_week=#{monday}"
      at = fn date -> LocalizedDateTime.new!(date, ~T[12:00:00]) end

      full =
        fixture(:campaign, %{
          program_id: ctx.program.id,
          delivery_start: at.(monday),
          delivery_end: DateTime.add(at.(monday), 30, :minute)
        })

      fixture(:task, %{campaign: full, rider: fixture(:rider)})

      {:ok, live, html} = live(ctx.conn, path)
      assert has_element?(live, "section#day-#{monday} h2 + span", "1 delivery · all full")
      assert has_element?(live, ~s{[data-day-button="day-#{monday}"]}, "Full")
      assert html =~ "Every spot is filled this week"

      # An opportunity signs up elsewhere, so we can't say its day or the week is full
      fixture(:opportunity, %{
        program_id: ctx.program.id,
        published: true,
        delivery_start: at.(tuesday),
        delivery_end: DateTime.add(at.(tuesday), 30, :minute)
      })

      {:ok, live, html} = live(ctx.conn, path)
      assert has_element?(live, "section#day-#{monday} h2 + span", "1 delivery · all full")
      assert has_element?(live, "section#day-#{tuesday} h2 + span", "1 delivery")
      refute has_element?(live, "section#day-#{tuesday} h2 + span", "full")
      refute has_element?(live, ~s{[data-day-button="day-#{tuesday}"]}, "Full")
      refute html =~ "Every spot is filled this week"
    end

    test "A day whose deliveries are over reads as completed, not full", ctx do
      today = LocalizedDateTime.today()
      start = LocalizedDateTime.new!(today, ~T[00:00:00])

      campaign =
        fixture(:campaign, %{
          program_id: ctx.program.id,
          delivery_start: start,
          delivery_end: DateTime.add(start, 1, :second)
        })

      # it ended with a spot nobody took
      fixture(:task, %{campaign: campaign, rider: nil})

      {:ok, live, html} = live(ctx.conn, ~p"/campaigns/signup/map")

      assert has_element?(live, "section#day-#{today} h2 + span", "Completed")
      refute has_element?(live, "section#day-#{today} h2 + span", "full")
      assert has_element?(live, ~s{[data-day-button="day-#{today}"]}, "Done")
      refute html =~ "Every spot is filled this week"
    end

    test "An opportunity that hides its address shows its neighbourhood, not the address", ctx do
      monday = LocalizedDateTime.today() |> Date.beginning_of_week() |> Date.add(7)
      start = LocalizedDateTime.new!(monday, ~T[12:00:00])

      [shown, hidden] =
        for hide_address <- [false, true] do
          fixture(:opportunity, %{
            program_id: ctx.program.id,
            published: true,
            hide_address: hide_address,
            delivery_start: start,
            delivery_end: DateTime.add(start, 30, :minute)
          })
        end

      area = BikeBrigade.Locations.neighborhood_areas([hidden.location_id])[hidden.location_id]
      assert %{"type" => type, "coordinates" => _} = area.outline
      assert type in ["Polygon", "MultiPolygon"]

      {:ok, live, html} = live(ctx.conn, ~p"/campaigns/signup/map?current_week=#{monday}")

      assert has_element?(live, "#opportunity-#{shown.id}[data-lat]", shown.location.address)
      refute has_element?(live, "#opportunity-#{shown.id}[data-area]")

      # the card names the neighbourhood, and points the map at its shape
      card = "#opportunity-#{hidden.id}"
      assert has_element?(live, card, "#{area.name} · address at sign-up")
      assert has_element?(live, ~s{#{card}[data-area="#{area.id}"]})

      # the address and where it is never reach the page
      refute has_element?(live, card, hidden.location.address)
      refute has_element?(live, "#{card}[data-lat]")
      refute has_element?(live, "#{card}[data-lng]")
      refute has_element?(live, "#{card}[data-address]")

      # the map gets that neighbourhood's shape, and only that one
      [areas_json] =
        html |> Floki.parse_document!() |> Floki.attribute("#signup-week", "data-areas")

      areas = Jason.decode!(areas_json)
      assert Map.keys(areas) == ["#{area.id}"]

      assert %{"name" => name, "outline" => %{"type" => _}, "lat" => lat, "lng" => lng} =
               areas["#{area.id}"]

      assert name == area.name
      assert is_float(lat) and is_float(lng)
    end

    test "Opportunities added, changed or removed show up while the page is open", ctx do
      monday = LocalizedDateTime.today() |> Date.beginning_of_week() |> Date.add(7)
      start = LocalizedDateTime.new!(monday, ~T[12:00:00])

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map?current_week=#{monday}")

      opportunity =
        fixture(:opportunity, %{
          program_id: ctx.program.id,
          published: true,
          delivery_start: start,
          delivery_end: DateTime.add(start, 30, :minute)
        })

      assert has_element?(live, "section#day-#{monday} #opportunity-#{opportunity.id}")

      {:ok, opportunity} = Delivery.update_opportunity(opportunity, %{published: false})
      refute has_element?(live, "#opportunity-#{opportunity.id}")

      {:ok, opportunity} = Delivery.update_opportunity(opportunity, %{published: true})
      assert has_element?(live, "#opportunity-#{opportunity.id}")

      {:ok, _} = Delivery.delete_opportunity(opportunity)
      refute has_element?(live, "#opportunity-#{opportunity.id}")
    end

    test "Cards show the program's short name and the pickup address", ctx do
      {:ok, program} =
        Delivery.update_program(ctx.program, %{short_code: "acm"})

      campaign = fixture(:campaign, %{program_id: program.id})
      fixture(:task, %{campaign: campaign, rider: nil})

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")

      assert has_element?(live, "#campaign-#{campaign.id}[data-code=ACM]", "ACM")
      assert has_element?(live, "#campaign-#{campaign.id}", campaign.location.address)
    end

    test "A day whose last delivery starts at 11 PM ends at 12 AM, not 12 PM", ctx do
      next_monday = LocalizedDateTime.today() |> Date.beginning_of_week() |> Date.add(7)
      start = LocalizedDateTime.new!(next_monday, ~T[23:00:00])

      fixture(:campaign, %{
        program_id: ctx.program.id,
        delivery_start: start,
        delivery_end: DateTime.add(start, 30, :minute)
      })

      {:ok, _live, html} = live(ctx.conn, ~p"/campaigns/signup/map?current_week=#{next_monday}")
      ticks = html |> Floki.parse_document!() |> Floki.find("section#day-#{next_monday}")

      assert Floki.text(ticks) =~ "11 PM"
      assert Floki.text(ticks) =~ "12 AM"
      refute Floki.text(ticks) =~ "12 PM"
    end
  end

  describe "Index - user without a rider" do
    test "sees open deliveries as open, not as signed up", ctx do
      user = fixture(:user, %{})
      {:ok, user} = Accounts.update_user_flags(user, %{signup_map: true})
      conn = login_user(ctx.conn, user)

      campaign = fixture(:campaign, %{program_id: fixture(:program).id})
      fixture(:task, %{campaign: campaign, rider: nil})
      fixture(:task, %{campaign: campaign, rider: nil})

      {:ok, live, _html} = live(conn, ~p"/campaigns/signup/map")

      assert has_element?(live, "#campaign-#{campaign.id}", "2 open")
      refute has_element?(live, "#campaign-#{campaign.id}", "Signed up")
    end
  end

  describe "Index - Campaign shows correct signup button" do
    setup ctx do
      program = fixture(:program, %{name: "ACME Delivery"})
      res = login_as_rider_with_signup_map(ctx)
      Map.merge(res, %{program: program})
    end

    test "A campaign shows the correct filled to total tasks", ctx do
      campaign = fixture(:campaign, %{program_id: ctx.program.id})
      rider_1 = fixture(:rider, %{name: "Hannah Bannana"})
      _rider_2 = fixture(:rider, %{name: "Kiwi Stevie"})
      fixture(:task, %{campaign: campaign, rider: rider_1})
      fixture(:task, %{campaign: campaign, rider: nil})

      {:ok, _live, html} = live(ctx.conn, ~p"/campaigns/signup/map")

      # HACK to cleanup html with tons of whitespace.
      # Could also just use Floki to find the element and test it's there.
      normalized_html = html |> String.split() |> Enum.join(" ")
      assert normalized_html =~ "1 open"
    end

    test "'Join as backup' when every task is assigned", ctx do
      campaign = fixture(:campaign, %{program_id: ctx.program.id})
      fixture(:task, %{campaign: campaign, rider: fixture(:rider)})

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")
      assert has_element?(live, "#campaign-#{campaign.id}", "Full")
      assert has_element?(live, "#campaign-#{campaign.id} a", "Join as backup")
    end

    test "'Backup ✓' once the rider is a backup rider, including while the page is open", ctx do
      campaign = fixture(:campaign, %{program_id: ctx.program.id})
      fixture(:task, %{campaign: campaign, rider: fixture(:rider)})

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")
      assert has_element?(live, "#campaign-#{campaign.id} a", "Join as backup")

      {:ok, _} =
        Delivery.create_backup_campaign_rider(%{
          "campaign_id" => campaign.id,
          "rider_id" => ctx.rider.id
        })

      assert has_element?(live, "#campaign-#{campaign.id}", "✓ Backup")
      assert has_element?(live, "#campaign-#{campaign.id} a", "Backup ✓")
      refute has_element?(live, "#campaign-#{campaign.id} a", "Join as backup")

      # and on a fresh load
      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")
      assert has_element?(live, "#campaign-#{campaign.id} a", "Backup ✓")
    end

    test "Updates a campaign's counts while the page is open", ctx do
      campaign = fixture(:campaign, %{program_id: ctx.program.id})
      task = fixture(:task, %{campaign: campaign, rider: nil})
      fixture(:task, %{campaign: campaign, rider: nil})

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")
      assert has_element?(live, "#campaign-#{campaign.id}", "2 open")

      {:ok, _} = Delivery.update_task(task, %{assigned_rider_id: fixture(:rider).id})
      assert has_element?(live, "#campaign-#{campaign.id}", "1 open")

      for t <- Delivery.get_campaign(campaign.id, preload: [:tasks]).tasks do
        {:ok, _} = Delivery.delete_task(t)
      end

      assert has_element?(live, "#campaign-#{campaign.id}", "Not ready")
    end

    test "'signup' when rider hasn't signed up and there are open tasks", ctx do
      campaign = fixture(:campaign, %{program_id: ctx.program.id})
      rider_1 = fixture(:rider, %{name: "Hannah Bannana"})
      fixture(:rider, %{name: "Kiwi Stevie"})
      fixture(:task, %{campaign: campaign, rider: rider_1})
      fixture(:task, %{campaign: campaign, rider: nil})

      {:ok, _live, html} = live(ctx.conn, ~p"/campaigns/signup/map")
      assert html =~ "Sign up"
    end

    test "'signed up for N deliveries' if open deliveries and rider has at least one.", ctx do
      campaign = fixture(:campaign, %{program_id: ctx.program.id})
      fixture(:task, %{campaign: campaign, rider: ctx.rider})
      fixture(:task, %{campaign: campaign, rider: ctx.rider})
      fixture(:task, %{campaign: campaign, rider: nil})

      {:ok, _live, html} = live(ctx.conn, ~p"/campaigns/signup/map")
      assert html =~ "Signed up for 2 deliveries"
    end
  end

  describe "Index - filter by urgent campaign" do
    setup ctx do
      program = fixture(:program, %{name: "ACME Delivery"})
      res = login_as_rider_with_signup_map(ctx)

      campaign = fixture(:campaign, %{program_id: program.id})
      campaign2 = fixture(:campaign, %{program_id: program.id})
      campaign3 = fixture(:campaign, %{program_id: program.id})

      Map.merge(res, %{
        program: program,
        campaign: campaign,
        campaign2: campaign2,
        campaign3: campaign3
      })
    end

    test "It shows urgent campaigns when called with `campaign_ids`", ctx do
      {:ok, live, html} =
        live(
          ctx.conn,
          ~p"/campaigns/signup/map?campaign_ids[]=#{ctx.campaign.id}&campaign_ids[]=#{ctx.campaign2.id}"
        )

      assert html =~ "These deliveries need riders in the next 48 hours:"
      assert live |> has_element?("#campaign-#{ctx.campaign.id}")
      assert live |> has_element?("#campaign-#{ctx.campaign2.id}")
      refute live |> has_element?("#campaign-#{ctx.campaign3.id}")

      # assert that only 2 campaigns - the ones who's ids we sent
      assert Floki.parse_document!(html)
             |> Floki.find(".campaign-item")
             |> Enum.count() == 2
    end
  end

  describe "Index - show opportunities (links to spreadhseet)" do
    setup ctx do
      program = fixture(:program, %{name: "ACME Delivery"})
      res = login_as_rider_with_signup_map(ctx)
      Map.merge(res, %{program: program})
    end

    test "It displays the link to the spreadsheet", ctx do
      campaigns =
        for _n <- 1..3 do
          fixture(:campaign, %{program_id: ctx.program.id})
        end

      opportunity = fixture(:opportunity, %{program_id: ctx.program.id, published: true})

      {:ok, live, _html} = live(ctx.conn, ~p"/campaigns/signup/map")

      for c <- campaigns do
        assert has_element?(live, "#campaign-#{c.id}")
      end

      assert has_element?(live, ~s{[href="#{opportunity.signup_link}"]})
    end
  end

  describe "Flag" do
    test "riders without the signup_map flag are sent to the classic page", ctx do
      %{conn: conn} = login_as_rider(ctx)

      assert {:error, {:live_redirect, %{to: "/campaigns/signup"}}} =
               live(conn, ~p"/campaigns/signup/map")
    end

    test "the classic page sends flagged riders to the map, keeping the week", ctx do
      %{conn: conn} = login_as_rider_with_signup_map(ctx)

      assert {:error, {:live_redirect, %{to: to}}} =
               live(conn, ~p"/campaigns/signup?current_week=2026-11-23")

      assert to == "/campaigns/signup/map?current_week=2026-11-23"
    end

    test "switching to the classic view turns the flag off", ctx do
      %{conn: conn, user: user} = login_as_rider_with_signup_map(ctx)
      {:ok, live, _html} = live(conn, ~p"/campaigns/signup/map")

      live |> element("#use-classic-signup") |> render_click()

      assert_redirect(
        live,
        ~p"/campaigns/signup?current_week=#{Date.beginning_of_week(LocalizedDateTime.today())}"
      )

      refute Accounts.get_user(user.id).flags.signup_map
    end

    test "riders aren't offered the new page from the classic one", ctx do
      %{conn: conn, user: user} = login_as_rider(ctx)
      {:ok, live, _html} = live(conn, ~p"/campaigns/signup")

      refute has_element?(live, "#use-signup-map")

      # nor can they turn it on by sending the event themselves
      render_click(live, "use_signup_map")
      refute Accounts.get_user(user.id).flags.signup_map
    end

    test "switching pages keeps the user's other flags, even from a page opened earlier", ctx do
      %{conn: conn, user: user} = login_as_rider_and_dispatcher(ctx)
      {:ok, live, _html} = live(conn, ~p"/campaigns/signup")

      # e.g. they opted into the messaging inbox in another tab
      {:ok, _} = Accounts.update_user_flags(user, %{unified_messaging: true})

      live |> element("#use-signup-map") |> render_click()

      assert %{signup_map: true, unified_messaging: true} = Accounts.get_user(user.id).flags
    end

    test "a dispatcher trying the new page from the classic one turns the flag on", ctx do
      %{conn: conn, user: user} = login_as_rider_and_dispatcher(ctx)
      {:ok, live, _html} = live(conn, ~p"/campaigns/signup")

      live |> element("#use-signup-map") |> render_click()

      assert_redirect(
        live,
        ~p"/campaigns/signup/map?current_week=#{Date.beginning_of_week(LocalizedDateTime.today())}"
      )

      assert Accounts.get_user(user.id).flags.signup_map
    end
  end

  defp login_as_rider_with_signup_map(ctx) do
    %{user: user} = res = login_as_rider(ctx)
    {:ok, user} = Accounts.update_user_flags(user, %{signup_map: true})
    %{res | user: user}
  end

  defp make_campaign_in_past(program_id) do
    fixture(:campaign, %{
      program_id: program_id,
      delivery_start: LocalizedDateTime.now() |> DateTime.add(-7, :day),
      delivery_end: LocalizedDateTime.now() |> DateTime.add(-7, :day) |> DateTime.add(60, :second)
    })
  end
end
