defmodule BikeBrigade.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  def start(_type, _args) do
    topologies = Application.get_env(:libcluster, :topologies) || []

    children =
      [
        # Before Horde, so it outlives the MagicLinkMessenger that starts tasks on it
        {Task.Supervisor, name: BikeBrigade.TaskSupervisor},
        # Set up Clustering
        {Cluster.Supervisor, [topologies, [name: BikeBrigade.ClusterSupervisor]]},
        {Horde.Registry, [name: BikeBrigade.HordeRegistry, keys: :unique, members: :auto]},
        {Horde.DynamicSupervisor,
         [name: BikeBrigade.HordeSupervisor, strategy: :one_for_one, members: :auto]},
        # Start the Ecto repository
        BikeBrigade.Repo,
        # Start the Telemetry supervisor
        BikeBrigadeWeb.Telemetry,
        # Start the PubSub system
        {Phoenix.PubSub, name: BikeBrigade.PubSub},
        # Provide user presence
        BikeBrigade.Presence,
        BikeBrigade.RateLimiter,
        # Start the Endpoint (http/https)
        BikeBrigadeWeb.Endpoint,

        # Maintain state of text-based authentication codes
        BikeBrigade.AuthenticationMessenger,

        # Maintain state of single-use email sign-in links
        BikeBrigade.MagicLinkMessenger,

        # Send scheduled campaign messages
        BikeBrigade.ScheduledMessenger,

        # Post campaign delivery summaries to Slack
        BikeBrigade.CampaignSummaryPoster
      ]
      |> BikeBrigade.TaskRunner.append_child_spec()
      |> BikeBrigade.Google.append_child_spec()
      |> BikeBrigade.SlackApi.append_child_spec()
      |> BikeBrigade.SmsService.append_child_spec()
      |> BikeBrigade.EmailService.append_child_spec()
      |> BikeBrigade.Geocoder.append_child_spec()
      |> BikeBrigade.MediaStorage.append_child_spec()
      |> BikeBrigade.MailchimpApi.append_child_spec()

    # Hook up telemetry to Honeybadger
    BikeBrigade.HoneybadgerTelemetry.attach()

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: BikeBrigade.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  def config_change(changed, _new, removed) do
    BikeBrigadeWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
