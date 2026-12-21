defmodule BikeBrigadeWeb.Router do
  use BikeBrigadeWeb, :router

  import BikeBrigade.Utils, only: [dev?: 0]

  require Logger

  alias BikeBrigadeWeb.LiveHooks

  # Don't alert expired deliveries to honeybadger
  use Honeybadger.Plug
  def handle_errors(_conn, %{reason: %BikeBrigadeWeb.DeliveryExpiredError{}}), do: :ok
  def handle_errors(conn, err), do: super(conn, err)

  import BikeBrigadeWeb.AuthenticationController,
    only: [
      require_authenticated_user: 2,
      require_dispatcher: 2,
      redirect_if_user_is_authenticated: 2,
      get_user_from_session: 2
    ]

  @maintenance_mode false

  pipeline :sessions do
    plug :fetch_session
    plug :get_user_from_session
  end

  pipeline :browser do
    plug :accepts, ["html"]
    plug :sessions
    plug :fetch_live_flash
    plug :put_root_layout, {BikeBrigadeWeb.Layouts, :root}
    plug :protect_from_forgery_with_login_recovery
    plug :put_secure_browser_headers
    plug :check_maintenance_mode
  end

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/analytics" do
    pipe_through [:sessions, :fetch_live_flash, :require_dispatcher]

    forward "/", ReverseProxyPlug,
      upstream: Application.compile_env(:bike_brigade, __MODULE__)[:analytics_upstream],
      preserve_host_header: true,
      error_callback: &__MODULE__.log_reverse_proxy_error/1

    def log_reverse_proxy_error(error) do
      Logger.warning("ReverseProxyPlug network error: #{inspect(error)}")
    end
  end

  scope "/app", BikeBrigadeWeb do
    pipe_through [:browser]

    live "/delivery/:token", DeliveryLive.Show, :show
  end

  scope "/embed", BikeBrigadeWeb do
    pipe_through [:browser, :allow_framing]
    live "/calendar", CalendarLive.Index, :index
    live "/calendar/:id", CalendarLive.Index, :show

    if dev?() do
      get "/test", EmbedTestController, :index
    end
  end

  scope "/", BikeBrigadeWeb do
    pipe_through [:browser, :set_honeybadger_context]

    get "/", Plugs.RedirectUser,
      unauthenticated: [to: "/login"],
      dispatcher: [to: "/campaigns"],
      default: [to: "/home"]
  end

  scope "/", BikeBrigadeWeb do
    pipe_through [:browser, :redirect_if_user_is_authenticated]

    get "/login", AuthenticationController, :show
    post "/login", AuthenticationController, :login
    delete "/login", AuthenticationController, :cancel

    post "/login/email", MagicLinkController, :create
    get "/login/email/:token", MagicLinkController, :show
    post "/login/email/:token", MagicLinkController, :login
  end

  scope "/", BikeBrigadeWeb do
    pipe_through [:browser]

    get "/new-rider-guide", RedirectController, :new_rider_guide
  end

  # this scope is for authenticated users that aren't dispatchers (ie: riders).
  scope "/", BikeBrigadeWeb do
    pipe_through [:browser, :require_authenticated_user, :set_honeybadger_context]

    live_session :user, on_mount: LiveHooks.Authentication do
      live "/profile", RiderLive.Show, :profile
      live "/profile/edit", RiderLive.Show, :edit_profile
      live "/itinerary", ItineraryLive.Index, :index
      live "/home", RiderHomeLive.Index, :index
      live "/campaigns/signup", CampaignSignupLive.Index, :index
      # Behind the signup_map user flag; must come before /campaigns/signup/:id
      live "/campaigns/signup/map", CampaignSignupLive.MapIndex, :index
      live "/campaigns/signup/:id", CampaignSignupLive.Show, :new
      live "/campaigns/signup/:id/task/:task_id", CampaignSignupLive.Show, :rider_signup
      live "/leaderboard", StatsLive.Leaderboard, :show

      if dev?() do
        live "/mockups/fridge_signup", Mockups.FridgeSignupLive.MockA, :index
        live "/mockups/fridge_signup/a", Mockups.FridgeSignupLive.MockA, :index
        live "/mockups/fridge_signup/b", Mockups.FridgeSignupLive.MockB, :index
        live "/mockups/fridge_signup/c", Mockups.FridgeSignupLive.MockC, :index
        live "/mockups/fridge_signup/d", Mockups.FridgeSignupLive.Simple, :table
        live "/mockups/fridge_signup/e", Mockups.FridgeSignupLive.Simple, :preferences
        live "/mockups/fridge_signup/f", Mockups.FridgeSignupLive.Simple, :area
      end
    end

    delete "/logout", AuthenticationController, :logout
  end

  scope "/", BikeBrigadeWeb do
    pipe_through [:browser, :require_dispatcher, :set_honeybadger_context]

    live_session :dispatch, on_mount: {LiveHooks.Authentication, :require_dispatcher} do
      live "/riders", RiderLive.Index, :index
      live "/riders/message", RiderLive.Index, :message
      # this is mostly used for testing!
      live "/riders/map", RiderLive.Index, :map

      # Redirect for the old next url
      get "/riders-next", Plugs.Redirect, to: "/riders", status: :moved_permanently

      live "/stats", StatsLive.Dashboard, :show
      live "/stats/leaderboard", StatsLive.Leaderboard, :show
      live "/campaigns", CampaignLive.Index, :index
      live "/campaigns/new", CampaignLive.Index, :new
      live "/campaigns/:id/edit", CampaignLive.Index, :edit
      live "/campaigns/:id/duplicate", CampaignLive.Index, :duplicate

      live "/campaigns/:id", CampaignLive.Show, :show
      live "/campaigns/:id/show/edit", CampaignLive.Show, :edit
      live "/campaigns/:id/messaging", CampaignLive.Show, :messaging
      live "/campaigns/:id/messaging/riders/", CampaignLive.Show, :campaign_message_list
      live "/campaigns/:id/messaging/riders/:rider_id", CampaignLive.Show, :campaign_message_list
      live "/campaigns/:id/bulk_message", CampaignLive.Show, :bulk_message
      live "/campaigns/:id/add_rider", CampaignLive.Show, :add_rider
      live "/campaigns/:id/edit_rider/:rider_id", CampaignLive.Show, :edit_rider
      live "/campaigns/:id/tasks/new", CampaignLive.Show, :new_task
      live "/campaigns/:id/tasks/:task_id/edit", CampaignLive.Show, :edit_task
      live "/campaigns/:id/printable/assignments", PrintableLive.CampaignAssignments, :index
      live "/campaigns/:id/printable/safety_check", PrintableLive.SafetyCheck, :index

      live "/opportunities", OpportunityLive.Index, :index
      live "/opportunities/new", OpportunityLive.Index, :new
      live "/opportunities/:id/edit", OpportunityLive.Index, :edit

      live "/items", ItemLive.Index, :index
      live "/items/new", ItemLive.Index, :new
      live "/items/:id/edit", ItemLive.Index, :edit

      live "/riders/:id", RiderLive.Show, :show
      live "/riders/:id/show/edit", RiderLive.Show, :edit

      live "/users", UserLive.Index, :index
      live "/users/new", UserLive.Index, :new
      live "/users/:id/edit", UserLive.Index, :edit

      live "/users/:id", UserLive.Show, :show
      live "/users/:id/show/edit", UserLive.Show, :edit

      live "/messages", SmsMessageLive.Index, :index
      live "/messages/inbox", SmsMessageLive.Inbox, :index
      live "/messages/new", SmsMessageLive.Index, :new
      live "/messages/:id", SmsMessageLive.Index, :show
      live "/messages/:id/tasks", SmsMessageLive.Index, :tasks

      live "/programs", ProgramLive.Index, :index
      live "/programs/new", ProgramLive.Index, :new
      live "/programs/:id/edit", ProgramLive.Index, :edit
      live "/programs/:id/items/new", ProgramLive.Index, :new_item
      live "/programs/:id/items/:item_id/edit", ProgramLive.Index, :edit_item

      live "/programs/:id", ProgramLive.Show, :show
      live "/programs/:id/show/edit", ProgramLive.Show, :edit
      live "/programs/:id/campaigns/new", ProgramLive.Show, :new_campaign

      live "/banners", BannerLive.Index, :index
      live "/banners/new", BannerLive.Index, :new
      live "/banners/:id/edit", BannerLive.Index, :edit

      live "/tags", TagLive.Index, :index
      live "/tags/new", TagLive.Index, :new
      live "/tags/:id/edit", TagLive.Index, :edit

      live "/delivery_notes", DeliveryNoteLive.Index, :index

      live "/community_fridges", CommunityFridgeLive.Index, :index
      live "/community_fridges/new", CommunityFridgeLive.Index, :new
      live "/community_fridges/:id/edit", CommunityFridgeLive.Index, :edit

      # DaisyUI component gallery in dev
      if Application.compile_env(:bike_brigade, :dev_routes) do
        live "/dev/components", Dev.ComponentGalleryLive, :index
      end
    end

    get "/stats/leaderboard/download", ExportStatsController, :leaderboard

    # TODO: this is unused
    get "/campaigns/download_stats", CampaignController, :download_stats

    get "/campaigns/:id/download_assignments", CampaignController, :download_assignments
    get "/campaigns/:id/download_results", CampaignController, :download_results
  end

  scope "/", BikeBrigadeWeb do
    pipe_through [:api]

    get "/status", StatusController, :status
    get "/status/conn", StatusController, :conn
    post "/webhooks/twilio", Webhooks.Twilio, :incoming_sms
    post "/webhooks/twilio/status_callback", Webhooks.Twilio, :status_callback
    post "/webhooks/slack", Webhooks.Slack, :webhook
  end

  import Phoenix.LiveDashboard.Router

  scope "/" do
    pipe_through [:browser, :require_authenticated_user]
    live_dashboard "/dashboard", metrics: BikeBrigadeWeb.Telemetry, ecto_repos: [BikeBrigade.Repo]
  end

  defp set_honeybadger_context(conn, _opts) do
    user = conn.assigns[:current_user]

    if user do
      Honeybadger.context(user_id: user.id, user_email: user.email)
    end

    conn
  end

  defp protect_from_forgery_with_login_recovery(conn, opts) do
    protect_from_forgery(conn, opts)
  rescue
    error in Plug.CSRFProtection.InvalidCSRFTokenError ->
      if conn.method in ["POST", "DELETE"] and String.starts_with?(conn.request_path, "/login") do
        # Reject the submission, but let an expired form recover with a fresh GET.
        conn
        |> put_flash(:error, "Your login page expired. Please try again.")
        |> put_status(:see_other)
        |> redirect(to: login_recovery_path(conn.request_path))
        |> halt()
      else
        reraise error, __STACKTRACE__
      end
  end

  defp login_recovery_path("/login/email" <> _), do: "/login?via=email"
  defp login_recovery_path(_path), do: "/login"

  defp check_maintenance_mode(conn, _opts) do
    if @maintenance_mode do
      conn
      |> put_status(:service_unavailable)
      |> text("Down for maintenance, please check again in a few minutes")
      |> halt()
    else
      conn
    end
  end

  defp allow_framing(conn, _opts) do
    conn
    |> Plug.Conn.delete_resp_header("x-frame-options")
    |> Plug.Conn.put_resp_header(
      "content-security-policy",
      "base-uri 'self'; frame-ancestors 'self' https://bikebrigade.ca https://*.bikebrigade.ca https://bikebrigade.squarespace.com;"
    )
  end
end

defmodule BikeBrigadeWeb.Plugs.Redirect do
  import Plug.Conn, only: [halt: 1, put_status: 2]
  import Phoenix.Controller, only: [redirect: 2]

  @behaviour Plug

  @impl Plug
  def init(options) do
    options
  end

  @impl Plug
  def call(conn, options) do
    {status, options} = Keyword.pop(options, :status, :found)

    conn
    |> put_status(status)
    |> redirect(options)
    |> halt()
  end
end

defmodule BikeBrigadeWeb.Plugs.RedirectUser do
  alias BikeBrigadeWeb.Plugs.Redirect

  @behaviour Plug

  @impl Plug
  def init(options) do
    options
  end

  @impl Plug
  def call(conn, options) do
    case conn.assigns do
      %{current_user: %{is_dispatcher: true}} ->
        Redirect.call(conn, options[:dispatcher])

      %{current_user: _} ->
        Redirect.call(conn, options[:default])

      _ ->
        Redirect.call(conn, options[:unauthenticated])
    end
  end
end
